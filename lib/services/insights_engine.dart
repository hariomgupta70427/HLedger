import 'dart:math' as math;

import '../models/transaction.dart';
import 'merchant_memory.dart';

enum Cadence {
  weekly(7, 1, 4, 'week'),
  monthly(30, 4, 3, 'month'),
  quarterly(91, 8, 3, 'quarter'),
  yearly(365, 12, 2, 'year');

  const Cadence(this.days, this.tolerance, this.minimumSeen, this.unit);

  final int days;
  final int tolerance;
  final int minimumSeen;
  final String unit;

  int get perYear => switch (this) {
    weekly => 52,
    monthly => 12,
    quarterly => 4,
    yearly => 1,
  };
}

/// A charge that comes back on a schedule: rent, a subscription, an EMI.
class RecurringCharge {
  const RecurringCharge({
    required this.label,
    required this.category,
    required this.cadence,
    required this.amount,
    required this.previousAmount,
    required this.lastDate,
    required this.nextDate,
    required this.timesSeen,
  });

  final String label;
  final String category;
  final Cadence cadence;

  /// What it last cost, which is the best guess at what it will cost next.
  final double amount;
  final double previousAmount;
  final DateTime lastDate;
  final DateTime nextDate;
  final int timesSeen;

  RecurringCharge at(DateTime date) => RecurringCharge(
    label: label,
    category: category,
    cadence: cadence,
    amount: amount,
    previousAmount: previousAmount,
    lastDate: lastDate,
    nextDate: date,
    timesSeen: timesSeen,
  );

  double get yearlyCost => amount * cadence.perYear;

  /// A rise big enough to be a price change rather than a varying bill.
  double? get increase {
    final rise = amount - previousAmount;
    return rise > 0 && rise / previousAmount >= 0.05 ? rise : null;
  }
}

enum AlertKind { doubleCharge, unusual, priceRise }

/// Something in the ledger worth a second look.
class SpendAlert {
  const SpendAlert({
    required this.id,
    required this.kind,
    required this.label,
    required this.amount,
    required this.usual,
    required this.date,
  });

  /// Stable across recomputation, so a dismissal sticks.
  final String id;
  final AlertKind kind;
  final String label;
  final double amount;
  final double usual;
  final DateTime date;
}

class CategorySpend {
  const CategorySpend(this.category, this.amount, this.share, this.before);

  final String category;
  final double amount;
  final double share;

  /// Spend in the same category by the same day last month.
  final double before;
}

class MerchantSpend {
  const MerchantSpend(this.label, this.category, this.amount, this.visits);

  final String label;
  final String category;
  final double amount;
  final int visits;
}

class MonthTotal {
  const MonthTotal(this.month, this.spent, this.received);

  final DateTime month;
  final double spent;
  final double received;
}

/// The month with fixed charges left out: the part a person decides day to day.
///
/// Rent on the 3rd is most of a month's money and none of its decisions. Drawn
/// together, it flattens everything worth looking at.
class EverydaySpend {
  const EverydaySpend({
    required this.fixed,
    required this.today,
    required this.pace,
    required this.lastPace,
    required this.projected,
    required this.budget,
    required this.categories,
  });

  /// Fixed charges this month, paid or still to come.
  final double fixed;

  /// Spent today, apart from fixed charges.
  final double today;
  final List<double> pace;
  final List<double> lastPace;
  final double? projected;

  /// What the budget leaves after [fixed], or null when it leaves nothing.
  final double? budget;
  final List<CategorySpend> categories;

  double get total => pace.last;

  /// Everyday spend by this same day last month.
  double? get lastByNow => lastPace.isEmpty
      ? null
      : lastPace[math.min(pace.length, lastPace.length) - 1];
}

/// Every figure the app derives from the ledger, computed in one place.
///
/// Pure and synchronous: it runs on the device over the user's own entries, and
/// the same inputs always give the same answers, which is what makes the
/// numbers testable.
class LedgerInsights {
  LedgerInsights._({
    required this.now,
    required this.spentToday,
    required this.spentYesterday,
    required this.typicalDay,
    required this.monthSpent,
    required this.monthReceived,
    required this.pace,
    required this.lastPace,
    required this.projected,
    required this.everyday,
    required this.budget,
    required this.budgetIsEstimate,
    required this.recurring,
    required this.upcoming,
    required this.alerts,
    required this.categories,
    required this.habits,
    required this.topMerchants,
    required this.byDay,
    required this.months,
    required this.balance,
    required this.firstEntry,
  });

