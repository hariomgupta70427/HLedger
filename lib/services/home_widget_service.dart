import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';

import '../core/format/money.dart';
import '../core/theme/palette.dart';
import '../models/task.dart';
import 'appearance.dart';
import 'insights_engine.dart';

/// Pushes current figures to the Android home screen widgets.
class HomeWidgetService {
  HomeWidgetService._();

  /// The figure the user chose, or the nearest one there is without a budget.
  static ({String caption, double amount, double? level}) widgetLead(
    LedgerInsights i,
    WidgetFigure figure,
  ) {
    final safe = i.safeToSpend;
    final budget = i.budget;
    final spent = (caption: 'Spent today', amount: i.spentToday, level: null);
    switch (figure) {
      case WidgetFigure.spent:
        return spent;
      case WidgetFigure.month:
        if (budget == null || budget <= 0) return spent;
        final left = budget - i.monthSpent;
        return (
          caption: left < 0 ? 'Over budget by' : 'Left this month',
          amount: left.abs(),
          level: (left / budget).clamp(0.0, 1.0),
        );
      case WidgetFigure.today:
        if (safe == null) return spent;
        final allowance = i.allowanceToday ?? 0;
        return (
          caption: safe < 0 ? 'Over for today' : 'Left for today',
          amount: safe.abs(),
          level: allowance <= 0 ? 0 : (safe / allowance).clamp(0.0, 1.0),
        );
    }
  }

  static Map<String, Color> widgetColors(Appearance look) {
    if (look.widgetLook == WidgetLook.app) {
      final deep = look.rang.deep;
      const white = Color(0xFFFFFFFF);
      return {
        'canvas': deep,
        'raised': Color.lerp(deep, white, 0.18)!,
        'ink': white,
        'quiet': Color.lerp(deep, white, 0.86)!,
        'accent': white,
        'on_accent': deep,
      };
    }
    final c = Palette.of(
      look.rang,
      look.widgetLook == WidgetLook.dark ? Brightness.dark : Brightness.light,
    );
    return {
      'canvas': c.isDark ? c.background : c.surface,
      'raised': c.surface2,
      'ink': c.ink,
      'quiet': c.quiet,
      'accent': c.accent,
      'on_accent': c.onAccent,
    };
  }

  static Future<void> updateAll({
    required LedgerInsights insights,
    required List<Task> tasks,
  }) async {
    try {
      final open = tasks.where((t) => !t.completed).toList();

      final look = Appearance.instance;
      final colors = widgetColors(look);
      String money(double v) =>
          look.widgetHidesAmounts ? '••••' : Money.rupees(v);
      final lead = widgetLead(insights, look.widgetFigure);

      final values = <String, String>{
        // Lets the widget tell yesterday's figures from today's.
        'as_of': DateFormat('yyyy-MM-dd', 'en_US').format(insights.now),
        'lead_caption': lead.caption,
        'lead_figure': money(lead.amount),
        'lead_level': lead.level?.toStringAsFixed(3) ?? '',
        'month_spend': money(insights.monthSpent),
        'month_income': money(insights.monthReceived),
        for (final MapEntry(:key, :value) in colors.entries)
          'w_$key': '#${value.toARGB32().toRadixString(16).padLeft(8, '0')}',
        'pending_tasks': '${open.length}',
        for (var i = 0; i < 5; i++) ...{
          'task_${i + 1}': i < open.length ? open[i].title : '',
          'task_pri_${i + 1}': i < open.length ? open[i].priority : 'low',
        },
      };
      for (final entry in values.entries) {
        await HomeWidget.saveWidgetData(entry.key, entry.value);
      }
      for (final receiver in const [
        'ExpenseWidgetReceiver',
        'TasksWidgetReceiver',
        'QuickNoteWidgetReceiver',
      ]) {
        await HomeWidget.updateWidget(
          qualifiedAndroidName: 'com.hariverse.hledger.widget.$receiver',
        );
      }
    } catch (e) {
      debugPrint('Home widgets not updated: $e');
    }
  }
}
