import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../app_theme.dart';

/// Cached GPU FragmentPrograms for [NoellyneGrainient] and [NoellyneGradientAscii].
/// Pre-warmed at app startup so the very first splash frame runs on the GPU.
class NoellyneShaderCache {
  NoellyneShaderCache._();

  static ui.FragmentProgram? _grainient;
  static ui.FragmentProgram? _gradientAscii;
  static Future<void>? _warming;

  static ui.FragmentProgram? get grainient => _grainient;
  static ui.FragmentProgram? get gradientAscii => _gradientAscii;

  static Future<void> warmUp() {
    return _warming ??= _loadAll();
  }

  static Future<void> _loadAll() async {
    await Future.wait([
      _load('shaders/grainient.frag').then((p) => _grainient = p),
      _load('shaders/gradient_ascii.frag').then((p) => _gradientAscii = p),
    ]);
  }

  static Future<ui.FragmentProgram?> _load(String asset) async {
    try {
      return await ui.FragmentProgram.fromAsset(asset);
    } catch (_) {
      // Safe graceful fallback in headless widget tests or unsupported software rasterizers.
      return null;
    }
  }
}

/// Converts sRGB [Color] into OKLab `[L, a, b]` (matches React Bits shader math).
List<double> _colorToOklab(Color color) {
  double toLin(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

  final lr = toLin(color.r);
  final lg = toLin(color.g);
  final lb = toLin(color.b);

  final l = _cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb);
  final m = _cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb);
  final s = _cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb);

  return <double>[
    0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s,
  ];
}

double _cbrt(double x) {
  if (x == 0) return 0;
  return x < 0
      ? -math.pow(-x, 1.0 / 3.0).toDouble()
      : math.pow(x, 1.0 / 3.0).toDouble();
}

List<Color> _normalizeStops(List<Color> input, int count) {
  if (input.isEmpty) {
    return List<Color>.filled(count, NoellyneColors.canvasDark);
  }
  if (input.length == count) return input;
  return List<Color>.generate(count, (i) {
    final t = i / (count - 1);
    final scaled = t * (input.length - 1);
    final idx = scaled.floor().clamp(0, input.length - 1);
    final next = (idx + 1).clamp(0, input.length - 1);
    return Color.lerp(input[idx], input[next], scaled - idx) ?? input[idx];
  });
}

/// Default Suno-inspired warm ember silk palette (dark mode) & alabaster silk (light mode).
class NoellynePalettes {
  const NoellynePalettes._();

  static const List<Color> emberSilkDark = [
    Color(0xFF141212),
    Color(0xFF2A0F0A),
    Color(0xFF9A3412),
    Color(0xFFE86A38),
    Color(0xFFFED7AA),
  ];

  static const List<Color> emberSilkLight = [
    Color(0xFFFAF7F5),
    Color(0xFFFCF0EA),
    Color(0xFFF9D5C6),
    Color(0xFFF4A28C),
    Color(0xFFE88267),
  ];

  static const List<Color> asciiHorizonDark = [
    Color(0xFF9A3412),
    Color(0xFFFED7AA),
    Color(0xFFF97316),
    Color(0xFFEA580C),
  ];

  static const List<Color> asciiHorizonCoolDark = [
    Color(0xFF1E3FD8),
    Color(0xFFF6F8FF),
    Color(0xFFA5D8FF),
    Color(0xFF38BDF8),
  ];

  static const List<Color> asciiHorizonLight = [
    Color(0xFFE88267),
    Color(0xFFFDE6DC),
    Color(0xFFF4A28C),
    Color(0xFFC85A3F),
  ];
}

// =============================================================================
// 1. NoellyneGrainient — Flutter GPU port of React Bits <Grainient />
// =============================================================================

/// Silk-folded OKLab animated grain gradient with finger stir & tap swirl.
class NoellyneGrainient extends StatefulWidget {
  const NoellyneGrainient({
    super.key,
    this.colors,
    this.angle = 55,
    this.bands = 1.0,
    this.softness = 0.95,
    this.flow = 0.85,
    this.scale = 1.0,
    this.speed = 1.0,
    this.silk = 0.35,
    this.grainAmount = 0.075,
    this.contrast = 1.0,
    this.saturation = 1.05,
    this.interactive = true,
    this.intro = true,
    this.lightMode,
    this.child,
  });

