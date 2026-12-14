# Agent Instructions — KiloClaim (DriveLog)

## Rule Table

| Rule | Enforced By |
| :--- | :--- |
| Never use public OpenStreetMap tile servers (`tile.openstreetmap.org`, `tile.osm.org`) as a default or fallback, and never instantiate `TileLayer(...)` outside `MapTileConfig.buildTileLayer()` (`lib/core/config/map_tile_config.dart`). | `test/architecture/map_tile_policy_test.dart` (`flutter test`) + `MapTileConfig.resolveUrlTemplate` debug assertion |
| Never instantiate `FlutterMap(...)` directly outside `NativeRouteMapView` (`lib/ui/screens/trips/widgets/native_route_map_view.dart`) so iOS always uses native Apple MapKit and fallback/grid logic is never duplicated. | `test/architecture/map_tile_policy_test.dart` (`flutter test`) |
| Under `FlutterSceneDelegate` + `FlutterImplicitEngineDelegate`, register iOS `PlatformView` factories unconditionally on `engineBridge.applicationRegistrar` inside `didInitializeImplicitFlutterEngine` (never gate behind a flag set in `application(_:didFinishLaunchingWithOptions:)`). | `integration_test/native_map_test.dart` (`flutter test -d <ios-simulator>`) |
| Never branch UI layout density on `MediaQuery.sizeOf` / `MediaQuery.of(context).size`, never call `MediaQuery.textScalerOf` directly in `lib/ui/`, and never use non-uniform `canvas.scale(sx, sy)` in painters. Use `ViewportBudget`, `AppTextScale` (`lib/core/layout/`), and `AdaptiveActionPage` (`lib/ui/widgets/layout/adaptive_action_page.dart`). | `test/architecture/layout_policy_test.dart` + `test/welcome_layout_test.dart` (`flutter test`) |
| Never call `abr.business.gov.au` or embed `ABR_GUID` / `KILOCLAIM_ABR_GUID` in `lib/`. Route all online ABN lookups through `AustralianBusinessRegisterService` (`KILOCLAIM_ABR_PROXY_URL`) to `supabase/functions/abr-lookup/index.ts`, which must log `cf-ray` and `x-support-id` on upstream errors. | `test/architecture/abr_lookup_policy_test.dart` (`flutter test`) |
| Never call `context.watch<AppState>()` in `MainScaffoldScreen`, `EvidenceHomeScreen`, or `EvidenceExpensesScreen`; use `context.select`, lazy tab mounting (`_visitedTabs`), `RepaintBoundary`, and `AnimatedOpacity` (`AppMotion.state`). Never bypass `TaxRuleService.rulesByYear` or leave year gaps in `assets/data/ato_rates_baseline.json`. | `test/architecture/tab_performance_policy_test.dart` + `test/ui/home/tab_performance_and_motion_test.dart` (`flutter test`) |
