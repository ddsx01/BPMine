import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/l10n/app_strings.dart';
import '../theme/metro_theme.dart';

class MetroToastMessage {
  final int id;
  final String text;
  final bool isError;
  final String? actionLabel;
  final VoidCallback? onAction;

  const MetroToastMessage({
    required this.id,
    required this.text,
    this.isError = false,
    this.actionLabel,
    this.onAction,
  });
}

class MetroToastController extends ChangeNotifier {
  int _nextId = 1;
  MetroToastMessage? _current;
  Timer? _timer;

  MetroToastMessage? get current => _current;

  void show(
    String text, {
    bool isError = false,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 3),
  }) {
    _timer?.cancel();
    _current = MetroToastMessage(
      id: _nextId++,
      text: text,
      isError: isError,
      actionLabel: actionLabel,
      onAction: onAction,
    );
    notifyListeners();

    // Action/error toasts stay until dismissed or acted on (WCAG 2.2.2).
    if (actionLabel == null && !isError) {
      _timer = Timer(duration, dismiss);
    }
  }

  void dismiss() {
    _timer?.cancel();
    if (_current != null) {
      _current = null;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class MetroToastHost extends StatelessWidget {
  const MetroToastHost({
    super.key,
    required this.controller,
    required this.colors,
    required this.child,
  });

  final MetroToastController controller;
  final MetroColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final msg = controller.current;
                final disableAnimations = MediaQuery.disableAnimationsOf(context);
                return IgnorePointer(
                  ignoring: msg == null,
                  child: AnimatedSwitcher(
                    duration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    reverseDuration: disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 140),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeOut,
                    transitionBuilder: (child, anim) {
                      if (disableAnimations) return child;
                      return FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, -0.25),
                            end: Offset.zero,
                          ).animate(anim),
                          child: child,
                        ),
                      );
                    },
                    child: msg == null
                        ? const SizedBox.shrink()
                        : Padding(
                            key: ValueKey(msg.id),
                            padding: const EdgeInsets.symmetric(
                              horizontal: kGutterMd,
                              vertical: kGutterSm,
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 520),
                                child: Semantics(
                                  liveRegion: true,
                                  label: msg.text,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: colors.surfaceVariant,
                                      border: Border.all(
                                        color: msg.isError ? colors.danger : colors.primary,
                                        width: 2,
                                      ),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          msg.isError ? Icons.error_outline : Icons.info_outline,
                                          size: 18,
                                          color: msg.isError ? colors.danger : colors.primary,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            msg.text,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w500,
                                              color: colors.onSurface,
                                            ),
                                          ),
                                        ),
                                        if (msg.actionLabel != null && msg.onAction != null) ...[
                                          const SizedBox(width: 8),
                                          MetroTile(
                                            color: msg.isError ? colors.danger : colors.primary,
                                            hoverColor: colors.surfaceHover,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            onTap: () {
                                              final action = msg.onAction;
                                              controller.dismiss();
                                              action?.call();
                                            },
                                            child: Text(
                                              msg.actionLabel!.toUpperCase(),
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: msg.isError ? Colors.white : colors.onPrimary,
                                              ),
                                            ),
                                          ),
                                        ],
                                        const SizedBox(width: 6),
                                        MetroTile(
                                          width: 26,
                                          height: 26,
                                          color: colors.surfaceVariant,
                                          hoverColor: colors.surfaceHover,
                                          semanticLabel: tr('Close notification', 'Закрыть уведомление'),
                                          onTap: controller.dismiss,
                                          child: Icon(
                                            Icons.close,
                                            size: 15,
                                            color: colors.onSurfaceVariant,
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
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
