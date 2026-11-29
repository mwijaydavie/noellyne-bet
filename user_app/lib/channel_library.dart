import 'package:shared_preferences/shared_preferences.dart';

import 'session_storage.dart';

/// Persist only channel IDs, never playback URLs, headers, or credentials.
class ChannelLibrary {
  ChannelLibrary();
  static final instance = ChannelLibrary();
  final Set<String> favorites = {};
  final List<String> recent = [];
  Future<void>? _loading;
  Future<void> _saving = Future.value();

  Future<void> load() => _loading ??= _load();

  /// Drops in-memory favorites/recents so an account switch reloads from the
  /// new user's scoped preferences instead of keeping the old account in RAM.
  void resetInMemory() {
    favorites.clear();
    recent.clear();
    _loading = null;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Scoped per account; legacy unscoped lists are read once for `anon`.
      final legacy = SessionStorage.scope == 'anon';
      favorites.addAll(
        prefs.getStringList(SessionStorage.key('channel_favorites_v1')) ??
            (legacy
                ? prefs.getStringList('nca_channel_favorites_v1') ?? const []
                : const []),
      );
      recent.addAll(
        (prefs.getStringList(SessionStorage.key('channel_recent_v1')) ??
                (legacy
                    ? prefs.getStringList('nca_channel_recent_v1') ?? const []
                    : const []))
            .take(30),
      );
    } catch (_) {
      _loading = null;
    }
  }

  Future<void> toggleFavorite(String id) async {
    await load();
    if (!favorites.remove(id)) favorites.add(id);
    await _save();
  }

  Future<void> recordRecent(String id) async {
    await load();
    recent.remove(id);
    recent.insert(0, id);
    if (recent.length > 30) recent.removeRange(30, recent.length);
    await _save();
  }

  Future<void> _save() {
    final favoritesSnapshot = favorites.toList();
    final recentSnapshot = recent.toList();
    _saving = _saving.catchError((Object _) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        SessionStorage.key('channel_favorites_v1'),
        favoritesSnapshot,
      );
      await prefs.setStringList(
        SessionStorage.key('channel_recent_v1'),
        recentSnapshot,
      );
    });
    return _saving;
  }
}
