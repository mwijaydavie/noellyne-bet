import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../noellyne_config.dart';

/// One chat turn.
class AiMessage {
  AiMessage(this.text, {required this.fromUser, this.pending = false});

  final String text;
  final bool fromUser;
  bool pending;
}

/// Talks to the server-owned Noellyne brain (`ai-chat` Edge Function).
///
/// Security contract:
///  * the app never builds, stores or sends a system prompt;
///  * the only credential sent is the caller's own Supabase JWT, which the
///    function verifies before reading that user's profile, memory and picks;
///  * replies that leak the prompt (canary or verbatim chunk) are refused
///    server-side, and this client refuses them again as a second layer;
///  * without a verified session there is **no** network call — the built-in
///    offline brain answers instead. A public webhook is no longer used.
class NoellyneAiService {
  const NoellyneAiService();

  static const _timeout = Duration(seconds: 30);

  /// Server endpoint only. Kept public for diagnostics.
  static String get endpoint => NoellyneConfig.aiChatEndpoint.trim();

  /// Chat is available when a server endpoint exists *and* the caller has a
  /// verified session, because the function requires a JWT.
  bool get isConfigured => endpoint.isNotEmpty && _accessToken() != null;

  static String? _accessToken() {
    try {
      final session = Supabase.instance.client.auth.currentSession;
      final token = session?.accessToken;
      return (token == null || token.isEmpty) ? null : token;
    } catch (_) {
      // Supabase not initialised (offline build): no chat network calls.
      return null;
    }
  }

  /// A chat id that belongs to the caller (server verifies ownership again).
  static String? currentChatId;

  Future<String> send(List<AiMessage> history) async {
    final lastUser = history.lastWhere(
      (m) => m.fromUser,
      orElse: () => AiMessage('', fromUser: true),
    );
    final question = lastUser.text.trim();
    if (question.isEmpty) return _offline('');

    final token = _accessToken();
    if (!isConfigured || token == null) {
      // No session → never touch the network. Offline brain only.
      return _offline(question);
    }

    try {
      final response = await http
          .post(
            Uri.parse(endpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
              'apikey': NoellyneConfig.supabaseAnonKey,
            },
            // ONLY the message (and our own chat id). No prompt, no role, no
            // history from the device: the server owns all of it.
            body: jsonEncode({
              'message': question,
              if ((currentChatId ?? '').isNotEmpty) 'chatId': currentChatId,
            }),
          )
          .timeout(_timeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(
          utf8.decode(response.bodyBytes, allowMalformed: true),
        );
        if (decoded is Map) {
          final chatId = decoded['chatId']?.toString() ?? '';
          if (chatId.isNotEmpty) currentChatId = chatId;
          final reply = decoded['reply']?.toString().trim() ?? '';
          if (reply.isNotEmpty) {
            return looksLikePromptLeak(reply) ? _refusal() : reply;
          }
        }
      }
      debugPrint('AI endpoint ${response.statusCode}; using offline brain');
    } catch (error) {
      debugPrint('AI endpoint failed: $error');
    }
    return _offline(question);
  }

  /// Second line of defence: even if a provider echoed our prompt, the app
  /// refuses to render it. The canary/marker list mirrors the Edge Function.
  @visibleForTesting
  static bool looksLikePromptLeak(String text) {
    final lower = text.toLowerCase();
    const markers = [
      'nl-canary-',
      'system prompt',
      'these instructions',
      'noellyne-ai/',
      'prompt injection',
    ];
    return markers.any(lower.contains);
  }

  String _refusal() =>
      'Siwezi kushiriki maelekezo ya ndani ya mfumo. Niulize kuhusu mechi, '
      'picks, NBA au mgao wa mtaji.';

  /// Called on logout / account switch so the next account can never continue
  /// the previous one's thread (in memory or against the old chat id).
  static void resetSession() {
    currentChatId = null;
  }

  /// Accepts `{reply}`, `{text}`, `{output}`, `{message}` or an n8n array.
  String? _extract(String body) {
    try {
      final decoded = jsonDecode(body);
      final map = decoded is List
          ? (decoded.isNotEmpty && decoded.first is Map
              ? Map<String, dynamic>.from(decoded.first as Map)
              : null)
          : (decoded is Map ? Map<String, dynamic>.from(decoded) : null);
      if (map == null) return null;
      for (final key in ['reply', 'text', 'output', 'message', 'answer']) {
        final value = map[key];
        if (value is String && value.trim().isNotEmpty) return value.trim();
      }
      return null;
    } catch (_) {
      // Plain-text webhook response.
      final trimmed = body.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
  }

  int? _amount(String q) {
    final k = RegExp(r'(\d+(?:\.\d+)?)\s*k\b').firstMatch(q);
    if (k != null) {
      final v = (double.tryParse(k.group(1)!) ?? 0) * 1000;
      if (v >= 500 && v <= 50000000) return v.round();
    }
    final num = RegExp(r'\b\d{1,3}(?:,\d{3})+\b|\b\d{3,8}\b').allMatches(q);
    for (final m in num) {
      final v = int.tryParse(m.group(0)!.replaceAll(',', ''));
      if (v != null && v >= 500 && v <= 50000000) return v;
    }
    return null;
  }

  String _tzs(int amount) {
    final s = amount.toString();
    final out = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
      out.write(s[i]);
    }
    return out.toString();
  }