  final DateTime now;
  final double spentToday;
  final double spentYesterday;

  /// Median spend on days when anything was spent. The mean is useless here: one
  /// rent day would make every ordinary day look frugal.
  final double typicalDay;
  final double monthSpent;
  final double monthReceived;

  /// Cumulative spend by day of month, index 0 being the 1st, up to today.
  final List<double> pace;

  /// The same for the whole of last month; empty when nothing was recorded.
  final List<double> lastPace;

  /// Expected spend by month end, or null until there is enough to go on.
  final double? projected;

  final EverydaySpend everyday;

  final double? budget;

  /// True when [budget] was inferred from earlier months, not set by the user.
  final bool budgetIsEstimate;

  final List<RecurringCharge> recurring;

  /// Recurring charges still expected before this month ends.
  final List<RecurringCharge> upcoming;
  final List<SpendAlert> alerts;
  final List<CategorySpend> categories;

  /// Small purchases that add up: frequent, and individually forgettable.
  final List<MerchantSpend> habits;
  final List<MerchantSpend> topMerchants;

  /// Spend per calendar day, keyed by UTC midnight.
  final Map<DateTime, double> byDay;

  /// Oldest first, ending with the current month.
  final List<MonthTotal> months;
  final double balance;
  final DateTime? firstEntry;

  /// Whether a day without entries yesterday means nothing was spent, rather
  /// than that the ledger had not begun.
  bool get coversYesterday =>
      firstEntry != null && dayOf(firstEntry!).isBefore(dayOf(now));

  int get daysInMonth => DateTime(now.year, now.month + 1, 0).day;
  int get daysLeft => daysInMonth - now.day + 1;
  double get upcomingTotal => upcoming.fold(0, (sum, c) => sum + c.amount);
  double get recurringPerMonth =>
      recurring.fold(0.0, (sum, c) => sum + c.yearlyCost) / 12;

  /// What today may cost while still finishing the month inside the budget, with
  /// bills that have not landed yet already set aside. A bill paid today comes
  /// out of the month, not out of today.
  double? get allowanceToday {
    final limit = budget;
    if (limit == null) return null;
    final free = limit - (monthSpent - everyday.today) - upcomingTotal;
    return math.max(0, free / daysLeft);
  }

  double? get safeToSpend {
    final allowance = allowanceToday;
    return allowance == null ? null : allowance - everyday.today;
  }

  /// What tomorrow could cost if [spend] more went out today. Null on the last
  /// day of the month, when there is no tomorrow to share with.
  double? tomorrowAfter(double spend) {
    final limit = budget;
    if (limit == null || daysLeft <= 1) return null;
    final free = limit - monthSpent - upcomingTotal - spend;
    return math.max(0, free / (daysLeft - 1));
  }

  /// Spend by this same day last month, or null without a last month.
  double? get lastMonthByNow => lastPace.isEmpty
      ? null
      : lastPace[math.min(now.day, lastPace.length) - 1];

  static DateTime dayOf(DateTime t) => DateTime.utc(t.year, t.month, t.day);

