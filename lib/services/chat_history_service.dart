import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ChatMessage {
  final String text;
  final bool isUser;
  final DateTime timestamp;

  /// Holds figures from the ledger, so it is never sent to the AI as context.
  final bool isPrivate;

  /// An amount to show large above [text].
  final String? figure;

  ChatMessage({
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.isPrivate = false,
    this.figure,
  });

  Map<String, dynamic> toJson() {
    return {
      'text': text,
      'isUser': isUser,
      'timestamp': timestamp.toIso8601String(),
      'private': isPrivate,
      if (figure != null) 'figure': figure,
    };
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      text: json['text'],
      isUser: json['isUser'],
      timestamp: DateTime.parse(json['timestamp']),
      // Versions before the flag wrote balances as ordinary replies.
      isPrivate: json['private'] as bool? ?? !(json['isUser'] as bool),
      figure: json['figure'] as String?,
    );
  }
}

/// Chat transcripts, kept on this device only, one per account: two people who
/// share a phone must not read each other's.
class ChatHistoryService {
  static const String _prefix = 'chat_history';
  static const int _maxMessages = 100;

  static String _keyFor(String userId) => '${_prefix}_$userId';

  static Future<List<ChatMessage>> loadChatHistory(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Older versions kept one transcript for the phone, cleared at sign-out,
      // so it belongs to whoever is signed in now.
      final old = prefs.getString(_prefix);
      if (old != null) {
        if (!prefs.containsKey(_keyFor(userId))) {
          await prefs.setString(_keyFor(userId), old);
        }
        await prefs.remove(_prefix);
      }
      final stored = prefs.getString(_keyFor(userId));
      if (stored == null || stored.isEmpty) return [];
      return [
        for (final item in json.decode(stored) as List)
          ChatMessage.fromJson(item as Map<String, dynamic>),
      ];
    } catch (e) {
      debugPrint('Chat history unreadable: $e');
      return [];
    }
  }

  static Future<void> saveChatHistory(
    String userId,
    List<ChatMessage> messages,
  ) async {
    final start = messages.length > _maxMessages
        ? messages.length - _maxMessages
        : 0;
    final encoded = json.encode([
      for (final m in messages.sublist(start)) m.toJson(),
    ]);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyFor(userId), encoded);
    } catch (e) {
      debugPrint('Chat history not saved: $e');
    }
  }

  /// Clears [userId]'s transcript, or every one on the phone.
  static Future<void> clearChatHistory([String? userId]) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = userId == null
          ? prefs.getKeys().where((k) => k.startsWith(_prefix)).toList()
          : [_keyFor(userId)];
      for (final key in keys) {
        await prefs.remove(key);
      }
    } catch (e) {
      debugPrint('Chat history not cleared: $e');
    }
  }
}
