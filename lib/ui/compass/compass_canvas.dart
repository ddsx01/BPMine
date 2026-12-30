import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

enum CompassPlane {
  center(Offset(0, 0)),
  north(Offset(0, -1)),
  west(Offset(-1, 0)),
  east(Offset(1, 0)),
  south(Offset(0, 1));

  const CompassPlane(this.coords);
  final Offset coords;
}

class CompassCanvasController extends ChangeNotifier {
  CompassCanvasController({CompassPlane initial = CompassPlane.center})
      : _current = initial,
        _offset = initial.coords;

  CompassPlane _current;
  Offset _offset;
  bool interactionLocked = false;

  CompassPlane get current => _current;
  Offset get offset => _offset;

  void setOffset(Offset next) {
    _offset = Offset(next.dx.clamp(-1.15, 1.15), next.dy.clamp(-1.15, 1.15));
    notifyListeners();
  }

  void setPlaneImmediate(CompassPlane plane) {
    _current = plane;
    _offset = plane.coords;
    notifyListeners();
  }

  /// Picks the nearest of the 5 planes given a projected offset.
  static CompassPlane nearestPlane(Offset projected) {
    CompassPlane best = CompassPlane.center;
    double bestDist = double.infinity;
    for (final p in CompassPlane.values) {
      final d = (p.coords - projected).distance;
      if (d < bestDist) {
        bestDist = d;
        best = p;
      }
    }
    return best;
  }
}

/// Free 2D spatial canvas placing 5 planes around the Center hub with inertia and spring snapping.
class CompassCanvas extends StatefulWidget {
  const CompassCanvas({
    super.key,
    required this.controller,
    required this.backgroundColor,
    required this.center,
    required this.north,
    required this.west,
    required this.east,
    required this.south,
  });

  final CompassCanvasController controller;
  final Color backgroundColor;
  final Widget center;
  final Widget north;
  final Widget west;
  final Widget east;
  final Widget south;

  @override
  State<CompassCanvas> createState() => _CompassCanvasState();
}

class _CompassCanvasState extends State<CompassCanvas> with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  Offset _startOffset = Offset.zero;
  Offset _targetOffset = Offset.zero;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        final t = _anim.value;
        widget.controller.setOffset(Offset.lerp(_startOffset, _targetOffset, t)!);
      });
    widget.controller.addListener(_onExternalChange);
  }

  void _onExternalChange() {
    if (mounted) setState(() {});
  }

  void goTo(CompassPlane plane) {
    _anim.stop();
    _startOffset = widget.controller.offset;
    _targetOffset = plane.coords;
    widget.controller._current = plane;
    const spring = SpringDescription(mass: 1, stiffness: 220, damping: 28);
    _anim.animateWith(SpringSimulation(spring, 0, 1, 0));
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onExternalChange);
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _CompassScope(
      goTo: goTo,
      controller: widget.controller,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final off = widget.controller.offset;

          Widget place(CompassPlane plane, Widget child) {
            final dx = (plane.coords.dx - off.dx) * w;
            final dy = (plane.coords.dy - off.dy) * h;
            final visible = (plane.coords.dx - off.dx).abs() < 1.05 &&
                (plane.coords.dy - off.dy).abs() < 1.05;
            return Positioned(
              key: ValueKey(plane),
              left: dx,
              top: dy,
              width: w,
              height: h,
              child: Offstage(
                offstage: !visible,
                child: ClipRect(
                  child: SafeArea(child: child),
                ),
              ),
            );
          }

          return Container(
            color: widget.backgroundColor,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) {
                if (!widget.controller.interactionLocked) {
                  _anim.stop();
                }
              },
              onPanUpdate: (details) {
                if (widget.controller.interactionLocked) return;
                final cur = widget.controller.offset;
                widget.controller.setOffset(
                  Offset(cur.dx - details.delta.dx / math.max(1, w),
                      cur.dy - details.delta.dy / math.max(1, h)),
                );
              },
              onPanEnd: (details) {
                if (widget.controller.interactionLocked) return;
                final v = details.velocity.pixelsPerSecond;
                final projected = Offset(
                  widget.controller.offset.dx - (v.dx / math.max(1, w)) * 0.18,
                  widget.controller.offset.dy - (v.dy / math.max(1, h)) * 0.18,
                );
                goTo(CompassCanvasController.nearestPlane(projected));
              },
              child: SizedBox(
                width: w,
                height: h,
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    place(CompassPlane.center, widget.center),
                    place(CompassPlane.north, widget.north),
                    place(CompassPlane.west, widget.west),
                    place(CompassPlane.east, widget.east),
                    place(CompassPlane.south, widget.south),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CompassScope extends InheritedWidget {
  const _CompassScope({
    required this.goTo,
    required this.controller,
    required super.child,
  });

  final void Function(CompassPlane) goTo;
  final CompassCanvasController controller;

  @override
  bool updateShouldNotify(_CompassScope oldWidget) => false;
}

extension CompassContext on BuildContext {
  void goToPlane(CompassPlane plane) {
    dependOnInheritedWidgetOfExactType<_CompassScope>()?.goTo(plane);
  }

  void setCanvasLocked(bool locked) {
    final scope = dependOnInheritedWidgetOfExactType<_CompassScope>();
    if (scope != null) {
      scope.controller.interactionLocked = locked;
    }
  }
}
