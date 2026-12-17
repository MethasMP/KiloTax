-- Disposable Supabase test database only. Synthetic rows roll back.
BEGIN;
SELECT plan(10);
INSERT INTO auth.users (id,email)
VALUES ('50000000-0000-4000-8000-000000000001','trip-test@example.invalid');
INSERT INTO public.vehicles (id,user_id,make,model,rego_plate,initial_odometer,tax_method,logbook_start_date)
VALUES ('50000000-0000-4000-8000-000000000002','50000000-0000-4000-8000-000000000001','Ford','Ranger','TEST42',1000,'logbook',now()-interval '100 days');
INSERT INTO public.trips (id,user_id,vehicle_id,date,distance_km,purpose,classification,tax_method,evidence_source)
SELECT id::uuid,'50000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000002',
       departure, 12,'Repair gate','business','logbook',source
FROM (VALUES
  ('50000000-0000-4000-8000-000000000003',now()-interval '99 days','native_motion_geofence'),
  ('50000000-0000-4000-8000-000000000004',now(),'manual_route_reconstructed_razored')
) AS t(id,departure,source);
INSERT INTO public.trip_evidence_links (id,user_id,trip_id,association_method)
VALUES ('50000000-0000-4000-8000-000000000005','50000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000004','manual_user');
INSERT INTO public.expenses (id,user_id,vehicle_id,date,amount,category,linked_trip_id)
VALUES ('50000000-0000-4000-8000-000000000006','50000000-0000-4000-8000-000000000001',
        '50000000-0000-4000-8000-000000000002',now(),15,'fuel','50000000-0000-4000-8000-000000000004');
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claim.sub" TO '50000000-0000-4000-8000-000000000009';
SET LOCAL "request.jwt.claims" TO '{"sub":"50000000-0000-4000-8000-000000000009","role":"authenticated"}';
SELECT is(count(*)::int,0,'Another account cannot see the trip') FROM public.trips
 WHERE id='50000000-0000-4000-8000-000000000004';
WITH other_owner AS (
 UPDATE public.trips SET purpose='other account' WHERE id='50000000-0000-4000-8000-000000000004' RETURNING id
) SELECT is(count(*)::int,0,'Another account cannot edit the trip') FROM other_owner;
SET LOCAL "request.jwt.claim.sub" TO '50000000-0000-4000-8000-000000000001';
SET LOCAL "request.jwt.claims" TO '{"sub":"50000000-0000-4000-8000-000000000001","role":"authenticated"}';
SELECT throws_ok($$UPDATE public.trips SET date=now() WHERE id='50000000-0000-4000-8000-000000000003'$$,
  '23514','Trip belongs to a closed logbook','Cannot move a closed trip to today');
SELECT throws_ok($$DELETE FROM public.trips WHERE id='50000000-0000-4000-8000-000000000003'$$,
  '23514','Trip belongs to a closed logbook','Cannot remove a closed trip');
SELECT is(count(*)::int,1,'Receipt starts linked to the trip') FROM public.expenses
 WHERE id='50000000-0000-4000-8000-000000000006' AND linked_trip_id='50000000-0000-4000-8000-000000000004';
CREATE TEMP TABLE checkpoint AS SELECT id,updated_at FROM public.trips WHERE id='50000000-0000-4000-8000-000000000004';
UPDATE public.trips SET purpose='Install new gate' WHERE id='50000000-0000-4000-8000-000000000004';
SELECT ok((SELECT t.updated_at>c.updated_at FROM public.trips t JOIN checkpoint c USING(id)),'Server advances revision');
WITH stale AS (
 UPDATE public.trips t SET purpose='stale' FROM checkpoint c
 WHERE t.id=c.id AND t.updated_at=c.updated_at RETURNING t.id
) SELECT is(count(*)::int,0,'Stale device changes no rows') FROM stale;
UPDATE public.trips SET deleted_at=now() WHERE id='50000000-0000-4000-8000-000000000004';
SELECT is((SELECT count(*)::int FROM public.trip_evidence_links WHERE id='50000000-0000-4000-8000-000000000005'),0,'Soft delete removes evidence links');
SELECT throws_ok($$UPDATE public.trips SET deleted_at=NULL WHERE id='50000000-0000-4000-8000-000000000004'$$,
  '23514','Trip already deleted','Stale upload cannot resurrect a trip');
SELECT is(count(*)::int,1,'Soft delete preserves the receipt and clears its trip') FROM public.expenses
 WHERE id='50000000-0000-4000-8000-000000000006' AND linked_trip_id IS NULL AND deleted_at IS NULL;
SELECT * FROM finish();
ROLLBACK;
