import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_theme.dart';
import '../design/noellyne_shaders.dart';
import 'home_page.dart';

/// First frame of the app: a live GPU [NoellyneGrainient] silk-grain bloom
/// paired with a subtle decoding [NoellyneGradientAscii] horizon, an elastic
/// squircle emblem wrapped in a rotating conic light ring, and ASCII-decoded
/// brand typography. After ~1.85s it zoom-crossfades smoothly into [HomePage].
class SplashGate extends StatefulWidget {
  const SplashGate({super.key, this.backendReady, this.initialMatchId});

  final Future<void>? backendReady;
  final String? initialMatchId;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  bool _ready = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Never block startup on the network: the lobby loads in parallel.
    _timer = Timer(const Duration(milliseconds: 1850), () {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 480),
      switchInCurve: NoellyneMotion.revealCurve,
      switchOutCurve: NoellyneMotion.revealCurve,
      transitionBuilder: (child, animation) {
        final isIncomingLobby = child.key == const ValueKey('lobby');
        final scale = isIncomingLobby
            ? Tween<double>(begin: 1.03, end: 1.0).animate(animation)
            : Tween<double>(begin: 0.96, end: 1.0).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: scale, child: child),
        );
      },
      child: _ready
          ? HomePage(
              key: const ValueKey('lobby'),
              backendReady: widget.backendReady,
              initialMatchId: widget.initialMatchId,
            )
          : const NoellyneSplash(key: ValueKey('splash')),
    );
  }
}

class NoellyneSplash extends StatefulWidget {
  const NoellyneSplash({super.key});

  @override
  State<NoellyneSplash> createState() => _NoellyneSplashState();
}

