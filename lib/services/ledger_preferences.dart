import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Per-account settings: the monthly budget, limits per category, days checked
/// in, and warnings the user has waved away. Kept on the device, with a copy in
/// the account so that a new phone starts where the old one stopped.
@immutable
class LedgerPreferences {
  const LedgerPreferences({
    this.monthlyBudget,
    this.categoryLimits = const {},
    this.checkIns = const {},
    this.dismissed = const {},
    this.eveningReminder = false,
    this.changedAt = 0,
  });

  final double? monthlyBudget;
  final Map<String, double> categoryLimits;

  /// Days as `yyyy-mm-dd`.
  final Set<String> checkIns;
  final Set<String> dismissed;
  final bool eveningReminder;

  /// When a setting was last chosen, in epoch milliseconds. Checking in does
  /// not count, or an idle phone could undo a budget set on another.
  final int changedAt;

  static String _key(String userId) => 'hledger_ledger_prefs_$userId';

  static String dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  bool checkedIn(DateTime day) => checkIns.contains(dayKey(day));

  /// Consecutive days up to today. Today not being done yet does not break it.
  int streak(DateTime now) {
    var day = DateTime(now.year, now.month, now.day);
    if (!checkedIn(day)) day = DateTime(day.year, day.month, day.day - 1);
    var count = 0;
    while (checkedIn(day)) {
      count++;
      day = DateTime(day.year, day.month, day.day - 1);
    }
    return count;
  }

  LedgerPreferences copyWith({
    double? monthlyBudget,
    bool clearBudget = false,
    Map<String, double>? categoryLimits,
    Set<String>? checkIns,
    Set<String>? dismissed,
    bool? eveningReminder,
    int? changedAt,
  }) => LedgerPreferences(
    monthlyBudget: clearBudget ? null : monthlyBudget ?? this.monthlyBudget,
    categoryLimits: categoryLimits ?? this.categoryLimits,
    checkIns: checkIns ?? this.checkIns,
    dismissed: dismissed ?? this.dismissed,
    eveningReminder: eveningReminder ?? this.eveningReminder,
    changedAt: changedAt ?? this.changedAt,
  );

  /// This phone's copy and the account's, as one. The settings chosen last win;
  /// days checked in and warnings dismissed on either count on both.
  LedgerPreferences mergedWith(LedgerPreferences other) {
    final latest = other.changedAt > changedAt ? other : this;
    return latest.copyWith(
      checkIns: {...checkIns, ...other.checkIns},
      dismissed: {...dismissed, ...other.dismissed},
    );
  }

  factory LedgerPreferences.fromJson(Map<String, dynamic> map) =>
      LedgerPreferences(
        monthlyBudget: (map['budget'] as num?)?.toDouble(),
        categoryLimits: {
          for (final e in (map['limits'] as Map? ?? const {}).entries)
            e.key as String: (e.value as num).toDouble(),
        },
        checkIns: {...List<String>.from(map['checkIns'] as List? ?? const [])},
        dismissed: {
          ...List<String>.from(map['dismissed'] as List? ?? const []),
        },
        eveningReminder: map['evening'] as bool? ?? false,
        changedAt: (map['changedAt'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() {
    final days = checkIns.toList()..sort();
    final waved = dismissed.toList();
    return {
      'budget': monthlyBudget,
      'limits': categoryLimits,
      'checkIns': days.length > 400 ? days.sublist(days.length - 400) : days,
      'dismissed': waved.length > 200
          ? waved.sublist(waved.length - 200)
          : waved,
      'evening': eveningReminder,
      'changedAt': changedAt,
    };
  }

  static Future<LedgerPreferences> load(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(userId));
      if (raw == null) return const LedgerPreferences();
      return LedgerPreferences.fromJson(
        json.decode(raw) as Map<String, dynamic>,
      );
    } catch (e) {
      debugPrint('Ledger preferences unreadable: $e');
      return const LedgerPreferences();
    }
  }

  Future<void> save(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(userId), json.encode(toJson()));
  }

  static Future<void> clear(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(userId));
  }
}
