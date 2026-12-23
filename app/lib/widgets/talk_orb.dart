import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

class TalkOrb extends StatefulWidget {
  const TalkOrb({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.icon,
    this.onTap,
    this.recording = false,
    this.microphoneLevel,
    this.size = 300,
  });

  final String label;
  final String semanticLabel;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool recording;
  final double? microphoneLevel;
  final double size;

  @override
  State<TalkOrb> createState() => _TalkOrbState();
}

class _TalkOrbState extends State<TalkOrb>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  bool _appActive = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appActive = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateAnimation();
  }

  @override
  void didUpdateWidget(covariant TalkOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateAnimation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    _updateAnimation();
  }

  void _updateAnimation() {
    final shouldAnimate =
        _appActive &&
        (!widget.recording || widget.microphoneLevel == null) &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.of(context).disableAnimations;
    if (shouldAnimate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldAnimate && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final buttonSize = widget.size * 0.72;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(widget.size),
              painter: _OrbPainter(
                progress: _controller.value,
                recording: widget.recording,
                level: widget.microphoneLevel,
              ),
            ),
            Semantics(
              button: true,
              label: widget.semanticLabel,
              enabled: widget.onTap != null,
              child: Material(
                color: AppColors.bright,
                shape: const CircleBorder(
                  side: BorderSide(color: AppColors.deep, width: 3),
                ),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: widget.onTap,
                  child: SizedBox(
                    width: buttonSize,
                    height: buttonSize,
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.icon != null) ...[
                              Icon(
                                widget.icon,
                                size: widget.size * 0.17,
                                color: AppColors.deep,
                              ),
                              if (widget.label.isNotEmpty)
                                const SizedBox(height: 6),
                            ],
                            if (widget.label.isNotEmpty)
                              Text(
                                widget.label,
                                textAlign: TextAlign.center,
                                style: AppTheme.text(
                                  18,
                                  weight: FontWeight.w800,
                                  color: AppColors.deep,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrbPainter extends CustomPainter {
  const _OrbPainter({
    required this.progress,
    required this.recording,
    this.level,
  });

  final double progress;
  final bool recording;
  final double? level;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final scale = size.width / 300;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 * scale;
    for (var index = 0; index < 2; index++) {
      final phase = (progress + index * 0.5) % 1;
      ring.color = AppColors.bright.withValues(
        alpha: recording ? 0.16 : (1 - phase) * 0.25,
      );
      canvas.drawCircle(center, (108 + 30 * phase) * scale, ring);
    }

    for (var index = 0; index < 48; index++) {
      final angle = -math.pi / 2 + index * (2 * math.pi / 48);
      final baseline = 13 + ((index * 37) % 25);
      final breathe = recording && level != null
          ? 0.0
          : (recording ? 8 : 4) *
                math.sin(2 * math.pi * progress + index * 0.45);
      final microphone = recording && level != null
          ? 24 * level!.clamp(0, 1)
          : 0.0;
      final length = (baseline + breathe + microphone) * scale;
      final start = 113 * scale;
      final end = start + length;
      final paint = Paint()
        ..color = index % 5 == 0 ? AppColors.highlight : AppColors.wave
        ..strokeWidth = 6 * scale
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(
          center.dx + math.cos(angle) * start,
          center.dy + math.sin(angle) * start,
        ),
        Offset(
          center.dx + math.cos(angle) * end,
          center.dy + math.sin(angle) * end,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OrbPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.recording != recording ||
      oldDelegate.level != level;
}