  final List<Color>? colors;
  final double angle;
  final double bands;
  final double softness;
  final double flow;
  final double scale;
  final double speed;
  final double silk;
  final double grainAmount;
  final double contrast;
  final double saturation;
  final bool interactive;
  final bool intro;
  final bool? lightMode;
  final Widget? child;

  @override
  State<NoellyneGrainient> createState() => _NoellyneGrainientState();
}

class _NoellyneGrainientState extends State<NoellyneGrainient>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  ui.FragmentProgram? _program;
  Duration _lastElapsed = Duration.zero;

  double _time = 0;
  double _reveal = 1;
  double _frameSeed = 0;
  double _grainClock = 0;

  // Interactive finger stir + tap swirl state
  Offset _touchPos = Offset.zero;
  Offset _touchVel = Offset.zero;
  Offset _swirlPos = Offset.zero;
  double _swirlAge = 99;
  double _swirlDir = 1;
  Size _lastSize = const Size(360, 640);

  @override
  void initState() {
    super.initState();
    _reveal = widget.intro ? 0.0 : 1.0;
    _program = NoellyneShaderCache.grainient;
    if (_program == null) {
      NoellyneShaderCache.warmUp().then((_) {
        if (mounted && NoellyneShaderCache.grainient != null) {
          setState(() => _program = NoellyneShaderCache.grainient);
        }
      });
    }
    _ticker = createTicker(_onTick)..start();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? 1 / 60
        : ((elapsed - _lastElapsed).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastElapsed = elapsed;

    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      if (_reveal < 1) {
        setState(() => _reveal = 1);
      }
      _ticker.stop();
      return;
    }

    _time += dt * widget.speed * 0.18;
    if (_reveal < 1) {
      _reveal = (_reveal + dt / 1.55).clamp(0.0, 1.0);
    }
    _grainClock += dt;
    if (_grainClock > 1 / 24) {
      _grainClock = 0;
      _frameSeed = (_frameSeed + 1) % 97;
    }

    // Smooth decay of stir velocity & tap swirl
    final decay = math.exp(-dt * 4.5);
    _touchVel = Offset(_touchVel.dx * decay, _touchVel.dy * decay);
    if (_swirlAge < 2.6) _swirlAge += dt;

    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  Offset _toAspectPos(Offset local) {
    final w = math.max(1.0, _lastSize.width);
    final h = math.max(1.0, _lastSize.height);
    final aspect = w / h;
    final nx = local.dx / w;
    final ny = 1.0 - (local.dy / h);
    return Offset((nx - 0.5) * aspect, ny - 0.5);
  }

  void _onPanUpdate(DragUpdateDetails d) {
    if (!widget.interactive) return;
    _touchPos = _toAspectPos(d.localPosition);
    final dx = (d.delta.dx / math.max(1.0, _lastSize.height)) * 2.2;
    final dy = (-d.delta.dy / math.max(1.0, _lastSize.height)) * 2.2;
    _touchVel = Offset(
      (_touchVel.dx * 0.4 + dx).clamp(-0.35, 0.35),
      (_touchVel.dy * 0.4 + dy).clamp(-0.35, 0.35),
    );
  }

  void _onTapDown(TapDownDetails d) {
    if (!widget.interactive) return;
    HapticFeedback.selectionClick();
    _swirlPos = _toAspectPos(d.localPosition);
    _swirlAge = 0;
    _swirlDir = -_swirlDir;
  }

  @override
  Widget build(BuildContext context) {
    final isLight = widget.lightMode ??
        (Theme.of(context).brightness == Brightness.light);
    final palette = _normalizeStops(
      widget.colors ??
          (isLight
              ? NoellynePalettes.emberSilkLight
              : NoellynePalettes.emberSilkDark),
      5,
    );

    double swirlAngle = 0;
    double swirlRadius = 0.22;
    if (_swirlAge < 2.6) {
      final k = _swirlAge / 2.6;
      final env = math.min(1.0, _swirlAge / 0.18) * (1 - k) * (1 - k);
      swirlAngle = _swirlDir * 2.1 * env;
      swirlRadius = 0.16 + 0.10 * math.min(1.0, _swirlAge / 0.5);
    }

    Widget canvas = LayoutBuilder(
      builder: (context, constraints) {
        _lastSize = Size(
          constraints.maxWidth.isFinite ? constraints.maxWidth : 360,
          constraints.maxHeight.isFinite ? constraints.maxHeight : 640,
        );
        return RepaintBoundary(
          child: CustomPaint(
            painter: _GrainientPainter(
              program: _program,
              colors: palette,
              time: _time,
              reveal: _reveal,
              flow: widget.flow,
              scale: widget.scale,
              silk: widget.silk,
              grain: widget.grainAmount,
              frameSeed: _frameSeed,
              angleRad: widget.angle * math.pi / 180.0,
              bands: widget.bands,
              softness: widget.softness,
              contrast: widget.contrast,
              saturation: widget.saturation,
              lightMode: isLight,
              touchPos: _touchPos,
              touchVel: _touchVel,
              swirlPos: _swirlPos,
              swirlAngle: swirlAngle,
              swirlRadius: swirlRadius,
            ),
            child: widget.child,
          ),
        );
      },
    );

    if (widget.interactive) {
      canvas = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapDown: _onTapDown,
        onPanUpdate: _onPanUpdate,
        child: canvas,
      );
    }

    return canvas;
  }
}

