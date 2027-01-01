import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/l10n/app_strings.dart';
import '../../data/cache/range_cache_server.dart';
import '../../data/stream/stream_resolver.dart';

class MetroColors {
  final bool isDark;
  final Color surface;
  final Color surfaceVariant;
  final Color surfaceHover;
  final Color onSurface;
  final Color onSurfaceVariant;
  final Color primary;
  final Color onPrimary;
  final Color outline;
  final Color danger;
  final Color success;

  const MetroColors({
    required this.isDark,
    required this.surface,
    required this.surfaceVariant,
    required this.surfaceHover,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.primary,
    required this.onPrimary,
    required this.outline,
    this.danger = const Color(0xFFE81123),
    this.success = const Color(0xFF107C10),
  });

  static const dark = MetroColors(
    isDark: true,
    surface: Color(0xFF0A0A0C),
    surfaceVariant: Color(0xFF141418),
    surfaceHover: Color(0xFF1F1F26),
    onSurface: Color(0xFFF4F4F6),
    onSurfaceVariant: Color(0xFF8E8E98),
    primary: Color(0xFF1BA1E2),
    onPrimary: Color(0xFF000000),
    outline: Color(0xFF26262E),
  );

  static const light = MetroColors(
    isDark: false,
    surface: Color(0xFFF7F7F9),
    surfaceVariant: Color(0xFFECECF0),
    surfaceHover: Color(0xFFE2E2E8),
    onSurface: Color(0xFF111114),
    onSurfaceVariant: Color(0xFF60606C),
    primary: Color(0xFF0078D7),
    onPrimary: Color(0xFFFFFFFF),
    outline: Color(0xFFD8D8E0),
  );

  MetroColors withAccent(Color accent) {
    final fg = accent.computeLuminance() > 0.34
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF);
    return MetroColors(
      isDark: isDark,
      surface: surface,
      surfaceVariant: surfaceVariant,
      surfaceHover: surfaceHover,
      onSurface: onSurface,
      onSurfaceVariant: onSurfaceVariant,
      primary: accent,
      onPrimary: fg,
      outline: outline,
      danger: danger,
      success: success,
    );
  }
}

const kMetroAccentPresets = <Color>[
  Color(0xFF1BA1E2), // Metro Cyan
  Color(0xFF0078D7), // Metro Blue
  Color(0xFF00ABA9), // Teal
  Color(0xFF60A917), // Green
  Color(0xFFFA6800), // Orange
  Color(0xFFE81123), // Danger Red
];

const double kDesktopBreakpoint = 860.0;
const double kGutterXs = 4.0;
const double kGutterSm = 8.0;
const double kGutterMd = 16.0;
const double kGutterLg = 24.0;

const kTabularFeatures = <FontFeature>[FontFeature.tabularFigures()];

TextStyle monoStyle({
  required double fontSize,
  required Color color,
  FontWeight fontWeight = FontWeight.w400,
  double? letterSpacing,
}) {
  return TextStyle(
    fontFamily: 'SourceCodePro',
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    letterSpacing: letterSpacing,
    fontFeatures: kTabularFeatures,
  );
}

String formatDuration(Duration d) {
  if (d.isNegative) return '00:00';
  final total = d.inSeconds;
  final m = (total ~/ 60).toString().padLeft(2, '0');
  final s = (total % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes ${tr('B', 'Б')}';
  final kb = bytes / 1024.0;
  if (kb < 1024) return '${kb.toStringAsFixed(0)} ${tr('KB', 'КБ')}';
  final mb = kb / 1024.0;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} ${tr('MB', 'МБ')}';
  return '${(mb / 1024.0).toStringAsFixed(2)} ${tr('GB', 'ГБ')}';
}

String pluralRu(int n, String one, String few, String many) {
  final abs = n.abs();
  final mod100 = abs % 100;
  final mod10 = abs % 10;
  String form = many;
  if (mod100 < 11 || mod100 > 14) {
    if (mod10 == 1) {
      form = one;
    } else if (mod10 >= 2 && mod10 <= 4) {
      form = few;
    }
  }
  return '$n $form';
}

