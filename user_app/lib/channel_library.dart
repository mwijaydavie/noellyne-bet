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
  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Scoped per account; the legacy unscoped lists are only read once so an
      // existing install keeps its pins, and are never written again.
      final favKey = SessionStorage.key('channel_favorites_v1');
      final recentKey = SessionStorage.key('channel_recent_v1');
      favorites.addAll(
        prefs.getStringList(favKey) ??
            (SessionStorage.scope == 'anon'
                ? prefs.getStringList('nca_channel_favorites_v1') ?? const []
                : const []),
      );
      recent.addAll(
        (prefs.getStringList(recentKey) ??
                (SessionStorage.scope == 'anon'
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
