import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/l10n/app_strings.dart';
import '../../data/innertube/innertube_client.dart';
import '../../player/player_controller.dart';
import '../theme/metro_theme.dart';
import 'metro_slider.dart';

/// Swipe-up flat Metro Equalizer sheet supporting per-track EQ profiles and precision sliders.
Future<void> showEqualizerSheet({
  required BuildContext context,
  required MetroColors colors,
  required PlayerController player,
  TrackItem? targetTrack,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (ctx) => _EqualizerSheet(
      colors: colors,
      player: player,
      targetTrack: targetTrack,
    ),
  );
}

class _EqualizerSheet extends StatefulWidget {
  const _EqualizerSheet({
    required this.colors,
    required this.player,
    this.targetTrack,
  });

  final MetroColors colors;
  final PlayerController player;
  final TrackItem? targetTrack;

  @override
  State<_EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<_EqualizerSheet> {
  late bool _perTrack;

  @override
  void initState() {
    super.initState();
    _perTrack = widget.targetTrack != null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final player = widget.player;
    final track = widget.targetTrack;
    final maxH = MediaQuery.sizeOf(context).height * 0.88;
    const speedPresets = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 720, maxHeight: maxH),
        child: Container(
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border(top: BorderSide(color: colors.primary, width: 2)),
          ),
          child: SafeArea(
            top: false,
            child: ListenableBuilder(
              listenable: player,
              builder: (context, _) {
                final st = player.state;
                final scopeId = (_perTrack && track != null) ? track.id : null;
                final bands = player.eqBandsFor(scopeId);
                final hasCustom = track != null && player.hasCustomEq(track.id);

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 560;
                    final bandCount = wide ? 10 : 5;
                    final labels = wide ? kEq10Labels : kEq5Labels;

                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(width: 40, height: 3, color: colors.outline),
                          ),
                          const SizedBox(height: 12),
                          // Header
                          Row(
                            children: [
                              if (track != null) ...[
                                MetroCoverArt(
                                  url: track.thumbnailUrl,
                                  colors: colors,
                                  size: 38,
                                ),
                                const SizedBox(width: 10),
                              ] else
                                Padding(
                                  padding: const EdgeInsets.only(right: 10),
                                  child: Icon(Icons.equalizer, color: colors.primary, size: 22),
                                ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _perTrack && track != null
                                          ? track.title
                                          : tr('Equalizer', 'Эквалайзер'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w500,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                    Text(
                                      _perTrack && track != null
                                          ? (hasCustom
                                              ? tr('Custom track profile', 'Свой профиль трека')
                                              : tr('Track profile', 'Профиль трека'))
                                          : tr('Global profile', 'Общий профиль'),
                                      style: monoStyle(
                                        fontSize: 11,
                                        color: hasCustom && _perTrack
                                            ? colors.primary
                                            : colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (track != null) ...[
                                MetroTile(
                                  width: 36,
                                  height: 36,
                                  color: _perTrack ? colors.primary : colors.surfaceVariant,
                                  hoverColor: colors.surfaceHover,
                                  tooltip: _perTrack
                                      ? tr('For this track', 'Для этого трека')
                                      : tr('Global EQ', 'Общий EQ'),
                                  onTap: () => setState(() => _perTrack = !_perTrack),
                                  child: Icon(
                                    _perTrack ? Icons.music_note : Icons.public,
                                    size: 18,
                                    color: _perTrack ? colors.onPrimary : colors.onSurface,
                                  ),
                                ),
                                const SizedBox(width: kGutterXs),
                              ],
                              MetroTile(
                                width: 36,
                                height: 36,
                                color: colors.surfaceVariant,
                                hoverColor: colors.surfaceHover,
                                tooltip: tr('Reset EQ', 'Сбросить EQ'),
                                onTap: () => player.resetEqFor(scopeId),
                                child: Icon(Icons.restart_alt, size: 18, color: colors.onSurface),
                              ),
                              const SizedBox(width: kGutterXs),
                              MetroTile(
                                width: 36,
                                height: 36,
                                color: colors.surfaceVariant,
                                hoverColor: colors.surfaceHover,
                                tooltip: tr('Close', 'Закрыть'),
                                onTap: () => Navigator.of(context).pop(),
                                child: Icon(Icons.close, size: 18, color: colors.onSurface),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          // Vertical EQ Bars with cap indicator + wheel + double-tap reset
                          Container(
                            height: 186,
                            color: colors.surfaceVariant,
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: List.generate(bandCount, (i) {
                                final bi = wide ? i : kEq5Indices[i];
                                final v = bands[bi];
                                final db = (v - 0.5) * 24.0;
                                final dbStr = '${db > 0.05 ? "+" : ""}${db.toStringAsFixed(0)}';
                                return Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(left: i == 0 ? 0 : kGutterXs),
                                    child: Column(
                                      children: [
                                        Text(
                                          dbStr,
                                          style: monoStyle(
                                            fontSize: 10,
                                            color: db.abs() > 0.5
                                                ? colors.primary
                                                : colors.onSurfaceVariant,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Expanded(
                                          child: Listener(
                                            onPointerSignal: (event) {
                                              if (event is PointerScrollEvent) {
                                                final d = event.scrollDelta.dy > 0 ? -0.04 : 0.04;
                                                player.setEqBandFor(
                                                  scopeId,
                                                  bi,
                                                  (v + d).clamp(0.0, 1.0),
                                                );
                                              }
                                            },
                                            child: LayoutBuilder(
                                              builder: (ctx, c) {
                                                final h = c.maxHeight > 0 ? c.maxHeight : 1.0;
                                                void setAt(Offset pos) {
                                                  player.setEqBandFor(
                                                    scopeId,
                                                    bi,
                                                    (1.0 - pos.dy / h).clamp(0.0, 1.0),
                                                  );
                                                }

                                                final fillH = (v.clamp(0.02, 1.0)) * h;
                                                return GestureDetector(
                                                  onVerticalDragStart: (d) => setAt(d.localPosition),
                                                  onVerticalDragUpdate: (d) => setAt(d.localPosition),
                                                  onTapDown: (d) => setAt(d.localPosition),
                                                  onDoubleTap: () => player.setEqBandFor(scopeId, bi, 0.5),
                                                  child: Container(
                                                    width: double.infinity,
                                                    color: colors.surface,
                                                    child: Stack(
                                                      children: [
                                                        Align(
                                                          alignment: Alignment.center,
                                                          child: Container(
                                                            height: 1,
                                                            width: double.infinity,
                                                            color: colors.outline.withValues(alpha: 0.55),
                                                          ),
                                                        ),
                                                        Positioned(
                                                          left: 0,
                                                          right: 0,
                                                          bottom: 0,
                                                          height: fillH,
                                                          child: Container(color: colors.primary),
                                                        ),
                                                        Positioned(
                                                          left: 0,
                                                          right: 0,
                                                          bottom: (fillH - 2).clamp(0.0, h - 4),
                                                          height: 4,
                                                          child: Container(color: colors.onSurface),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          labels[i],
                                          style: monoStyle(
                                            fontSize: 10,
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ),
                          const SizedBox(height: 10),
                          // EQ Presets strip (highlights currently matching preset)
                          SizedBox(
                            height: 34,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: kEqPresets.length,
                              separatorBuilder: (_, _) => const SizedBox(width: kGutterXs),
                              itemBuilder: (_, idx) {
                                final p = kEqPresets[idx];
                                bool matches = true;
                                for (var i = 0; i < 10; i++) {
                                  if ((bands[i] - p.values[i]).abs() > 0.025) {
                                    matches = false;
                                    break;
                                  }
                                }
                                return MetroTile(
                                  height: 34,
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  color: matches ? colors.primary : colors.surfaceVariant,
                                  hoverColor: colors.surfaceHover,
                                  isSelected: matches,
                                  onTap: () => player.applyEqPresetFor(scopeId, p),
                                  child: Center(
                                    child: Text(
                                      p.name,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: matches ? FontWeight.w600 : FontWeight.w400,
                                        color: matches ? colors.onPrimary : colors.onSurface,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 12),
                          // Precision full-width MetroSliders
                          MetroSlider(
                            colors: colors,
                            icon: Icons.tune,
                            tooltip: tr('Reset Preamp', 'Сбросить Preamp'),
                            onIconTap: () => player.setPreampDb(0.0),
                            value: st.preampDb,
                            min: -6.0,
                            max: 6.0,
                            step: 0.5,
                            defaultValue: 0.0,
                            label: '${st.preampDb >= 0 ? "+" : ""}${st.preampDb.toStringAsFixed(1)} dB',
                            onChanged: player.setPreampDb,
                          ),
                          const SizedBox(height: 2),
                          MetroSlider(
                            colors: colors,
                            icon: st.volume <= 0.01
                                ? Icons.volume_off_outlined
                                : Icons.volume_up_outlined,
                            tooltip: tr('Mute', 'Без звука'),
                            onIconTap: player.toggleMute,
                            value: st.volume,
                            min: 0.0,
                            max: 1.0,
                            step: 0.05,
                            defaultValue: 1.0,
                            label: '${(st.volume * 100).round()}%',
                            onChanged: player.setVolume,
                          ),
                          const SizedBox(height: 2),
                          MetroSlider(
                            colors: colors,
                            icon: Icons.speed,
                            tooltip: tr('Reset speed', 'Сбросить скорость'),
                            onIconTap: () => player.setSpeed(1.0),
                            value: st.speed,
                            min: 0.5,
                            max: 2.0,
                            step: 0.05,
                            defaultValue: 1.0,
                            label: '${st.speed.toStringAsFixed(2)}x',
                            onChanged: player.setSpeed,
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: List.generate(speedPresets.length, (i) {
                              final sp = speedPresets[i];
                              final active = (st.speed - sp).abs() < 0.03;
                              return Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(left: i == 0 ? 0 : kGutterXs),
                                  child: MetroTile(
                                    height: 30,
                                    color: active ? colors.primary : colors.surfaceVariant,
                                    hoverColor: colors.surfaceHover,
                                    onTap: () => player.setSpeed(sp),
                                    child: Center(
                                      child: Text(
                                        '${sp}x',
                                        style: monoStyle(
                                          fontSize: 10,
                                          color: active ? colors.onPrimary : colors.onSurface,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
