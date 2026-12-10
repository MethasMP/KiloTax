import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kiloclaim/services/auth/supabase_auth_service.dart';
import 'package:kiloclaim/services/engine/tax_rule_service.dart';
import 'package:kiloclaim/services/storage/local_storage_service.dart';
import 'package:kiloclaim/services/sync/sync_engine_service.dart';
import 'package:kiloclaim/state/app_state.dart';
import 'package:kiloclaim/ui/screens/dashboard/widgets/account_settings_sheet.dart';
import 'package:kiloclaim/ui/widgets/account_avatar.dart';

class _FakeAuthService extends SupabaseAuthService {
  AuthUser? user;
  bool signedOutCalled = false;

  _FakeAuthService(this.user);

  @override
  AuthUser? getCurrentUser() => user;

  @override
  Stream<AuthState>? get onAuthStateChange => null;

  @override
  Future<void> signOut() async {
    signedOutCalled = true;
    user = null;
  }
}

class _TestAppState extends AppState {
  _TestAppState({
    super.storageService,
    super.authService,
    super.syncEngine,
    super.taxRuleService,
  });

  @override
  Future<CloudRestoreResult> restoreFromCloud() async {
    return CloudRestoreResult(
      success: true,
      vehicles: const [],
      trips: const [],
      expenses: const [],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AccountAvatar helpers', () {
    test('initialsFor derives initials from displayName or email', () {
      expect(
        AccountAvatar.initialsFor(const AuthUser(
          id: 'u1',
          email: 'tradie@example.com',
          provider: 'google',
          displayName: 'Sam Taylor',
        )),
        'ST',
      );
      expect(
        AccountAvatar.initialsFor(const AuthUser(
          id: 'u2',
          email: 'tradie@example.com',
          provider: 'apple',
          displayName: 'Alex',
        )),
        'AL',
      );
      expect(
        AccountAvatar.initialsFor(const AuthUser(
          id: 'u3',
          email: 'kate@example.com',
          provider: 'apple',
        )),
        'K',
      );
      expect(
        AccountAvatar.initialsFor(const AuthUser(
          id: 'u4',
          email: '',
          provider: 'apple',
        )),
        '',
      );
    });

    test('signedInWithLabel formats Google, Apple, and fallback providers', () {
      expect(AccountAvatar.signedInWithLabel('google'), 'Signed in with Google');
      expect(AccountAvatar.signedInWithLabel('apple'), 'Signed in with Apple');
      expect(AccountAvatar.signedInWithLabel('oauth'), 'Signed in');
    });
  });

