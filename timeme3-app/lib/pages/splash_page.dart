import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/app_fonts.dart';
import '../theme/app_palette.dart';

/// Shows [SplashPage] over [child] for [duration] when the app starts, then
/// fades it away. [child] is built straight away underneath, so saved data
/// loads while the splash is on screen.
class SplashGate extends StatefulWidget {
  const SplashGate({
    super.key,
    required this.child,
    this.duration = const Duration(seconds: 4),
  });

  final Widget child;
  final Duration duration;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  static const _fadeOut = Duration(milliseconds: 450);

  Timer? _timer;
  bool _fading = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    // Count the 4 seconds from when the splash is actually on the display:
    // frame timings arrive once a frame has been drawn to the screen, which
    // on a cold start can be seconds after the frame was built.
    SchedulerBinding.instance.addTimingsCallback(_onFrameDrawn);
    // In case timings never arrive, start counting anyway.
    _fallback = Timer(const Duration(seconds: 6), _startCountdown);
  }

  Timer? _fallback;

  void _onFrameDrawn(List<FrameTiming> timings) => _startCountdown();

  void _startCountdown() {
    SchedulerBinding.instance.removeTimingsCallback(_onFrameDrawn);
    _fallback?.cancel();
    if (_timer != null || !mounted) return;
    _timer = Timer(widget.duration, () {
      if (mounted) setState(() => _fading = true);
    });
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onFrameDrawn);
    _fallback?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (!_done)
          Positioned.fill(
            // Taps wait until the splash has gone.
            child: AbsorbPointer(
              absorbing: !_fading,
              child: AnimatedOpacity(
                opacity: _fading ? 0 : 1,
                duration: _fadeOut,
                onEnd: () {
                  if (_fading && mounted) setState(() => _done = true);
                },
                child: const SplashPage(),
              ),
            ),
          ),
      ],
    );
  }
}

/// "Welcome to TimeMe. Don't Just Travel." in the brand fonts and the
/// current light/dark palette.
class SplashPage extends StatelessWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.palette;
    return Material(
      color: p.page,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0.72, -0.7),
            radius: 1.2,
            colors: [p.chromeGlow, p.chromeGlow.withAlpha(0)],
          ),
        ),
        child: SafeArea(
          child: Center(
            // No fade-in: the text is readable for the whole 4 seconds.
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Welcome to',
                      style: TextStyle(
                        color: p.text,
                        fontFamily: AppFonts.display,
                        fontSize: 34,
                        fontWeight: FontWeight.w500,
                        height: 1,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'TimeMe',
                      style: TextStyle(
                        color: p.accent,
                        fontFamily: AppFonts.logo,
                        fontSize: 78,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                        height: 1.05,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      "Don't Just Travel.",
                      style: TextStyle(
                        color: p.muted,
                        fontFamily: AppFonts.display,
                        fontSize: 32,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
