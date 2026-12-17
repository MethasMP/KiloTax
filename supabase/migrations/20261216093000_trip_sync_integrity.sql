-- Reconcile databases where the historical logbook trigger was not installed.
-- Use the stored row as well as the proposed row when checking the period.
CREATE OR REPLACE FUNCTION public.guard_trip_revision()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    NEW.updated_at := clock_timestamp();
    RETURN NEW;
  END IF;
  -- Account erasure runs as the owner of the SECURITY DEFINER function.
  IF TG_OP = 'DELETE' AND current_user = (
    SELECT pg_get_userbyid(proowner) FROM pg_catalog.pg_proc
    WHERE oid = to_regprocedure('public.delete_user_account()') AND prosecdef
  ) THEN RETURN OLD; END IF;
  IF EXISTS (
    SELECT 1 FROM public.vehicles v
    WHERE v.id = OLD.vehicle_id AND OLD.tax_method = 'logbook'
      AND v.logbook_start_date + interval '84 days' <= now()
      AND OLD.date >= v.logbook_start_date
      AND OLD.date < v.logbook_start_date + interval '84 days'
  ) THEN
    RAISE EXCEPTION 'Trip belongs to a closed logbook' USING ERRCODE = '23514';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  IF OLD.deleted_at IS NOT NULL THEN
    RAISE EXCEPTION 'Trip already deleted' USING ERRCODE = '23514';
  END IF;
  IF NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id OR NEW.user_id IS DISTINCT FROM OLD.user_id OR NEW.id IS DISTINCT FROM OLD.id THEN
    RAISE EXCEPTION 'Trip identity cannot change' USING ERRCODE = '23514';
  END IF;
  IF NEW.tax_method = 'logbook' AND EXISTS (
    SELECT 1 FROM public.vehicles v
    WHERE v.id = NEW.vehicle_id
      AND v.logbook_start_date + interval '84 days' <= now()
      AND NEW.date >= v.logbook_start_date
      AND NEW.date < v.logbook_start_date + interval '84 days'
  ) THEN
    RAISE EXCEPTION 'Trip cannot move into a closed logbook' USING ERRCODE = '23514';
  END IF;
  NEW.updated_at := greatest(clock_timestamp(), OLD.updated_at + interval '1 microsecond');
  IF NEW.deleted_at IS NOT NULL THEN
    UPDATE public.expenses SET linked_trip_id = NULL, updated_at = clock_timestamp()
      WHERE linked_trip_id = OLD.id AND user_id = OLD.user_id;
    DELETE FROM public.trip_evidence_links WHERE trip_id = OLD.id AND user_id = OLD.user_id;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.guard_trip_revision() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS trg_lock_finalized_trips ON public.trips;
CREATE TRIGGER trg_lock_finalized_trips BEFORE INSERT OR UPDATE OR DELETE ON public.trips
FOR EACH ROW EXECUTE FUNCTION public.guard_trip_revision();
-- Both native engines, route reconstruction, passive review and split/merge
-- emit these source tags. Preserve provenance on repeated splits.
ALTER TABLE public.trips DROP CONSTRAINT IF EXISTS trips_evidence_source_check;
ALTER TABLE public.trips ADD CONSTRAINT trips_evidence_source_check CHECK (
  regexp_replace(evidence_source, '(_razored)+$', '') IN (
    'auto_telemetry', 'bluetooth_auto', 'manual_retroactive', 'gps_recorded',
    'rescued_crash_continuity', 'native_bluetooth_auto', 'native_motion_geofence',
    'manual_gap_resolution', 'user_confirmed_auto_gap', 'auto_reconciled_odometer_gap',
    'manual_route_reconstructed', 'chained_s28_125_3',
    'passive_linkt_toll', 'passive_etag_toll', 'passive_eastlink_toll',
    'passive_servicem8_invoice', 'passive_tradify_invoice', 'passive_simpro_invoice',
    'passive_generic_email'
  )
) NOT VALID;
NOTIFY pgrst, 'reload schema';