class _GrainientPainter extends CustomPainter {
  _GrainientPainter({
    required this.program,
    required this.colors,
    required this.time,
    required this.reveal,
    required this.flow,
    required this.scale,
    required this.silk,
    required this.grain,
    required this.frameSeed,
    required this.angleRad,
    required this.bands,
    required this.softness,
    required this.contrast,
    required this.saturation,
    required this.lightMode,
    required this.touchPos,
    required this.touchVel,
    required this.swirlPos,
    required this.swirlAngle,
    required this.swirlRadius,
  });

  final ui.FragmentProgram? program;
  final List<Color> colors;
  final double time;
  final double reveal;
  final double flow;
  final double scale;
  final double silk;
  final double grain;
  final double frameSeed;
  final double angleRad;
  final double bands;
  final double softness;
  final double contrast;
  final double saturation;
  final bool lightMode;
  final Offset touchPos;
  final Offset touchVel;
  final Offset swirlPos;
  final double swirlAngle;
  final double swirlRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final p = program;
    if (p == null) {
      final fallback = Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: colors,
        ).createShader(rect);
      canvas.drawRect(rect, fallback);
      return;
    }

    final shader = p.fragmentShader();
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, time);
    shader.setFloat(3, reveal);
    shader.setFloat(4, flow);
    shader.setFloat(5, scale);
    shader.setFloat(6, silk);
    shader.setFloat(7, grain);
    shader.setFloat(8, frameSeed);
    shader.setFloat(9, angleRad);
    shader.setFloat(10, bands);
    shader.setFloat(11, softness);
    shader.setFloat(12, contrast);
    shader.setFloat(13, saturation);
    shader.setFloat(14, lightMode ? 1.0 : 0.0);
    shader.setFloat(15, touchPos.dx);
    shader.setFloat(16, touchPos.dy);
    shader.setFloat(17, touchVel.dx);
    shader.setFloat(18, touchVel.dy);
    shader.setFloat(19, swirlPos.dx);
    shader.setFloat(20, swirlPos.dy);
    shader.setFloat(21, swirlAngle);
    shader.setFloat(22, swirlRadius);

    var slot = 23;
    for (var i = 0; i < 5; i++) {
      final lab = _colorToOklab(colors[i]);
      shader.setFloat(slot++, lab[0]);
      shader.setFloat(slot++, lab[1]);
      shader.setFloat(slot++, lab[2]);
    }

    canvas.drawRect(rect, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _GrainientPainter old) => true;
}

// =============================================================================
// 2. NoellyneGradientAscii — Flutter GPU + Monospace Port of <GradientASCII />
// =============================================================================

enum AsciiShape { horizon, pinch, rise, eclipse }

class _AsciiRipple {
  _AsciiRipple(this.origin);
  final Offset origin;
  double age = 0;
}

class _AsciiTrailPt {
  _AsciiTrailPt(this.pos);
  final Offset pos;
  double age = 0;
}

/// GPU OKLab horizon/eclipse shader layered with interactive decoding monospace
/// ASCII characters (` =+xX0S8#@`), flicker, film grain, and tap wave ripples.
class NoellyneGradientAscii extends StatefulWidget {
  const NoellyneGradientAscii({
    super.key,
    this.colors,
    this.shape = AsciiShape.horizon,
    this.characters = ' =+xX0S8#@',
    this.cellSize = 18.0,
    this.density = 0.82,
    this.glyphOpacity = 0.82,
    this.gradientOpacity = 0.92,
    this.flicker = 0.22,
    this.softness = 0.55,
    this.scale = 1.0,
    this.flow = 0.5,
    this.speed = 1.0,
    this.grain = 0.08,
    this.interactive = true,
    this.intro = true,
    this.lightMode,
    this.bottomFadeColor,
    this.child,
  });

