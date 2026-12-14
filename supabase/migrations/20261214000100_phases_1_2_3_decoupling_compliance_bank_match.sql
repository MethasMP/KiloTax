-- KiloClaim Phases 1-3: Schema Decoupling, Supplier Rules & Bank Transactions
-- Additive and backward-compatible. No historic rows are rewritten.

-- ============================================================================
-- PHASE 1: Schema Decoupling (Vehicle-Independent Expenses & Tax Codes)
-- ============================================================================

ALTER TABLE public.expenses
  ALTER COLUMN vehicle_id DROP NOT NULL;

ALTER TABLE public.expenses
  ADD COLUMN IF NOT EXISTS expense_scope text NOT NULL DEFAULT 'vehicle';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'expenses_expense_scope_check'
      AND conrelid = 'public.expenses'::regclass
  ) THEN
    ALTER TABLE public.expenses
      ADD CONSTRAINT expenses_expense_scope_check
      CHECK (expense_scope IN ('vehicle', 'business', 'job'));
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.validate_receipt_allocations()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  item jsonb;
  item_amount numeric;
  item_gst numeric;
  item_tax_code text;
  allocated numeric := 0;
  known_gst numeric := 0;
BEGIN
  IF NEW.expense_scope IS NULL OR NEW.expense_scope NOT IN ('vehicle', 'business', 'job') THEN
    RAISE EXCEPTION 'Invalid expense_scope' USING ERRCODE = '23514';
  END IF;

  IF NEW.category IN ('fuel', 'rego', 'insurance', 'maintenanceTyres', 'interest') THEN
    IF NEW.expense_scope <> 'vehicle' OR NEW.vehicle_id IS NULL THEN
      RAISE EXCEPTION 'Car-running expenses must have expense_scope = vehicle and a non-null vehicle_id' USING ERRCODE = '23514';
    END IF;
  END IF;

  IF NEW.expense_scope = 'vehicle' AND NEW.vehicle_id IS NULL THEN
    RAISE EXCEPTION 'Vehicle-scoped expenses require a non-null vehicle_id' USING ERRCODE = '23514';
  END IF;

  IF NEW.linked_trip_id IS NOT NULL AND NOT EXISTS (
    SELECT 1
    FROM public.trips t
    WHERE t.id = NEW.linked_trip_id
      AND t.user_id = NEW.user_id
      AND (NEW.vehicle_id IS NULL OR t.vehicle_id = NEW.vehicle_id)
  ) THEN
    RAISE EXCEPTION 'Linked trip must belong to the receipt user and vehicle' USING ERRCODE = '23514';
  END IF;

  IF NEW.amount IS NULL OR NEW.amount::text IN ('NaN','Infinity','-Infinity') OR NEW.amount < 0
     OR NEW.amount <> round(NEW.amount, 2) THEN
    RAISE EXCEPTION 'Invalid receipt total' USING ERRCODE = '23514';
  END IF;

  IF NEW.gst_amount IS NOT NULL AND (NEW.gst_amount < 0 OR NEW.gst_amount > NEW.amount / 11 + 0.01) THEN
    RAISE EXCEPTION 'Invalid receipt GST' USING ERRCODE = '23514';
  END IF;

  IF NEW.business_percentage IS NOT NULL AND
    (NEW.business_percentage::text IN ('NaN','Infinity','-Infinity') OR NEW.business_percentage < 0 OR NEW.business_percentage > 100) THEN
    RAISE EXCEPTION 'Invalid business percentage' USING ERRCODE = '23514';
  END IF;

  IF jsonb_typeof(NEW.allocations) IS DISTINCT FROM 'array' OR jsonb_array_length(NEW.allocations) > 200 THEN
    RAISE EXCEPTION 'Receipt allocations must be an array of at most 200 items' USING ERRCODE = '23514';
  END IF;

  FOR item IN SELECT value FROM jsonb_array_elements(NEW.allocations) LOOP
    IF jsonb_typeof(item) IS DISTINCT FROM 'object'
       OR jsonb_typeof(item->'description') IS DISTINCT FROM 'string'
       OR length(trim(item->>'description')) = 0
       OR jsonb_typeof(item->'amount') IS DISTINCT FROM 'number'
       OR (item->>'purpose') IS NULL OR (item->>'purpose') NOT IN ('work','private','unresolved') THEN
      RAISE EXCEPTION 'Invalid receipt item' USING ERRCODE = '23514';
    END IF;

    IF item->>'category' IS NOT NULL AND item->>'category' NOT IN
      ('fuel','rego','insurance','maintenanceTyres','interest','tollsParking','toolsMaterials','otherBusiness') THEN
      RAISE EXCEPTION 'Invalid receipt item category' USING ERRCODE = '23514';
    END IF;

    IF item ? 'tax_code' AND item->>'tax_code' IS NOT NULL THEN
      item_tax_code := item->>'tax_code';
      IF item_tax_code NOT IN ('GST', 'GST_FREE', 'INPUT_TAXED', 'MIXED', 'NONE') THEN
        RAISE EXCEPTION 'Invalid receipt item tax_code' USING ERRCODE = '23514';
      END IF;
    END IF;

    item_amount := (item->>'amount')::numeric;
    IF item_amount <= 0 OR item_amount <> round(item_amount, 2) THEN
      RAISE EXCEPTION 'Item amount must be positive cents' USING ERRCODE = '23514';
    END IF;

    item_gst := NULL;
    IF item->>'gst_amount' IS NOT NULL THEN
      IF jsonb_typeof(item->'gst_amount') IS DISTINCT FROM 'number' THEN
        RAISE EXCEPTION 'Invalid item GST type' USING ERRCODE = '23514';
      END IF;
      item_gst := (item->>'gst_amount')::numeric;
      IF item_gst < 0 OR item_gst <> round(item_gst, 2) OR item_gst > item_amount / 11 + 0.01 THEN
        RAISE EXCEPTION 'Invalid item GST' USING ERRCODE = '23514';
      END IF;
    END IF;

    allocated := allocated + item_amount;
    known_gst := known_gst + coalesce(item_gst, 0);
  END LOOP;

  IF jsonb_array_length(NEW.allocations) > 0 AND allocated <> NEW.amount THEN
    RAISE EXCEPTION 'Receipt items must reconcile to the full receipt total' USING ERRCODE = '23514';
  END IF;

  IF NEW.gst_amount IS NOT NULL AND known_gst > NEW.gst_amount + 0.01 THEN
    RAISE EXCEPTION 'Item GST exceeds receipt GST' USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.validate_receipt_allocations() FROM PUBLIC, anon, authenticated;