  factory LedgerInsights.from(
    List<Transaction> transactions, {
    required DateTime now,
    double? monthlyBudget,
    Set<String> dismissed = const {},
  }) {
    // Entries dated ahead are plans, not spending.
    final past =
        transactions
            .where((t) => !dayOf(t.timestamp).isAfter(dayOf(now)))
            .toList()
          ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final expenses = past.where((t) => !t.isIncome).toList();

    final today = dayOf(now);
    final byDay = <DateTime, double>{};
    for (final t in expenses) {
      final day = dayOf(t.timestamp);
      byDay[day] = (byDay[day] ?? 0) + t.amount;
    }
    final yesterday = today.subtract(const Duration(days: 1));

    bool inMonth(Transaction t, DateTime month) =>
        t.timestamp.year == month.year && t.timestamp.month == month.month;
    final thisMonth = DateTime(now.year, now.month);
    final lastMonth = DateTime(now.year, now.month - 1);
    final monthExpenses = expenses.where((t) => inMonth(t, thisMonth)).toList();
    final lastExpenses = expenses.where((t) => inMonth(t, lastMonth)).toList();

    final monthSpent = _sum(monthExpenses);
    final recurring = _findRecurring(expenses, now);
    final monthEnd = DateTime.utc(now.year, now.month + 1, 0);
    final upcoming = [
      for (final c in recurring)
        // A weekly charge lands several times before the month is out.
        for (
          var next = c.nextDate;
          !dayOf(next).isAfter(monthEnd);
          // One that is late is late once: the next follows its payment.
          next = _advance(
            dayOf(next).isBefore(dayOf(now)) ? now : next,
            c.cadence,
          )
        )
          c.at(next),
    ]..sort((a, b) => a.nextDate.compareTo(b.nextDate));
    final months = _monthTotals(past, now);
    final estimate = _estimateBudget(months);
    final budget = monthlyBudget ?? estimate;
    final projected = _project(
      expenses,
      recurring,
      upcoming,
      byDay,
      monthSpent,
      now,
    );

    final scheduled = {
      for (final c in recurring) MerchantMemory.normalise(c.label),
    };
    bool isEveryday(Transaction t) =>
        !scheduled.contains(MerchantMemory.normalise(t.displayLabel));
    final monthEveryday = monthExpenses.where(isEveryday).toList();
    final lastEveryday = lastExpenses.where(isEveryday).toList();
    final fixed =
        monthSpent -
        _sum(monthEveryday) +
        upcoming.fold(0.0, (sum, c) => sum + c.amount);
    final lastMonthDays = DateTime(now.year, now.month, 0).day;

    return LedgerInsights._(
      now: now,
      spentToday: byDay[today] ?? 0,
      spentYesterday: byDay[yesterday] ?? 0,
      typicalDay: _median([
        for (final e in byDay.entries)
          if (e.key.isBefore(today) && today.difference(e.key).inDays <= 60)
            e.value,
      ]),
      monthSpent: monthSpent,
      monthReceived: _sum(
        past.where((t) => t.isIncome && inMonth(t, thisMonth)),
      ),
      pace: _cumulative(monthExpenses, now.day),
      lastPace: lastExpenses.isEmpty
          ? const []
          : _cumulative(lastExpenses, lastMonthDays),
      projected: projected,
      everyday: EverydaySpend(
        fixed: fixed,
        today: _sum(monthEveryday.where((t) => dayOf(t.timestamp) == today)),
        pace: _cumulative(monthEveryday, now.day),
        lastPace: lastEveryday.isEmpty
            ? const []
            : _cumulative(lastEveryday, lastMonthDays),
        projected: projected == null ? null : projected - fixed,
        budget: budget == null || budget <= fixed ? null : budget - fixed,
        categories: _categories(monthEveryday, lastEveryday, now.day),
      ),
      budget: budget,
      budgetIsEstimate: monthlyBudget == null && estimate != null,
      recurring: recurring,
      upcoming: upcoming,
      alerts: _findAlerts(
        expenses,
        recurring,
        now,
      ).where((a) => !dismissed.contains(a.id)).toList(),
      categories: _categories(monthExpenses, lastExpenses, now.day),
      habits: _merchants(
        monthExpenses,
      ).where((m) => m.visits >= 5 && m.amount / m.visits <= 300).toList(),
      topMerchants: _merchants(monthExpenses),
      byDay: byDay,
      months: months,
      balance: _sum(past.where((t) => t.isIncome)) - _sum(expenses),
      firstEntry: past.isEmpty ? null : past.first.timestamp,
    );
  }

  static double _sum(Iterable<Transaction> list) =>
      list.fold(0.0, (sum, t) => sum + t.amount);

  static double _median(List<double> values) {
    if (values.isEmpty) return 0;
    final sorted = [...values]..sort();
    final mid = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[mid]
        : (sorted[mid - 1] + sorted[mid]) / 2;
  }

  static List<double> _cumulative(List<Transaction> list, int days) {
    final perDay = List<double>.filled(days, 0);
    for (final t in list) {
      if (t.timestamp.day <= days) perDay[t.timestamp.day - 1] += t.amount;
    }
    var running = 0.0;
    return [for (final amount in perDay) running += amount];
  }

  static List<MonthTotal> _monthTotals(List<Transaction> past, DateTime now) {
    if (past.isEmpty) return const [];
    final first = past.first.timestamp;
    final result = <MonthTotal>[];
    for (var back = 11; back >= 0; back--) {
      final month = DateTime(now.year, now.month - back);
      if (month.isBefore(DateTime(first.year, first.month))) continue;
      var spent = 0.0;
      var received = 0.0;
      for (final t in past) {
        if (t.timestamp.year != month.year ||
            t.timestamp.month != month.month) {
          continue;
        }
        t.isIncome ? received += t.amount : spent += t.amount;
      }
      result.add(MonthTotal(month, spent, received));
    }
    return result;
  }

