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
      return null;
    }
  }
}

/// Converts sRGB [Color] into OKLab `[L, a, b]`.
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

  static const List<Color> asciiHorizonLight = [
    Color(0xFFE88267),
    Color(0xFFFDE6DC),
    Color(0xFFF4A28C),
    Color(0xFFC85A3F),
  ];
}

// =============================================================================
// 1. NoellyneGrainient — Zero-rebuild, single-shader-instance 30fps GPU silk
// =============================================================================

class _GrainientStateData extends ChangeNotifier {
  double time = 0;
  double reveal = 1;
  double frameSeed = 0;
  Offset touchPos = Offset.zero;
  Offset touchVel = Offset.zero;
  Offset swirlPos = Offset.zero;
  double swirlAngle = 0;
  double swirlRadius = 0.22;

  void tick() => notifyListeners();
}

/// Silk-folded OKLab animated grain gradient with finger stir & tap swirl.
/// Uses a single reused [ui.FragmentShader] + [ChangeNotifier] repaint handle
/// (zero widget rebuilds, capped at 30fps -> ultra-low Mali GPU & CPU load).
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
  static const _frameIntervalSec = 1.0 / 30.0;

  late final Ticker _ticker;
  final _state = _GrainientStateData();
  ui.FragmentShader? _shader;

  Duration _lastElapsed = Duration.zero;
  double _accum = 0;
  double _grainClock = 0;
  double _swirlAge = 99;
  double _swirlDir = 1;
  Size _lastSize = const Size(360, 640);

  @override
  void initState() {
    super.initState();
    _state.reveal = widget.intro ? 0.0 : 1.0;
    _attachProgram(NoellyneShaderCache.grainient);
    if (_shader == null) {
      NoellyneShaderCache.warmUp().then((_) {
        if (mounted) _attachProgram(NoellyneShaderCache.grainient);
      });
    }
    _ticker = createTicker(_onTick)..start();
  }

  void _attachProgram(ui.FragmentProgram? program) {
    if (program == null || _shader != null) return;
    _shader = program.fragmentShader();
    if (mounted) setState(() {});
  }

  void _onTick(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? _frameIntervalSec
        : ((elapsed - _lastElapsed).inMicroseconds / 1e6).clamp(0.001, 0.06);
    _lastElapsed = elapsed;

    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      if (_state.reveal < 1) {
        _state.reveal = 1;
        _state.tick();
      }
      _ticker.stop();
      return;
    }

    _accum += dt;
    if (_accum < _frameIntervalSec) return;
    final step = _accum;
    _accum = 0;

    _state.time += step * widget.speed * 0.18;
    if (_state.reveal < 1) {
      _state.reveal = (_state.reveal + step / 1.45).clamp(0.0, 1.0);
    }
    _grainClock += step;
    if (_grainClock > 1 / 18) {
      _grainClock = 0;
      _state.frameSeed = (_state.frameSeed + 1) % 97;
    }

    final decay = math.exp(-step * 4.5);
    _state.touchVel =
        Offset(_state.touchVel.dx * decay, _state.touchVel.dy * decay);
    if (_swirlAge < 2.4) {
      _swirlAge += step;
      final k = (_swirlAge / 2.4).clamp(0.0, 1.0);
      final env = math.min(1.0, _swirlAge / 0.18) * (1 - k) * (1 - k);
      _state.swirlAngle = _swirlDir * 2.0 * env;
      _state.swirlRadius = 0.16 + 0.10 * math.min(1.0, _swirlAge / 0.5);
    } else {
      _state.swirlAngle = 0;
    }

    // Repaint ONLY the CustomPaint layer — zero widget tree rebuild!
    _state.tick();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _shader?.dispose();
    _state.dispose();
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
    _state.touchPos = _toAspectPos(d.localPosition);
    final dx = (d.delta.dx / math.max(1.0, _lastSize.height)) * 2.2;
    final dy = (-d.delta.dy / math.max(1.0, _lastSize.height)) * 2.2;
    _state.touchVel = Offset(
      (_state.touchVel.dx * 0.4 + dx).clamp(-0.35, 0.35),
      (_state.touchVel.dy * 0.4 + dy).clamp(-0.35, 0.35),
    );
  }

  void _onTapDown(TapDownDetails d) {
    if (!widget.interactive) return;
    HapticFeedback.selectionClick();
    _state.swirlPos = _toAspectPos(d.localPosition);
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
    final oklabStops = palette.map(_colorToOklab).toList(growable: false);

    Widget canvas = LayoutBuilder(
      builder: (context, constraints) {
        _lastSize = Size(
          constraints.maxWidth.isFinite ? constraints.maxWidth : 360,
          constraints.maxHeight.isFinite ? constraints.maxHeight : 640,
        );
        return RepaintBoundary(
          child: CustomPaint(
            painter: _GrainientPainter(
              shader: _shader,
              state: _state,
              colors: palette,
              oklabStops: oklabStops,
              flow: widget.flow,
              scale: widget.scale,
              silk: widget.silk,
              grain: widget.grainAmount,
              angleRad: widget.angle * math.pi / 180.0,
              bands: widget.bands,
              softness: widget.softness,
              contrast: widget.contrast,
              saturation: widget.saturation,
              lightMode: isLight,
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
    required this.shader,
    required this.state,
    required this.colors,
    required this.oklabStops,
    required this.flow,
    required this.scale,
    required this.silk,
    required this.grain,
    required this.angleRad,
    required this.bands,
    required this.softness,
    required this.contrast,
    required this.saturation,
    required this.lightMode,
  }) : super(repaint: state);

  final ui.FragmentShader? shader;
  final _GrainientStateData state;
  final List<Color> colors;
  final List<List<double>> oklabStops;
  final double flow;
  final double scale;
  final double silk;
  final double grain;
  final double angleRad;
  final double bands;
  final double softness;
  final double contrast;
  final double saturation;
  final bool lightMode;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final s = shader;
    if (s == null) {
      final fallback = Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: colors,
        ).createShader(rect);
      canvas.drawRect(rect, fallback);
      return;
    }

    s.setFloat(0, size.width);
    s.setFloat(1, size.height);
    s.setFloat(2, state.time);
    s.setFloat(3, state.reveal);
    s.setFloat(4, flow);
    s.setFloat(5, scale);
    s.setFloat(6, silk);
    s.setFloat(7, grain);
    s.setFloat(8, state.frameSeed);
    s.setFloat(9, angleRad);
    s.setFloat(10, bands);
    s.setFloat(11, softness);
    s.setFloat(12, contrast);
    s.setFloat(13, saturation);
    s.setFloat(14, lightMode ? 1.0 : 0.0);
    s.setFloat(15, state.touchPos.dx);
    s.setFloat(16, state.touchPos.dy);
    s.setFloat(17, state.touchVel.dx);
    s.setFloat(18, state.touchVel.dy);
    s.setFloat(19, state.swirlPos.dx);
    s.setFloat(20, state.swirlPos.dy);
    s.setFloat(21, state.swirlAngle);
    s.setFloat(22, state.swirlRadius);

    var slot = 23;
    for (var i = 0; i < 5; i++) {
      final lab = oklabStops[i];
      s.setFloat(slot++, lab[0]);
      s.setFloat(slot++, lab[1]);
      s.setFloat(slot++, lab[2]);
    }

    canvas.drawRect(rect, Paint()..shader = s);
  }

  @override
  bool shouldRepaint(covariant _GrainientPainter old) =>
      old.shader != shader ||
      old.lightMode != lightMode ||
      old.angleRad != angleRad;
}

// =============================================================================
// 2. NoellyneGradientAscii — Zero-rebuild 24fps GPU + Cached Monospace Matrix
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

class _AsciiStateData extends ChangeNotifier {
  double time = 0;
  double glyphTime = 0;
  double intro = 1;
  double frameSeed = 0;
  final List<_AsciiRipple> ripples = [];
  final List<_AsciiTrailPt> trail = [];

  void tick() => notifyListeners();
}

/// GPU OKLab horizon/eclipse shader layered with interactive decoding monospace
/// ASCII characters (` =+xX0S8#@`), flicker, film grain, and tap wave ripples.
/// Runs with a single reused [ui.FragmentShader] + zero-rebuild [ChangeNotifier]
/// at a silky 24fps cadence (zero ANR risk on any Android GPU).
class NoellyneGradientAscii extends StatefulWidget {
  const NoellyneGradientAscii({
    super.key,
    this.colors,
    this.shape = AsciiShape.horizon,
    this.characters = ' =+xX0S8#@',
    this.cellSize = 20.0,
    this.density = 0.80,
    this.glyphOpacity = 0.82,
    this.gradientOpacity = 0.92,
    this.flicker = 0.22,
    this.softness = 0.55,
    this.scale = 1.0,
    this.flow = 0.5,
    this.speed = 1.0,
    this.grain = 0.075,
    this.interactive = true,
    this.intro = true,
    this.renderBackgroundShader = true,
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

  /// Set false when layering glyphs directly over [NoellyneGrainient] so only
  /// one GPU fragment shader runs per screen.
  final bool renderBackgroundShader;
  final bool? lightMode;
  final Color? bottomFadeColor;
  final Widget? child;

  @override
  State<NoellyneGradientAscii> createState() => _NoellyneGradientAsciiState();
}

class _NoellyneGradientAsciiState extends State<NoellyneGradientAscii>
    with SingleTickerProviderStateMixin {
  static const _frameIntervalSec = 1.0 / 24.0;

  late final Ticker _ticker;
  final _state = _AsciiStateData();
  ui.FragmentShader? _shader;

  Duration _lastElapsed = Duration.zero;
  double _accum = 0;

  final Map<String, List<TextPainter>> _glyphCache = {};
  bool? _cachedLight;
  double? _cachedCell;

  static const _alphaBuckets = <double>[0.24, 0.48, 0.74, 0.96];

  @override
  void initState() {
    super.initState();
    _state.intro = widget.intro ? 0.0 : 1.0;
    if (widget.renderBackgroundShader) {
      _attachProgram(NoellyneShaderCache.gradientAscii);
      if (_shader == null) {
        NoellyneShaderCache.warmUp().then((_) {
          if (mounted) _attachProgram(NoellyneShaderCache.gradientAscii);
        });
      }
    }
    _ticker = createTicker(_onTick)..start();
  }

  void _attachProgram(ui.FragmentProgram? program) {
    if (program == null || _shader != null) return;
    _shader = program.fragmentShader();
    if (mounted) setState(() {});
  }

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
        ? _frameIntervalSec
        : ((elapsed - _lastElapsed).inMicroseconds / 1e6).clamp(0.001, 0.06);
    _lastElapsed = elapsed;

    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      if (_state.intro < 1) {
        _state.intro = 1;
        _state.tick();
      }
      _ticker.stop();
      return;
    }

    _accum += dt;
    if (_accum < _frameIntervalSec) return;
    final step = _accum;
    _accum = 0;

    _state.time += step * widget.speed * 0.5;
    _state.glyphTime += step * math.max(widget.speed, 0.2);
    if (_state.intro < 1) {
      _state.intro = (_state.intro + step / 1.9).clamp(0.0, 1.0);
    }
    _state.frameSeed = (_state.frameSeed + 1) % 97;

    for (final r in _state.ripples) {
      r.age += step;
    }
    _state.ripples.removeWhere((r) => r.age > 1.25);

    for (final pt in _state.trail) {
      pt.age += step;
    }
    _state.trail.removeWhere((pt) => pt.age > 0.75);

    _state.tick();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _shader?.dispose();
    _state.dispose();
    super.dispose();
  }

  void _handleTap(TapDownDetails d) {
    if (!widget.interactive) return;
    HapticFeedback.selectionClick();
    _state.ripples.insert(0, _AsciiRipple(d.localPosition));
    if (_state.ripples.length > 4) _state.ripples.removeLast();
  }

  void _handlePan(DragUpdateDetails d) {
    if (!widget.interactive) return;
    _state.trail.insert(0, _AsciiTrailPt(d.localPosition));
    if (_state.trail.length > 16) _state.trail.removeLast();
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
    final oklabStops = palette.map(_colorToOklab).toList(growable: false);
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
              shader: widget.renderBackgroundShader ? _shader : null,
              renderBackground: widget.renderBackgroundShader,
              state: _state,
              colors: palette,
              oklabStops: oklabStops,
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
              lightMode: isLight,
              glyphCache: _glyphCache,
            ),
          ),
        ),
        if (widget.bottomFadeColor != null &&
            widget.bottomFadeColor != Colors.transparent)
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
    required this.shader,
    required this.renderBackground,
    required this.state,
    required this.colors,
    required this.oklabStops,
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
    required this.lightMode,
    required this.glyphCache,
  }) : super(repaint: state);

  final ui.FragmentShader? shader;
  final bool renderBackground;
  final _AsciiStateData state;
  final List<Color> colors;
  final List<List<double>> oklabStops;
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
  final bool lightMode;
  final Map<String, List<TextPainter>> glyphCache;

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
        final arch = -0.17 - 0.2 * x * x + 0.02 * math.sin(state.time * 0.6);
        final soft = 0.05 + 0.17 * softness;
        final edge = py - arch;
        return _smoothstep(-soft, 0.55, edge);
      case AsciiShape.pinch:
        final span = 0.5 * math.max(aspect, 0.75);
        final x = px / span;
        final sway = 0.02 * math.sin(x * 1.7 + state.time * 0.55);
        final width = (0.14 + 0.22 * x * x) * (0.85 + 0.35 * softness);
        final y = (py - sway).abs() / width;
        return math.exp(-math.pow(y, 2.2)) *
            (0.45 + 0.55 * math.exp(-x * x * 1.8));
      case AsciiShape.rise:
        final wide = math.max(aspect, 0.9);
        final cx = 0.05 * math.sin(state.time * 0.45) * wide;
        final dx = (px - cx) / (0.82 * wide);
        final dy = (py + 0.7) / 0.64;
        final d = math.sqrt(dx * dx + dy * dy);
        return (1.0 - d).clamp(0.0, 1.0);
      case AsciiShape.eclipse:
        final fit = math.min(1.0, aspect * 1.25);
        final r = 0.23 * fit;
        final d = math.sqrt(px * px + py * py) - r;
        final reach = (0.08 + 0.08 * softness) * fit;
        return _smoothstep(-0.01, 0.02, d) *
            math.exp(-math.max(d, 0.0) / reach);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (renderBackground) {
      final s = shader;
      if (s != null) {
        s.setFloat(0, size.width);
        s.setFloat(1, size.height);
        s.setFloat(2, state.time);
        s.setFloat(3, state.intro);
        s.setFloat(4, shape.index.toDouble());
        s.setFloat(5, softness);
        s.setFloat(6, scale);
        s.setFloat(7, flow);
        s.setFloat(8, grain);
        s.setFloat(9, state.frameSeed);
        s.setFloat(10, gradientOpacity);
        s.setFloat(11, lightMode ? 1.0 : 0.0);
        var slot = 12;
        for (var i = 0; i < 4; i++) {
          final lab = oklabStops[i];
          s.setFloat(slot++, lab[0]);
          s.setFloat(slot++, lab[1]);
          s.setFloat(slot++, lab[2]);
        }
        canvas.drawRect(rect, Paint()..shader = s);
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
    }

    if (glyphOpacity <= 0.01 || characters.isEmpty) return;
    final cellH = cellSize.clamp(12.0, 40.0);
    final cellW = cellH * 0.64;
    final cols = (size.width / cellW).ceil();
    final rows = (size.height / cellH).ceil();
    final offX = (size.width - cols * cellW) * 0.5;
    final offY = (size.height - rows * cellH) * 0.5;
    final aspect = size.width / math.max(1.0, size.height);
    final charCount = characters.length;
    final frameTick = (state.glyphTime * 14.0).floorToDouble();

    for (var r = 0; r < rows; r++) {
      final cy = offY + (r + 0.5) * cellH;
      final v = 1.0 - (cy / math.max(1.0, size.height));
      for (var c = 0; c < cols; c++) {
        final cx = offX + (c + 0.5) * cellW;
        final u = cx / math.max(1.0, size.width);

        final luma = _fieldLuma(u, v, aspect);
        if (luma < 0.08) continue;

        final revealOrder = (1.0 - v).clamp(0.0, 1.0);
        final reveal = _smoothstep(0.0, 0.45, state.intro * 1.45 - revealOrder);
        if (reveal <= 0.02) continue;

        final pick = _hash12(c.toDouble(), r.toDouble());
        final level = _hash12(c * 1.73 + 4.1, r * 1.73 + 4.1);
        final tick = (state.glyphTime * 7.0 + level * 7.0).floorToDouble();
        final wobble =
            (_hash12(c * 2.31 + tick * 17.7, r * 2.31 + tick * 11.3) - 0.5) *
                flicker *
                0.42;
        final tone = (math.pow(luma, 0.78) + wobble).clamp(0.0, 1.0);

        if (pick > density * (0.45 + 0.55 * (0.3 + tone * 1.1))) continue;

        double scramble = 1.0 - reveal;
        for (final pt in state.trail) {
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
        for (final rp in state.ripples) {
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
                _smoothstep(0.06, 0.28, luma) *
                (0.45 + 0.55 * level))
            .clamp(0.0, 1.0);
        if (alpha < 0.10) continue;

        final bucketIdx = (alpha * (buckets.length - 1))
            .round()
            .clamp(0, buckets.length - 1);
        final tp = buckets[bucketIdx];
        tp.paint(canvas, Offset(cx - tp.width * 0.5, cy - tp.height * 0.5));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GradientAsciiPainter old) =>
      old.shader != shader ||
      old.lightMode != lightMode ||
      old.renderBackground != renderBackground;
}

// =============================================================================
// 3. DecodeText — Editorial ASCII-decode letter reveal for Splash & Hero titles
// =============================================================================

class DecodeText extends StatefulWidget {
  const DecodeText(
    this.text, {
    super.key,
    this.style,
    this.duration = const Duration(milliseconds: 820),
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
        final tick = (_c.value * 20).floor();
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
// 4. FilmGrainOverlay — Ultra-light static studio texture (220 pts, 0 idle GPU)
// =============================================================================

class FilmGrainOverlay extends StatelessWidget {
  const FilmGrainOverlay({super.key, this.opacity = 0.03});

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
    final pts = List<Offset>.generate(
      220,
      (_) => Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height),
      growable: false,
    );
    canvas.drawPoints(ui.PointMode.points, pts, paint);
  }

  @override
  bool shouldRepaint(covariant _StaticGrainPainter old) => old.color != color;
}
