import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:itoju_mobile/core/colors/colors.dart';

/// Which illustration to show.
enum OnboardingArtKind { symptoms, triggers, calm }

/// The animated pictures on the welcome slides. Drawn in code, so there is
/// nothing to download, and they stand still for anyone who has animations
/// turned off in their phone's accessibility settings.
class OnboardingArt extends StatefulWidget {
  const OnboardingArt(this.kind, {super.key});

  final OnboardingArtKind kind;

  @override
  State<OnboardingArt> createState() => _OnboardingArtState();
}

class _OnboardingArtState extends State<OnboardingArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(seconds: switch (widget.kind) {
      OnboardingArtKind.symptoms => 5,
      OnboardingArtKind.triggers => 8,
      OnboardingArtKind.calm => 6,
    }),
  );

  /// Where in its loop each picture rests when it is not moving: the chart
  /// fully drawn, the web mid-spin, the rings spread out.
  double get _restAt => switch (widget.kind) {
        OnboardingArtKind.symptoms => 0.8,
        OnboardingArtKind.triggers => 0.12,
        OnboardingArtKind.calm => 0.4,
      };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
      _c.value = _restAt;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String get _label => switch (widget.kind) {
        OnboardingArtKind.symptoms => 'A chart line trending down as symptoms ease',
        OnboardingArtKind.triggers => 'Food, sleep, medication and activity linked to how you feel',
        OnboardingArtKind.calm => 'Calm rings spreading out from a heart',
      };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: _label,
      image: true,
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) => CustomPaint(
              size: Size.infinite,
              painter: switch (widget.kind) {
                OnboardingArtKind.symptoms => _SymptomsPainter(_c.value),
                OnboardingArtKind.triggers => _TriggersPainter(_c.value),
                OnboardingArtKind.calm => _CalmPainter(_c.value),
              },
            ),
          ),
        ),
      ),
    );
  }
}

const _purple = AppColors.primaryColorPurple;
const _gold = AppColors.goldenYellow;

double _clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

void _icon(Canvas canvas, IconData icon, Offset center, double size, Color color) {
  final tp = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontSize: size,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: color,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
}

/// A line that draws itself and trends down, with a dot for each day logged.
class _SymptomsPainter extends CustomPainter {
  _SymptomsPainter(this.t);
  final double t;

  // x, y (0 = top). Symptoms ease as the days go by, so the line trends down.
  static const _pts = [
    Offset(0.00, 0.30),
    Offset(0.17, 0.52),
    Offset(0.34, 0.38),
    Offset(0.51, 0.64),
    Offset(0.68, 0.52),
    Offset(0.84, 0.76),
    Offset(1.00, 0.86),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final pad = size.width * 0.08;
    final chart = Rect.fromLTRB(pad, size.height * 0.16, size.width - pad, size.height * 0.84);
    // Fade the whole thing out at the end of the loop, then start again.
    final fade = t > 0.9 ? _clamp01((1 - t) / 0.1) : 1.0;

    final grid = Paint()
      ..color = _purple.withValues(alpha: 0.10 * fade)
      ..strokeWidth = 1.5;
    for (var i = 0; i <= 3; i++) {
      final y = chart.top + chart.height * i / 3;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), grid);
    }

    final points = [for (final p in _pts) Offset(chart.left + p.dx * chart.width, chart.top + p.dy * chart.height)];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final mid = (a.dx + b.dx) / 2;
      path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }

    final p = Curves.easeInOut.transform(_clamp01(t / 0.75));
    final metric = path.computeMetrics().first;
    final drawn = metric.extractPath(0, metric.length * p);
    final head = metric.getTangentForOffset(metric.length * p)?.position ?? points.first;

    if (p > 0) {
      final area = Path.from(drawn)
        ..lineTo(head.dx, chart.bottom)
        ..lineTo(points.first.dx, chart.bottom)
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_purple.withValues(alpha: 0.20 * fade), _purple.withValues(alpha: 0)],
          ).createShader(chart),
      );
      canvas.drawPath(
        drawn,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = _purple.withValues(alpha: fade),
      );
    }

    // A dot appears as the line reaches each day.
    for (var i = 0; i < points.length; i++) {
      final reach = _clamp01((p * (points.length - 1) - i) * 2 + 0.5);
      if (reach <= 0) continue;
      canvas.drawCircle(points[i], 9 * reach, Paint()..color = Colors.white.withValues(alpha: fade));
      canvas.drawCircle(
        points[i],
        6.5 * reach,
        Paint()..color = (i == points.length - 1 ? _gold : _purple).withValues(alpha: fade),
      );
    }

    // A soft ring pulses at the newest point once the line is complete.
    if (t > 0.75 && t < 0.9) {
      final k = (t - 0.75) / 0.15;
      canvas.drawCircle(
        points.last,
        8 + 22 * k,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = _gold.withValues(alpha: 0.7 * (1 - k)),
      );
    }
  }

  @override
  bool shouldRepaint(_SymptomsPainter old) => old.t != t;
}