  /// Median of up to three complete months. The first recorded month is left
  /// out unless it is the only one, since it usually started part-way through.
  static double? _estimateBudget(List<MonthTotal> months) {
    if (months.length < 2) return null;
    var complete = months.sublist(0, months.length - 1);
    if (complete.length > 1) complete = complete.sublist(1);
    final spends = [
      for (final m in complete.reversed.take(3))
        if (m.spent > 0) m.spent,
    ];
    if (spends.isEmpty) return null;
    final rounded = (_median(spends) / 500).round() * 500.0;
    return rounded > 0 ? rounded : null;
  }

  static List<RecurringCharge> _findRecurring(
    List<Transaction> expenses,
    DateTime now,
  ) {
    final groups = <String, List<Transaction>>{};
    for (final t in expenses) {
      final label = t.displayLabel;
      final key = MerchantMemory.normalise(label);
      if (key.length < 3 || label.contains('••') || label == t.category) {
        continue;
      }
      groups.putIfAbsent(key, () => []).add(t);
    }

    final found = <RecurringCharge>[];
    for (final group in groups.values) {
      if (group.length < 2) continue;
      final gaps = [
        for (var i = 1; i < group.length; i++)
          dayOf(
            group[i].timestamp,
          ).difference(dayOf(group[i - 1].timestamp)).inDays,
      ];
      final recentGaps = gaps.length > 5 ? gaps.sublist(gaps.length - 5) : gaps;

      for (final cadence in Cadence.values) {
        if (group.length < cadence.minimumSeen) continue;
        if (recentGaps.any(
          (g) => (g - cadence.days).abs() > cadence.tolerance,
        )) {
          continue;
        }
        final recent = group
            .sublist(math.max(0, group.length - 6))
            .map((t) => t.amount)
            .toList();
        final middle = _median(recent);
        // The same shop on a regular day is a habit; a similar bill is a charge.
        if (recent.any((a) => (a - middle).abs() > middle * 0.4)) break;

        final last = group.last;
        final next = _advance(last.timestamp, cadence);
        // Well past due means it was cancelled, not that it is late.
        if (dayOf(now).difference(dayOf(next)).inDays > cadence.tolerance + 3) {
          break;
        }
        found.add(
          RecurringCharge(
            label: last.displayLabel,
            category: last.category,
            cadence: cadence,
            amount: last.amount,
            previousAmount: group[group.length - 2].amount,
            lastDate: last.timestamp,
            nextDate: next,
            timesSeen: group.length,
          ),
        );
        break;
      }
    }
    return found..sort((a, b) => a.nextDate.compareTo(b.nextDate));
  }

  /// Calendar months rather than thirty days, so rent due on the 1st stays on
  /// the 1st. A 31st falls back to the last day of a shorter month.
  static DateTime _advance(DateTime from, Cadence cadence) {
    if (cadence == Cadence.weekly) {
      return DateTime(from.year, from.month, from.day + 7);
    }
    final months = switch (cadence) {
      Cadence.monthly => 1,
      Cadence.quarterly => 3,
      _ => 12,
    };
    final lastDay = DateTime(from.year, from.month + months + 1, 0).day;
    return DateTime(
      from.year,
      from.month + months,
      math.min(from.day, lastDay),
    );
  }

  /// Spent so far, plus bills still due, plus the usual everyday pace for the
  /// days that remain. Large one-offs are capped so that one flight ticket does
  /// not get projected onto every remaining day.
  static double? _project(
    List<Transaction> expenses,
    List<RecurringCharge> recurring,
    List<RecurringCharge> upcoming,
    Map<DateTime, double> byDay,
    double monthSpent,
    DateTime now,
  ) {
    if (expenses.isEmpty) return null;
    final today = dayOf(now);
    final started = dayOf(expenses.first.timestamp);
    final window = math.min(30, today.difference(started).inDays);
    if (window < 5) return null;

    final scheduled = {
      for (final c in recurring) MerchantMemory.normalise(c.label),
    };
    final everyday = List<double>.filled(window, 0);
    for (final t in expenses) {
      final back = today.difference(dayOf(t.timestamp)).inDays;
      if (back < 1 || back > window) continue;
      if (scheduled.contains(MerchantMemory.normalise(t.displayLabel))) {
        continue;
      }
      everyday[back - 1] += t.amount;
    }
    final sorted = [...everyday]..sort();
    final cap = sorted[((window - 1) * 0.9).floor()];
    final perDay =
        everyday.fold(0.0, (sum, a) => sum + math.min(a, cap)) / window;

    final daysAfterToday = DateTime(now.year, now.month + 1, 0).day - now.day;
    return monthSpent +
        perDay * daysAfterToday +
        upcoming.fold(0.0, (sum, c) => sum + c.amount);
  }

