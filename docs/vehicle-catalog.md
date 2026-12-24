# Australian vehicle catalog maintenance

Maintain **only** `australia_vehicles.json` at the repository root. It is the
offline Flutter asset, GitHub raw source and jsDelivr source (CDN is a cache,
not a second database). No separate manually maintained catalog is needed.

For a new or revised variant, verify its exact Australian market, model year,
variant/cab/drive/body and applicable manufacturer specification. Record
`payload_kg` (positive numeric designed load, not towing capacity) and/or
`seating_capacity` (positive integer including driver) only where that exact
variant is documented. Add corresponding HTTPS links
`payload_kg_source` / `seating_capacity_source` to the manufacturer or official
specification. A citation URL must be manually checked: the quality gate
validates its presence/format, not the factual claim on a remote page. If
specs vary by year or configuration and the catalog cannot distinguish them,
omit the ambiguous capacity facts. Use explicit variant/model-year metadata
when creating distinct confirmed records. Existing 2026.5 rows with known
seat labels contain source URLs; no payload has been fabricated.

Do not add a per-model tax flag. The runtime VehicleClassificationEngine
derives the ATO threshold from verified values: designed load at least
1,000 kg OR seats at least nine -> non-car; both facts confirmed below the
threshold -> car; otherwise tax methods need capacity confirmation.
Body/propulsion is independent of eligibility. Unknown data never becomes
a positive eligibility guarantee.

Update numeric `version`, `updated_at`, and `total` when changing the file.
Preserve known facts and stable IDs, unless explicitly correcting them with
evidence. Before publishing run the same offline validation used by CI:

```sh
flutter test --no-pub --reporter expanded test/vehicle_catalog_publish_test.dart
# Alternatively validate a proposed replacement without changing the asset:
VEHICLE_CATALOG_FILE=/absolute/path/to/proposed.json flutter test --no-pub --reporter expanded test/vehicle_catalog_publish_test.dart
```

The check reuses the actual loader and classifier, reports car/non-car/
unknown counts and unknown body count, and rejects malformed/incomplete
catalogs, duplicate IDs, invalid supplied capacity and missing source links.
The external candidate is compared against the current canonical file using
the real runtime version/coverage checks; use `VEHICLE_CATALOG_BASELINE` to
compare with a specific previous committed snapshot. CI extracts its checkout's
first-parent catalog to a temporary file when available (PR merge base / prior
commit; not a separate maintained catalog). Fix failed checks and review the
diff and evidence before merging.
The GitHub Actions job is a quality check only; require it in branch
protection if pre-merge enforcement is desired. No automatic publication,
external source harvesting or backend synchronization is part of this check.