ThemeData buildMetroThemeData(MetroColors colors) {
  final brightness = colors.isDark ? Brightness.dark : Brightness.light;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: colors.surface,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: colors.primary,
      onPrimary: colors.onPrimary,
      secondary: colors.primary,
      onSecondary: colors.onPrimary,
      error: colors.danger,
      onError: Colors.white,
      surface: colors.surface,
      onSurface: colors.onSurface,
    ),
    cardTheme: const CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 450),
      decoration: BoxDecoration(
        color: colors.isDark ? const Color(0xFF2B2B2B) : const Color(0xFF1F1F1F),
        border: Border.all(color: colors.outline, width: 1),
      ),
      textStyle: const TextStyle(fontSize: 12, color: Colors.white),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceVariant,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: colors.outline.withValues(alpha: 0.65), width: 1),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: colors.outline.withValues(alpha: 0.65), width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: colors.primary, width: 2),
      ),
    ),
  );
}

/// Flat Windows 8 / Metro clickable tile with 150ms scale(0.96) press tilt,
/// smooth hover/selection surface transition, keyboard activation, and visible focus ring.
class MetroTile extends StatefulWidget {
  const MetroTile({
    super.key,
    required this.onTap,
    required this.color,
    this.hoverColor,
    this.padding,
    this.width,
    this.height,
    this.border,
    this.hoverBorder,
    this.semanticLabel,
    this.tooltip,
    this.isSelected = false,
    required this.child,
  });

  final VoidCallback? onTap;
  final Color color;
  final Color? hoverColor;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
  final Border? border;
  final Border? hoverBorder;
  final String? semanticLabel;
  final String? tooltip;
  final bool isSelected;
  final Widget child;

  @override
  State<MetroTile> createState() => _MetroTileState();
}

class _MetroTileState extends State<MetroTile> {
  bool _pressed = false;
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final bg = enabled && (_pressed || _hovered)
        ? (widget.hoverColor ?? widget.color)
        : widget.color;
    final brightness = Theme.of(context).brightness;
    final focusColor = brightness == Brightness.dark ? Colors.white : Colors.black;
    final effectiveBorder = _focused && enabled
        ? Border.all(color: focusColor, width: 2)
        : (_hovered && enabled && widget.hoverBorder != null)
            ? widget.hoverBorder
            : widget.border;

    Widget content = AnimatedScale(
      scale: (enabled && _pressed && !disableAnimations) ? 0.96 : 1.0,
      duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        width: widget.width,
        height: widget.height,
        padding: widget.padding,
        decoration: BoxDecoration(
          color: bg,
          border: effectiveBorder,
        ),
        child: widget.child,
      ),
    );

    content = FocusableActionDetector(
      enabled: enabled,
      onShowFocusHighlight: (v) {
        if (_focused != v) setState(() => _focused = v);
      },
      onShowHoverHighlight: (v) {
        if (_hovered != v) setState(() => _hovered = v);
      },
      mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: widget.onTap,
        child: content,
      ),
    );

    if (widget.semanticLabel != null) {
      content = Semantics(
        button: enabled,
        enabled: enabled,
        selected: widget.isSelected,
        label: widget.semanticLabel,
        child: content,
      );
    }

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      content = Tooltip(message: widget.tooltip!, child: content);
    }

    return content;
  }
}

class MetroSectionHeader extends StatelessWidget {
  const MetroSectionHeader({
    super.key,
    required this.title,
    required this.colors,
    required this.isDesktop,
  });

  final String title;
  final MetroColors colors;
  final bool isDesktop;

  @override
  Widget build(BuildContext context) {
    return Text(
      title.toLowerCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: isDesktop ? 48 : 32,
        fontWeight: FontWeight.w300,
        height: 1.12,
        letterSpacing: isDesktop ? -0.5 : -0.25,
        color: colors.onSurface,
      ),
    );
  }
}

class MetroCoverArt extends StatelessWidget {
  const MetroCoverArt({
    super.key,
    required this.url,
    required this.colors,
    this.size,
    this.isActive = false,
    this.animateTrackChange = false,
  });