/// Everyday things orbiting you, one lighting up at a time: the habits that
/// may be linked to how you feel.
class _TriggersPainter extends CustomPainter {
  _TriggersPainter(this.t);
  final double t;

  static const _icons = [
    Icons.restaurant_rounded,
    Icons.bedtime_rounded,
    Icons.medication_rounded,
    Icons.directions_run_rounded,
    Icons.water_drop_rounded,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) * 0.36;
    final spin = t * 2 * math.pi;
    final n = _icons.length;
    // Which link is carrying a signal right now, and how far along it is.
    final slot = t * n;
    final active = slot.floor() % n;
    final along = slot - slot.floor();

    // An orbit ring.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = _purple.withValues(alpha: 0.12),
    );

    final spots = [
      for (var i = 0; i < n; i++)
        c + Offset(math.cos(spin + i * 2 * math.pi / n - math.pi / 2), math.sin(spin + i * 2 * math.pi / n - math.pi / 2)) * r,
    ];

    for (var i = 0; i < n; i++) {
      final on = i == active;
      canvas.drawLine(
        c,
        spots[i],
        Paint()
          ..strokeWidth = on ? 3 : 1.5
          ..strokeCap = StrokeCap.round
          ..color = (on ? _gold : _purple).withValues(alpha: on ? 0.9 : 0.18),
      );
    }
    // The signal travelling in to the centre.
    final from = spots[active];
    canvas.drawCircle(
      Offset.lerp(from, c, Curves.easeIn.transform(along))!,
      6,
      Paint()..color = _gold,
    );

    // The centre pulses when a signal lands.
    final pulse = along > 0.8 ? (along - 0.8) / 0.2 : 0.0;
    final cr = math.min(size.width, size.height) * 0.13 * (1 + 0.12 * math.sin(pulse * math.pi));
    canvas.drawCircle(c, cr * 1.5, Paint()..color = _purple.withValues(alpha: 0.10));
    canvas.drawCircle(c, cr, Paint()..color = _purple);
    _icon(canvas, Icons.favorite_rounded, c, cr * 0.95, Colors.white);

    for (var i = 0; i < n; i++) {
      final on = i == active;
      final br = math.min(size.width, size.height) * 0.085 * (on ? 1.12 : 1);
      canvas.drawCircle(spots[i], br + 3, Paint()..color = Colors.white);
      canvas.drawCircle(spots[i], br, Paint()..color = on ? AppColors.opaqueYellow : AppColors.opaquePurple);
      _icon(canvas, _icons[i], spots[i], br * 1.15, on ? _gold : _purple);
    }
  }

  @override
  bool shouldRepaint(_TriggersPainter old) => old.t != t;
}

/// Rings that spread outward from a heart, like a slow breath, with a few
/// sparks drifting up.
class _CalmPainter extends CustomPainter {
  _CalmPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final m = math.min(size.width, size.height);

    for (var i = 0; i < 4; i++) {
      final phase = (t * 1.0 + i / 4) % 1;
      canvas.drawCircle(
        c,
        m * (0.15 + 0.35 * phase),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = _purple.withValues(alpha: 0.28 * (1 - phase)),
      );
    }

    // Breathes in and out.
    final breath = 1 + 0.07 * math.sin(t * 2 * math.pi * 2);
    canvas.drawCircle(c, m * 0.17 * breath * 1.45, Paint()..color = _purple.withValues(alpha: 0.10));
    canvas.drawCircle(c, m * 0.17 * breath, Paint()..color = _purple);
    _icon(canvas, Icons.favorite_rounded, c, m * 0.17 * breath * 1.05, Colors.white);

    for (var i = 0; i < 6; i++) {
      final phase = (t * 0.8 + i * 0.17) % 1;
      final x = c.dx + (i - 2.5) * m * 0.13 + math.sin((phase + i) * 2 * math.pi) * m * 0.02;
      final y = c.dy + m * 0.44 - phase * m * 0.9;
      canvas.drawCircle(
        Offset(x, y),
        3 + (i % 3),
        Paint()..color = _gold.withValues(alpha: 0.75 * math.sin(phase * math.pi)),
      );
    }
  }

  @override
  bool shouldRepaint(_CalmPainter old) => old.t != t;
}
