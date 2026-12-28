import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/transaction.dart';

/// What the user has taught the app about each counterparty.
///
/// Correcting "RAMESH STORES" to Food once should be enough. Corrections are
/// kept on the device and applied to every later detection from that party.
class MerchantMemory {
  MerchantMemory._();

  static const _legacyKey = 'hledger_merchant_memory';
  static String _storageKey = _legacyKey;
  static const _capacity = 400;

  static Map<String, String> _categories = {};

  /// The insights compare every label with every other, and this is the costly
  /// part of that on a ledger of thousands.
  static final _normalised = <String, String>{};

  /// Strips what varies between two alerts about the same party: case,
  /// punctuation, company suffixes, and the trailing digits of a store code.
  static String normalise(String label) {
    if (_normalised.length > 5000) _normalised.clear();
    return _normalised[label] ??= _normalise(label);
  }

  static String _normalise(String label) => label
      .toLowerCase()
      .split('@')
      .first
      .replaceAll(RegExp(r'[^a-z0-9 ]+'), ' ')
      .replaceAll(
        RegExp(
          r'\b(?:pvt|private|ltd|limited|llp|inc|india|technologies|'
          r'services|payments?|online|com|www)\b',
        ),
        ' ',
      )
      .replaceAll(RegExp(r'\d{3,}'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Each account teaches its own memory. The first to load after an update
  /// takes over the one that used to be shared.
  static Future<void> load(String userId) async {
    _storageKey = '${_legacyKey}_$userId';
    _categories = {};
    try {
      final prefs = await SharedPreferences.getInstance();
      final shared = prefs.getString(_legacyKey);
      if (shared != null) {
        if (!prefs.containsKey(_storageKey)) {
          await prefs.setString(_storageKey, shared);
        }
        await prefs.remove(_legacyKey);
      }
      final raw = prefs.getString(_storageKey);
      if (raw == null) return;
      _categories = Map<String, String>.from(json.decode(raw) as Map);
    } catch (e) {
      debugPrint('Merchant memory unreadable: $e');
    }
  }

  static String? categoryFor(String label) {
    final key = normalise(label);
    return key.length < 2 ? null : _categories[key];
  }

  static Future<void> learn(Transaction confirmed) async {
    final key = normalise(confirmed.displayLabel);
    if (key.length < 2 || confirmed.displayLabel.contains('••')) return;
    if (_categories[key] == confirmed.category) return;

    _categories
      ..remove(key)
      ..[key] = confirmed.category;
    while (_categories.length > _capacity) {
      _categories.remove(_categories.keys.first);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, json.encode(_categories));
    } catch (e) {
      debugPrint('Merchant memory not saved: $e');
    }
  }

  /// Forgets what is loaded, without touching what is stored.
  static void unload() => _categories = {};

  static Future<void> clear(String userId) async {
    _categories = {};
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('${_legacyKey}_$userId');
  }
}