-- Update expenses RLS to allow vehicle_id IS NULL while preserving ownership checks
DROP POLICY IF EXISTS "Users can manage their own expenses" ON public.expenses;
CREATE POLICY "Users can manage their own expenses"
ON public.expenses
FOR ALL
TO authenticated
USING (
  user_id = (SELECT auth.uid())
  AND (
    vehicle_id IS NULL
    OR EXISTS (
      SELECT 1 FROM public.vehicles v
      WHERE v.id = expenses.vehicle_id
        AND v.user_id = (SELECT auth.uid())
    )
  )
)
WITH CHECK (
  user_id = (SELECT auth.uid())
  AND (
    vehicle_id IS NULL
    OR EXISTS (
      SELECT 1 FROM public.vehicles v
      WHERE v.id = expenses.vehicle_id
        AND v.user_id = (SELECT auth.uid())
    )
  )
);

-- Update v_accountant_deductions to LEFT JOIN vehicles and expose expense_scope & tax_code
CREATE OR REPLACE VIEW public.v_accountant_deductions WITH (security_invoker = true) AS
WITH effective_expenses AS (
  SELECT
    e.id,
    e.user_id,
    e.vehicle_id,
    e.expense_scope,
    e.date,
    e.supplier,
    CASE WHEN jsonb_array_length(e.allocations) > 0 THEN 100.0 ELSE e.business_percentage END AS business_percentage,
    e.receipt_storage_path,
    e.linked_trip_id,
    e.client_dedup_id,
    e.deleted_at,
    coalesce(line.value->>'category', e.category) AS category,
    (CASE WHEN line.value IS NULL THEN e.amount ELSE (line.value->>'amount')::numeric END)::numeric(10,2) AS amount,
    coalesce(
      line.value->>'tax_code',
      CASE
        WHEN coalesce(
          CASE WHEN line.value IS NULL THEN e.gst_amount ELSE (line.value->>'gst_amount')::numeric END,
          0
        ) > 0 THEN 'GST'
        ELSE 'NONE'
      END
    ) AS tax_code
  FROM public.expenses e
  LEFT JOIN LATERAL jsonb_array_elements(e.allocations) line(value) ON true
  WHERE NOT e.is_vault_only
    AND e.deleted_at IS NULL
    AND (line.value IS NULL OR line.value->>'purpose' = 'work')
),
vehicle_logbook_rates AS (
  SELECT
    v.id AS vehicle_id,
    public.get_financial_year(t.date) AS financial_year,
    CASE
      WHEN coalesce(sum(t.distance_km), 0) > 0
      THEN round(sum(CASE WHEN t.classification = 'business' THEN t.distance_km ELSE 0 END) / sum(t.distance_km) * 100, 2)
      ELSE 0::numeric
    END AS logbook_percentage
  FROM public.vehicles v
  LEFT JOIN public.trips t ON t.vehicle_id = v.id AND t.deleted_at IS NULL
  WHERE v.deleted_at IS NULL
  GROUP BY v.id, public.get_financial_year(t.date)
)
SELECT
  e.id AS expense_id,
  e.vehicle_id,
  e.user_id,
  v.rego_plate,
  v.display_name AS vehicle_name,
  v.tax_method,
  e.date,
  public.get_financial_year(e.date) AS financial_year,
  e.category,
  e.supplier,
  e.amount,
  coalesce(e.business_percentage, 100.0) AS business_percentage,
  e.receipt_storage_path,
  e.linked_trip_id,
  e.client_dedup_id,
  e.deleted_at,
  CASE
    WHEN e.category IN ('toolsMaterials','tollsParking','otherBusiness') OR e.vehicle_id IS NULL
    THEN 'direct_work_deduction'
    ELSE 'car_running_cost'
  END AS claim_type,
  CASE
    WHEN e.category IN ('toolsMaterials','tollsParking','otherBusiness') OR e.vehicle_id IS NULL
    THEN 'direct_100_percent'
    ELSE 'logbook_apportioned'
  END AS deduction_method,
  (e.category IN ('toolsMaterials','tollsParking','otherBusiness') OR e.vehicle_id IS NULL) AS is_direct_claim,
  CASE
    WHEN e.category IN ('toolsMaterials','tollsParking','otherBusiness') OR e.vehicle_id IS NULL
    THEN round(e.amount * coalesce(e.business_percentage, 100.0) / 100, 2)
    WHEN v.tax_method = 'centsPerKm' THEN 0.00
    ELSE round(e.amount * coalesce(vlr.logbook_percentage, 0) / 100, 2)
  END AS safe_deductible_amount,
  CASE
    WHEN e.category IN ('toolsMaterials','tollsParking','otherBusiness') OR e.vehicle_id IS NULL
    THEN 'direct_100_claim'
    WHEN v.tax_method = 'centsPerKm' THEN 'substantiation_only'
    ELSE 'logbook_claimable'
  END AS ato_status,
  e.expense_scope,
  e.tax_code
