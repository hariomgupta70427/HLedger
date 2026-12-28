import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hledger/models/transaction.dart';
import 'package:hledger/providers/app_provider.dart';
import 'package:hledger/services/detection_service.dart';
import 'package:hledger/services/ledger_preferences.dart';
import 'package:hledger/services/merchant_memory.dart';
import 'package:hledger/services/pending_transaction_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _noon = DateTime(2026, 8, 21, 12);

Transaction _seen(
  String capture, {
  String userId = 'preview',
  double amount = 450,
  String origin = 'com.phonepe.app',
  String label = 'Zomato',
}) => Transaction(
  id: 'capture_$capture',
  userId: userId,
  amount: amount,
  type: 'expense',
  category: 'Food',
  description: label,
  timestamp: _noon,
  source: TransactionSource.autoDetected,
  status: TransactionStatus.pending,
  detectionKey: 'syn:$capture',
  origin: origin,
);

class _Ledger extends AppProvider {
  _Ledger() : super.preview(now: _noon);

  final added = <Transaction>[];

  @override
  Future<void> addTransaction(Transaction t) async => added.add(t);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('hledger/notification_capture'),
          (call) async {
            calls.add(call);
            return null;
          },
        );
  });

  test(
    'Add pressed on the second alert for one payment still adds it',
    () async {
      final ledger = _Ledger();
      expect(await ledger.file(_seen('a')), FilingResult.filed);
      expect(
        await ledger.file(_seen('b', origin: 'VM-HDFCBK-S')),
        FilingResult.duplicate,
      );
      expect(await ledger.decide('capture_b', add: true), isTrue);
      expect(ledger.added, hasLength(1));
      expect(ledger.pendingReview, isEmpty);
      expect(await ledger.decide('capture_a', add: true), isFalse);
      expect(ledger.added, hasLength(1));
    },
  );

  test('deleting an account leaves the other one waiting entries', () async {
    await PendingTransactionStore.save([
      _seen('a', userId: 'one'),
      _seen('b', userId: 'two'),
    ]);
    final ledger = _Ledger();
    await ledger.clearLocalData('one');
    final left = await PendingTransactionStore.load();
    expect([for (final t in left) t.userId], ['two']);
    final end = calls.singleWhere((c) => c.method == 'endSession');
    expect((end.arguments as Map)['erase'], isTrue);
  });

  test('ignoring everything clears the alerts in the shade too', () async {
    final ledger = _Ledger();
    await ledger.file(_seen('a'));
    await ledger.file(_seen('b', amount: 90, label: 'Metro'));
    await ledger.rejectAllPending();
    expect(ledger.pendingReview, isEmpty);
    final cancel = calls.lastWhere((c) => c.method == 'cancelAlerts');
    expect((cancel.arguments as Map)['ids'], unorderedEquals(['a', 'b']));
  });

  test('what one account taught is not applied to another', () async {
    await MerchantMemory.load('one');
    await MerchantMemory.learn(_seen('a', label: 'Ramesh Stores'));
    expect(MerchantMemory.categoryFor('Ramesh Stores'), 'Food');
    await MerchantMemory.load('two');
    expect(MerchantMemory.categoryFor('Ramesh Stores'), isNull);
    await MerchantMemory.load('one');
    expect(MerchantMemory.categoryFor('Ramesh Stores'), 'Food');
  });

  group('settings on two phones', () {
    const old = LedgerPreferences(
      monthlyBudget: 20000,
      categoryLimits: {'Food': 3000},
      checkIns: {'2026-08-19'},
      changedAt: 100,
    );
    const recent = LedgerPreferences(
      monthlyBudget: 30000,
      checkIns: {'2026-08-20'},
      eveningReminder: true,
      changedAt: 200,
    );

    test('the later choice wins, whichever phone it is read on', () {
      for (final merged in [old.mergedWith(recent), recent.mergedWith(old)]) {
        expect(merged.monthlyBudget, 30000);
        expect(merged.categoryLimits, isEmpty);
        expect(merged.eveningReminder, isTrue);
        expect(merged.checkIns, {'2026-08-19', '2026-08-20'});
      }
    });

    test('a new phone takes everything from the account', () {
      final merged = const LedgerPreferences(
        checkIns: {'2026-08-21'},
      ).mergedWith(LedgerPreferences.fromJson(old.toJson()));
      expect(merged.monthlyBudget, 20000);
      expect(merged.categoryLimits, {'Food': 3000});
      expect(merged.checkIns, hasLength(2));
    });
  });

  test('a UPI handle is shown as a name, an id is left whole', () {
    expect(_seen('a', label: 'chaipoint@ybl').partyName, 'Chaipoint');
    expect(
      _seen('a', label: 'paytmqr2810@paytm').partyName,
      'paytmqr2810@paytm',
    );
  });
}
