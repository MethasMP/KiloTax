# ATO Sentinel: reviewed statutory changes only

The 1 January 2027 writer rebuilt only instrument publication years, omitted the two continuing years, and copied one depreciation cap to every row. It also wrote rows individually to a legacy Supabase project. A valid CPK deduction instrument does **not** establish a car depreciation limit.

| FY | CPK rate | Car depreciation cap | CPK instrument |
|---|---:|---:|---|
| 2020–21 | 72¢ | $59,136 | F2020L00676 |
| 2021–22 | 72¢ | $60,733 | F2020L00676 (continuing) |
| 2022–23 | 78¢ | $64,741 | F2022L00813 |
| 2023–24 | 85¢ | $68,108 | F2023L00767 |
| 2024–25 | 88¢ | $69,674 | F2024L00697 |
| 2025–26 | 88¢ | $69,674 | F2024L00697 (continuing) |
| 2026–27 | 91¢ | $69,883 | F2026L00785 |

Sources: [ATO cents-per-kilometre method](https://www.ato.gov.au/individuals-and-families/income-deductions-offsets-and-records/deductions-you-can-claim/work-related-deductions/cars-transport-and-travel/motor-vehicle-and-car-expenses/expenses-for-a-car-you-own-or-lease/cents-per-kilometre-method), [ATO historical car limits table](https://www.ato.gov.au/individuals-and-families/your-tax-return/instructions-to-complete-your-tax-return/paper-tax-return-instructions/2026/supporting-information-individual-tax-return-2026/special-circumstances-2026), [ATO 2026–27 car threshold](https://www.ato.gov.au/businesses-and-organisations/small-business-newsroom/car-thresholds-from-1-july). [F2020L00676](https://www.legislation.gov.au/F2020L00676) and [F2024L00697](https://www.legislation.gov.au/F2024L00697) explicitly continued until varied; F2021L00756 was unrelated fishing-levy legislation, not a CPK authority. [F2026L00785](https://www.legislation.gov.au/F2026L00785) sets the FY 2026–27 91¢ rate. The 2026 explanatory statement describes a temporary uplift, not a guaranteed 91¢ rate in future years. The separate car limit is under ITAA 1997 s.40-230.

## Publish process

1. Run `python3 scripts/ato_sentinel.py --validate-only` and `python3 -m unittest discover -s scripts -p test_ato_sentinel.py` to check the complete canonical list. Normal Sentinel runs only report candidates and source disagreements/errors. They never change files, commit, or connect to Supabase. A search result alone is not legal verification; manually inspect applicable official CPK instrument effective dates and the separate annual ATO car-limit authority. Absence of a result is not proof of no change.
2. For a newly verified income year, submit a PR adding the full row with both authorities to the **same** `assets/data/ato_rates_baseline.json`. Retain all historical years, including continuations. Do not guess an unpublished rate or reuse last year's cap. The offline CI validation checks continuity, numeric fields and provenance format; human review checks factual source contents. A source URL is not proof of a legal fact.
3. App reads the bundled baseline plus an optional complete snapshot from the reviewed `MethasMP/KiloTax/main` file. It rejects mismatched existing values, truncated/malformed responses and legacy caches; future data must preserve every accepted row. A prepublished row becomes active by actual July 1 date, not the server's `isActive` marker. Unsupported dates have no verified CPK rate (numeric lookup returns zero, not another year's rate). When the current FY is unsupported, records remain visible in their actual FY but the unverified rule blocks statutory estimates and claim exports. Already-installed older APKs and existing database mirrors are not fixed by this source PR; their data requires separately approved correction. Existing historical facts cannot be changed over the network; a reviewed correction to an already bundled row needs an app update.
4. The former direct Supabase writer is removed, legacy Dart entry point delegates to the same read-only script. `docs/compliance/ato-sentinel-2027-01-01-review-only.sql` is a proposed atomic corrective transaction for an explicitly selected deployment; it is deliberately outside migrations and must be independently approved and verified against that deployment before any execution. This PR does not touch deployed databases or trigger the Sentinel.
