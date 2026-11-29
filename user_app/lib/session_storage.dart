import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'channel_library.dart';
import 'services/noellyne_ai_service.dart';
import 'services/noellyne_auth_service.dart';

/// Local storage isolation for Noellyne Bet Viewer.
///
/// 1. Every private cache key is namespaced by the authenticated
///    [NoellyneAuthService] user id (`u_<id>:<key>`), or `anon:` when signed
///    out. Two accounts on the same device can never read each other's chats,
///    pinned teams, or channel history.
/// 2. On sign-out or account switch, [wipe] removes every scoped key, legacy
///    unscoped key, and in-memory private cache so the next account starts clean.
///
/// Nothing here ever stores a password, a service-role key or an AI prompt.
class SessionStorage {
  SessionStorage._();

  static const String _scopePrefix = 'noellyne_scope';
  static const String _lastUserKey = 'noellyne_last_user_v1';

  /// Legacy unscoped keys written by older builds without a user namespace.
  static const List<String> legacyKeys = <String>[
    'nca_channel_favorites_v1',
    'nca_channel_recent_v1',
    'nca_channel_catalog_v1',
    'nca_channel_catalog_cache_v1',
    'nca_matches_cache_v1',
    'noellyne_ai_chat_history_v1',
    'noellyne.profile.name',
    'noellyne.profile.pinned',
  ];

  static bool _watching = false;
  static String? _activeUserId;

  /// Current identity from [NoellyneAuthService], or `anon`. Never trusts a
  /// caller-supplied id.
  static String get scope {
    final id = NoellyneAuthService.instance.user.value?.id.trim();
    if (id != null && id.isNotEmpty) return 'u_$id';
    return 'anon';
  }

  static String key(String base) => '$scope:$base';

  /// Starts the auth-transition watcher once per process on the real
  /// [NoellyneAuthService.instance.user] notifier (not the anonymous stream DB).
  static void watchAuth() {
    if (_watching) return;
    _watching = true;
    _activeUserId = NoellyneAuthService.instance.user.value?.id.trim();
    NoellyneAuthService.instance.user.addListener(_onAuthChanged);
  }

  static void _onAuthChanged() {
    final nextId = NoellyneAuthService.instance.user.value?.id.trim();
    final normalized = (nextId == null || nextId.isEmpty) ? null : nextId;
    if (normalized == _activeUserId) return;
    _activeUserId = normalized;
    unawaited(ensureScopedFor(normalized));
  }

  /// Synchronizes local storage to [userId] (or `null` when signed out).
  /// Safe to await before writing freshly signed-in account preferences so a
  /// concurrent transition wipe can never race and delete newly written keys.
  static Future<void> ensureScopedFor(String? userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final previous = (prefs.getString(_lastUserKey) ?? '').trim();
      final nextMarker = (userId ?? '').trim();
      _activeUserId = nextMarker.isEmpty ? null : nextMarker;

      // Cold-start restore or refresh of the SAME signed-in account: preserve own data.
      if (nextMarker.isNotEmpty && nextMarker == previous) {
        ChannelLibrary.instance.resetInMemory();
        return;
      }

      // Sign-out or switching to a different account: wipe all prior private data.
      await wipe();
      if (nextMarker.isNotEmpty) {
        await prefs.setString(_lastUserKey, nextMarker);
      }
    } catch (error) {
      debugPrint('SessionStorage transition failed: $error');
    }
  }

  /// Removes every scoped key, legacy key, in-memory channel cache, AI quota
  /// state, and the last-user marker.
  static Future<void> wipe() async {
    ChannelLibrary.instance.resetInMemory();
    NoellyneAiService.resetSession();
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
