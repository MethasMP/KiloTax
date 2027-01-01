#!/usr/bin/env python3
"""Read-only ATO monitoring. Only a reviewed PR may publish statutory data.

A CPK instrument may continue across multiple income years. Car depreciation
limits have separate authority. Never infer either from an incomplete scrape.
"""
import argparse
import datetime as dt
import json
import math
import re
import sys
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, urlopen
from zoneinfo import ZoneInfo

BASELINE = Path(__file__).resolve().parents[1] / 'assets/data/ato_rates_baseline.json'
FIRST_YEAR = 2020
MINIMUM_LAST_YEAR = 2026  # never drop any currently supported historical year
ATO_CPK_SOURCE = "https://www.ato.gov.au/individuals-and-families/income-deductions-offsets-and-records/deductions-you-can-claim/work-related-deductions/cars-transport-and-travel/motor-vehicle-and-car-expenses/expenses-for-a-car-you-own-or-lease/cents-per-kilometre-method"


def start_year(date):
    return date.year if date.month >= 7 else date.year - 1


def fy(year):
    return f'{year}-{(year + 1) % 100:02d}'


def valid_https(url, host):
    if not isinstance(url, str):
        return False
    parts = urlsplit(url)
    return parts.scheme == 'https' and parts.netloc == host and bool(parts.path)


def validate_rows(rows):
    if not isinstance(rows, list) or not rows:
        raise ValueError('Expected a non-empty, complete statutory baseline list')
    by_year = {}
    active = 0
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError('Invalid row')
        year = row.get('startYear')
        if type(year) is not int or not FIRST_YEAR <= year <= 2200 or year in by_year:
            raise ValueError(f'Invalid or duplicate startYear: {year}')
        if row.get('financialYear') != fy(year):
            raise ValueError(f'Mismatching financialYear for {year}')
        rate, km, cap = (row.get(key) for key in ('centsPerKmRate', 'centsPerKmMaxKm', 'carDepreciationLimit'))
        if type(rate) not in (int, float) or not math.isfinite(rate) or not 0.5 <= rate <= 2 or abs(rate * 100 - round(rate * 100)) > 1e-8:
            raise ValueError(f'Invalid statutory rate for {year}')
        if type(km) not in (int, float) or km != 5000:
            raise ValueError(f'Invalid statutory km cap for {year}')
        if type(cap) not in (int, float) or not math.isfinite(cap) or not 10000 <= cap <= 1000000 or cap != int(cap):
            raise ValueError(f'Invalid car depreciation limit for {year}')
        instrument = row.get('cpkInstrumentId')
        if not isinstance(instrument, str) or not re.fullmatch(r'F\d{4}L\d{5}', instrument) or int(instrument[1:5]) > year:
            raise ValueError(f'Invalid CPK instrument for {year}')
        if row.get('sourceUrl') != f'https://www.legislation.gov.au/{instrument}' or not isinstance(row.get('legislativeRef'), str) or instrument not in row['legislativeRef'] or not isinstance(row.get('source'), str) or instrument not in row['source']:
            raise ValueError(f'Missing or inconsistent CPK provenance for {year}')
        if row.get('carLimitLegislativeRef') != 'ITAA 1997 s.40-230' or not valid_https(row.get('carLimitSourceUrl'), 'www.ato.gov.au'):
            raise ValueError(f'Missing separate depreciation authority for {year}')
        if 'logbook_min_weeks' in row or 'logbook_validity_years' in row:
            raise ValueError(f'Noncanonical logbook aliases for {year}')
        if ('logbookMinWeeks' in row and row['logbookMinWeeks'] != 12) or ('logbookValidityYears' in row and row['logbookValidityYears'] != 5):
            raise ValueError(f'Invalid logbook statutory fields for {year}')
        if type(row.get('isActive')) is not bool:
            raise ValueError(f'Invalid isActive for {year}')
        active += row['isActive']
        by_year[year] = row
    if set(by_year) != set(range(FIRST_YEAR, max(max(by_year), MINIMUM_LAST_YEAR) + 1)):
        raise ValueError('Missing years: baseline must retain every supported income year')
    if active != 1:
        raise ValueError('Exactly one published active marker required (clients use actual date)')
    return by_year


def fetch_public(url):
    request = Request(url, headers={'User-Agent': 'KiloClaim-ATO-Sentinel/2.0'})
    with urlopen(request, timeout=15) as response:
        if response.status != 200:
            raise ValueError(f'Government source HTTP {response.status}')
        return response.read(4_000_001).decode('utf-8')


def probe_instruments(year, fetch=fetch_public):
    # Report only candidates: no rate, year coverage or effective date is
    # inferred from the search title alone.
    query = urlencode({'$filter': f"contains(name,'Cents per Kilometre') and contains(name,'{year}')", '$select': 'id,name'})
    payload = json.loads(fetch('https://api.prod.legislation.gov.au/v1/titles?' + query))
    items = payload.get('value') if isinstance(payload, dict) else None
    if not isinstance(items, list) or any(not isinstance(item, dict) or not isinstance(item.get('id'), str) or not isinstance(item.get('name'), str) for item in items):
        raise ValueError('Malformed Federal Register search response')
    return [item for item in items if re.fullmatch(r'F\d{4}L\d{5}', item['id']) and re.search(r'cents per kilometre deduction rate for car expenses', item['name'], re.I)]