  final String url;
  final MetroColors colors;
  final double? size;
  final bool isActive;
  final bool animateTrackChange;

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.disableAnimationsOf(context);
    final outlineColor = colors.isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.10);

    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
    final decodePx = size != null
        ? (size! * dpr).round().clamp(48, 512)
        : (320 * dpr).round().clamp(256, 640);

    final image = url.isNotEmpty
        ? Image.network(
            url,
            key: ValueKey(url),
            fit: BoxFit.cover,
            cacheWidth: decodePx,
            cacheHeight: decodePx,
            filterQuality:
                size != null && size! <= 64 ? FilterQuality.low : FilterQuality.medium,
            frameBuilder: (ctx, child, frame, wasSync) {
              if (wasSync || disable) return child;
              return Stack(
                fit: StackFit.expand,
                children: [
                  _placeholder(),
                  AnimatedOpacity(
                    opacity: frame != null ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                    child: child,
                  ),
                ],
              );
            },
            errorBuilder: (_, _, _) => _placeholder(),
          )
        : KeyedSubtree(key: const ValueKey('placeholder'), child: _placeholder());

    final visual = (animateTrackChange && !disable)
        ? AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeOut,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.985, end: 1.0).animate(anim),
                child: child,
              ),
            ),
            child: image,
          )
        : image;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        border: Border.all(
          color: isActive ? colors.primary : outlineColor,
          width: isActive ? 2 : 1,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          visual,
          if (isActive)
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(height: 3, color: colors.primary),
            ),
        ],
      ),
    );
  }

  Widget _placeholder() {
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: Icon(
            Icons.album_outlined,
            size: size != null ? size! * 0.42 : 48,
            color: colors.onSurfaceVariant,
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(height: 6, color: colors.primary),
        ),
      ],
    );
  }
}

/// Smoothly scrolls overflowing single-line text after a short pause (respects reduced motion).
class MetroMarqueeText extends StatefulWidget {
  const MetroMarqueeText({
    super.key,
    required this.text,
    required this.style,
  });

  final String text;
  final TextStyle style;

  @override
  State<MetroMarqueeText> createState() => _MetroMarqueeTextState();
}

class _MetroMarqueeTextState extends State<MetroMarqueeText> {
  final _scrollCtrl = ScrollController();
  bool _running = false;
  bool _hovered = false;
  Timer? _startTimer;

  @override
  void initState() {
    super.initState();
    _scheduleScroll();
  }

  @override
  void didUpdateWidget(MetroMarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _startTimer?.cancel();
      if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
      _scheduleScroll();
    }
  }

  void _scheduleScroll() {
    _startTimer?.cancel();
    _startTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted || _hovered || !_scrollCtrl.hasClients) return;
      if (MediaQuery.disableAnimationsOf(context)) return;
      _animateLoop();
    });
  }

  Future<void> _animateLoop() async {
    if (_running || !mounted || !_scrollCtrl.hasClients) return;
    final max = _scrollCtrl.position.maxScrollExtent;
    if (max <= 4) return;
    _running = true;
    try {
      while (mounted && !_hovered && _scrollCtrl.hasClients) {
        if (MediaQuery.disableAnimationsOf(context)) break;
        final durationMs = (max * 28).clamp(1800, 12000).round();
        await _scrollCtrl.animateTo(
          max,
          duration: Duration(milliseconds: durationMs),
          curve: Curves.linear,
        );
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!mounted || _hovered || !_scrollCtrl.hasClients) break;
        await _scrollCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOut,
        );
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    } catch (_) {
    } finally {
      _running = false;
    }
  }

  @override
  void dispose() {
    _startTimer?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.text,
      child: MouseRegion(
        onEnter: (_) => _hovered = true,
        onExit: (_) {
          _hovered = false;
          _scheduleScroll();
        },
        child: SingleChildScrollView(
          controller: _scrollCtrl,
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          child: Text(
            widget.text,
            maxLines: 1,
            softWrap: false,
            style: widget.style,
          ),
        ),
      ),
    );
  }
}

/// Compact 3-bar playing indicator that animates smoothly only while [isPlaying] is true.
class MetroPlayingBars extends StatefulWidget {
  const MetroPlayingBars({
    super.key,
    required this.color,
    required this.isPlaying,
    this.size = 14,
  });

  final Color color;
  final bool isPlaying;
  final double size;

  @override
  State<MetroPlayingBars> createState() => _MetroPlayingBarsState();
}

class _MetroPlayingBarsState extends State<MetroPlayingBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (widget.isPlaying) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(MetroPlayingBars oldWidget) {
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
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final t = disable ? 0.0 : _ctrl.value * math.pi * 2;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(3, (i) {
              final hFrac = (widget.isPlaying && !disable)
                  ? 0.25 + 0.72 * (0.5 + 0.5 * math.sin(t * (1 + i * 0.45) + i * 1.4))
                  : (i == 1 ? 0.68 : 0.38);
              return Container(
                width: (widget.size - 4) / 3,
                height: widget.size * hFrac.clamp(0.2, 1.0),
                color: widget.color,
              );
            }),
          );
        },
      ),
    );
  }
}

