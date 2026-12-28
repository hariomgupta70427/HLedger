import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/feel/feel.dart';
import '../core/theme/palette.dart';

/// Parts of Home the user can reorder or hide. Payments waiting for a yes or no
/// are not among them: hiding those would hide work left undone.
enum HomePart {
  brief('Daily brief'),
  alerts('Worth a look'),
  upcoming('Bills coming up'),
  tasks('Next tasks'),
  pace('Everyday pace'),
  latest('Latest entries');

  const HomePart(this.label);
  final String label;
}

/// The figure the home screen widget leads with.
enum WidgetFigure {
  today('Left today'),
  month('Left this month'),
  spent('Spent today');

  const WidgetFigure(this.label);
  final String label;
}

enum WidgetLook {
  app('Your colour'),
  light('Light'),
  dark('Dark');

  const WidgetLook(this.label);
  final String label;
}

/// How the app looks and feels on this phone. Not synced: a tablet at home and
/// a phone outdoors may well want different things.
class Appearance extends ChangeNotifier {
  Appearance._();

  static final instance = Appearance._();
  static const _key = 'hledger_appearance';

  ThemeMode mode = ThemeMode.system;
  Rang rang = Rang.mor;
  bool haptics = true;
  List<HomePart> order = HomePart.values;
  Set<HomePart> hidden = {};
  WidgetFigure widgetFigure = WidgetFigure.today;
  WidgetLook widgetLook = WidgetLook.app;
  bool widgetHidesAmounts = false;

  /// Whether the "slide to try a spend" hint has done its job.
  bool triedTank = false;

  List<HomePart> get shown => [
    for (final part in order)
      if (!hidden.contains(part)) part,
  ];

  Brightness brightnessFor(Brightness system) => switch (mode) {
    ThemeMode.light => Brightness.light,
    ThemeMode.dark => Brightness.dark,
    ThemeMode.system => system,
  };

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null) read(json.decode(raw) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Appearance unreadable, using defaults: $e');
    }
    Feel.enabled = haptics;
  }

  @visibleForTesting
  void read(Map<String, dynamic> map) {
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.asNameMap()[name] ?? fallback;
    List<HomePart> parts(Object? names) => [
      for (final name in names as List? ?? const [])
        if (HomePart.values.asNameMap()[name] case final part?) part,
    ];

    mode = pick(ThemeMode.values, map['mode'], ThemeMode.system);
    rang = pick(Rang.values, map['rang'], Rang.mor);
    haptics = map['haptics'] as bool? ?? true;
    final saved = parts(map['order']).toSet();
    // A part added in a later version goes last instead of missing.
    order = [...saved, ...HomePart.values.where((p) => !saved.contains(p))];
    hidden = parts(map['hidden']).toSet();
    widgetFigure = pick(
      WidgetFigure.values,
      map['widgetFigure'],
      WidgetFigure.today,
    );
    widgetLook = pick(WidgetLook.values, map['widgetLook'], WidgetLook.app);
    widgetHidesAmounts = map['widgetHidesAmounts'] as bool? ?? false;
    triedTank = map['triedTank'] as bool? ?? false;
  }

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'rang': rang.name,
    'haptics': haptics,
    'order': [for (final p in order) p.name],
    'hidden': [for (final p in hidden) p.name],
    'widgetFigure': widgetFigure.name,
    'widgetLook': widgetLook.name,
    'widgetHidesAmounts': widgetHidesAmounts,
    'triedTank': triedTank,
  };

  Future<void> change(VoidCallback edit) async {
    edit();
    Feel.enabled = haptics;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, json.encode(toJson()));
  }
}
