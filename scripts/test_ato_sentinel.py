import copy
import datetime as dt
import hashlib
import json
import unittest
from unittest.mock import patch
from pathlib import Path
import ato_sentinel as sentinel


class SentinelTests(unittest.TestCase):
    def setUp(self):
        self.rows = json.loads(sentinel.BASELINE.read_text())
        self.by_year = sentinel.validate_rows(self.rows)

    def test_authoritative_historical_values_and_continuing_instruments(self):
        expected = {
            2020: (.72, 59136, 'F2020L00676'),
            2021: (.72, 60733, 'F2020L00676'),
            2022: (.78, 64741, 'F2022L00813'),
            2023: (.85, 68108, 'F2023L00767'),
            2024: (.88, 69674, 'F2024L00697'),
            2025: (.88, 69674, 'F2024L00697'),
            2026: (.91, 69883, 'F2026L00785'),
        }
        for y, (rate, cap, instrument) in expected.items():
            r = self.by_year[y]
            self.assertEqual((r['centsPerKmRate'], r['carDepreciationLimit'], r['cpkInstrumentId']), (rate, cap, instrument))

    def test_regression_partial_duplicate_and_invalid_rejected(self):
        for bad in ([r for r in self.rows if r['startYear'] not in (2021, 2025)], self.rows + [self.rows[0]], self.rows[1:]):
            with self.assertRaises(ValueError): sentinel.validate_rows(bad)
        for key, value in [('financialYear', '2026-28'), ('centsPerKmRate', float('nan')), ('carDepreciationLimit', 0), ('centsPerKmMaxKm', 0), ('carLimitSourceUrl', 'https://example.com'), ('sourceUrl', 'https://other.example'), ('isActive', 'true'), ('logbookMinWeeks', 0), ('logbook_min_weeks', 1), ('legislativeRef', ['F2026L00785'])]:
            bad = copy.deepcopy(self.rows); bad[0][key] = value
            with self.subTest(key=key), self.assertRaises(ValueError): sentinel.validate_rows(bad)

    def test_date_cutoff_and_complete_future_row(self):
        self.assertEqual(sentinel.start_year(dt.date(2027,6,30)), 2026)
        self.assertEqual(sentinel.start_year(dt.date(2027,7,1)), 2027)
        last = self.rows[0]
        future = dict(last, startYear=2027, financialYear='2027-28', isActive=False, cpkInstrumentId='F2027L12345', legislativeRef='ITAA 1997 s.28-25 / F2027L12345', source='Australian Government Gazette (F2027L12345)', sourceUrl='https://www.legislation.gov.au/F2027L12345')
        self.assertIn(2027, sentinel.validate_rows(self.rows + [future]))
        future['startYear'] = 2028; future['financialYear'] = '2028-29'
        with self.assertRaises(ValueError): sentinel.validate_rows(self.rows + [future])

    def test_exact_cap_not_merely_amount_on_page(self):
        self.assertTrue(sentinel.cap_matches('<p>The car limit threshold for 2026–27 is $69,883.</p>', 2026, 69883))
        self.assertTrue(sentinel.cap_matches('<tr><td>2023–24</td><td>$68,108</td></tr>', 2023, 68108))
        self.assertFalse(sentinel.cap_matches('<p>Car limit for 2026–27 is $69,674. Other threshold $69,883</p>', 2026, 69883))

    def test_grouped_continuing_rates_and_conflicting_cap(self):
        grouped = '<li>2020–21 and 2021–22: use 72 cents per kilometre</li>'
        self.assertEqual(sentinel.cpk_values(grouped, 2020), {72})
        self.assertEqual(sentinel.cpk_values(grouped, 2021), {72})
        self.assertFalse(sentinel.cap_matches('<p>Car limit for 2026-27 is $69,883</p><p>Car limit for 2026-27 is $69,674</p>',2026,69883))

    def test_report_no_writes_and_failures_are_not_success(self):
        before = hashlib.sha256(sentinel.BASELINE.read_bytes()).hexdigest()
        def fetch(url):
            if 'api.prod.legislation.gov.au' in url:
                return json.dumps({'value': []})
            if url == sentinel.ATO_CPK_SOURCE:
                return ''.join(f"<li>{r['financialYear']}: use {round(r['centsPerKmRate']*100)} cents per kilometre</li>" for r in self.rows)
            return '<p>The car limit threshold for 2026–27 is $69,883.</p>'
        self.assertTrue(sentinel.report(self.by_year, dt.date(2027,1,1), fetch))
        def offline(_): raise OSError('network unavailable')
        self.assertFalse(sentinel.report(self.by_year, dt.date(2027,1,1), offline))
        self.assertFalse(sentinel.report(self.by_year, dt.date(2027,7,1), fetch))
        self.assertEqual(before, hashlib.sha256(sentinel.BASELINE.read_bytes()).hexdigest())

    def test_new_instrument_or_bad_payload_requires_review(self):
        def fetch(url):
            if 'api.prod.legislation.gov.au' in url:
                return json.dumps({'value': [{'id': 'F2027L12345', 'name': 'Income Tax Assessment (Cents per Kilometre Deduction Rate for Car Expenses) Determination 2027'}]})
            if url == sentinel.ATO_CPK_SOURCE:
                return ''.join(f"<li>{r['financialYear']}: use {round(r['centsPerKmRate']*100)} cents per kilometre</li>" for r in self.rows)
            return '<p>The car limit threshold for 2026–27 is $69,883.</p>'
        self.assertFalse(sentinel.report(self.by_year, dt.date(2027,1,1), fetch))
        with self.assertRaises(ValueError): sentinel.probe_instruments(2027, lambda _: '{}')

    def test_both_entry_points_and_workflow_do_not_have_cloud_write_path(self):
        root=Path(__file__).resolve().parents[1]
        workflow=(root/'.github/workflows/ato_tax_sentinel.yml').read_text()
        for removed in ('contents: write', 'git push', 'SUPABASE_SERVICE_ROLE_KEY', 'SUPABASE_URL'):
            self.assertNotIn(removed, workflow)
        for path in ('scripts/ato_sentinel.py', 'scripts/ato_tax_sentinel.dart'):
            source=(root/path).read_text()
            self.assertNotIn('SERVICE_ROLE_KEY',source)
            self.assertNotIn('writeAsString',source)
            self.assertNotIn('rest/v1/ato_tax_rules',source)
        self.assertIn('contents: read',workflow)
        self.assertIn('persist-credentials: false',workflow)

if __name__ == '__main__': unittest.main()
