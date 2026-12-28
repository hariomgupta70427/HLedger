import 'package:flutter_test/flutter_test.dart';
import 'package:hledger/models/transaction.dart';
import 'package:hledger/services/insights_engine.dart';
import 'package:hledger/services/ledger_preferences.dart';

var _next = 0;

Transaction _spend(
  DateTime at,
  double amount, {
  String label = 'Shop',
  String category = 'Food',
  String type = 'expense',
}) => Transaction(
  id: 't${_next++}',
  userId: 'u',
  amount: amount,
  type: type,
  category: category,
  description: label,
  timestamp: at,
);

LedgerInsights _read(List<Transaction> t, DateTime now, {double? budget}) =>
    LedgerInsights.from(t, now: now, monthlyBudget: budget);

void main() {
  final now = DateTime(2026, 8, 21, 18);

  group('safe to spend', () {
    test('divides what is left over the days that remain', () {
      final i = _read([_spend(DateTime(2026, 8, 5), 9000)], now, budget: 20000);
      expect(i.daysLeft, 11);
      expect(i.safeToSpend, closeTo(1000, 0.01));
    });

    test('today counts against today, not against the allowance', () {
      final i = _read(
        [
          _spend(DateTime(2026, 8, 5), 9000),
          _spend(DateTime(2026, 8, 21, 9), 400),
        ],
        now,
        budget: 20000,
      );
      expect(i.allowanceToday, closeTo(1000, 0.01));
      expect(i.safeToSpend, closeTo(600, 0.01));
    });

    test('a bill still to come is set aside first', () {
      final i = _read(
        [
          for (final month in [5, 6, 7])
            _spend(
              DateTime(2026, month, 25),
              2200,
              label: 'Tata Power',
              category: 'Bills',
            ),
        ],
        now,
        budget: 13200,
      );
      expect(i.upcoming.single.label, 'Tata Power');
      expect(i.safeToSpend, closeTo(1000, 0.01));
    });

    test('a bill paid today comes out of the month, not out of today', () {
      final i = _read(
        [
          for (final month in [5, 6, 7])
            _spend(
              DateTime(2026, month, 21),
              2200,
              label: 'Tata Power',
              category: 'Bills',
            ),
          _spend(
            DateTime(2026, 8, 21, 9),
            2200,
            label: 'Tata Power',
            category: 'Bills',
          ),
        ],
        now,
        budget: 13200,
      );
      expect(i.allowanceToday, closeTo(1000, 0.01));
      expect(i.safeToSpend, closeTo(1000, 0.01));
    });

    test('a weekly charge is set aside for every week left', () {
      final i = _read(
        [
          for (final day in [
            DateTime(2026, 7, 24),
            DateTime(2026, 7, 31),
            DateTime(2026, 8, 7),
            DateTime(2026, 8, 14),
          ])
            _spend(day, 300, label: 'Milk Plan', category: 'Bills'),
        ],
        DateTime(2026, 8, 15, 18),
        budget: 20000,
      );
      expect([for (final c in i.upcoming) c.nextDate.day], [21, 28]);
    });

    test('a late bill is set aside once', () {
      final i = _read(
        [
          for (final month in [4, 5, 6])
            _spend(
              DateTime(2026, month, 28),
              20000,
              label: 'Rent',
              category: 'Bills',
            ),
        ],
        DateTime(2026, 8, 2, 18),
        budget: 40000,
      );
      expect(i.upcomingTotal, 20000);
    });

    test('a few rupees a month do not infer a budget of zero', () {
      final i = _read([
        for (final month in [5, 6, 7]) _spend(DateTime(2026, month, 10), 120),
      ], now);
      expect(i.budget, isNull);
    });

    test('never offers a negative allowance', () {
      final i = _read(
        [_spend(DateTime(2026, 8, 5), 30000)],
        now,
        budget: 20000,
      );
      expect(i.allowanceToday, 0);
    });

    test('without a budget or history there is no number to show', () {
      expect(_read([_spend(now, 100)], now).safeToSpend, isNull);
      expect(_read(const [], now).safeToSpend, isNull);
    });

    test('a budget is inferred from complete months', () {
      final i = _read([
        _spend(DateTime(2026, 6, 10), 18200),
        _spend(DateTime(2026, 7, 10), 22100),
        _spend(DateTime(2026, 8, 2), 500),
      ], now);
      expect(i.budget, 22000);
      expect(i.budgetIsEstimate, isTrue);
    });
  });

  group('recurring charges', () {
    test('a monthly subscription, its next date and its yearly cost', () {
      final i = _read([
        for (final month in [5, 6, 7, 8])
          _spend(
            DateTime(2026, month, 3),
            199,
            label: 'NETFLIX ${month}00$month',
            category: 'Entertainment',
          ),
      ], now);
      final c = i.recurring.single;
      expect(c.cadence, Cadence.monthly);
      expect(c.nextDate, DateTime(2026, 9, 3));
      expect(c.yearlyCost, 2388);
    });

    test('a charge on the 31st lands inside shorter months', () {
      final i = _read([
        _spend(DateTime(2026, 6, 30), 900, label: 'Gym'),
        _spend(DateTime(2026, 7, 31), 900, label: 'Gym'),
        _spend(DateTime(2026, 8, 31), 900, label: 'Gym'),
      ], DateTime(2026, 9, 2));
      expect(i.recurring.single.nextDate, DateTime(2026, 9, 30));
    });

    test('frequent orders are not a subscription', () {
      final i = _read([
        for (var d = 1; d < 20; d += 3)
          _spend(DateTime(2026, 8, d), 200.0 + d * 10, label: 'Swiggy'),
      ], now);
      expect(i.recurring, isEmpty);
    });

    test('a cancelled subscription drops off', () {
      final i = _read([
        for (final month in [2, 3, 4])
          _spend(DateTime(2026, month, 3), 199, label: 'Netflix'),
      ], now);
      expect(i.recurring, isEmpty);
    });

    test('a price rise is reported once, with the old price', () {
      final i = _read([
        _spend(DateTime(2026, 6, 10), 199, label: 'Netflix'),
        _spend(DateTime(2026, 7, 10), 199, label: 'Netflix'),
        _spend(DateTime(2026, 8, 10), 249, label: 'Netflix'),
      ], now);
      final alert = i.alerts.single;
      expect(alert.kind, AlertKind.priceRise);
      expect(alert.usual, 199);
      expect(
        LedgerInsights.from(
          [
            _spend(DateTime(2026, 6, 10), 199, label: 'Netflix'),
            _spend(DateTime(2026, 7, 10), 199, label: 'Netflix'),
            _spend(DateTime(2026, 8, 10), 249, label: 'Netflix'),
          ],
          now: now,
          dismissed: {alert.id},
        ).alerts,
        isEmpty,
      );
    });
  });

  group('alerts', () {
    test('the same large bill twice in minutes', () {
      final i = _read([
        _spend(DateTime(2026, 8, 20, 20, 1), 940, label: 'Barbeque Nation'),
        _spend(DateTime(2026, 8, 20, 20, 4), 940, label: 'Barbeque Nation'),
      ], now);
      expect(i.alerts.single.kind, AlertKind.doubleCharge);
    });

    test('two teas are not a double charge', () {
      final i = _read([
        _spend(DateTime(2026, 8, 20, 20, 1), 20, label: 'Chai Point'),
        _spend(DateTime(2026, 8, 20, 20, 4), 20, label: 'Chai Point'),
      ], now);
      expect(i.alerts, isEmpty);
    });

    test('far above what this shop usually costs', () {
      final i = _read([
        for (var d = 1; d < 8; d += 2)
          _spend(DateTime(2026, 8, d), 250, label: 'Swiggy'),
        _spend(DateTime(2026, 8, 20), 1400, label: 'Swiggy'),
      ], now);
      expect(i.alerts.single.kind, AlertKind.unusual);
      expect(i.alerts.single.usual, 250);
    });
  });

  group('forecast', () {
    test('one flight ticket is not projected onto every remaining day', () {
      final i = _read([
        for (var d = 1; d <= 20; d++) _spend(DateTime(2026, 8, d), 300),
        _spend(DateTime(2026, 8, 10), 15000, label: 'IndiGo'),
      ], now);
      expect(i.monthSpent, 21000);
      expect(i.projected, closeTo(24000, 300));
    });

    test('is withheld until there is enough history', () {
      expect(
        _read([_spend(DateTime(2026, 8, 20), 300)], now).projected,
        isNull,
      );
    });
  });

  test('a future-dated entry is not spending yet', () {
    final i = _read([_spend(DateTime(2026, 8, 28), 5000)], now);
    expect(i.monthSpent, 0);
  });

  test('last month is compared at the same day, even a shorter month', () {
    final i = _read([
      _spend(DateTime(2026, 2, 10), 700),
      _spend(DateTime(2026, 3, 1), 100),
    ], DateTime(2026, 3, 31));
    expect(i.lastMonthByNow, 700);
  });

  group('streak', () {
    test('survives until the day is over', () {
      const p = LedgerPreferences(checkIns: {'2026-08-19', '2026-08-20'});
      expect(p.streak(now), 2);
    });

    test('ends after a missed day', () {
      const p = LedgerPreferences(checkIns: {'2026-08-18', '2026-08-19'});
      expect(p.streak(now), 0);
    });
  });

  test('a ledger of thousands is read quickly', () {
    final entries = [
      for (var n = 0; n < 6000; n++)
        _spend(
          now.subtract(Duration(hours: n * 3 ~/ 2)),
          50.0 + n % 700,
          label: 'Shop ${String.fromCharCode(97 + n % 26)}${n % 40}',
        ),
    ];
    final watch = Stopwatch()..start();
    _read(entries, now, budget: 20000);
    expect(watch.elapsedMilliseconds, lessThan(1500));
  });
}