class _NoellyneSplashState extends State<NoellyneSplash>
    with TickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1550),
  )..forward();

  late final AnimationController _orbit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();

  late final Animation<double> _markScale = CurvedAnimation(
    parent: _entrance,
    curve: const Interval(0.06, 0.56, curve: Curves.easeOutBack),
  );
  late final Animation<double> _markFade = CurvedAnimation(
    parent: _entrance,
    curve: const Interval(0.04, 0.36, curve: Curves.easeOut),
  );
  late final Animation<double> _ringPulse = CurvedAnimation(
    parent: _entrance,
    curve: const Interval(0.18, 0.92, curve: NoellyneMotion.revealCurve),
  );
  late final Animation<double> _textFade = CurvedAnimation(
    parent: _entrance,
    curve: const Interval(0.32, 0.85, curve: NoellyneMotion.revealCurve),
  );
  late final Animation<double> _barProgress = CurvedAnimation(
    parent: _entrance,
    curve: const Interval(0.15, 1.0, curve: Curves.easeInOutCubic),
  );

  Timer? _hapticTimer;

  @override
  void initState() {
    super.initState();
    _hapticTimer = Timer(const Duration(milliseconds: 340), () {
      if (mounted) HapticFeedback.lightImpact();
    });
  }

  @override
  void dispose() {
    _hapticTimer?.cancel();
    _entrance.dispose();
    _orbit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final titleColor = dark ? Colors.white : NoellyneColors.ink;
    final subColor = dark
        ? Colors.white.withValues(alpha: 0.72)
        : NoellyneColors.ink.withValues(alpha: 0.68);

    return Scaffold(
      backgroundColor: scheme.surface,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Live GPU Grainient silk-grain bloom (Suno warm ember studio vibe).
          Positioned.fill(
            child: NoellyneGrainient(
              interactive: false,
              intro: true,
              lightMode: !dark,
              angle: 52,
              flow: 0.9,
              silk: 0.42,
              grainAmount: dark ? 0.085 : 0.055,
              speed: 1.15,
            ),
          ),

          // 2. Lightweight ASCII horizon glyphs layered directly over Grainient
          //    (single GPU fragment shader pass -> locked 60-120fps, zero ANR).
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.sizeOf(context).height * 0.45,
            child: IgnorePointer(
              child: NoellyneGradientAscii(
                shape: AsciiShape.horizon,
                interactive: false,
                intro: true,
                renderBackgroundShader: false,
                lightMode: !dark,
                cellSize: 20,
                density: 0.65,
                glyphOpacity: dark ? 0.50 : 0.36,
                gradientOpacity: 0.0,
                flicker: 0.22,
                grain: 0.0,
                bottomFadeColor: Colors.transparent,
              ),
            ),
          ),

          // 3. Soft center vignette for effortless foreground legibility.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: 0.85,
                    colors: [
                      (dark ? NoellyneColors.canvasDark : NoellyneColors.canvasLight)
                          .withValues(alpha: dark ? 0.42 : 0.52),
                      (dark ? NoellyneColors.canvasDark : NoellyneColors.canvasLight)
                          .withValues(alpha: dark ? 0.14 : 0.10),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 4. Centerpiece emblem + decoded brand typography.
          SafeArea(
            child: Column(
              children: [
                const Spacer(flex: 5),
                SizedBox(
                  width: 200,
                  height: 200,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Expanding broadcast pulse ring.
                      AnimatedBuilder(
                        animation: _ringPulse,
                        builder: (context, _) {
                          final v = reduceMotion ? 1.0 : _ringPulse.value;
                          return Transform.scale(
                            scale: 0.78 + v * 0.56,
                            child: Opacity(
                              opacity: ((1.0 - v) * 0.65).clamp(0.0, 1.0),
                              child: Container(
                                width: 136,
                                height: 136,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: (dark
                                            ? NoellyneColors.glowSoft
                                            : NoellyneColors.glowDeep)
                                        .withValues(alpha: 0.75),
                                    width: 1.5,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),

                      // Rotating conic light-sweep halo ring.
                      FadeTransition(
                        opacity: _markFade,
                        child: AnimatedBuilder(
                          animation: _orbit,
                          builder: (context, _) {
                            final angle =
                                reduceMotion ? 0.0 : _orbit.value * 2 * math.pi;
                            return Transform.rotate(
                              angle: angle,
                              child: Container(
                                width: 112,
                                height: 112,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(32),
                                  gradient: SweepGradient(
                                    colors: [
                                      Colors.transparent,
                                      NoellyneColors.glowSoft
                                          .withValues(alpha: dark ? 0.75 : 0.55),
                                      NoellyneColors.glowDeep,
                                      Colors.transparent,
                                    ],
                                    stops: const [0.0, 0.35, 0.55, 1.0],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),

                      // Elastic-settling frosted squircle mark.
                      FadeTransition(
                        opacity: _markFade,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.68, end: 1.0).animate(
                            reduceMotion
                                ? const AlwaysStoppedAnimation(1.0)
                                : _markScale,
                          ),
                          child: Container(
                            width: 104,
                            height: 104,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(28),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: dark
                                    ? [
                                        NoellyneColors.surfaceDark
                                            .withValues(alpha: 0.92),
                                        NoellyneColors.canvasDark
                                            .withValues(alpha: 0.96),
                                      ]
                                    : const [
                                        NoellyneColors.glowSoft,
                                        NoellyneColors.glowDeep,
                                      ],
                              ),
                              border: Border.all(
                                color: Colors.white
                                    .withValues(alpha: dark ? 0.22 : 0.55),
                                width: 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: NoellyneColors.glowDeep
                                      .withValues(alpha: dark ? 0.42 : 0.38),
                                  blurRadius: 40,
                                  spreadRadius: 2,
                                  offset: const Offset(0, 16),
                                ),
                              ],
                            ),
                            child: ShaderMask(
                              shaderCallback: (bounds) => LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: dark
                                    ? const [
                                        Colors.white,
                                        NoellyneColors.glowSoft,
                                      ]
                                    : const [Colors.white, Colors.white],
                              ).createShader(bounds),
                              child: const Text(
                                'N',
                                style: TextStyle(
                                  fontSize: 48,
                                  height: 1,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Decoded brand mark + tagline.
                FadeTransition(
                  opacity: _textFade,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.22),
                      end: Offset.zero,
                    ).animate(_textFade),
                    child: Column(
                      children: [
                        DecodeText(
                          'NOELLYNE',
                          delay: const Duration(milliseconds: 220),
                          duration: const Duration(milliseconds: 780),
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 3.6,
                            color: titleColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            color: (dark ? Colors.white : NoellyneColors.ink)
                                .withValues(alpha: 0.08),
                            border: Border.all(
                              color: (dark ? Colors.white : NoellyneColors.ink)
                                  .withValues(alpha: 0.14),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.graphic_eq_rounded,
                                size: 13,
                                color: dark
                                    ? NoellyneColors.glowSoft
                                    : NoellyneColors.glowDeep,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'LIVE FOOTBALL · AI PICKS',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.5,
                                  color: subColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(flex: 5),

                // Fine studio progress hairline at the bottom.
                Padding(
                  padding: const EdgeInsets.fromLTRB(64, 0, 64, 32),
                  child: AnimatedBuilder(
                    animation: _barProgress,
                    builder: (context, _) {
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: SizedBox(
                          height: 2.5,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ColoredBox(
                                color: (dark ? Colors.white : NoellyneColors.ink)
                                    .withValues(alpha: 0.12),
                              ),
                              FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: reduceMotion
                                    ? 1.0
                                    : _barProgress.value.clamp(0.05, 1.0),
                                child: const DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        NoellyneColors.glowDeep,
                                        NoellyneColors.glowSoft,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