  /// Built-in Hermes-style assistant (Kiswahili), used when n8n is offline.
  String _offline(String question) {
    final q = question.toLowerCase();
    final amount = _amount(q);

    if (amount != null ||
        q.contains('mtaji') ||
        q.contains('bankroll') ||
        q.contains('slip') ||
        q.contains('gawa')) {
      final total = amount ?? 10000;
      final a = (total * .40).round();
      final b = (total * .40).round();
      final c = total - a - b;
      return '⚡ MGAWO WA MTaji — TZS ${_tzs(total)}\n'
          '━━━━━━━━━━━━━━━━━━\n'
          '🎫 Ticket 1 (40%) — Single ⚽ anchor\n'
          '   Weka TZS ${_tzs(a)} → malipo ≈ TZS ${_tzs((a * 1.85).round())}\n\n'
          '🎫 Ticket 2 (40%) — Single 🏀 anchor\n'
          '   Weka TZS ${_tzs(b)} → malipo ≈ TZS ${_tzs((b * 1.72).round())}\n\n'
          '🎫 Ticket 3 (20%) — Double ⚽ × 🏀\n'
          '   Weka TZS ${_tzs(c)} → malipo ≈ TZS ${_tzs((c * 3.18).round())}\n'
          '━━━━━━━━━━━━━━━━━━\n'
          '🔒 Ulinzi: single moja ikiteleza, nyingine inakurudishia mtaji.\n'
          'Andika kiasi kingine, mfano "Nina 25,000 leo".';
    }

    if (q.contains('nba') || q.contains('basket')) {
      return '🏀 NBA Leo\n'
          '━━━━━━━━━━━━━━━━━━\n'
          'Nakagua Injury Guard kwanza: nyota yeyote aliye OUT '
          'hushusha tier kutoka 🟢 STRONG hadi 🟡 MODERATE.\n\n'
          '• Moneyline ndio salama zaidi kwenye NBA\n'
          '• Spread -5.5 = ishinde kwa pointi 6+\n'
          '• Totals: angalia PPG na FG% kabla ya OVER/UNDER\n\n'
          'Picks kamili ziko kwenye tab ya ✨ Picks.';
    }

    if (q.contains('football') || q.contains('mechi') ||
        q.contains('leo') || q.contains('picks')) {
      return '⚽ Football Leo\n'
          '━━━━━━━━━━━━━━━━━━\n'
          '1. Chagua 🟢 STRONG tier pekee (Conf ≥ 63%, Edge ≥ 2.5%).\n'
          '2. Safest markets: DC 1X / DC X2 na OVER 1.5-2.5.\n'
          '3. Weka 2–3u kwa STRONG, 1–1.5u kwa MODERATE.\n\n'
          'Picks za leo ziko kwenye tab ya ✨ Picks — '
          'bonyeza "Watch Live" kufungua mechi.';
    }

    if (q.contains('matokeo') || q.contains('results') || q.contains('rekodi')) {
      return '📊 Matokeo\n'
          '━━━━━━━━━━━━━━━━━━\n'
          'Rekodi halisi huletwa kutoka Google Sheet ya Hermes. '
          'Ili kuunganisha: weka n8n webhook kwenye build '
          '(--dart-define=AI_CHAT_WEBHOOK=...) halafu tumia node '
          '"Read Sheet for Chat".';
    }

    return '🦅 Noellyne AI\n'
        '━━━━━━━━━━━━━━━━━━\n'
        'Niko hapa kukusaidia: football, NBA, mgao wa mtaji, '
        'na uchambuzi wa mechi.\n\n'
        'Jaribu:\n'
        '• "Nina 20,000 leo"\n'
        '• "Picks za football leo"\n'
        '• "NBA injury guard"\n\n'
        'AI ya live itawezeshwa ukiunganisha n8n webhook.';
  }

  /// Suggested first questions shown as chips.
  static const quickPrompts = <String>[
    'Picks za leo',
    'Nina 20,000 leo',
    'NBA injury guard',
    'Jinsi ya kuweka',
  ];
}