FROM effective_expenses e
LEFT JOIN public.vehicles v ON v.id = e.vehicle_id AND v.deleted_at IS NULL
LEFT JOIN vehicle_logbook_rates vlr ON vlr.vehicle_id = v.id AND vlr.financial_year = public.get_financial_year(e.date)
WHERE e.vehicle_id IS NULL OR v.id IS NOT NULL;

-- ============================================================================
-- PHASE 2: Supplier Rules (Auto-Categorisation)
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.supplier_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  abn text,
  match_pattern text NOT NULL,
  default_category text NOT NULL,
  default_scope text NOT NULL DEFAULT 'business'
    CHECK (default_scope IN ('vehicle', 'business', 'job')),
  default_tax_code text NOT NULL DEFAULT 'GST'
    CHECK (default_tax_code IN ('GST', 'GST_FREE', 'INPUT_TAXED', 'MIXED', 'NONE')),
  default_business_percentage numeric(5,2) NOT NULL DEFAULT 100.0
    CHECK (default_business_percentage >= 0 AND default_business_percentage <= 100),
  hit_count integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_supplier_rules_user_abn
  ON public.supplier_rules (user_id, abn)
  WHERE abn IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_supplier_rules_user_pattern
  ON public.supplier_rules (user_id, lower(match_pattern));

