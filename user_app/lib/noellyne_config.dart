/// Noellyne Bet build-time configuration.
///
/// Every value can be overridden without touching code:
///   flutter build apk --dart-define=SUPABASE_URL=... \
///                     --dart-define=SUPABASE_ANON_KEY=... \
///                     --dart-define=PUBLIC_API_BASE=... \
///                     --dart-define=UPDATE_MANIFEST_URL=...
///
/// The defaults keep the current public feed working while the Noellyne
/// backend is being provisioned. Once the new Supabase project exists, only
/// these defaults (or the CI `--dart-define` flags) need to change.
class NoellyneConfig {
  const NoellyneConfig._();

  /// Supabase is ON by default — it is not decoration, it powers:
  ///   • realtime refresh: websocket on `matches` + `stream_links`, so a new
  ///     match or a fixed line appears in ~1s instead of the 60s poll;
  ///   • a second authoritative match source (Postgres) that is raced against
  ///     the Cloudflare API when a network blocks one route;
  ///   • channel group ordering (`channel_group_order`);
  ///   • the cloud Daily Picks feed written by n8n.
  ///
  /// Every call is guarded, so the app still runs if the project is
  /// unreachable — you just lose freshness and cloud picks. Pass empty
  /// defines (`SUPABASE_URL=""`) to disable it entirely.
  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://woggzixprvyjnfjzsglz.supabase.co',
  );

  static const supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_ka-rZxHdJUMYng6WJDDQUg_ZcWZJl3O',
  );

  static bool get supabaseEnabled =>
      supabaseUrl.trim().isNotEmpty && supabaseAnonKey.trim().isNotEmpty;

  /// Shown in diagnostics/More so the operator can see which project is live.
  static String get supabaseLabel {
    if (!supabaseEnabled) return 'disabled (local only)';
    final uri = Uri.tryParse(supabaseUrl);
    return uri?.host ?? supabaseUrl;
  }

  /// Server-side Noellyne AI chat (Supabase Edge Function).
  ///
  /// The system prompt, the caller's role, their memory and the published picks
  /// are all assembled on the server. The app only sends the user's message and
  /// its own JWT — never a prompt, never an identity claim.
  ///
  /// The old n8n `AI_CHAT_WEBHOOK` is deliberately **not** used any more: that
  /// webhook was public, unauthenticated and owned by the same provider keys.
  static const aiChatEndpoint = String.fromEnvironment(
    'AI_CHAT_ENDPOINT',
    defaultValue:
        'https://woggzixprvyjnfjzsglz.supabase.co/functions/v1/ai-chat',
  );

  /// Cloudflare / Vercel match feed.
  static const publicApiBase = String.fromEnvironment(
    'PUBLIC_API_BASE',
    defaultValue: 'https://football-api.nyeinchanaung.us.ci',
  );

  /// Rolling manifest published by `.github/workflows/build-noellyne-apk.yml`
  /// on the `viewer-latest` release of OUR repository.
  static const updateManifestUrl = String.fromEnvironment(
    'UPDATE_MANIFEST_URL',
    defaultValue: 'https://github.com/mwijaydavie/noellyne-bet/'
        'releases/download/viewer-latest/latest.json',
  );

  /// Owner/repo that in-app updates are allowed to come from.
  static const releaseRepoPath = '/mwijaydavie/noellyne-bet/releases/download/';
}