  static List<SpendAlert> _findAlerts(
    List<Transaction> expenses,
    List<RecurringCharge> recurring,
    DateTime now,
  ) {
    final alerts = <SpendAlert>[];
    final recent = expenses
        .where((t) => now.difference(t.timestamp).inDays <= 14)
        .toList();
    final byParty = <String, List<Transaction>>{};
    for (final t in expenses) {
      byParty
          .putIfAbsent(MerchantMemory.normalise(t.displayLabel), () => [])
          .add(t);
    }

    for (final t in recent) {
      final key = MerchantMemory.normalise(t.displayLabel);
      if (key.length < 3 || t.displayLabel == t.category) continue;
      final earlier = byParty[key]!
          .where((o) => !identical(o, t) && !o.timestamp.isAfter(t.timestamp))
          .toList();

      final twin = earlier.where(
        (o) =>
            o.amount == t.amount &&
            t.timestamp.difference(o.timestamp).inMinutes <= 30,
      );
      // Two ₹20 teas are normal. Two identical ₹900 bills minutes apart are not.
      if (t.amount >= 200 && twin.isNotEmpty) {
        alerts.add(
          SpendAlert(
            id: 'double:${t.id}',
            kind: AlertKind.doubleCharge,
            label: t.displayLabel,
            amount: t.amount,
            usual: t.amount,
            date: t.timestamp,
          ),
        );
        continue;
      }

      if (earlier.length < 3) continue;
      final usual = _median(earlier.map((o) => o.amount).toList());
      if (t.amount >= 500 && t.amount >= usual * 2.5) {
        alerts.add(
          SpendAlert(
            id: 'unusual:${t.id}',
            kind: AlertKind.unusual,
            label: t.displayLabel,
            amount: t.amount,
            usual: usual,
            date: t.timestamp,
          ),
        );
      }
    }

    for (final charge in recurring) {
      if (charge.increase == null ||
          now.difference(charge.lastDate).inDays > 30) {
        continue;
      }
      alerts.add(
        SpendAlert(
          id:
              'rise:${MerchantMemory.normalise(charge.label)}:'
              '${charge.amount.round()}',
          kind: AlertKind.priceRise,
          label: charge.label,
          amount: charge.amount,
          usual: charge.previousAmount,
          date: charge.lastDate,
        ),
      );
    }
    return alerts..sort((a, b) => b.date.compareTo(a.date));
  }

  /// Spending by category over any set of entries, largest first.
  static List<CategorySpend> categoriesOf(Iterable<Transaction> entries) =>
      _categories(entries.where((t) => !t.isIncome).toList(), const [], 31);

  static List<CategorySpend> _categories(
    List<Transaction> month,
    List<Transaction> last,
    int dayOfMonth,
  ) {
    Map<String, double> total(Iterable<Transaction> list) {
      final sums = <String, double>{};
      for (final t in list) {
        sums[t.category] = (sums[t.category] ?? 0) + t.amount;
      }
      return sums;
    }

    final current = total(month);
    final before = total(last.where((t) => t.timestamp.day <= dayOfMonth));
    final all = current.values.fold(0.0, (a, b) => a + b);
    return [
      for (final e in current.entries)
        CategorySpend(e.key, e.value, e.value / all, before[e.key] ?? 0),
    ]..sort((a, b) => b.amount.compareTo(a.amount));
  }

  static List<MerchantSpend> _merchants(List<Transaction> month) {
    final groups = <String, List<Transaction>>{};
    for (final t in month) {
      if (t.displayLabel == t.category || t.displayLabel.contains('••')) {
        continue;
      }
      groups
          .putIfAbsent(MerchantMemory.normalise(t.displayLabel), () => [])
          .add(t);
    }
    return [
      for (final g in groups.values)
        MerchantSpend(g.last.displayLabel, g.last.category, _sum(g), g.length),
    ]..sort((a, b) => b.amount.compareTo(a.amount));
  }
}