/// Clean Metro transition between menu blocks and sub-windows
/// (opacity + subtle horizontal slide + gentle scale).
class MetroSubViewTransition extends StatelessWidget {
  const MetroSubViewTransition({
    super.key,
    required this.viewKey,
    required this.child,
  });

  final Object viewKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.disableAnimationsOf(context);
    if (disable) return child;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 140),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeOut,
      transitionBuilder: (child, anim) {
        final slide = Tween<Offset>(
          begin: const Offset(0.025, 0),
          end: Offset.zero,
        ).animate(anim);
        final scale = Tween<double>(begin: 0.985, end: 1.0).animate(anim);
        return FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: slide,
            child: ScaleTransition(scale: scale, child: child),
          ),
        );
      },
      child: KeyedSubtree(key: ValueKey(viewKey), child: child),
    );
  }
}

/// Cross-fades contextual icons (e.g. play/pause, favorite, repeat) with scale + optical alignment.
class MetroIconSwap extends StatelessWidget {
  const MetroIconSwap({
    super.key,
    required this.icon,
    required this.size,
    required this.color,
    this.opticalOffset = Offset.zero,
  });

  final IconData icon;
  final double size;
  final Color color;
  final Offset opticalOffset;

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.disableAnimationsOf(context);
    final inner = Transform.translate(
      offset: opticalOffset,
      child: Icon(icon, key: ValueKey(icon.codePoint), size: size, color: color),
    );
    if (disable) return inner;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 140),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeOut,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.65, end: 1.0).animate(anim),
          child: child,
        ),
      ),
      child: inner,
    );
  }
}

/// Staggers infrequent hub block entrances with a subtle fade + vertical lift.
class MetroStaggerEntrance extends StatefulWidget {
  const MetroStaggerEntrance({
    super.key,
    required this.index,
    required this.child,
    this.step = const Duration(milliseconds: 35),
    this.offsetY = 12.0,
  });

  final int index;
  final Widget child;
  final Duration step;
  final double offsetY;

  @override
  State<MetroStaggerEntrance> createState() => _MetroStaggerEntranceState();
}

