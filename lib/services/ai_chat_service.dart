import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/constants/app_constants.dart';
import '../core/utils/input_validator.dart';
import 'munshi.dart';

/// What the AI made of a message.
class AIChatResponse {
  const AIChatResponse({
    required this.action,
    required this.reply,
    this.lang = Bhasha.hinglish,
    this.data,
    this.items = const [],
    this.ask,
    this.failed = false,
  });

  /// NONE, ADD_TRANSACTION, ADD_TASK or ASK_LEDGER.
  final String action;
  final String reply;
  final Bhasha lang;

  /// The task, for ADD_TASK.
  final Map<String, dynamic>? data;

  /// The payments, for ADD_TRANSACTION.
  final List<Map<String, dynamic>> items;

  /// The question, for ASK_LEDGER.
  final Map<String, dynamic>? ask;

  /// The AI was not reached, and [reply] says why.
  final bool failed;

  /// The model likes to decorate its replies; the app does not.
  static final _pictures = RegExp(
    r'\s*[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}]',
    unicode: true,
  );

  factory AIChatResponse.fromJson(Map<String, dynamic> json, Bhasha asked) {
    Map<String, dynamic>? object(Object? v) =>
        v is Map<String, dynamic> ? v : null;
    // A server from before version 2 has one payment, in data, and one question.
    final isOld = json['action'] == 'GET_BALANCE';
    final action = isOld ? 'ASK_LEDGER' : json['action'];
    final reply = json['reply'];
    final data = object(json['data']);
    final items = json['items'] ?? [data];
    return AIChatResponse(
      action: action is String ? action : 'NONE',
      reply: reply is String ? reply.replaceAll(_pictures, '').trim() : '',
      lang: Bhasha.named(json['lang']) ?? asked,
      data: data,
      items: [
        if (items is List)
          for (final item in items)
            if (object(item) case final Map<String, dynamic> found) found,
      ],
      ask: isOld ? const {'metric': 'compare'} : object(json['ask']),
    );
  }
}

/// AI chat client.
///
/// Holds no provider credentials. Model selection, provider fallback and both
/// API keys live in the HLedger AI Worker: a key compiled into the APK is
/// readable by anyone who decompiles it, and cannot be rotated out of an app
/// that is already installed. See `backend/hledger-ai-worker/`.
class AiChatService {
  static const Duration _timeout = Duration(seconds: 40);

  /// Sends a message and returns what to do about it.
  ///
  /// [history] holds the earlier turns, without [userMessage].
  ///
  /// Never throws: chat failure is a reply the user can read, not an exception
  /// for the widget tree to handle.
  Future<AIChatResponse> sendMessage(
    List<Map<String, dynamic>> history,
    String userMessage,
  ) async {
    final lang = Bhasha.of(userMessage);
    if (!AppConstants.hasAiProxy) {
      debugPrint('AI_PROXY_URL not set for this build');
      return _failure('unavailable', lang);
    }

    final token = await _idToken();
    if (token == null) return _failure('signed_out', lang);

    // The device's own local time. The Worker runs in UTC at an arbitrary edge
    // location, so it cannot resolve "kal" or "shaam" on its own.
    final now = DateTime.now().toIso8601String().substring(0, 16);

    try {
      final response = await http
          .post(
            Uri.parse('${AppConstants.aiProxyUrl}/chat'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'v': 2,
              'message': InputValidator.sanitizeForAI(userMessage),
              // The Worker keeps eight turns; sending more only costs data.
              'history': history.length > 8
                  ? history.sublist(history.length - 8)
                  : history,
              'now': now,
            }),
          )
          .timeout(_timeout);

      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is! Map<String, dynamic>) return _failure('server', lang);
      if (response.statusCode != 200) {
        debugPrint('AI proxy ${response.statusCode} ${body['error']}');
        return _failure(
          response.statusCode == 401 ? 'signed_out' : '${body['error']}',
          lang,
        );
      }
      debugPrint('AI reply via ${body['provider']}/${body['model']}');
      final parsed = AIChatResponse.fromJson(body, lang);
      return parsed.reply.isEmpty ? _failure('server', lang) : parsed;
    } on TimeoutException {
      return _failure('timeout', lang);
    } on SocketException {
      return _failure('offline', lang);
    } on http.ClientException catch (e) {
      debugPrint('AI proxy network error: $e');
      return _failure('offline', lang);
    } catch (e) {
      debugPrint('AI proxy error: $e');
      return _failure('server', lang);
    }
  }

  /// A fresh Firebase ID token, which is what the Worker authenticates against.
  Future<String?> _idToken() async {
    try {
      return await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (e) {
      debugPrint('Could not get ID token: $e');
      return null;
    }
  }

  static AIChatResponse _failure(String code, Bhasha lang) => AIChatResponse(
    action: 'NONE',
    lang: lang,
    failed: true,
    reply: switch (code) {
      'offline' => lang.pick(
        'No internet right now. Something simple like "200 chai" I can still '
            'write down.',
        'Internet nahi mil raha. "200 chai" jaisi seedhi entry main phir bhi '
            'likh sakta hoon.',
        'इंटरनेट नहीं मिल रहा। "200 चाय" जैसी सीधी एंट्री मैं फिर भी लिख सकता हूँ।',
      ),
      'signed_out' => lang.pick(
        'Please sign in again and we will carry on.',
        'Ek baar phir se sign in kar lo, phir baat karte hain.',
        'एक बार फिर से साइन इन कर लीजिए, फिर बात करते हैं।',
      ),
      'slow_down' => lang.pick(
        'Give me a minute to catch up, then ask again.',
        'Ek minute do mujhe, phir poochho.',
        'एक मिनट दीजिए, फिर पूछिए।',
      ),
      'daily_limit' => lang.pick(
        'That is all the chat I have for today. I can still write down entries '
            'like "200 chai".',
        'Aaj ki baat-cheet ki limit ho gayi. "200 chai" jaisi entry main ab '
            'bhi likh dunga.',
        'आज की बातचीत की सीमा हो गई। "200 चाय" जैसी एंट्री मैं अब भी लिख दूँगा।',
      ),
      'unavailable' => lang.pick(
        'Chat is not set up in this version of the app.',
        'App ke is version mein chat set up nahi hai.',
        'ऐप के इस संस्करण में चैट चालू नहीं है।',
      ),
      _ => lang.pick(
        'I could not think that through just now. Try once more in a moment.',
        'Abhi jawab nahi ban paya. Thodi der mein ek baar aur poochho.',
        'अभी जवाब नहीं बन पाया। थोड़ी देर में एक बार और पूछिए।',
      ),
    },
  );
}