  group('AccountSettingsSheet - Data & Backup UI Rendering', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      rootBundle.clear();
    });

    testWidgets('Guest sign-in is separate from local data management',
        (tester) async {
      final storage = await LocalStorageService.init();
      final appState = AppState(
        storageService: storage,
        taxRuleService: TaxRuleService(
          storageService: storage,
          httpClient: MockClient((_) async => http.Response('[]', 200)),
        ),
      );
      addTearDown(appState.dispose);
      await tester.runAsync(() => appState.init());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => AccountSettingsSheet.show(context, appState),
                child: const Text('Open Settings'),
              ),
            ),
          ),
        ),
      );

      // Tap button to open sheet
      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();

      expect(find.text('Sign in').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Continue with Apple'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Export backup file'), findsNothing);
      await tester.tap(find.byTooltip('Back to Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Backup & sync'), findsNothing);
      expect(find.text('Account & sync'), findsNothing);
      expect(find.text('Continue with Apple'), findsNothing);
      expect(find.text('Reset Local Data'), findsNothing);
      expect(find.text('Export backup file'), findsNothing);
      await tester.tap(find.text('Manage data'));
      await tester.pumpAndSettle();
      expect(find.text('Export backup file'), findsOneWidget);
      expect(find.text('Restore backup file'), findsOneWidget);
      expect(find.text('Include receipt images and pending drafts'),
          findsOneWidget);
      expect(find.text('Continue with Apple'), findsNothing);
      expect(find.text('Reset Local Data'), findsOneWidget);
      await tester.tap(find.text('Reset Local Data'));
      await tester.pumpAndSettle();
      expect(find.text('Erase Everything Anyway'), findsOneWidget);
      await tester.tap(find.text('Keep Data & Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Send feedback'));
      await tester.tap(find.text('Send feedback'));
      await tester.pumpAndSettle();
      expect(find.text('Tell us what got in the way'), findsOneWidget);
    });

    testWidgets(
        'Authenticated Google user sees profile card, initials, and Sign out in root Settings and Account & sync',
        (tester) async {
      final storage = await LocalStorageService.init();
      final auth = _FakeAuthService(const AuthUser(
        id: 'g-1',
        email: 'sam.tradie@gmail.com',
        provider: 'google',
        displayName: 'Sam Tradie',
      ));
      final appState = _TestAppState(
        storageService: storage,
        authService: auth,
        syncEngine: SyncEngineService(
          httpClient: MockClient((request) async => http.Response('[]', 200)),
        ),
        taxRuleService: TaxRuleService(
          storageService: storage,
          httpClient: MockClient((_) async => http.Response('[]', 200)),
        ),
      );
      addTearDown(appState.dispose);
      await tester.runAsync(() => appState.init());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => AccountSettingsSheet.show(context, appState),
                child: const Text('Open Settings'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();

      // Root Settings shows profile card with initials, name, email, Google badge text, and Sign out
      expect(find.text('ST'), findsOneWidget);
      expect(find.text('Sam Tradie'), findsOneWidget);
      expect(find.text('sam.tradie@gmail.com'), findsOneWidget);
      expect(find.textContaining('Signed in with Google'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
      expect(find.text('Sign in'), findsNothing);

      // Tapping profile card opens Account & sync with profile card, Sync now, and Sign out
      await tester.tap(find.text('Sam Tradie'));
      await tester.pumpAndSettle();
      expect(find.text('Account & sync'), findsOneWidget);
      expect(find.text('Sam Tradie'), findsOneWidget);
      expect(find.text('sam.tradie@gmail.com'), findsOneWidget);
      expect(find.text('Signed in with Google'), findsOneWidget);
      expect(find.text('Sync now'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);

      // Go back to root Settings and tap Sign out
      await tester.tap(find.byTooltip('Back to Settings'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sign out'));
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();

      expect(find.text('Keep on this iPhone'), findsOneWidget);
      expect(find.text('Remove from this iPhone'), findsOneWidget);

      await tester.tap(find.text('Keep on this iPhone'));
      await tester.pumpAndSettle();

      expect(auth.signedOutCalled, isTrue);
      expect(appState.isAuthenticated, isFalse);
    });

    testWidgets(
        'Authenticated Apple user without displayName shows email initial and Apple label',
        (tester) async {
      final storage = await LocalStorageService.init();
      final auth = _FakeAuthService(const AuthUser(
        id: 'a-1',
        email: 'pat@privaterelay.appleid.com',
        provider: 'apple',
      ));
      final appState = _TestAppState(
        storageService: storage,
        authService: auth,
        syncEngine: SyncEngineService(
          httpClient: MockClient((request) async => http.Response('[]', 200)),
        ),
        taxRuleService: TaxRuleService(
          storageService: storage,
          httpClient: MockClient((_) async => http.Response('[]', 200)),
        ),
      );
      addTearDown(appState.dispose);
      await tester.runAsync(() => appState.init());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => AccountSettingsSheet.show(context, appState),
                child: const Text('Open Settings'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();

      expect(find.text('P'), findsOneWidget);
      expect(find.text('pat@privaterelay.appleid.com'), findsOneWidget);
      expect(find.textContaining('Signed in with Apple'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
    });
  });
}
