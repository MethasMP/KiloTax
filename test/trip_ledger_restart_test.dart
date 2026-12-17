import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiloclaim/data/models/trip.dart';
import 'package:kiloclaim/data/models/vehicle_expense.dart';
import 'package:kiloclaim/services/storage/local_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class InterruptedStorage extends LocalStorageService {
  InterruptedStorage(super.prefs);
  @override
  Future<void> recoverRestoreIntent() async =>
      throw StateError('process stopped');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('offline receipt deletion survives restart only for its owner',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final interrupted = InterruptedStorage(prefs);
    await expectLater(
        interrupted
            .saveLedger([], [], deletionOwner: 'a', deletedReceipt: 'receipt'),
        throwsStateError);
    await prefs.reload();
    final resumed = LocalStorageService(prefs);
    await resumed.recoverRestoreIntent();
    expect(resumed.pendingReceiptDeletes('b'), isEmpty);
    expect(resumed.pendingReceiptDeletes('a'), {'receipt'});
    expect(await resumed.acknowledgeReceiptDelete('a', 'receipt'), isTrue);
    await prefs.reload();
    expect(resumed.pendingReceiptDeletes('a'), isEmpty);
  });
  for (var completed = 0; completed <= 2; completed++) {
    test('restart after $completed of 2 ledger writes', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final interrupted = InterruptedStorage(prefs);
      final date = DateTime(2026, 10, 10);
      final trip = Trip(
          id: 't',
          vehicleId: 'v',
          date: date,
          distanceKm: 7,
          startOdometer: 100,
          endOdometer: 107,
          purpose: 'Repair gate',
          linkedExpenseIds: const ['e']);
      final receipt = VehicleExpense(
          id: 'e',
          vehicleId: 'v',
          date: date,
          amount: 10,
          category: ExpenseCategory.fuel,
          linkedTripId: 't');
      await expectLater(
          interrupted.saveLedger([trip], [receipt]), throwsStateError);
      const key = 'kiloclaim_restore_intent_v2';
      final writes = jsonDecode(prefs.getString(key)!) as Map<String, dynamic>;
      expect(writes, hasLength(2));
      for (final entry in writes.entries.take(completed)) {
        await prefs.setString(entry.key, entry.value as String);
      }
      expect(await interrupted.saveTrips([]), isFalse);
      expect(await interrupted.saveExpenses([]), isFalse);
      await prefs.reload();
      final resumed = LocalStorageService(prefs);
      await resumed.recoverRestoreIntent();
      await resumed.recoverRestoreIntent();
      expect(resumed.loadTrips().single.linkedExpenseIds, ['e']);
      expect(resumed.loadExpenses().single.linkedTripId, 't');
      expect(prefs.containsKey(key), isFalse);
    });
  }
}
