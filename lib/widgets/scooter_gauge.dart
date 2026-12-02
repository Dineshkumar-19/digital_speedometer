import 'dart:math' as math;

import 'package:flutter/material.dart';

class ScooterSpeedometerGauge extends StatelessWidget {
  final double speedKmh;
  final double totalKm;
  final double tripAKm;
  final double tripBKm;
  final Duration rideDuration;
  final bool isTracking;
  final bool isOilDue;
  final VoidCallback onEditOdometer;
  final VoidCallback onResetTripA;
  final VoidCallback onResetTripB;

  const ScooterSpeedometerGauge({
    super.key,
    required this.speedKmh,
    required this.totalKm,
    required this.tripAKm,
    required this.tripBKm,
    required this.rideDuration,
    required this.isTracking,
    required this.isOilDue,
    required this.onEditOdometer,
    required this.onResetTripA,
    required this.onResetTripB,
  });

  String _formatDuration(Duration d) {
    final int hours = d.inHours;
    final int minutes = d.inMinutes.remainder(60);
    final int seconds = d.inSeconds.remainder(60);
    if (hours > 0) {
      return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
    }
    return '${minutes.toString().padLeft(2, '0')}m ${seconds.toString().padLeft(2, '0')}s';
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: speedKmh.clamp(0.0, 120.0)),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      builder: (context, animatedSpeed, _) {
        final Color speedGlowColor = animatedSpeed < 60
            ? const Color(0xFF00F0FF)
            : (animatedSpeed < 85 ? Colors.amberAccent : Colors.redAccent);

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          decoration: BoxDecoration(
            gradient: const RadialGradient(
              center: Alignment(0, -0.1),
              radius: 0.95,
              colors: [Color(0xFF1E2530), Color(0xFF0D1015)],
            ),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: isTracking
                  ? const Color(0xFF00F0FF).withValues(alpha: 0.5)
                  : Colors.white12,
              width: 2,
            ),
            boxShadow: [
              BoxShadow(
                color: isTracking
                    ? const Color(0xFF00F0FF).withValues(alpha: 0.12)
                    : Colors.black45,
                blurRadius: 24,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            children: [
              // Top Tell-Tale Indicators
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _IndicatorBadge(
                      icon: Icons.gps_fixed_rounded,
                      label: isTracking ? 'GPS LOCKED' : 'STANDBY',
                      active: isTracking,
                      activeColor: const Color(0xFF00F0FF),
                    ),
                    _IndicatorBadge(
                      icon: Icons.oil_barrel_rounded,
                      label: isOilDue ? 'OIL DUE' : 'OIL OK',
                      active: isOilDue,
                      activeColor: Colors.orangeAccent,
                    ),
                  ],
                ),
              ),

              // Analog + Digital Dial Canvas
              SizedBox(
                height: 225,
                width: 250,
                child: CustomPaint(
                  painter: _SpeedometerPainter(
                    speed: animatedSpeed,
                    maxSpeed: 120.0,
                  ),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            animatedSpeed.round().toString(),
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 62,
                              fontWeight: FontWeight.w900,
                              height: 1.0,
                              letterSpacing: -2,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              shadows: [
                                if (animatedSpeed > 0)
                                  Shadow(
                                    color: speedGlowColor.withValues(
                                      alpha: 0.55,
                                    ),
                                    blurRadius: 18,
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'km/h',
                            style: TextStyle(
                              color: speedGlowColor,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.5,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: const Color(0xFF00F0FF)
                                    .withValues(alpha: 0.25),
                              ),
                            ),
                            child: const Text(
                              'BY DINESH',
                              style: TextStyle(
                                color: Colors.white60,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 2.0,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Master ODO Drum
              InkWell(
                onTap: onEditOdometer,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF080A0D),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'ODO',
                        style: TextStyle(
                          color: Colors.white38,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        totalKm.toStringAsFixed(1).padLeft(7, '0'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 3.0,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'km',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.edit,
                        color: Color(0xFF00F0FF),
                        size: 14,
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 10),

              // Trip A, Drive Time & Trip B Row
              Row(
                children: [
                  Expanded(
                    child: _TripCounterBox(
                      label: 'TRIP A',
                      value: '${tripAKm.toStringAsFixed(1)} km',
                      onReset: onResetTripA,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A0D12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const Text(
                            'DRIVE TIME',
                            style: TextStyle(
                              color: Colors.white38,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatDuration(rideDuration),
                            style: TextStyle(
                              color: isTracking
                                  ? Colors.greenAccent
                                  : Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _TripCounterBox(
                      label: 'TRIP B',
                      value: '${tripBKm.toStringAsFixed(1)} km',
                      onReset: onResetTripB,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TripCounterBox extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onReset;

  const _TripCounterBox({
    required this.label,
    required this.value,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0D12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white38,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF00F0FF),
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: onReset,
            borderRadius: BorderRadius.circular(6),
            child: const Padding(
              padding: EdgeInsets.all(2.0),
              child: Icon(
                Icons.refresh_rounded,
                color: Colors.white54,
                size: 16,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IndicatorBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;

  const _IndicatorBadge({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? activeColor : Colors.white24;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 15),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.0,
          ),
        ),
      ],
    );
  }
}

class _SpeedometerPainter extends CustomPainter {
  final double speed;
  final double maxSpeed;

  _SpeedometerPainter({required this.speed, required this.maxSpeed});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2 + 10);
    final radius = math.min(size.width, size.height) * 0.45;

    const double startAngle = 150 * math.pi / 180;
    const double sweepAngle = 240 * math.pi / 180;

    final bezelPaint = Paint()
      ..color = Colors.white10
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(center, radius + 10, bezelPaint);

    final bgArcPaint = Paint()
      ..color = Colors.white10
      ..style = PaintingStyle.stroke
      ..strokeWidth = 13
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepAngle,
      false,
      bgArcPaint,
    );

    final double speedRatio = (speed / maxSpeed).clamp(0.0, 1.0);
    final Color activeColor = speed < 60
        ? const Color(0xFF00F0FF)
        : (speed < 85 ? Colors.amberAccent : Colors.redAccent);

    final activeArcPaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 13
      ..strokeCap = StrokeCap.round;

    if (speedRatio > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweepAngle * speedRatio,
        false,
        activeArcPaint,
      );
    }

    final textPainter = TextPainter(textDirection: TextDirection.ltr);
    const int totalTicks = 24;

    for (int i = 0; i <= totalTicks; i++) {
      final double fraction = i / totalTicks;
      final double angle = startAngle + (sweepAngle * fraction);
      final bool isMajor = i % 4 == 0;

      final double outerTickR = radius - 11;
      final double innerTickR = isMajor ? radius - 22 : radius - 16;

      final p1 = Offset(
        center.dx + outerTickR * math.cos(angle),
        center.dy + outerTickR * math.sin(angle),
      );
      final p2 = Offset(
        center.dx + innerTickR * math.cos(angle),
        center.dy + innerTickR * math.sin(angle),
      );

      final tickPaint = Paint()
        ..color = (fraction <= speedRatio && speed > 0)
            ? activeColor
            : (isMajor ? Colors.white70 : Colors.white24)
        ..strokeWidth = isMajor ? 2.5 : 1.5
        ..strokeCap = StrokeCap.round;

      canvas.drawLine(p1, p2, tickPaint);

      if (isMajor) {
        final int labelSpeed = (i * 5);
        textPainter.text = TextSpan(
          text: '$labelSpeed',
          style: TextStyle(
            color: labelSpeed >= 90 ? Colors.redAccent : Colors.white70,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        );
        textPainter.layout();

        final double textR = radius - 35;
        final textOffset = Offset(
          center.dx + textR * math.cos(angle) - textPainter.width / 2,
          center.dy + textR * math.sin(angle) - textPainter.height / 2,
        );
        textPainter.paint(canvas, textOffset);
      }
    }

    final double needleAngle = startAngle + (sweepAngle * speedRatio);
    final needleTip = Offset(
      center.dx + (radius - 9) * math.cos(needleAngle),
      center.dy + (radius - 9) * math.sin(needleAngle),
    );
    final needleTail = Offset(
      center.dx - 14 * math.cos(needleAngle),
      center.dy - 14 * math.sin(needleAngle),
    );

    final needlePaint = Paint()
      ..color = Colors.redAccent
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(needleTail, needleTip, needlePaint);

    canvas.drawCircle(center, 7, Paint()..color = const Color(0xFF2B3240));
    canvas.drawCircle(center, 3.5, Paint()..color = Colors.redAccent);
  }

  @override
  bool shouldRepaint(covariant _SpeedometerPainter oldDelegate) {
    return oldDelegate.speed != speed;
  }
}
