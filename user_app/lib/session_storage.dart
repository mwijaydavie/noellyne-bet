import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Local storage rules for Noellyne Bet.
///
/// 1. Every private cache key is namespaced by the signed-in user id
///    (`u_<id>:<key>`), or `anon:` when nobody is signed in. Two accounts on the
///    same device can never read each other's data.
/// 2. On sign-out (or an account switch) [wipe] removes every scoped key plus
///    the legacy unscoped keys, so the next account starts clean.
///
/// Nothing here ever stores a password, a service-role key or an AI prompt.
class SessionStorage {
  SessionStorage._();

  static const String _scopePrefix = 'noellyne_scope';
  static const String _lastUserKey = 'noellyne_last_user_v1';

  /// Legacy keys written by older builds without a user namespace.
  static const List<String> legacyKeys = <String>[
    'nca_channel_favorites_v1',
    'nca_channel_recent_v1',
    'nca_channel_catalog_v1',
    'nca_channel_catalog_cache_v1',
    'nca_matches_cache_v1',
  ];

  static StreamSubscription<AuthState>? _watch;

  /// Current identity, or `anon`. Never trusts a caller-supplied id.
  static String get scope {
    try {
      final id = Supabase.instance.client.auth.currentSession?.user.id;
      if (id != null && id.isNotEmpty) return 'u_$id';
    } catch (_) {}
    return 'anon';
  }

  static String key(String base) => '${scope}:$base';

  /// Starts the sign-out watcher once per process.
  static void watchAuth() {
    if (_watch != null) return;
    try {
      _watch = Supabase.instance.client.auth.onAuthStateChange.listen((state) async {
        final userId = state.event == AuthChangeEvent.signedOut
            ? null
            : Supabase.instance.client.auth.currentSession?.user.id;
        final prefs = await SharedPreferences.getInstance();
        final previous = prefs.getString(_lastUserKey);
        if (userId != null && userId == previous) return;
        await prefs.setString(_lastUserKey, userId ?? '');
        await wipe();
      });
    } catch (_) {
      // No backend configured: nothing is persisted privately either.
    }
  }

  /// Removes every scoped key, the legacy keys and the last-user marker.
  static Future<void> wipe() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().toList();
      for (final k in keys) {
        if (k.startsWith('$_scopePrefix:') ||
            k.startsWith('u_') ||
            k.startsWith('anon:') ||
            legacyKeys.contains(k)) {
          await prefs.remove(k);
        }
      }
      await prefs.remove(_lastUserKey);
      debugPrint('SessionStorage: local cache wiped');
    } catch (error) {
      debugPrint('SessionStorage wipe failed: $error');
    }
  }
}