class _MetroStaggerEntranceState extends State<MetroStaggerEntrance> {
  Timer? _timer;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    final delayMs = math.min(widget.index * widget.step.inMilliseconds, 210);
    if (delayMs == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _shown = true);
      });
    } else {
      _timer = Timer(Duration(milliseconds: delayMs), () {
        if (mounted) setState(() => _shown = true);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.disableAnimationsOf(context);
    if (disable) return widget.child;
    return AnimatedOpacity(
      opacity: _shown ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      child: AnimatedSlide(
        offset: _shown ? Offset.zero : Offset(0, widget.offsetY / 100.0),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// 4-bar crisp Metro visual quality meter (`low: 1`, `medium: 2`, `high: 3`, `max: 4`).
class MetroQualityBars extends StatelessWidget {
  const MetroQualityBars({
    super.key,
    required this.colors,
    required this.quality,
    this.onPrimary = false,
    this.height = 11,
  });

  final MetroColors colors;
  final StreamQuality quality;
  final bool onPrimary;
  final double height;

  @override
  Widget build(BuildContext context) {
    final activeBars = quality.level;
    final activeColor = onPrimary
        ? colors.onPrimary
        : switch (quality) {
            StreamQuality.low => const Color(0xFFFA6800),
            StreamQuality.medium => colors.primary,
            _ => colors.success,
          };
    final inactiveColor = (onPrimary ? colors.onPrimary : colors.onSurfaceVariant)
        .withValues(alpha: 0.25);

    const factors = [0.36, 0.55, 0.75, 1.0];
    return SizedBox(
      height: height,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(4, (i) {
          final lit = i < activeBars;
          return Container(
            width: 2.2,
            height: (height * factors[i]).clamp(3.0, height),
            margin: EdgeInsets.only(right: i < 3 ? 1.4 : 0),
            color: lit ? activeColor : inactiveColor,
          );
        }),
      ),
    );
  }
}

/// Compact flat Metro icon indicator for tracks cached on disk (`complete` / `partial`)
/// plus a 4-bar quality meter when quality metadata is available.
class MetroCacheBadge extends StatelessWidget {
  const MetroCacheBadge({
    super.key,
    required this.colors,
    required this.info,
    this.onPrimary = false,
    this.size = 14,
    this.showBars = false,
  });

  final MetroColors colors;
  final CachedTrackInfo info;
  final bool onPrimary;
  final double size;
  final bool showBars;

  @override
  Widget build(BuildContext context) {
    if (info.status == AudioCacheStatus.none) return const SizedBox.shrink();
    final isComplete = info.status == AudioCacheStatus.complete;
    final fg = onPrimary
        ? (isComplete ? colors.onPrimary : colors.onPrimary.withValues(alpha: 0.78))
        : isComplete
            ? switch (info.quality) {
                StreamQuality.low => const Color(0xFFFA6800),
                StreamQuality.medium => colors.primary,
                _ => colors.success,
              }
            : colors.onSurfaceVariant;
    final icon = isComplete ? Icons.offline_pin : Icons.downloading;

    final parts = <String>[
      isComplete
          ? tr('Cached · available offline', 'В кэше · доступно офлайн')
          : tr('Partially cached', 'Частично в кэше'),
      if (info.quality != null) info.quality!.label,
      if (info.audioKbps > 0) '${info.audioKbps} ${tr('kbps', 'кбит/с')}',
      if (info.codecLabel.isNotEmpty) info.codecLabel,
    ];

    return Tooltip(
      message: parts.join(' · '),
      child: showBars && info.quality != null
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: size, color: fg),
                const SizedBox(width: 3),
                MetroQualityBars(
                  colors: colors,
                  quality: info.quality!,
                  onPrimary: onPrimary,
                  height: (size - 3).clamp(9.0, 14.0),
                ),
              ],
            )
          : Icon(icon, size: size, color: fg),
    );
  }
}

/// Live-updating wrapper around [MetroCacheBadge] bound to [RangeCacheServer].
class MetroLiveCacheBadge extends StatelessWidget {
  const MetroLiveCacheBadge({
    super.key,
    required this.cacheServer,
    required this.trackId,
    required this.colors,
    this.isLocal = false,
    this.onPrimary = false,
    this.size = 14,
    this.showBars = false,
  });

  final RangeCacheServer cacheServer;
  final String trackId;
  final MetroColors colors;
  final bool isLocal;
  final bool onPrimary;
  final double size;
  final bool showBars;

  @override
  Widget build(BuildContext context) {
    if (isLocal || trackId.isEmpty) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: cacheServer,
      builder: (context, _) {
        final info = cacheServer.infoOf(trackId);
        if (info.status == AudioCacheStatus.none) return const SizedBox.shrink();
        return MetroCacheBadge(
          colors: colors,
          info: info,
          onPrimary: onPrimary,
          size: size,
          showBars: showBars,
        );
      },
    );
  }
}

/// Flat Metro skeleton placeholder list with subtle breathing opacity (static under reduced motion).
class MetroSkeletonList extends StatefulWidget {
  const MetroSkeletonList({
    super.key,
    required this.colors,
    this.count = 6,
  });

  final MetroColors colors;
  final int count;

  @override
  State<MetroSkeletonList> createState() => _MetroSkeletonListState();
}

class _MetroSkeletonListState extends State<MetroSkeletonList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final disable = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final op = disable ? 0.62 : (0.42 + 0.40 * _ctrl.value);
        return Opacity(
          opacity: op,
          child: ListView.separated(
            physics: const NeverScrollableScrollPhysics(),
            itemCount: widget.count,
            separatorBuilder: (_, _) => const SizedBox(height: kGutterXs),
            itemBuilder: (_, idx) => Container(
              height: 58,
              color: colors.surfaceVariant,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  Container(width: 42, height: 42, color: colors.surfaceHover),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FractionallySizedBox(
                          widthFactor: idx.isEven ? 0.56 : 0.42,
                          child: Container(height: 12, color: colors.surfaceHover),
                        ),
                        const SizedBox(height: 6),
                        FractionallySizedBox(
                          widthFactor: idx.isEven ? 0.34 : 0.28,
                          child: Container(height: 9, color: colors.surfaceHover),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