ALTER TABLE public.supplier_rules ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can manage their own supplier rules" ON public.supplier_rules;
CREATE POLICY "Users can manage their own supplier rules"
ON public.supplier_rules
FOR ALL
TO authenticated
USING (user_id = (SELECT auth.uid()))
WITH CHECK (user_id = (SELECT auth.uid()));

-- ============================================================================
-- PHASE 3: Bank Transactions (CSV/OFX Import & 3-Way Match)
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.bank_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  account_label text NOT NULL DEFAULT 'Business Account',
  posted_date date NOT NULL,
  amount numeric(10,2) NOT NULL,
  description text NOT NULL,
  fit_id text,
  dedup_hash text NOT NULL,
  matched_expense_id uuid REFERENCES public.expenses(id) ON DELETE SET NULL,
  matched_trip_id uuid REFERENCES public.trips(id) ON DELETE SET NULL,
  match_status text NOT NULL DEFAULT 'unmatched'
    CHECK (match_status IN ('unmatched', 'matched', 'excluded')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_bank_transactions_user_dedup
  ON public.bank_transactions (user_id, dedup_hash);

CREATE UNIQUE INDEX IF NOT EXISTS idx_bank_transactions_user_fit
  ON public.bank_transactions (user_id, fit_id)
  WHERE fit_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_bank_transactions_user_date
  ON public.bank_transactions (user_id, posted_date DESC);

ALTER TABLE public.bank_transactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can manage their own bank transactions" ON public.bank_transactions;
CREATE POLICY "Users can manage their own bank transactions"
ON public.bank_transactions
FOR ALL
TO authenticated
USING (user_id = (SELECT auth.uid()))
WITH CHECK (user_id = (SELECT auth.uid()));

-- Update delete_user_account() to purge vehicle-independent expenses, supplier_rules, and bank_transactions
CREATE OR REPLACE FUNCTION public.delete_user_account()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
    v_uid uuid := auth.uid();
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Not authenticated';
    END IF;

    IF EXISTS (SELECT FROM pg_tables WHERE schemaname = 'public' AND tablename = 'audit_evidence') THEN
        DELETE FROM public.audit_evidence WHERE user_id = v_uid;
    END IF;
    IF EXISTS (SELECT FROM pg_tables WHERE schemaname = 'public' AND tablename = 'bank_transactions') THEN
        DELETE FROM public.bank_transactions WHERE user_id = v_uid;
    END IF;
    IF EXISTS (SELECT FROM pg_tables WHERE schemaname = 'public' AND tablename = 'supplier_rules') THEN
        DELETE FROM public.supplier_rules WHERE user_id = v_uid;
    END IF;
    DELETE FROM public.expenses
      WHERE user_id = v_uid
         OR vehicle_id IN (SELECT id FROM public.vehicles WHERE user_id = v_uid);
    DELETE FROM public.trips
      WHERE vehicle_id IN (SELECT id FROM public.vehicles WHERE user_id = v_uid);
    DELETE FROM public.vehicles WHERE user_id = v_uid;

    DELETE FROM auth.users WHERE id = v_uid;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.delete_user_account() FROM public;
GRANT EXECUTE ON FUNCTION public.delete_user_account() TO authenticated;

NOTIFY pgrst, 'reload schema';
