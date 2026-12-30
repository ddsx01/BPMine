import 'package:flutter/material.dart';

import '../../core/config_store.dart';
import '../../core/log_buffer.dart';
import '../../player/player_controller.dart';
import '../compass/compass_canvas.dart';
import '../theme/metro_theme.dart';

class EqualizerScreen extends StatefulWidget {
  const EqualizerScreen({
    super.key,
    required this.colors,
    required this.player,
    required this.configStore,
    required this.logs,
    required this.onToggleTheme,
    required this.onSelectAccent,
    required this.onToggleDynamicAccent,
    required this.onSignInYouTube,
    required this.onSaveNetworkSettings,
  });

  final MetroColors colors;
  final PlayerController player;
  final ConfigStore configStore;
  final LogBuffer logs;
  final VoidCallback onToggleTheme;
  final ValueChanged<Color> onSelectAccent;
  final VoidCallback onToggleDynamicAccent;
  final VoidCallback onSignInYouTube;
  final Future<void> Function(String proxyUrl, String cookiesPath) onSaveNetworkSettings;

  @override
  State<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends State<EqualizerScreen> {
  late final TextEditingController _proxyCtrl;
  late final TextEditingController _cookiesCtrl;

  @override
  void initState() {
    super.initState();
    _proxyCtrl = TextEditingController(text: widget.configStore.config.proxyUrl);
    _cookiesCtrl = TextEditingController(text: widget.configStore.config.youtubeCookiesPath);
  }

  @override
  void dispose() {
    _proxyCtrl.dispose();
    _cookiesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.player, widget.configStore, widget.logs]),
      builder: (context, _) {
        final st = widget.player.state;
        final cfg = widget.configStore.config;
        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= kDesktopBreakpoint;
            return Padding(
              padding: EdgeInsets.all(isDesktop ? kGutterLg : kGutterMd),
              child: isDesktop
                  ? _buildDesktop(context, colors, st, cfg)
                  : _buildMobile(context, colors, st, cfg),
            );
          },
        );
      },
    );
  }

  Widget _buildMobile(
    BuildContext context,
    MetroColors colors,
    PlayerState st,
    AppConfig cfg,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            MetroSectionHeader(title: 'эквалайзер', colors: colors, isDesktop: false),
            MetroTile(
              width: 40,
              height: 40,
              color: colors.surfaceVariant,
              hoverColor: colors.surfaceHover,
              onTap: () => context.goToPlane(CompassPlane.center),
              child: Icon(Icons.west, size: 20, color: colors.onSurface),
            ),
          ],
        ),
        const SizedBox(height: kGutterMd),
        Expanded(
          child: ListView(
            children: [
              Container(
                color: colors.surfaceVariant,
                padding: const EdgeInsets.all(kGutterMd),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          st.eqPresetName,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: colors.onSurface,
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.restart_alt, color: colors.primary),
                          onPressed: widget.player.resetEq,
                        ),
                      ],
                    ),
                    const SizedBox(height: kGutterSm),
                    SizedBox(
                      height: 190,
                      child: Row(
                        children: List.generate(5, (i) {
                          final bi = kEq5Indices[i];
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(left: i == 0 ? 0 : kGutterXs),
                              child: _eqBar(context, colors, kEq5Labels[i], st.eqBands[bi], (v) {
                                widget.player.setEqBand(bi, v);
                              }),
                            ),
                          );
                        }),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: kGutterXs),
              SizedBox(
                height: 148,
                child: Row(
                  children: [
                    Expanded(
                      child: MetroTile(
                        color: colors.primary,
                        hoverColor: colors.surfaceHover,
                        padding: const EdgeInsets.all(kGutterMd),
                        onTap: widget.onSignInYouTube,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.headphones, size: 24, color: colors.onPrimary),
                            Text(
                              'YouTube Music',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                color: colors.onPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: kGutterXs),
                    Expanded(
                      child: MetroTile(
                        color: colors.surfaceVariant,
                        hoverColor: colors.surfaceHover,
                        padding: const EdgeInsets.all(kGutterMd),
                        onTap: widget.onToggleTheme,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.contrast, size: 24, color: colors.primary),
                            Text(
                              'Тема',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                color: colors.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: kGutterMd),
              _settingsTail(context, colors, st, cfg, false),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDesktop(
    BuildContext context,
    MetroColors colors,
    PlayerState st,
    AppConfig cfg,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                MetroSectionHeader(title: 'эквалайзер', colors: colors, isDesktop: true),
                const SizedBox(width: kGutterMd),
                Text(
                  'LIBMPV · 48 KHZ',
                  style: TextStyle(fontFamily: 'SourceCodePro', fontSize: 12, color: colors.primary),
                ),
              ],
            ),
            Row(
              children: [
                MetroTile(
                  width: 44,
                  height: 44,
                  color: colors.surfaceVariant,
                  hoverColor: colors.surfaceHover,
                  onTap: widget.player.resetEq,
                  child: Icon(Icons.restart_alt, size: 20, color: colors.onSurface),
                ),
                const SizedBox(width: kGutterXs),
                MetroTile(
                  width: 44,
                  height: 44,
                  color: colors.primary,
                  hoverColor: colors.surfaceHover,
                  onTap: () => context.goToPlane(CompassPlane.center),
                  child: Icon(Icons.play_arrow, size: 22, color: colors.onPrimary),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: kGutterMd),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left 58%: 10-band EQ
              Expanded(
                flex: 58,
                child: Container(
                  color: colors.surfaceVariant,
                  padding: const EdgeInsets.all(kGutterLg),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            st.eqPresetName,
                            style: TextStyle(fontSize: 24, color: colors.onSurface),
                          ),
                          Text(
                            '+0.0 DB PREAMP',
                            style: TextStyle(
                              fontFamily: 'SourceCodePro',
                              fontSize: 12,
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 24),
                          child: Row(
                            children: List.generate(10, (i) {
                              return Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(left: i == 0 ? 0 : kGutterXs),
                                  child: _eqBar(
                                    context,
                                    colors,
                                    kEq10Labels[i],
                                    st.eqBands[i],
                                    (v) => widget.player.setEqBand(i, v),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: kGutterMd),
              // Right 42%: Output + Presets + Settings + Logs
              Expanded(
                flex: 42,
                child: ListView(
                  children: [
                    Container(
                      color: colors.primary,
                      padding: const EdgeInsets.all(kGutterMd),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'ВЫВОД ЗВУКА',
                                style: TextStyle(
                                  fontFamily: 'SourceCodePro',
                                  fontSize: 11,
                                  color: colors.onPrimary,
                                ),
                              ),
                              Text(
                                'libmpv · ${st.speed.toStringAsFixed(2)}x',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w500,
                                  color: colors.onPrimary,
                                ),
                              ),
                            ],
                          ),
                          Icon(Icons.speaker_outlined, size: 24, color: colors.onPrimary),
                        ],
                      ),
                    ),
                    const SizedBox(height: kGutterXs),
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      crossAxisSpacing: kGutterXs,
                      mainAxisSpacing: kGutterXs,
                      childAspectRatio: 2.3,
                      physics: const NeverScrollableScrollPhysics(),
                      children: kEqPresets.map((preset) {
                        final active = st.eqPresetName == preset.name;
                        return MetroTile(
                          color: active ? colors.surfaceHover : colors.surfaceVariant,
                          hoverColor: colors.surfaceHover,
                          padding: const EdgeInsets.all(12),
                          onTap: () => widget.player.applyEqPreset(preset),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                preset.name,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: colors.onSurface,
                                ),
                              ),
                              Text(
                                preset.subtitle,
                                style: TextStyle(
                                  fontFamily: 'SourceCodePro',
                                  fontSize: 11,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: kGutterXs),
                    Row(
                      children: [
                        Expanded(
                          child: MetroTile(
                            height: 52,
                            color: colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            padding: const EdgeInsets.symmetric(horizontal: kGutterMd),
                            onTap: widget.onToggleTheme,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Тема',
                                  style: TextStyle(fontSize: 14, color: colors.onSurface),
                                ),
                                Icon(Icons.contrast, size: 18, color: colors.primary),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: kGutterXs),
                        Expanded(
                          child: MetroTile(
                            height: 52,
                            color: colors.surfaceVariant,
                            hoverColor: colors.surfaceHover,
                            padding: const EdgeInsets.symmetric(horizontal: kGutterMd),
                            onTap: widget.onToggleDynamicAccent,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                cfg.useDynamicAccent ? 'Автоакцент' : 'Фикс. цвет',
                                style: TextStyle(fontSize: 14, color: colors.primary),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: kGutterMd),
                    _settingsTail(context, colors, st, cfg, true),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _eqBar(
    BuildContext context,
    MetroColors colors,
    String label,
    double value,
    ValueChanged<double> onChanged,
  ) {
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final h = constraints.maxHeight;
              void setAt(Offset local) {
                if (h <= 0) return;
                onChanged((1.0 - local.dy / h).clamp(0.0, 1.0));
              }

              return GestureDetector(
                onVerticalDragStart: (d) {
                  context.setCanvasLocked(true);
                  setAt(d.localPosition);
                },
                onVerticalDragUpdate: (d) => setAt(d.localPosition),
                onVerticalDragEnd: (_) => context.setCanvasLocked(false),
                onVerticalDragCancel: () => context.setCanvasLocked(false),
                onTapDown: (d) => setAt(d.localPosition),
                child: Container(
                  width: double.infinity,
                  color: colors.surface,
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: value.clamp(0.02, 1.0),
                    widthFactor: 1.0,
                    child: Container(color: colors.primary),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: kGutterSm),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'SourceCodePro',
            fontSize: 11,
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _settingsTail(
    BuildContext context,
    MetroColors colors,
    PlayerState st,
    AppConfig cfg,
    bool isDesktop,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 84,
          child: Row(
            children: [
              Expanded(
                child: _liquidTile(
                  context,
                  colors,
                  'ГРОМКОСТЬ',
                  '${(st.volume * 100).round()}%',
                  st.volume,
                  widget.player.setVolume,
                ),
              ),
              const SizedBox(width: kGutterXs),
              Expanded(
                child: _liquidTile(
                  context,
                  colors,
                  'СКОРОСТЬ',
                  '${st.speed.toStringAsFixed(2)}x',
                  (st.speed - 0.5) / 1.5,
                  (r) => widget.player.setSpeed(0.5 + r * 1.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: kGutterSm),
        // Metro accent swatches
        Row(
          children: List.generate(kMetroAccentPresets.length, (i) {
            final c = kMetroAccentPresets[i];
            final selected = !cfg.useDynamicAccent && cfg.accentColor == c.toARGB32();
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : kGutterXs),
                child: GestureDetector(
                  onTap: () => widget.onSelectAccent(c),
                  child: Container(
                    height: 30,
                    decoration: BoxDecoration(
                      color: c,
                      border: selected ? Border.all(color: colors.onSurface, width: 2) : null,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: kGutterMd),
        if (isDesktop) ...[
          MetroTile(
            height: 44,
            color: colors.primary,
            hoverColor: colors.surfaceHover,
            onTap: widget.onSignInYouTube,
            child: Center(
              child: Text(
                'ВОЙТИ В YOUTUBE MUSIC',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.onPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(height: kGutterXs),
        ],
        TextField(
          controller: _proxyCtrl,
          style: TextStyle(color: colors.onSurface, fontSize: 14),
          decoration: InputDecoration(
            hintText: 'Прокси (http://host:port)',
            hintStyle: TextStyle(color: colors.onSurfaceVariant),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        ),
        const SizedBox(height: kGutterXs),
        TextField(
          controller: _cookiesCtrl,
          style: TextStyle(color: colors.onSurface, fontSize: 14),
          decoration: InputDecoration(
            hintText: 'Путь к cookies.txt',
            hintStyle: TextStyle(color: colors.onSurfaceVariant),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        ),
        const SizedBox(height: kGutterXs),
        MetroTile(
          height: 44,
          color: colors.surfaceVariant,
          hoverColor: colors.surfaceHover,
          onTap: () => widget.onSaveNetworkSettings(_proxyCtrl.text.trim(), _cookiesCtrl.text.trim()),
          child: Center(
            child: Text(
              'СОХРАНИТЬ НАСТРОЙКИ',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
          ),
        ),
        const SizedBox(height: kGutterMd),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Логи',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: colors.onSurface),
            ),
            MetroTile(
              color: colors.surfaceVariant,
              hoverColor: colors.surfaceHover,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              onTap: widget.logs.clear,
              child: Text(
                'ОЧИСТИТЬ',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: colors.onSurface),
              ),
            ),
          ],
        ),
        const SizedBox(height: kGutterXs),
        Container(
          color: colors.surfaceVariant,
          padding: const EdgeInsets.all(10),
          child: SelectableText(
            widget.logs.formatAll(maxLines: 25).isEmpty
                ? 'Логов пока нет.'
                : widget.logs.formatAll(maxLines: 25),
            style: TextStyle(
              fontFamily: 'SourceCodePro',
              fontSize: 11,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _liquidTile(
    BuildContext context,
    MetroColors colors,
    String label,
    String value,
    double frac,
    ValueChanged<double> onChanged,
  ) {
    final f = frac.clamp(0.0, 1.0);
    final topFg = f > 0.72 ? colors.onPrimary : colors.onSurface;
    final botFg = f > 0.30 ? colors.onPrimary : colors.onSurface;

    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight;
        void setAt(Offset local) {
          if (h <= 0) return;
          onChanged((1.0 - local.dy / h).clamp(0.0, 1.0));
        }

        return GestureDetector(
          onVerticalDragStart: (d) {
            context.setCanvasLocked(true);
            setAt(d.localPosition);
          },
          onVerticalDragUpdate: (d) => setAt(d.localPosition),
          onVerticalDragEnd: (_) => context.setCanvasLocked(false),
          onVerticalDragCancel: () => context.setCanvasLocked(false),
          onTapDown: (d) => setAt(d.localPosition),
          child: Container(
            color: colors.surfaceVariant,
            child: Stack(
              children: [
                Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: f,
                    widthFactor: 1.0,
                    child: Container(color: colors.primary),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: topFg,
                        ),
                      ),
                      Text(
                        value,
                        style: TextStyle(
                          fontFamily: 'SourceCodePro',
                          fontSize: 18,
                          fontWeight: FontWeight.w300,
                          color: botFg,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