  final List<Color>? colors;
  final AsciiShape shape;
  final String characters;
  final double cellSize;
  final double density;
  final double glyphOpacity;
  final double gradientOpacity;
  final double flicker;
  final double softness;
  final double scale;
  final double flow;
  final double speed;
  final double grain;
  final bool interactive;
  final bool intro;
  final bool? lightMode;
  final Color? bottomFadeColor;
  final Widget? child;

  @override
  State<NoellyneGradientAscii> createState() => _NoellyneGradientAsciiState();
}

class _NoellyneGradientAsciiState extends State<NoellyneGradientAscii>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  ui.FragmentProgram? _program;
  Duration _lastElapsed = Duration.zero;

  double _time = 0;
  double _glyphTime = 0;
  double _intro = 1.0;
  double _frameSeed = 0;
  double _grainClock = 0;

  final List<_AsciiRipple> _ripples = [];
  final List<_AsciiTrailPt> _trail = [];

  // Pre-baked 4-tier opacity TextPainters (zero saveLayer per frame -> locked 120fps)
  final Map<String, List<TextPainter>> _glyphCache = {};
  bool? _cachedLight;
  double? _cachedCell;

  @override
  void initState() {
    super.initState();
    _intro = widget.intro ? 0.0 : 1.0;
    _program = NoellyneShaderCache.gradientAscii;
    if (_program == null) {
      NoellyneShaderCache.warmUp().then((_) {
        if (mounted && NoellyneShaderCache.gradientAscii != null) {
          setState(() => _program = NoellyneShaderCache.gradientAscii);
        }
      });
    }
    _ticker = createTicker(_onTick)..start();
  }

  static const _alphaBuckets = <double>[0.22, 0.45, 0.72, 0.96];

  void _ensureGlyphCache(bool lightMode, Color glyphColor) {
    if (_cachedLight == lightMode &&
        _cachedCell == widget.cellSize &&
        _glyphCache.isNotEmpty) {
      return;
    }
    _glyphCache.clear();
    _cachedLight = lightMode;
    _cachedCell = widget.cellSize;
    final chars = widget.characters.isEmpty ? ' =+xX0S8#@' : widget.characters;
    for (var i = 0; i < chars.length; i++) {
      final ch = chars[i];
      if (_glyphCache.containsKey(ch)) continue;
      _glyphCache[ch] = _alphaBuckets.map((a) {
        return TextPainter(
          text: TextSpan(
            text: ch,
            style: TextStyle(
              fontFamily: 'monospace',
              fontFamilyFallback: const ['Courier New', 'Roboto Mono'],
              fontSize: widget.cellSize * 0.78,
              fontWeight: a > 0.7 ? FontWeight.w600 : FontWeight.w400,
              height: 1.0,
              color: glyphColor.withValues(alpha: a),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
      }).toList(growable: false);
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? 1 / 60
        : ((elapsed - _lastElapsed).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastElapsed = elapsed;

    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      if (_intro < 1) setState(() => _intro = 1);
      _ticker.stop();
      return;
    }

    _time += dt * widget.speed * 0.5;
    _glyphTime += dt * math.max(widget.speed, 0.2);
    if (_intro < 1) {
      _intro = (_intro + dt / 2.2).clamp(0.0, 1.0);
    }

    _grainClock += dt;
    if (_grainClock > 1 / 24) {
      _grainClock = 0;
      _frameSeed = (_frameSeed + 1) % 97;
    }

    for (final r in _ripples) {
      r.age += dt;
    }
    _ripples.removeWhere((r) => r.age > 1.25);

    for (final pt in _trail) {
      pt.age += dt;
    }
    _trail.removeWhere((pt) => pt.age > 0.75);

    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _handleTap(TapDownDetails d) {
    if (!widget.interactive) return;
    HapticFeedback.selectionClick();
    _ripples.insert(0, _AsciiRipple(d.localPosition));
    if (_ripples.length > 4) _ripples.removeLast();
  }

  void _handlePan(DragUpdateDetails d) {
    if (!widget.interactive) return;
    _trail.insert(0, _AsciiTrailPt(d.localPosition));
    if (_trail.length > 18) _trail.removeLast();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = widget.lightMode ??
        (Theme.of(context).brightness == Brightness.light);
    final palette = _normalizeStops(
      widget.colors ??
          (isLight
              ? NoellynePalettes.asciiHorizonLight
              : NoellynePalettes.asciiHorizonDark),
      4,
    );
    final glyphBaseColor = isLight
        ? NoellyneColors.ink
        : Color.lerp(palette[1], Colors.white, 0.45)!;
    _ensureGlyphCache(isLight, glyphBaseColor);

    Widget content = Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _GradientAsciiPainter(
              program: _program,
              colors: palette,
              shape: widget.shape,
              characters: widget.characters,
              cellSize: widget.cellSize,
              density: widget.density,
              glyphOpacity: widget.glyphOpacity,
              gradientOpacity: widget.gradientOpacity,
              flicker: widget.flicker,
              softness: widget.softness,
              scale: widget.scale,
              flow: widget.flow,
              grain: widget.grain,
              time: _time,
              glyphTime: _glyphTime,
              intro: _intro,
              frameSeed: _frameSeed,
              lightMode: isLight,
              glyphCache: _glyphCache,
              ripples: _ripples,
              trail: _trail,
            ),
          ),
        ),
        if (widget.bottomFadeColor != null)
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.56, 0.86, 1.0],
                  colors: [
                    Colors.transparent,
                    widget.bottomFadeColor!.withValues(alpha: 0.15),
                    widget.bottomFadeColor!.withValues(alpha: 0.85),
                    widget.bottomFadeColor!,
                  ],
                ),
              ),
            ),
          ),
        if (widget.child != null) widget.child!,
      ],
    );

    if (widget.interactive) {
      content = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapDown: _handleTap,
        onPanUpdate: _handlePan,
        child: content,
      );
    }

    return ClipRect(child: content);
  }
}

