import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_theme.dart';
import '../design/noellyne_shaders.dart';
import '../design/noellyne_ui.dart';
import '../theme_controller.dart';
import 'home_page.dart';

/// First-run welcome inspired by Suno & React Bits GradientASCII:
/// Full-bleed interactive GPU ASCII horizon along the top melting seamlessly
/// into a grounded obsidian / alabaster editorial surface below.
class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key, this.onDone});

  final VoidCallback? onDone;

  static const storageKey = 'noellyne_welcome_v1';

  static Future<bool> seen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(storageKey) ?? false;
    } catch (_) {
      return true;
    }
  }

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 920),
  )..forward();

  bool _busy = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    if (_busy) return;
    HapticFeedback.mediumImpact();
    setState(() => _busy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(WelcomePage.storageKey, true);
    } catch (_) {}
    if (widget.onDone != null) {
      widget.onDone!();
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const HomePage()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final canvas = dark ? NoellyneColors.canvasDark : NoellyneColors.canvasLight;
    final ink = dark ? Colors.white : NoellyneColors.ink;
    final muted = dark ? NoellyneColors.mutedDark : NoellyneColors.mutedLight;
    final topPad = MediaQuery.paddingOf(context).top;
    final heroHeight = (MediaQuery.sizeOf(context).height * 0.38).clamp(240.0, 340.0);

    return Scaffold(
      backgroundColor: canvas,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Whisper-subtle studio grain across the lower editorial canvas.
          Positioned.fill(
            child: FilmGrainOverlay(opacity: dark ? 0.03 : 0.02),
          ),

          SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Full-bleed interactive GradientASCII horizon hero (touch & tap ripples!).
                SizedBox(
                  height: heroHeight + topPad * 0.4,
                  width: double.infinity,
                  child: NoellyneGradientAscii(
                    shape: AsciiShape.horizon,
                    characters: ' =+xX0S8#@',
                    cellSize: 18,
                    density: 0.84,
                    glyphOpacity: dark ? 0.88 : 0.72,
                    gradientOpacity: dark ? 0.94 : 0.82,
                    flicker: 0.24,
                    softness: 0.55,
                    flow: 0.55,
                    grain: 0.08,
                    interactive: true,
                    intro: true,
                    lightMode: !dark,
                    bottomFadeColor: canvas,
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Reveal(
                              animation: _c,
                              interval: 0.0,
                              child: Row(
                                children: [
                                  _brandMark(dark: dark),
                                  const Spacer(),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      color: (dark
                                              ? NoellyneColors.canvasDark
                                              : Colors.white)
                                          .withValues(alpha: 0.55),
                                      border: Border.all(
                                        color: (dark
                                                ? Colors.white
                                                : NoellyneColors.ink)
                                            .withValues(alpha: 0.16),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.touch_app_rounded,
                                          size: 13,
                                          color: dark
                                              ? Colors.white
                                              : NoellyneColors.ink,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Touch sky',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: dark
                                                ? Colors.white
                                                : NoellyneColors.ink,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // 2. Grounded high-contrast editorial content below the horizon fade.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Reveal(
                        animation: _c,
                        interval: 0.10,
                        child: Text(
                          'Live football,\ncoded with edge.',
                          style: TextStyle(
                            fontSize: 34,
                            height: 1.08,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.85,
                            color: ink,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _Reveal(
                        animation: _c,
                        interval: 0.18,
                        child: Text(
                          'Real match streams, low-data audio mode, and transparent AI picks — engineered for fast mobile play.',
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.48,
                            color: muted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Clean hairline-divided feature list (zero card soup).
                      _Reveal(
                        animation: _c,
                        interval: 0.26,
                        child: _featureRow(
                          icon: Icons.sports_soccer_rounded,
                          title: 'Live matches & clean channels',
                          body:
                              'Real stream lines, kickoff schedules and verified crests.',
                          ink: ink,
                          muted: muted,
                        ),
                      ),
                      Divider(
                        height: 24,
                        color: (dark ? Colors.white : NoellyneColors.ink)
                            .withValues(alpha: 0.08),
                      ),
                      _Reveal(
                        animation: _c,
                        interval: 0.34,
                        child: _featureRow(
                          icon: Icons.graphic_eq_rounded,
                          title: 'Audio mode saves data',
                          body:
                              'Switch to background audio and keep listening anywhere.',
                          ink: ink,
                          muted: muted,
                        ),
                      ),
                      Divider(
                        height: 24,
                        color: (dark ? Colors.white : NoellyneColors.ink)
                            .withValues(alpha: 0.08),
                      ),
                      _Reveal(
                        animation: _c,
                        interval: 0.42,
                        child: _featureRow(
                          icon: Icons.auto_awesome_rounded,
                          title: 'Noellyne AI & transparent ledger',
                          body:
                              'Ask about form, markets, or stakes — zero fabricated odds.',
                          ink: ink,
                          muted: muted,
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Live theme preview switcher.
                      _Reveal(
                        animation: _c,
                        interval: 0.50,
                        child: _appearance(ink: ink, muted: muted, dark: dark),
                      ),
                      const SizedBox(height: 24),

                      // Primary high-contrast Suno-style pill button.
                      _Reveal(
                        animation: _c,
                        interval: 0.58,
                        child: PressableScale(
                          onTap: _busy ? null : _finish,
                          scale: 0.97,
                          child: Container(
                            width: double.infinity,
                            height: 56,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              color: dark ? Colors.white : NoellyneColors.ink,
                              boxShadow: [
                                BoxShadow(
                                  color: (dark
                                          ? NoellyneColors.glowDeep
                                          : NoellyneColors.ink)
                                      .withValues(alpha: dark ? 0.24 : 0.16),
                                  blurRadius: 28,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  _busy
                                      ? 'Setting things up…'
                                      : 'Start watching',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.2,
                                    color:
                                        dark ? NoellyneColors.ink : Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 20,
                                  color:
                                      dark ? NoellyneColors.ink : Colors.white,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: Text(
                          'Change appearance any time in More → Appearance',
                          style: TextStyle(fontSize: 11.5, color: muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _brandMark({required bool dark}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [NoellyneColors.glowSoft, NoellyneColors.glowDeep],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.45),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: NoellyneColors.glowDeep.withValues(alpha: 0.36),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: const Center(
            child: Text(
              'N',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 18,
                letterSpacing: -0.4,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          'NOELLYNE',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 2.4,
            color: dark ? Colors.white : NoellyneColors.ink,
          ),
        ),
      ],
    );
  }

  Widget _featureRow({
    required IconData icon,
    required String title,
    required String body,
    required Color ink,
    required Color muted,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: NoellyneColors.glowDeep.withValues(alpha: 0.14),
          ),
          child: Icon(icon, size: 20, color: NoellyneColors.glowDeep),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.25,
                  color: ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                body,
                style: TextStyle(fontSize: 13, height: 1.4, color: muted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _appearance({
    required Color ink,
    required Color muted,
    required bool dark,
  }) {
    final current = AppThemeController.instance.mode;
    final options = <(ThemeMode, String, IconData)>[
      (ThemeMode.light, 'Light', Icons.light_mode_rounded),
      (ThemeMode.dark, 'Dark', Icons.dark_mode_rounded),
      (ThemeMode.system, 'System', Icons.brightness_auto_rounded),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'APPEARANCE',
          style: TextStyle(
            fontSize: 11,
            letterSpacing: 1.6,
            fontWeight: FontWeight.w700,
            color: muted,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final (mode, label, icon) in options) ...[
              Expanded(
                child: PressableScale(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    AppThemeController.instance.setMode(mode);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: NoellyneMotion.tapCurve,
                    height: 48,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      color: current == mode
                          ? NoellyneColors.glowDeep.withValues(alpha: 0.16)
                          : Colors.transparent,
                      border: Border.all(
                        color: current == mode
                            ? NoellyneColors.glowDeep.withValues(alpha: 0.65)
                            : (dark
                                ? NoellyneColors.glassBorderDark
                                : Theme.of(context).colorScheme.outlineVariant),
                      ),
                    ),
                    child: Center(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            icon,
                            size: 16,
                            color: current == mode
                                ? NoellyneColors.glowDeep
                                : muted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: current == mode
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: current == mode
                                  ? NoellyneColors.glowDeep
                                  : ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (label != 'System') const SizedBox(width: 8),
            ],
          ],
        ),
      ],
    );
  }
}

class _Reveal extends StatelessWidget {
  const _Reveal({
    required this.animation,
    required this.interval,
    required this.child,
  });

  final Animation<double> animation;
  final double interval;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final start = interval.clamp(0.0, 0.72);
    final curved = CurvedAnimation(
      parent: animation,
      curve: Interval(
        start,
        (start + 0.42).clamp(0.0, 1.0),
        curve: NoellyneMotion.revealCurve,
      ),
    );
    final disabled = MediaQuery.of(context).disableAnimations;
    if (disabled) return child;
    return AnimatedBuilder(
      animation: curved,
      builder: (context, _) {
        final v = curved.value;
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 18),
            child: child,
          ),
        );
      },
    );
  }
}
