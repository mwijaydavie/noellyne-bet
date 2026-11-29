import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_web_source_cache.dart';
import 'tv_schedule_service.dart';

/// One place that guarantees "log out" really means "forget everything".
///
/// Earlier builds only rebound the private cache on web (`kIsWeb`), so on
/// Android/desktop an account switch kept the previous Admin's cached provider
/// rows and TV guide alive in memory. This guard runs on EVERY platform and
/// covers: private caches, shared guides, scoped preferences, the chat/AI
/// session, and the last-known admin identity.
class AdminSessionGuard {
  AdminSessionGuard._();

  static const String _lastUserKey = 'noellyne_admin_last_user_v1';
  static const List<String> _privateKeyPrefixes = <String>['admin_', 'nca_admin_'];
  static const List<String> _keepKeys = <String>[
    'theme_mode',
    'nca_admin_auth_route_v1',
    'noellyne_update_seen_v1',
  ];

  static String? _boundUser;

  /// Called by [AuthGate] for every identity transition, including sign-out.
  static Future<void> onIdentityChanged(String? userId) async {
    if (_boundUser == userId && userId != null) return;
    _boundUser = userId;
    await wipe(userId: userId);
  }

  /// Clears every private, in-memory and persisted store for the old account.
  static Future<void> wipe({String? userId}) async {
    // 1) in-memory provider caches (web AND Android), plus in-flight requests
    AdminWebSourceCache.clear();
    AdminWebSourceCache.bindUser(userId);

    // 2) shared TV guide / catalog futures
    TvScheduleService.invalidateShared();

    // 3) scoped SharedPreferences (private UI state, filters, drafts)
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().toList()) {
        if (_keepKeys.contains(key)) continue;
        if (_privateKeyPrefixes.any(key.startsWith)) {
          await prefs.remove(key);
        }
      }
      await prefs.setString(_lastUserKey, userId ?? '');
      debugPrint('AdminSessionGuard: private local state wiped');
    } catch (error) {
      debugPrint('AdminSessionGuard wipe failed: $error');
    }
  }

  /// Explicit sign-out: drop the Supabase session first, then the caches, so no
  /// request can re-populate them with the previous identity's data.
  static Future<void> signOut() async {
    try {
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
    await wipe(userId: null);
  }
}