class _GradientAsciiPainter extends CustomPainter {
  _GradientAsciiPainter({
    required this.program,
    required this.colors,
    required this.shape,
    required this.characters,
    required this.cellSize,
    required this.density,
    required this.glyphOpacity,
    required this.gradientOpacity,
    required this.flicker,
    required this.softness,
    required this.scale,
    required this.flow,
    required this.grain,
    required this.time,
    required this.glyphTime,
    required this.intro,
    required this.frameSeed,
    required this.lightMode,
    required this.glyphCache,
    required this.ripples,
    required this.trail,
  });

  final ui.FragmentProgram? program;
  final List<Color> colors;
  final AsciiShape shape;
  final String characters;
  final double cellSize;
  final double density;
  final double glyphOpacity;
  final double gradientOpacity;
  final double flicker;
  final double softness;
  final double scale;
  final double flow;
  final double grain;
  final double time;
  final double glyphTime;
  final double intro;
  final double frameSeed;
  final bool lightMode;
  final Map<String, List<TextPainter>> glyphCache;
  final List<_AsciiRipple> ripples;
  final List<_AsciiTrailPt> trail;

  static double _hash12(double x, double y) {
    final h = math.sin(x * 127.1 + y * 311.7) * 43758.5453123;
    return h - h.floorToDouble();
  }