class TextOnly(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.parts = []

    def handle_data(self, data):
        self.parts.append(data)


def normalized_text(html):
    parser = TextOnly()
    parser.feed(html)
    return ' '.join(' '.join(parser.parts).replace('–', '-').split())


def cap_values(html, year):
    text = normalized_text(html)
    # Explicit current threshold sentence or adjacent table cells. Merely
    # mentioning the same number elsewhere on the page is not evidence.
    label = re.escape(fy(year))
    pattern = (rf'\bcar limit(?: threshold)? (?:for )?{label}(?: income| financial)?(?: year)? (?:is )?\$([\d,]+)\b'
               rf'|\b{label}\s+\$([\d,]+)\b')
    return {int((a or b).replace(',', '')) for a,b in re.findall(pattern, text, re.I)}


def cap_matches(html, year, cap):
    return cap_values(html, year) == {int(cap)}


def cpk_values(html, year):
    # The ATO table groups continuing years (e.g. 2024-25 and 2025-26).
    # Require an explicit full FY label and cents-per-kilometre units; a
    # partial or conflicting result raises review instead of guessing.
    pattern = r'((?:20\d{2}-\d{2})(?:\s+and\s+20\d{2}-\d{2})?)\s*:\s*(?:use\s+)?(\d{2,3})\s+cents\s+per\s+kilometre'
    return {int(cents) for labels,cents in re.findall(pattern, normalized_text(html), re.I) if fy(year) in labels.split(' and ')}


def report(by_year, today, fetch=fetch_public):
    current = start_year(today)
    findings = []
    if current not in by_year:
        findings.append(f'No reviewed row for current FY {fy(current)}; manual verification required')
    # Independently check the current and forthcoming instrument registry.
    for year in (current, current + 1):
        try:
            candidates = probe_instruments(year, fetch)
            known = by_year.get(year, {}).get('cpkInstrumentId')
            unknown = [item for item in candidates if item['id'] != known]
            if unknown:
                findings.append(f'FY {fy(year)} candidate(s) require legal review: ' + ', '.join(item['id'] for item in unknown))
            else:
                print(f'FY {fy(year)}: no new matching instrument returned by search; not a verification of absence')
        except (OSError, ValueError) as error:
            findings.append(f'FY {fy(year)} instrument search unavailable: {type(error).__name__}')
    # Independent ATO CPK table: corroborate every supported rate where
    # explicitly published, including continuation years. Also flag a new
    # rate that is published before its canonical review.
    try:
        cpk_html = fetch(ATO_CPK_SOURCE)
        for year, row in by_year.items():
            if cpk_values(cpk_html, year) != {round(row['centsPerKmRate'] * 100)}:
                findings.append(f'FY {fy(year)} CPK rate not confirmed by ATO table; manual review required')
        if current + 1 not in by_year and cpk_values(cpk_html, current + 1):
            findings.append(f'FY {fy(current + 1)} upcoming CPK rate requires review')
    except (OSError, ValueError) as error:
        findings.append(f'ATO CPK table unavailable: {type(error).__name__}')
    # Car limit is never derived from a CPK instrument. Check the independent
    # cited ATO source for the reviewed current row, and flag inaccessible or
    # changed/ambiguous text instead of silently certifying it.
    if current in by_year:
        row = by_year[current]
        try:
            cap_html = fetch(row['carLimitSourceUrl'])
            if not cap_matches(cap_html, current, row['carDepreciationLimit']):
                findings.append(f'FY {fy(current)} car limit not confirmed by cited ATO source; manual review required')
            upcoming = by_year.get(current + 1)
            if upcoming is None:
                if cap_values(cap_html, current + 1):
                    findings.append(f'FY {fy(current + 1)} upcoming car limit requires separate review')
            else:
                upcoming_html = cap_html if upcoming['carLimitSourceUrl'] == row['carLimitSourceUrl'] else fetch(upcoming['carLimitSourceUrl'])
                if not cap_matches(upcoming_html, current + 1, upcoming['carDepreciationLimit']):
                    findings.append(f'FY {fy(current + 1)} published car limit not independently confirmed')
        except (OSError, ValueError) as error:
            findings.append(f'FY {fy(current)} car limit source unavailable: {type(error).__name__}')
    for finding in findings:
        print(f'REVIEW REQUIRED: {finding}', file=sys.stderr)
    print('Report only: baseline and cloud records unchanged.')
    return not findings


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--validate-only', action='store_true', help='Offline completeness/schema check; no government requests')
    args = parser.parse_args(argv)
    try:
        by_year = validate_rows(json.loads(BASELINE.read_text(encoding='utf-8')))
        print(f'Validated {len(by_year)} baseline rows ({fy(min(by_year))} through {fy(max(by_year))}).')
        if args.validate_only:
            return 0
        today = dt.datetime.now(ZoneInfo('Australia/Sydney')).date()
        return 0 if report(by_year, today) else 1
    except (OSError, ValueError) as error:
        print(f'REVIEW REQUIRED: {error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
