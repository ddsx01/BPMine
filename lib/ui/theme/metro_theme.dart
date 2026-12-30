import 'package:flutter/material.dart';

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
    surface: Color(0xFF000000),
    surfaceVariant: Color(0xFF1D1D1D),
    surfaceHover: Color(0xFF2D2D2D),
    onSurface: Color(0xFFFFFFFF),
    onSurfaceVariant: Color(0xFFA0A0A0),
    primary: Color(0xFF1BA1E2),
    onPrimary: Color(0xFF000000),
    outline: Color(0xFF333333),
  );

  static const light = MetroColors(
    isDark: false,
    surface: Color(0xFFF3F3F3),
    surfaceVariant: Color(0xFFE6E6E6),
    surfaceHover: Color(0xFFD9D9D9),
    onSurface: Color(0xFF000000),
    onSurfaceVariant: Color(0xFF595959),
    primary: Color(0xFF0078D7),
    onPrimary: Color(0xFFFFFFFF),
    outline: Color(0xFFCCCCCC),
  );

  MetroColors withAccent(Color accent) {
    final lum = 0.299 * accent.r + 0.587 * accent.g + 0.114 * accent.b;
    final fg = lum > 0.56 ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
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

String formatDuration(Duration d) {
  if (d.isNegative) return '00:00';
  final total = d.inSeconds;
  final m = (total ~/ 60).toString().padLeft(2, '0');
  final s = (total % 60).toString().padLeft(2, '0');
  return '$m:$s';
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
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceVariant,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: colors.outline, width: 2),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: colors.outline, width: 2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: colors.primary, width: 2),
      ),
    ),
  );
}

/// Flat Windows 8 / Metro clickable tile with 100ms scale(0.96) press tilt.
class MetroTile extends StatefulWidget {
  const MetroTile({
    super.key,
    required this.onTap,
    required this.color,
    this.hoverColor,
    this.padding,
    this.width,
    this.height,
    required this.child,
  });

  final VoidCallback? onTap;
  final Color color;
  final Color? hoverColor;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
  final Widget child;

  @override
  State<MetroTile> createState() => _MetroTileState();
}

class _MetroTileState extends State<MetroTile> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = (_pressed || _hovered) ? (widget.hoverColor ?? widget.color) : widget.color;
    return MouseRegion(
      cursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap != null ? (_) => setState(() => _pressed = true) : null,
        onTapUp: widget.onTap != null ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: widget.onTap != null ? () => setState(() => _pressed = false) : null,
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.96 : 1.0,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
          child: Container(
            width: widget.width,
            height: widget.height,
            padding: widget.padding,
            color: bg,
            child: widget.child,
          ),
        ),
      ),
    );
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
  });

  final String url;
  final MetroColors colors;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final child = url.isNotEmpty
        ? Image.network(
            url,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _placeholder(),
          )
        : _placeholder();
    return Container(
      width: size,
      height: size,
      color: colors.surfaceVariant,
      child: child,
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