  static double _smoothstep(double e0, double e1, double x) {
    final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  double _fieldLuma(double u, double v, double aspect) {
    final px = (u - 0.5) * aspect / scale;
    final py = (v - 0.5) / scale;
    switch (shape) {
      case AsciiShape.horizon:
        final span = 0.5 * math.max(aspect, 1.0);
        final x = px / span;
        final arch = -0.17 - 0.2 * x * x + 0.02 * math.sin(time * 0.6);
        final soft = 0.05 + 0.17 * softness;
        final edge = py - arch;
        return _smoothstep(-soft, 0.55, edge);
      case AsciiShape.pinch:
        final span = 0.5 * math.max(aspect, 0.75);
        final x = px / span;
        final sway = 0.02 * math.sin(x * 1.7 + time * 0.55);
        final width = (0.14 + 0.22 * x * x) * (0.85 + 0.35 * softness);
        final y = (py - sway).abs() / width;
        return math.exp(-math.pow(y, 2.2)) * (0.45 + 0.55 * math.exp(-x * x * 1.8));
      case AsciiShape.rise:
        final wide = math.max(aspect, 0.9);
        final cx = 0.05 * math.sin(time * 0.45) * wide;
        final dx = (px - cx) / (0.82 * wide);
        final dy = (py + 0.7) / 0.64;
        final d = math.sqrt(dx * dx + dy * dy);
        return (1.0 - d).clamp(0.0, 1.0);
      case AsciiShape.eclipse:
        final fit = math.min(1.0, aspect * 1.25);
        final r = 0.23 * fit;
        final d = math.sqrt(px * px + py * py) - r;
        final reach = (0.08 + 0.08 * softness) * fit;
        return _smoothstep(-0.01, 0.02, d) * math.exp(-math.max(d, 0.0) / reach);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // 1. Paint GPU OKLab Gradient Field
    final p = program;
    if (p != null) {
      final shader = p.fragmentShader();
      shader.setFloat(0, size.width);
      shader.setFloat(1, size.height);
      shader.setFloat(2, time);
      shader.setFloat(3, intro);
      shader.setFloat(4, shape.index.toDouble());
      shader.setFloat(5, softness);
      shader.setFloat(6, scale);
      shader.setFloat(7, flow);
      shader.setFloat(8, grain);
      shader.setFloat(9, frameSeed);
      shader.setFloat(10, gradientOpacity);
      shader.setFloat(11, lightMode ? 1.0 : 0.0);
      var slot = 12;
      for (var i = 0; i < 4; i++) {
        final lab = _colorToOklab(colors[i]);
        shader.setFloat(slot++, lab[0]);
        shader.setFloat(slot++, lab[1]);
        shader.setFloat(slot++, lab[2]);
      }
      canvas.drawRect(rect, Paint()..shader = shader);
    } else {
      final fallback = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colors[1].withValues(alpha: gradientOpacity),
            colors[0].withValues(alpha: gradientOpacity * 0.7),
            Colors.transparent,
          ],
        ).createShader(rect);
      canvas.drawRect(rect, fallback);
    }

    // 2. Paint Decoding Monospace ASCII Matrix
    if (glyphOpacity <= 0.01 || characters.isEmpty) return;
    final cellH = cellSize.clamp(10.0, 40.0);
    final cellW = cellH * 0.62;
    final cols = (size.width / cellW).ceil();
    final rows = (size.height / cellH).ceil();
    final offX = (size.width - cols * cellW) * 0.5;
    final offY = (size.height - rows * cellH) * 0.5;
    final aspect = size.width / math.max(1.0, size.height);
    final charCount = characters.length;
    final frameTick = (glyphTime * 18.0).floorToDouble();

    for (var r = 0; r < rows; r++) {
      final cy = offY + (r + 0.5) * cellH;
      final v = 1.0 - (cy / math.max(1.0, size.height));
      for (var c = 0; c < cols; c++) {
        final cx = offX + (c + 0.5) * cellW;
        final u = cx / math.max(1.0, size.width);

        final luma = _fieldLuma(u, v, aspect);
        if (luma < 0.06) continue;

        final revealOrder = (1.0 - v).clamp(0.0, 1.0);
        final reveal = _smoothstep(0.0, 0.45, intro * 1.45 - revealOrder);
        if (reveal <= 0.02) continue;

        final pick = _hash12(c.toDouble(), r.toDouble());
        final level = _hash12(c * 1.73 + 4.1, r * 1.73 + 4.1);
        final tick = (glyphTime * 8.0 + level * 8.0).floorToDouble();
        final wobble =
            (_hash12(c * 2.31 + tick * 17.7, r * 2.31 + tick * 11.3) - 0.5) *
                flicker *
                0.42;
        final tone = (math.pow(luma, 0.78) + wobble).clamp(0.0, 1.0);

        if (pick > density * (0.45 + 0.55 * (0.3 + tone * 1.1))) continue;

        // Interactive pointer trail & tap wave ripple scramble
        double scramble = 1.0 - reveal;
        for (final pt in trail) {
          final dx = cx - pt.pos.dx;
          final dy = cy - pt.pos.dy;
          final dist2 = dx * dx + dy * dy;
          final rad = size.height * 0.12;
          if (dist2 < rad * rad * 2.5) {
            final k = 1.0 - pt.age / 0.75;
            scramble = math.max(
              scramble,
              k * k * math.exp(-dist2 / (rad * rad)),
            );
          }
        }
        for (final rp in ripples) {
          final dx = cx - rp.origin.dx;
          final dy = cy - rp.origin.dy;
          final dist = math.sqrt(dx * dx + dy * dy);
          final waveRadius = rp.age * size.height * 0.72;
          final band = size.height * 0.075;
          final k = 1.0 - rp.age / 1.25;
          final ring =
              math.exp(-math.pow((dist - waveRadius) / band, 2.0)) * k * k;
          if (ring > scramble) scramble = ring;
        }

        int idx = (tone * (charCount - 1)).round().clamp(0, charCount - 1);
        if (scramble > 0.05 &&
            _hash12(c * 3.7 + frameTick * 5.3, r * 3.7 + frameTick * 2.9) <
                scramble * 1.2) {
          idx = 1 +
              (_hash12(c + frameTick * 1.37, r + frameTick * 1.91) *
                      (charCount - 1))
                  .floor()
                  .clamp(0, charCount - 2);
        }

        final ch = characters[idx];
        if (ch == ' ') continue;
        final buckets = glyphCache[ch];
        if (buckets == null || buckets.isEmpty) continue;

        final alpha = (glyphOpacity *
                reveal *
                _smoothstep(0.05, 0.25, luma) *
                (0.45 + 0.55 * level))
            .clamp(0.0, 1.0);
        if (alpha < 0.08) continue;

        final bucketIdx = (alpha * (buckets.length - 1))
            .round()
            .clamp(0, buckets.length - 1);
        final tp = buckets[bucketIdx];
        tp.paint(canvas, Offset(cx - tp.width * 0.5, cy - tp.height * 0.5));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GradientAsciiPainter old) => true;
}

// =============================================================================
// 3. DecodeText — Editorial ASCII-decode letter reveal for Splash & Hero titles
// =============================================================================

/// Decodes text left-to-right from crisp monospace glyphs (`=+xX0S8#@`) into
/// the final string. Respects `MediaQuery.disableAnimations`.
class DecodeText extends StatefulWidget {
  const DecodeText(
    this.text, {
    super.key,
    this.style,
    this.duration = const Duration(milliseconds: 900),
    this.delay = Duration.zero,
    this.charset = '=+xX0S8#@',
    this.textAlign,
  });

  final String text;
  final TextStyle? style;
  final Duration duration;
  final Duration delay;
  final String charset;
  final TextAlign? textAlign;

  @override
  State<DecodeText> createState() => _DecodeTextState();
}

class _DecodeTextState extends State<DecodeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _delayTimer = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      return Text(widget.text, style: widget.style, textAlign: widget.textAlign);
    }

    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_c.value);
        final target = widget.text;
        final revealedCount = (t * target.length).floor();
        final tick = (_c.value * 26).floor();
        final buf = StringBuffer();
        for (var i = 0; i < target.length; i++) {
          final ch = target[i];
          if (ch == ' ' || ch == '\n' || ch == '·' || i < revealedCount) {
            buf.write(ch);
          } else if (i <= revealedCount + 2 && _c.value > 0.02) {
            final idx = (i * 7 + tick * 5) % widget.charset.length;
            buf.write(widget.charset[idx]);
          } else {
            buf.write(' ');
          }
        }
        return Text(
          buf.toString(),
          style: widget.style,
          textAlign: widget.textAlign,
        );
      },
    );
  }
}

// =============================================================================
// 4. FilmGrainOverlay — Ultra-light static studio texture for app backgrounds
// =============================================================================

/// Subtle static micro-grain painted once inside a [RepaintBoundary] so the
/// warm obsidian / alabaster canvas feels tactile with 0 ongoing GPU cost.
class FilmGrainOverlay extends StatelessWidget {
  const FilmGrainOverlay({super.key, this.opacity = 0.032});

  final double opacity;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _StaticGrainPainter(
            color: (dark ? Colors.white : NoellyneColors.ink)
                .withValues(alpha: opacity),
          ),
        ),
      ),
    );
  }
}

class _StaticGrainPainter extends CustomPainter {
  const _StaticGrainPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0;
    final rng = math.Random(20261129);
    // ~900 fine deterministic specks across viewport — instant single drawPoints call
    final pts = <Offset>[];
    final count = ((size.width * size.height) / 380).clamp(400, 1200).toInt();
    for (var i = 0; i < count; i++) {
      pts.add(Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height));
    }
    canvas.drawPoints(ui.PointMode.points, pts, paint);
  }

  @override
  bool shouldRepaint(covariant _StaticGrainPainter old) => old.color != color;
}
