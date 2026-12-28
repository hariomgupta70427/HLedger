import 'package:flutter_test/flutter_test.dart';
import 'package:hledger/models/transaction.dart';
import 'package:hledger/services/detection_matcher.dart';
import 'package:hledger/services/headless_capture.dart';
import 'package:hledger/services/merchant_memory.dart';
import 'package:hledger/services/notification_capture.dart';
import 'package:hledger/services/transaction_classifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _noon = DateTime(2026, 8, 12, 12);

Transaction _entry({
  double amount = 20,
  String type = 'expense',
  Duration after = Duration.zero,
  String? ref,
  String? origin,
  String label = 'Chai Point',
  double confidence = 0.55,
}) => Transaction(
  id: '',
  userId: 'u',
  amount: amount,
  type: type,
  category: 'Food',
  description: label,
  timestamp: _noon.add(after),
  source: TransactionSource.autoDetected,
  detectionKey: ref == null ? 'syn:x' : 'ref:$ref',
  origin: origin,
  confidence: confidence,
);

CapturedAlert _alert(
  String id,
  String body, {
  CaptureSource source = CaptureSource.notification,
  String origin = 'com.phonepe.app',
  Duration after = Duration.zero,
  bool alerted = false,
}) => CapturedAlert(
  id: id,
  source: source,
  origin: origin,
  postedAt: _noon.add(after),
  title: '',
  body: body,
  alerted: alerted,
);

List<Object?> _announced(Map<String, Object> plan) =>
    (plan['announce']! as List).map((a) => (a as Map)['id']).toList();

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('matching two sightings', () {
    test('app alert and bank SMS minutes apart are one payment', () {
      expect(
        DetectionMatcher.isSamePayment(
          _entry(origin: 'com.phonepe.app'),
          _entry(
            origin: 'VM-HDFCBK-S',
            ref: '623456789012',
            after: const Duration(minutes: 4),
            label: 'HDFC ••1234',
          ),
        ),
        isTrue,
      );
    });

    test('equal payments hours apart stay separate when read together', () {
      expect(
        DetectionMatcher.isSamePayment(
          _entry(origin: 'com.phonepe.app'),
          _entry(origin: 'com.phonepe.app', after: const Duration(hours: 5)),
        ),
        isFalse,
      );
    });

    test('different references are different payments', () {
      expect(
        DetectionMatcher.isSamePayment(
          _entry(ref: '111111111111'),
          _entry(ref: '222222222222', after: const Duration(seconds: 20)),
        ),
        isFalse,
      );
    });

    test('one app naming two people is two payments', () {
      expect(
        DetectionMatcher.isSamePayment(
          _entry(origin: 'com.phonepe.app', label: 'Asha'),
          _entry(origin: 'com.phonepe.app', label: 'Vikram'),
        ),
        isFalse,
      );
    });

    test('two people paid the same within minutes are two payments', () {
      // One of them is already in the ledger, which does not keep the source.
      expect(
        DetectionMatcher.isSamePayment(
          _entry(label: 'Tea Stall'),
          _entry(
            label: 'Auto Rickshaw',
            origin: 'com.phonepe.app',
            after: const Duration(minutes: 5),
          ),
        ),
        isFalse,
      );
    });

    test('one shop named two ways is still one payment', () {
      expect(
        DetectionMatcher.isSamePayment(
          _entry(label: 'SWIGGY LIMITED', origin: 'VM-HDFCBK-S'),
          _entry(label: 'Swiggy', origin: 'com.phonepe.app'),
        ),
        isTrue,
      );
    });

    for (final (known, other) in [
      ('paytmqr281005@paytm', 'Ravi Stores'),
      ('Swiggy', 'PhonePe'),
      ('Swiggy', 'HDFC'),
    ]) {
      test('$other and $known can be one payment', () {
        expect(
          DetectionMatcher.isSamePayment(
            _entry(label: known, origin: 'VM-HDFCBK-S', ref: '623456789012'),
            _entry(label: other, origin: 'com.phonepe.app'),
          ),
          isTrue,
        );
      });
    }

    test('money in never cancels money out', () {
      expect(
        DetectionMatcher.isSamePayment(_entry(), _entry(type: 'income')),
        isFalse,
      );
    });

    test('a name is kept over a UPI handle, whichever came first', () {
      final named = _entry(label: 'Uber India', confidence: 0.6);
      final handle = _entry(label: 'uberindia@icici', confidence: 0.95);
      expect(DetectionMatcher.merge(named, handle).displayLabel, 'Uber India');
      expect(DetectionMatcher.merge(handle, named).displayLabel, 'Uber India');
    });

    test(
      'merging keeps the name from one and the reference from the other',
      () {
        final merged = DetectionMatcher.merge(
          _entry(ref: '623456789012', label: 'HDFC ••1234'),
          _entry(label: 'Chai Point'),
        );
        expect(merged.displayLabel, 'Chai Point');
        expect(merged.detectionKey, 'ref:623456789012');
      },
    );
  });

  group('closed-app alerts', () {
    test('a payment is announced and noise is discarded', () {
      final plan = planAlerts([
        _alert('a', '₹450 paid to Zomato'),
        _alert('b', 'Get up to ₹100 cashback on your next recharge'),
      ]);
      expect(_announced(plan), ['a']);
      expect(plan['discard'], ['b']);
    });

    test('the bank SMS for an announced payment stays quiet', () {
      final plan = planAlerts([
        _alert('a', '₹450 paid to Zomato', alerted: true),
        _alert(
          'b',
          'Rs.450.00 debited from A/c XX1234 to ZOMATO. UPI Ref 623456789012',
          source: CaptureSource.sms,
          origin: 'VM-HDFCBK-S',
          after: const Duration(minutes: 1),
        ),
      ]);
      expect(_announced(plan), isEmpty);
      expect(plan['repeats'], ['b']);
    });

    test('the self test announces itself and leaves nothing behind', () {
      final plan = planAlerts([
        _alert('t', '', source: CaptureSource.selfTest),
      ]);
      expect(_announced(plan), ['t']);
      expect(plan['discard'], ['t']);
    });
  });

  group('merchant memory', () {
    test('a correction applies to the next alert from that party', () async {
      await MerchantMemory.load('u');
      await MerchantMemory.clear('u');
      expect(MerchantMemory.categoryFor('Ramesh Stores'), isNull);
      await MerchantMemory.learn(
        _entry(label: 'Ramesh Stores').copyWith(category: 'Food'),
      );
      expect(MerchantMemory.categoryFor('RAMESH STORES PVT LTD'), 'Food');
      await MerchantMemory.load('u');
      expect(MerchantMemory.categoryFor('ramesh stores'), 'Food');
    });

    test('an account number is never learned as a merchant', () async {
      await MerchantMemory.load('u');
      await MerchantMemory.clear('u');
      await MerchantMemory.learn(_entry(label: 'HDFC ••1234'));
      expect(MerchantMemory.categoryFor('HDFC ••1234'), isNull);
    });
  });

  test('bank capitals are softened, initials are not', () {
    expect(TransactionClassifier.prettify('RELIANCE FRESH'), 'Reliance Fresh');
    expect(TransactionClassifier.prettify('KFC'), 'KFC');
    expect(TransactionClassifier.prettify('shop@upi'), 'shop@upi');
  });
}
