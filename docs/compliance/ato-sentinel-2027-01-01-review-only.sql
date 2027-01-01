-- REVIEW-ONLY incident repair; NOT an automatic Supabase migration.
-- No production execution is part of this PR. Verify the selected project,
-- schema and existing rows first. Run only after independent approval.
-- Covers statutory rows 2020-21 through 2026-27, no user data or deletion.
-- Sources: assets/data/ato_rates_baseline.json (separate CPK and ATO cap authority).
BEGIN;
LOCK TABLE public.ato_tax_rules IN SHARE ROW EXCLUSIVE MODE;

-- Abort on conflicting year identifiers or a later already-active tax year.
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM public.ato_tax_rules
      WHERE start_year BETWEEN 2020 AND 2026
        AND financial_year <> start_year::text || '-' || lpad(((start_year+1)%100)::text,2,'0'))
    OR EXISTS (SELECT 1 FROM public.ato_tax_rules
      WHERE is_active AND start_year NOT BETWEEN 2020 AND 2026)
    OR (extract(year FROM (now() AT TIME ZONE 'Australia/Sydney'))::int -
      CASE WHEN extract(month FROM (now() AT TIME ZONE 'Australia/Sydney')) < 7 THEN 1 ELSE 0 END) <> 2026
  THEN RAISE EXCEPTION 'Unexpected tax year identifiers or active year; manual review required'; END IF;
END $$;

CREATE TEMP TABLE expected_ato_rates (
  financial_year text PRIMARY KEY, start_year integer UNIQUE, cents_per_km_rate numeric,
  cents_per_km_max_km numeric, car_depreciation_limit numeric,
  legislative_ref text, source_url text, is_active boolean
) ON COMMIT DROP;
INSERT INTO expected_ato_rates VALUES
    ('2020-21', 2020, 0.72, 5000, 59136, 'ITAA 1997 s.28-25 / F2020L00676 ; ITAA 1997 s.40-230', 'https://www.legislation.gov.au/F2020L00676', false),
    ('2021-22', 2021, 0.72, 5000, 60733, 'ITAA 1997 s.28-25 / F2020L00676 (continuing) ; ITAA 1997 s.40-230', 'https://www.legislation.gov.au/F2020L00676', false),
    ('2022-23', 2022, 0.78, 5000, 64741, 'ITAA 1997 s.28-25 / F2022L00813 ; ITAA 1997 s.40-230', 'https://www.legislation.gov.au/F2022L00813', false),
    ('2023-24', 2023, 0.85, 5000, 68108, 'ITAA 1997 s.28-25 / F2023L00767 ; ITAA 1997 s.40-230', 'https://www.legislation.gov.au/F2023L00767', false),
    ('2024-25', 2024, 0.88, 5000, 69674, 'ITAA 1997 s.28-25 / F2024L00697 ; ITAA 1997 s.40-230', 'https://www.legislation.gov.au/F2024L00697', false),
    ('2025-26', 2025, 0.88, 5000, 69674, 'ITAA 1997 s.28-25 / F2024L00697 (continuing) ; ITAA 1997 s.40-230', 'https://www.legislation.gov.au/F2024L00697', false),
    ('2026-27', 2026, 0.91, 5000, 69883, 'ITAA 1997 s.28-25 / F2026L00785 ; ITAA 1997 s.40-230', 'https://www.legislation.gov.au/F2026L00785', true);

INSERT INTO public.ato_tax_rules (financial_year, start_year, cents_per_km_rate,
  cents_per_km_max_km, car_depreciation_limit, legislative_ref, source_url, is_active)
SELECT financial_year, start_year, cents_per_km_rate, cents_per_km_max_km,
  car_depreciation_limit, legislative_ref, source_url, is_active
FROM expected_ato_rates
ON CONFLICT (financial_year) DO UPDATE SET
  cents_per_km_rate = EXCLUDED.cents_per_km_rate,
  cents_per_km_max_km = EXCLUDED.cents_per_km_max_km,
  car_depreciation_limit = EXCLUDED.car_depreciation_limit,
  legislative_ref = EXCLUDED.legislative_ref,
  source_url = EXCLUDED.source_url,
  is_active = EXCLUDED.is_active,
  verified_at = now();

-- Atomic postcondition. Any failed row rolls back the entire incident repair.
DO $$ BEGIN
  IF (SELECT count(*) FROM expected_ato_rates e JOIN public.ato_tax_rules r
      USING (financial_year, start_year, cents_per_km_rate, cents_per_km_max_km,
        car_depreciation_limit, legislative_ref, source_url, is_active)) <> 7
    OR (SELECT count(*) FROM public.ato_tax_rules WHERE is_active) <> 1
  THEN RAISE EXCEPTION 'Tax rule verification failed; no correction committed'; END IF;
END $$;
SELECT financial_year, cents_per_km_rate, car_depreciation_limit, is_active
FROM public.ato_tax_rules WHERE start_year BETWEEN 2020 AND 2026 ORDER BY start_year;
COMMIT;
