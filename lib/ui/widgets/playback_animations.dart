import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/l10n/app_strings.dart';
import '../theme/metro_theme.dart';

/// Deterministic sharp-edged Metro spectrum visualizer modulated by live [eqBands],
/// [speed], and [trackSeed]. Stops ticking when paused or under reduced motion.
class MetroSpectrumVisualizer extends StatefulWidget {
  const MetroSpectrumVisualizer({
    super.key,
    required this.color,
    required this.isPlaying,
    this.trackSeed = '',
    this.eqBands = const [],
    this.speed = 1.0,
    this.barCount = 24,
    this.height = 28.0,
  });

  final Color color;
  final bool isPlaying;
  final String trackSeed;
  final List<double> eqBands;
  final double speed;
  final int barCount;
  final double height;

  @override
  State<MetroSpectrumVisualizer> createState() => _MetroSpectrumVisualizerState();
}

class _MetroSpectrumVisualizerState extends State<MetroSpectrumVisualizer>
    with TickerProviderStateMixin {
  late final AnimationController _phaseCtrl;
  late final AnimationController _energyCtrl;

  @override
  void initState() {
    super.initState();
    _phaseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    _energyCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: widget.isPlaying ? 1.0 : 0.0,
    );
    if (widget.isPlaying) {
      _phaseCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(MetroSpectrumVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      if (widget.isPlaying) {
        if (!_phaseCtrl.isAnimating) _phaseCtrl.repeat();
        _energyCtrl.forward();
      } else {
        _energyCtrl.reverse().then((_) {
          if (mounted && !widget.isPlaying) _phaseCtrl.stop();
        });
      }
    }
  }

  @override
  void dispose() {
    _phaseCtrl.dispose();
    _energyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.disableAnimationsOf(context);
    if (disable && _phaseCtrl.isAnimating) {
      _phaseCtrl.stop();
    }
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: AnimatedBuilder(
          animation: Listenable.merge([_phaseCtrl, _energyCtrl]),
          builder: (context, _) {
            final energy = disable ? (widget.isPlaying ? 0.55 : 0.14) : _energyCtrl.value;
            final phase = disable ? 0.0 : _phaseCtrl.value * math.pi * 2 * widget.speed.clamp(0.5, 2.0);
            return CustomPaint(
              painter: _SpectrumPainter(
                color: widget.color,
                barCount: widget.barCount,
                phase: phase,
                energy: energy,
                seed: widget.trackSeed.hashCode,
                eqBands: widget.eqBands,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter({
    required this.color,
    required this.barCount,
    required this.phase,
    required this.energy,
    required this.seed,
    required this.eqBands,
  });

  final Color color;
  final int barCount;
  final double phase;
  final double energy;
  final int seed;
  final List<double> eqBands;

  @override
  void paint(Canvas canvas, Size size) {
    if (barCount <= 0 || size.width <= 0 || size.height <= 0) return;
    final gap = barCount > 12 ? 2.5 : 2.0;
    final barW = math.max(1.5, (size.width - gap * (barCount - 1)) / barCount);
    final fillPaint = Paint()..color = color.withValues(alpha: 0.80);
    final capPaint = Paint()..color = color.withValues(alpha: 0.96);

    for (var i = 0; i < barCount; i++) {
      final norm = barCount > 1 ? i / (barCount - 1) : 0.5;
      final eqIdx = (norm * 9).round().clamp(0, 9);
      final eqBoost = eqBands.length > eqIdx ? (0.65 + eqBands[eqIdx] * 0.70) : 1.0;

      final s1 = ((seed + i * 37) % 17) / 17.0 * math.pi * 2;
      final s2 = ((seed + i * 91) % 23) / 23.0 * math.pi * 2;
      final w1 = 0.5 + 0.5 * math.sin(phase * (1.0 + (i % 3) * 0.5) + s1);
      final w2 = 0.5 + 0.5 * math.sin(phase * (2.0 + (i % 2) * 0.5) + s2);
      final envelope = 0.68 + 0.32 * math.sin(norm * math.pi);
      final dynamicH = (0.14 + (0.66 * w1 + 0.20 * w2) * envelope * eqBoost).clamp(0.12, 1.0);
      final hFrac = 0.12 + (dynamicH - 0.12) * energy;

      final barH = math.max(2.0, size.height * hFrac);
      final x = i * (barW + gap);
      final y = size.height - barH;
      canvas.drawRect(Rect.fromLTWH(x, y, barW, barH), fillPaint);

      if (energy > 0.08 && barH > 4.0) {
        final capY = math.max(0.0, y - 3.0);
        canvas.drawRect(Rect.fromLTWH(x, capY, barW, 2.0), capPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SpectrumPainter old) =>
      old.phase != phase ||
      old.energy != energy ||
      old.color != color ||
      old.seed != seed ||
      old.barCount != barCount;
}

/// Hero cover art frame with a breathing geometric accent border, directional track-swap
/// slide transition, top buffering shimmer bar, and optional bottom spectrum visualizer.
class MetroCoverPulseFrame extends StatefulWidget {
  const MetroCoverPulseFrame({
    super.key,
    required this.colors,
    required this.trackId,
    required this.thumbnailUrl,
    required this.isPlaying,
    required this.isBuffering,
    this.slideDirection = 1,
    this.eqBands = const [],
    this.speed = 1.0,
    this.showSpectrum = true,
  });

  final MetroColors colors;
  final String trackId;
  final String thumbnailUrl;
  final bool isPlaying;
  final bool isBuffering;
  final int slideDirection;
  final List<double> eqBands;
  final double speed;
  final bool showSpectrum;

  @override
  State<MetroCoverPulseFrame> createState() => _MetroCoverPulseFrameState();
}

class _MetroCoverPulseFrameState extends State<MetroCoverPulseFrame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    if (widget.isPlaying || widget.isBuffering) {
      _pulseCtrl.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(MetroCoverPulseFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldTick = widget.isPlaying || widget.isBuffering;
    if (shouldTick && !_pulseCtrl.isAnimating) {
      _pulseCtrl.repeat(reverse: true);
    } else if (!shouldTick && _pulseCtrl.isAnimating) {
      _pulseCtrl.stop();
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final disable = MediaQuery.disableAnimationsOf(context);
    if (disable && _pulseCtrl.isAnimating) _pulseCtrl.stop();

    final dir = widget.slideDirection >= 0 ? 1.0 : -1.0;

    return AnimatedScale(
      scale: (widget.isPlaying || disable) ? 1.0 : 0.965,
      duration: disable ? Duration.zero : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      child: AnimatedBuilder(
        animation: _pulseCtrl,
        builder: (context, child) {
          final borderAlpha = widget.isPlaying
              ? (disable ? 0.35 : (0.18 + 0.37 * _pulseCtrl.value))
              : 0.0;
          return Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              border: Border.all(
                color: colors.primary.withValues(alpha: borderAlpha),
                width: 1.5,
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                child!,
                if (widget.showSpectrum && widget.trackId.isNotEmpty)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.72),
                          ],
                        ),
                      ),
                      child: MetroSpectrumVisualizer(
                        color: colors.primary,
                        isPlaying: widget.isPlaying,
                        trackSeed: widget.trackId,
                        eqBands: widget.eqBands,
                        speed: widget.speed,
                        barCount: 24,
                        height: 26,
                      ),
                    ),
                  ),
                if (widget.isBuffering)
                  Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      height: 3,
                      child: LinearProgressIndicator(
                        backgroundColor: colors.surfaceVariant.withValues(alpha: 0.5),
                        color: colors.primary,
                        minHeight: 3,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
        child: disable
            ? MetroCoverArt(
                url: widget.thumbnailUrl,
                colors: colors,
                isActive: widget.isPlaying,
              )
            : AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                reverseDuration: const Duration(milliseconds: 150),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeOut,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: Offset(0.06 * dir, 0),
                      end: Offset.zero,
                    ).animate(anim),
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.97, end: 1.0).animate(anim),
                      child: child,
                    ),
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey('${widget.trackId}_${widget.thumbnailUrl}'),
                  child: MetroCoverArt(
                    url: widget.thumbnailUrl,
                    colors: colors,
                    isActive: widget.isPlaying,
                  ),
                ),
              ),
      ),
    );
  }
}

/// Primary flat Metro Play/Pause tile emitting a crisp square geometric ripple
/// when playback starts or on tap.
class MetroPlayButtonWave extends StatefulWidget {
  const MetroPlayButtonWave({
    super.key,
    required this.colors,
    required this.isPlaying,
    required this.isBuffering,
    required this.size,
    required this.iconSize,
    required this.onTap,
  });

  final MetroColors colors;
  final bool isPlaying;
  final bool isBuffering;
  final double size;
  final double iconSize;
  final VoidCallback onTap;

  @override
  State<MetroPlayButtonWave> createState() => _MetroPlayButtonWaveState();
}

class _MetroPlayButtonWaveState extends State<MetroPlayButtonWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
  }

  @override
  void didUpdateWidget(MetroPlayButtonWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !oldWidget.isPlaying) {
      _fireWave();
    }
  }

  void _fireWave() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _waveCtrl.forward(from: 0.0);
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _waveCtrl,
            builder: (context, _) {
              final t = _waveCtrl.value;
              if (t <= 0.0 || t >= 1.0) return const SizedBox.shrink();
              final curved = Curves.easeOutCubic.transform(t);
              final scale = 1.0 + 0.35 * curved;
              final alpha = (1.0 - curved) * 0.65;
              return IgnorePointer(
                child: Transform.scale(
                  scale: scale,
                  child: Container(
                    width: widget.size,
                    height: widget.size,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: colors.primary.withValues(alpha: alpha),
                        width: 2,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          MetroTile(
            width: widget.size,
            height: widget.size,
            color: colors.primary,
            hoverColor: colors.surfaceHover,
            semanticLabel: widget.isPlaying ? tr('Pause', 'Пауза') : tr('Play', 'Играть'),
            onTap: () {
              _fireWave();
              widget.onTap();
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: widget.isBuffering
                      ? SizedBox(
                          width: widget.iconSize * 0.7,
                          height: widget.iconSize * 0.7,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: colors.onPrimary,
                          ),
                        )
                      : MetroIconSwap(
                          icon: widget.isPlaying ? Icons.pause : Icons.play_arrow,
                          size: widget.iconSize,
                          color: colors.onPrimary,
                          opticalOffset:
                              widget.isPlaying ? Offset.zero : const Offset(1.5, 0),
                        ),
                ),
                if (widget.isPlaying)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      height: 3,
                      color: colors.onPrimary.withValues(alpha: 0.35),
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

/// Interactive flat Metro waveform progress scrubber seeded deterministically
/// per track, with live playhead pulse and buffering shimmer.
class MetroWaveScrubber extends StatefulWidget {
  const MetroWaveScrubber({
    super.key,
    required this.colors,
    required this.trackSeed,
    required this.position,
    required this.duration,
    required this.isPlaying,
    required this.isBuffering,
    required this.onSeek,
  });

  final MetroColors colors;
  final String trackSeed;
  final Duration position;
  final Duration duration;
  final bool isPlaying;
  final bool isBuffering;
  final ValueChanged<Duration> onSeek;

  @override
  State<MetroWaveScrubber> createState() => _MetroWaveScrubberState();
}

class _MetroWaveScrubberState extends State<MetroWaveScrubber>
    with SingleTickerProviderStateMixin {
  bool _hovered = false;
  bool _dragging = false;
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    if (widget.isPlaying || widget.isBuffering) {
      _pulseCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(MetroWaveScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldTick = widget.isPlaying || widget.isBuffering;
    if (shouldTick && !_pulseCtrl.isAnimating) {
      _pulseCtrl.repeat();
    } else if (!shouldTick && _pulseCtrl.isAnimating) {
      _pulseCtrl.stop();
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final disable = MediaQuery.disableAnimationsOf(context);
    if (disable && _pulseCtrl.isAnimating) _pulseCtrl.stop();

    final durMs = widget.duration.inMilliseconds;
    final posMs = widget.position.inMilliseconds.clamp(0, math.max(1, durMs));
    final frac = durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0.0;
    final active = _hovered || _dragging;

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final w = math.max(1.0, constraints.maxWidth);
            void seekAt(Offset local) {
              if (durMs <= 0) return;
              final f = (local.dx / w).clamp(0.0, 1.0);
              widget.onSeek(Duration(milliseconds: (f * durMs).round()));
            }

            return MouseRegion(
              cursor: durMs > 0 ? SystemMouseCursors.click : MouseCursor.defer,
              onEnter: (_) => setState(() => _hovered = true),
              onExit: (_) => setState(() => _hovered = false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (d) {
                  setState(() => _dragging = true);
                  seekAt(d.localPosition);
                },
                onHorizontalDragUpdate: (d) => seekAt(d.localPosition),
                onHorizontalDragEnd: (_) => setState(() => _dragging = false),
                onHorizontalDragCancel: () => setState(() => _dragging = false),
                onTapDown: (d) => seekAt(d.localPosition),
                child: RepaintBoundary(
                  child: SizedBox(
                    height: 32,
                    width: double.infinity,
                    child: AnimatedBuilder(
                      animation: _pulseCtrl,
                      builder: (context, _) => CustomPaint(
                        painter: _WaveScrubberPainter(
                          colors: colors,
                          progress: frac,
                          seed: widget.trackSeed.hashCode,
                          phase: disable ? 0.0 : _pulseCtrl.value,
                          isPlaying: widget.isPlaying && !disable,
                          isBuffering: widget.isBuffering && !disable,
                          isActive: active,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              formatDuration(widget.position),
              style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant),
            ),
            Text(
              formatDuration(widget.duration),
              style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ],
    );
  }
}

class _WaveScrubberPainter extends CustomPainter {
  _WaveScrubberPainter({
    required this.colors,
    required this.progress,
    required this.seed,
    required this.phase,
    required this.isPlaying,
    required this.isBuffering,
    required this.isActive,
  });

  final MetroColors colors;
  final double progress;
  final int seed;
  final double phase;
  final bool isPlaying;
  final bool isBuffering;
  final bool isActive;

  static const _bars = 48;

  @override
  void paint(Canvas canvas, Size size) {
    final gap = 2.0;
    final barW = math.max(1.5, (size.width - gap * (_bars - 1)) / _bars);
    final midY = size.height / 2;
    final playheadX = (size.width * progress).clamp(0.0, size.width);

    final playedPaint = Paint()..color = colors.primary;
    final unplayedPaint = Paint()..color = colors.surfaceVariant;
    final shimmerPaint = Paint()..color = colors.primary.withValues(alpha: 0.78);

    for (var i = 0; i < _bars; i++) {
      final norm = i / (_bars - 1);
      final h1 = ((seed + i * 53) % 19) / 19.0;
      final h2 = ((seed + i * 97) % 13) / 13.0;
      final env = 0.5 + 0.5 * math.sin(norm * math.pi);
      var hFrac = 0.24 + (0.50 * h1 + 0.26 * h2) * env;

      final distToHead = (norm - progress).abs();
      if (isPlaying && distToHead < 0.045) {
        final wave = 0.5 + 0.5 * math.sin(phase * math.pi * 2);
        hFrac = (hFrac + 0.18 * wave).clamp(0.24, 1.0);
      }

      final barH = math.max(4.0, (size.height - (isActive ? 2.0 : 6.0)) * hFrac);
      final x = i * (barW + gap);
      final y = midY - barH / 2;

      Paint barPaint;
      if (isBuffering) {
        final shimmer = ((norm - phase) % 1.0);
        barPaint = shimmer < 0.22 ? shimmerPaint : unplayedPaint;
      } else if (x + barW / 2 <= playheadX) {
        barPaint = playedPaint;
      } else {
        barPaint = unplayedPaint;
      }

      canvas.drawRect(Rect.fromLTWH(x, y, barW, barH), barPaint);
    }

    if (!isBuffering && progress > 0) {
      final headW = isActive ? 4.0 : 3.0;
      final headH = isActive ? size.height : size.height - 4.0;
      final headRect = Rect.fromCenter(
        center: Offset(playheadX, midY),
        width: headW,
        height: headH,
      );
      canvas.drawRect(headRect, Paint()..color = colors.onSurface);
      canvas.drawRect(
        headRect,
        Paint()
          ..color = colors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WaveScrubberPainter old) =>
      old.progress != progress ||
      old.phase != phase ||
      old.isPlaying != isPlaying ||
      old.isBuffering != isBuffering ||
      old.isActive != isActive ||
      old.seed != seed;
}

/// Subtle flowing wave bars rendered behind the "Моя волна" tile.
class MetroWaveBanner extends StatefulWidget {
  const MetroWaveBanner({
    super.key,
    required this.color,
    required this.isPlaying,
  });

  final Color color;
  final bool isPlaying;

  @override
  State<MetroWaveBanner> createState() => _MetroWaveBannerState();
}

class _MetroWaveBannerState extends State<MetroWaveBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
    if (widget.isPlaying) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(MetroWaveBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.isPlaying && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.disableAnimationsOf(context);
    if (disable && _ctrl.isAnimating) _ctrl.stop();
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) => CustomPaint(
            painter: _WaveBannerPainter(
              color: widget.color.withValues(alpha: 0.14),
              phase: disable ? 0.0 : _ctrl.value * math.pi * 2,
            ),
          ),
        ),
      ),
    );
  }
}

class _WaveBannerPainter extends CustomPainter {
  _WaveBannerPainter({required this.color, required this.phase});

  final Color color;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 20;
    final barW = size.width / (count * 1.45);
    final gap = barW * 0.45;
    final paint = Paint()..color = color;
    for (var i = 0; i < count; i++) {
      final norm = i / count;
      final hFrac = 0.25 + 0.55 * (0.5 + 0.5 * math.sin(phase + norm * math.pi * 2.5));
      final barH = size.height * hFrac;
      final x = i * (barW + gap);
      canvas.drawRect(Rect.fromLTWH(x, size.height - barH, barW, barH), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveBannerPainter old) =>
      old.phase != phase || old.color != color;
}
