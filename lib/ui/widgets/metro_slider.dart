import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/l10n/app_strings.dart';
import '../theme/metro_theme.dart';

/// Precision flat Metro slider with hover/drag-reactive rectangular thumb,
/// fine-step `-`/`+` buttons, mouse-wheel support, and tap-to-reset readout.
class MetroSlider extends StatefulWidget {
  const MetroSlider({
    super.key,
    required this.colors,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
    required this.label,
    this.icon,
    this.onIconTap,
    this.defaultValue,
    this.tooltip,
  });

  final MetroColors colors;
  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double> onChanged;
  final String label;
  final IconData? icon;
  final VoidCallback? onIconTap;
  final double? defaultValue;
  final String? tooltip;

  @override
  State<MetroSlider> createState() => _MetroSliderState();
}

class _MetroSliderState extends State<MetroSlider> {
  bool _hovered = false;
  bool _dragging = false;
  bool _readoutHover = false;

  double get _frac =>
      widget.max > widget.min ? ((widget.value - widget.min) / (widget.max - widget.min)).clamp(0.0, 1.0) : 0.0;

  void _setFrac(double f) {
    final clamped = f.clamp(0.0, 1.0);
    widget.onChanged((widget.min + clamped * (widget.max - widget.min)).clamp(widget.min, widget.max));
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final active = _hovered || _dragging;
    final thumbW = active ? 12.0 : 10.0;
    final thumbH = active ? 24.0 : 20.0;

    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          final delta = event.scrollDelta.dy > 0 ? -widget.step : widget.step;
          widget.onChanged((widget.value + delta).clamp(widget.min, widget.max));
        }
      },
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            if (widget.icon != null) ...[
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: widget.tooltip,
                icon: Icon(widget.icon, size: 18, color: colors.primary),
                onPressed: widget.onIconTap,
              ),
              const SizedBox(width: 2),
            ],
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: tr('Decrease', 'Уменьшить'),
              icon: Icon(Icons.remove, size: 16, color: colors.onSurfaceVariant),
              onPressed: () => widget.onChanged((widget.value - widget.step).clamp(widget.min, widget.max)),
            ),
            Expanded(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => setState(() => _hovered = true),
                onExit: (_) => setState(() => _hovered = false),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final w = constraints.maxWidth > 0 ? constraints.maxWidth : 1.0;
                    final usable = (w - thumbW).clamp(1.0, double.infinity);
                    final thumbLeft = _frac * usable;

                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (d) {
                        setState(() => _dragging = true);
                        _setFrac((d.localPosition.dx - thumbW / 2) / usable);
                      },
                      onHorizontalDragUpdate: (d) =>
                          _setFrac((d.localPosition.dx - thumbW / 2) / usable),
                      onHorizontalDragEnd: (_) => setState(() => _dragging = false),
                      onHorizontalDragCancel: () => setState(() => _dragging = false),
                      onTapDown: (d) => _setFrac((d.localPosition.dx - thumbW / 2) / usable),
                      child: SizedBox(
                        height: 36,
                        child: Stack(
                          alignment: Alignment.centerLeft,
                          children: [
                            Container(
                              height: active ? 7 : 6,
                              width: double.infinity,
                              color: colors.surfaceVariant,
                            ),
                            Container(
                              height: active ? 7 : 6,
                              width: thumbLeft + thumbW / 2,
                              color: colors.primary,
                            ),
                            Positioned(
                              left: thumbLeft,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 90),
                                width: thumbW,
                                height: thumbH,
                                decoration: BoxDecoration(
                                  color: _dragging ? colors.primary : colors.onSurface,
                                  border: Border.all(
                                    color: _dragging ? colors.onSurface : colors.primary,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: tr('Increase', 'Увеличить'),
              icon: Icon(Icons.add, size: 16, color: colors.onSurfaceVariant),
              onPressed: () => widget.onChanged((widget.value + widget.step).clamp(widget.min, widget.max)),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message: widget.defaultValue != null ? tr('Reset', 'Сбросить') : '',
              child: MouseRegion(
                cursor: widget.defaultValue != null
                    ? SystemMouseCursors.click
                    : MouseCursor.defer,
                onEnter: (_) => setState(() => _readoutHover = true),
                onExit: (_) => setState(() => _readoutHover = false),
                child: GestureDetector(
                  onTap: widget.defaultValue != null
                      ? () => widget.onChanged(widget.defaultValue!)
                      : null,
                  child: Container(
                    width: 62,
                    height: 28,
                    color: _readoutHover && widget.defaultValue != null
                        ? colors.surfaceHover
                        : colors.surfaceVariant,
                    alignment: Alignment.center,
                    child: Text(
                      widget.label,
                      style: monoStyle(fontSize: 11, color: colors.onSurface),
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
