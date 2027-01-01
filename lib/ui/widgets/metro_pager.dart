import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/l10n/app_strings.dart';
import '../theme/metro_theme.dart';

/// Minimalist flat Windows 8 / Metro pagination bar (`0px` corners, crisp borders,
/// tabular page indicator, optional remote continuation loading on the last page).
class MetroPager extends StatelessWidget {
  const MetroPager({
    super.key,
    required this.colors,
    required this.currentPage,
    required this.totalPages,
    this.hasMoreRemote = false,
    this.isLoading = false,
    required this.onPageChanged,
    this.onLoadMore,
  });

  final MetroColors colors;
  final int currentPage;
  final int totalPages;
  final bool hasMoreRemote;
  final bool isLoading;
  final ValueChanged<int> onPageChanged;
  final VoidCallback? onLoadMore;

  @override
  Widget build(BuildContext context) {
    final safeTotal = math.max(1, totalPages);
    if (safeTotal <= 1 && !hasMoreRemote && !isLoading) {
      return const SizedBox.shrink();
    }
    final safePage = currentPage.clamp(0, safeTotal - 1);
    final canPrev = safePage > 0 && !isLoading;
    final canNextLocal = safePage < safeTotal - 1;
    final canNext = !isLoading && (canNextLocal || (hasMoreRemote && onLoadMore != null));

    return Container(
      height: 42,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.outline, width: 1)),
      ),
      alignment: Alignment.center,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 340;
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (safeTotal > 2) ...[
                _iconTile(
                  icon: Icons.first_page,
                  tooltip: tr('First page', 'Первая страница'),
                  enabled: canPrev,
                  onTap: () => onPageChanged(0),
                ),
                const SizedBox(width: 4),
              ],
              _iconTile(
                icon: Icons.chevron_left,
                tooltip: tr('Previous page', 'Предыдущая страница'),
                enabled: canPrev,
                onTap: () => onPageChanged(safePage - 1),
              ),
              const SizedBox(width: 8),
              if (wide)
                ..._buildPageWindow(safePage, safeTotal)
              else
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    '${safePage + 1} / $safeTotal${hasMoreRemote ? '+' : ''}',
                    style: monoStyle(fontSize: 12, color: colors.onSurface),
                  ),
                ),
              const SizedBox(width: 8),
              _nextTile(
                enabled: canNext,
                onTap: () {
                  if (canNextLocal) {
                    onPageChanged(safePage + 1);
                  } else if (hasMoreRemote && onLoadMore != null) {
                    onLoadMore!();
                  }
                },
              ),
              if (!hasMoreRemote && safeTotal > 2) ...[
                const SizedBox(width: 4),
                _iconTile(
                  icon: Icons.last_page,
                  tooltip: tr('Last page', 'Последняя страница'),
                  enabled: canNextLocal && !isLoading,
                  onTap: () => onPageChanged(safeTotal - 1),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildPageWindow(int safePage, int safeTotal) {
    const windowSize = 5;
    int start = (safePage - windowSize ~/ 2).clamp(0, math.max(0, safeTotal - windowSize));
    final end = math.min(safeTotal - 1, start + windowSize - 1);
    start = math.max(0, end - windowSize + 1);

    final widgets = <Widget>[];
    for (var i = start; i <= end; i++) {
      final active = i == safePage;
      widgets.add(
        MetroTile(
          width: 30,
          height: 30,
          color: active ? colors.primary : colors.surfaceVariant,
          hoverColor: active ? colors.primary : colors.surfaceHover,
          semanticLabel: tr('Page ${i + 1}', 'Страница ${i + 1}'),
          onTap: (active || isLoading) ? null : () => onPageChanged(i),
          child: Center(
            child: Text(
              '${i + 1}',
              style: monoStyle(
                fontSize: 12,
                color: active ? colors.onPrimary : colors.onSurface,
              ),
            ),
          ),
        ),
      );
      if (i < end) widgets.add(const SizedBox(width: 4));
    }
    if (hasMoreRemote) {
      widgets.add(const SizedBox(width: 4));
      widgets.add(
        Text(
          '+',
          style: monoStyle(fontSize: 12, color: colors.onSurfaceVariant),
        ),
      );
    } else if (end < safeTotal - 1) {
      widgets.add(const SizedBox(width: 4));
      widgets.add(
        Text(
          '…',
          style: monoStyle(fontSize: 12, color: colors.onSurfaceVariant),
        ),
      );
    }
    return widgets;
  }

  Widget _iconTile({
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return MetroTile(
      width: 32,
      height: 30,
      color: colors.surfaceVariant,
      hoverColor: colors.surfaceHover,
      tooltip: tooltip,
      onTap: enabled ? onTap : null,
      child: Center(
        child: Icon(
          icon,
          size: 18,
          color: enabled ? colors.onSurface : colors.outline,
        ),
      ),
    );
  }

  Widget _nextTile({
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return MetroTile(
      width: 32,
      height: 30,
      color: colors.surfaceVariant,
      hoverColor: colors.surfaceHover,
      tooltip: tr('Next page', 'Следующая страница'),
      onTap: enabled ? onTap : null,
      child: Center(
        child: isLoading
            ? SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.primary,
                ),
              )
            : Icon(
                Icons.chevron_right,
                size: 18,
                color: enabled ? colors.onSurface : colors.outline,
              ),
      ),
    );
  }
}
