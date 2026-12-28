import 'package:flutter/material.dart';

/// The colour the user picks for their ledger.
enum Rang {
  mor(
    'Mor',
    'Peacock',
    Color(0xFF006A5E),
    Color(0xFF4FD1B8),
    Color(0xFF0C7567),
  ),
  neel(
    'Neel',
    'Ink blue',
    Color(0xFF1F4FD8),
    Color(0xFF8FB1FF),
    Color(0xFF2C56C9),
  ),
  neem('Neem', 'Leaf', Color(0xFF2F6B1F), Color(0xFF9BD67F), Color(0xFF3A7428)),
  jamun(
    'Jamun',
    'Berry',
    Color(0xFF7A2459),
    Color(0xFFF09AC8),
    Color(0xFF8A2F67),
  );

  const Rang(this.label, this.meaning, this.deep, this.bright, this.night);

  final String label;
  final String meaning;

  /// Accent and filled areas on light.
  final Color deep;

  /// Accent on dark, where [deep] would not reach 4.5:1.
  final Color bright;

  /// Filled areas on dark, still readable under white.
  final Color night;
}

/// Every colour the app paints, for one brightness and one [Rang].
///
/// Text pairs were checked for 4.5:1 on both surfaces; change one and check
/// again.
@immutable
class Palette {
  const Palette._({
    required this.rang,
    required this.isDark,
    required this.background,
    required this.surface,
    required this.surface2,
    required this.border,
    required this.ink,
    required this.quiet,
    required this.accent,
    required this.onAccent,
    required this.field,
    required this.drained,
    required this.green,
    required this.red,
    required this.faint,
  });

  factory Palette.of(Rang rang, Brightness brightness) {
    if (brightness == Brightness.light) {
      return Palette._(
        rang: rang,
        isDark: false,
        background: const Color(0xFFF2F5F4),
        surface: const Color(0xFFFFFFFF),
        surface2: const Color(0xFFE6ECEA),
        border: const Color(0xFFD8E0DD),
        ink: const Color(0xFF0E1B19),
        quiet: const Color(0xFF566561),
        accent: rang.deep,
        onAccent: const Color(0xFFFFFFFF),
        field: rang.deep,
        drained: Color.lerp(const Color(0xFFFFFFFF), rang.deep, 0.13)!,
        green: const Color(0xFF1B7A43),
        red: const Color(0xFFC4292F),
        faint: Color.lerp(const Color(0xFFFFFFFF), rang.deep, 0.72)!,
      );
    }
    return Palette._(
      rang: rang,
      isDark: true,
      background: const Color(0xFF0D1211),
      surface: const Color(0xFF161D1B),
      surface2: const Color(0xFF212A28),
      border: const Color(0xFF2A3533),
      ink: const Color(0xFFEDF3F1),
      quiet: const Color(0xFF97A6A2),
      accent: rang.bright,
      onAccent: Color.lerp(const Color(0xFF000000), rang.deep, 0.22)!,
      field: rang.night,
      drained: Color.lerp(const Color(0xFF161D1B), rang.night, 0.24)!,
      green: const Color(0xFF6FD39A),
      red: const Color(0xFFFF8A80),
      faint: Color.lerp(const Color(0xFF161D1B), rang.bright, 0.62)!,
    );
  }

  final Rang rang;
  final bool isDark;
  final Color background;
  final Color surface;
  final Color surface2;
  final Color border;
  final Color ink;
  final Color quiet;
  final Color accent;
  final Color onAccent;

  /// Large filled areas; always carries white.
  final Color field;

  /// The same area once it is empty; always carries [ink].
  final Color drained;
  final Color green;
  final Color red;

  /// Data that matters less than the rest but must still be seen.
  final Color faint;

  @override
  bool operator ==(Object other) =>
      other is Palette && other.rang == rang && other.isDark == isDark;

  @override
  int get hashCode => Object.hash(rang, isDark);
}
