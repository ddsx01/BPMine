import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../core/backup_service.dart';
import '../../core/config_store.dart';
import '../../core/db/app_database.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/log_buffer.dart';
import '../../data/innertube/innertube_client.dart';
import '../../data/stream/stream_resolver.dart';
import '../../data/sync/lan_sync_service.dart';
import '../../player/player_controller.dart';
import '../theme/metro_theme.dart';
import '../widgets/equalizer_sheet.dart';
import '../widgets/lan_sync_view.dart';
import '../widgets/metro_slider.dart';
import '../widgets/metro_toast.dart';

/// Window 3: Full-featured 6-module Metro Settings Hub:
/// `Звук и плеер`, `Аккаунт и сеть`, `Вид и интерфейс`,
/// `Хранилище и бэкап`, `Логи и диагностика`, `Управление и о BPMine`.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.colors,
    required this.configStore,
    required this.logs,
    required this.player,
    required this.db,
    required this.innertube,
    required this.lanSync,
    required this.proxyPort,
    required this.isAuthenticated,
    required this.onToggleTheme,
    required this.onSelectAccent,
    required this.onToggleDynamicAccent,
    required this.onSignInYouTube,
    required this.onSignOutYouTube,
    required this.onSaveNetworkSettings,
    required this.onScanFolder,
    required this.onRemoveFolder,
    required this.onSetCacheLimit,
    required this.onResetDefaults,
    required this.computeCacheBytes,
    required this.onClearCache,
    required this.toast,
  });

  final MetroColors colors;
  final ConfigStore configStore;
  final LogBuffer logs;
  final PlayerController player;
  final AppDatabase db;
  final InnertubeClient innertube;
  final LanSyncService lanSync;
  final int proxyPort;
  final bool isAuthenticated;
  final VoidCallback onToggleTheme;
  final ValueChanged<Color> onSelectAccent;
  final VoidCallback onToggleDynamicAccent;
  final VoidCallback onSignInYouTube;
  final VoidCallback onSignOutYouTube;
  final Future<void> Function(String proxyUrl, String cookiesPath) onSaveNetworkSettings;
  final Future<void> Function(String folder) onScanFolder;
  final Future<void> Function(String folder) onRemoveFolder;
  final Future<void> Function(int maxBytes) onSetCacheLimit;
  final Future<void> Function() onResetDefaults;
  final Future<int> Function() computeCacheBytes;
  final Future<void> Function() onClearCache;
  final MetroToastController toast;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

enum _SettingsView { menu, sync, playback, account, appearance, storage, logs, about }

class _SettingsScreenState extends State<SettingsScreen> {
  _SettingsView _view = _SettingsView.menu;
  String _logFilter = 'ALL';
  String _logQuery = '';
  late final TextEditingController _proxyCtrl;
  late final TextEditingController _cookiesCtrl;
  final _folderCtrl = TextEditingController();
  final _logSearchCtrl = TextEditingController();
  int? _cacheBytes;
  bool _scanning = false;
  bool _testingNet = false;
  String? _netStatus;

  @override
  void initState() {
    super.initState();
    _proxyCtrl = TextEditingController(text: widget.configStore.config.proxyUrl);
    _cookiesCtrl = TextEditingController(text: widget.configStore.config.youtubeCookiesPath);
    _refreshCacheSize();
  }

  Future<void> _refreshCacheSize() async {
    final bytes = await widget.computeCacheBytes();
    if (mounted) setState(() => _cacheBytes = bytes);
  }

  @override
  void dispose() {
    _proxyCtrl.dispose();
    _cookiesCtrl.dispose();
    _folderCtrl.dispose();
    _logSearchCtrl.dispose();
    super.dispose();
  }

  List<String> _suggestedFolders(AppConfig cfg) {
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '';
    final candidates = <String>[
      if ((Platform.isWindows || Platform.isLinux) && home.isNotEmpty) ...[
        p.join(home, 'Music'),
        p.join(home, 'Downloads'),
      ],
      if (Platform.isAndroid) ...[
        '/storage/emulated/0/Music',
        '/storage/emulated/0/Download',
      ],
    ];
    return candidates.where((f) => !cfg.localFolders.contains(f)).toList();
  }

  Future<void> _scan(String folder) async {
    if (folder.trim().isEmpty || _scanning) return;
    setState(() => _scanning = true);
    try {
      await widget.onScanFolder(folder.trim());
      widget.toast.show(
        tr('Scan complete: ${p.basename(folder)}', 'Сканирование завершено: ${p.basename(folder)}'),
      );
    } catch (e) {
      widget.toast.show(tr('Error: $e', 'Ошибка: $e'), isError: true);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _testNetwork() async {
    if (_testingNet) return;
    setState(() {
      _testingNet = true;
      _netStatus = null;
    });
    final sw = Stopwatch()..start();
    try {
      await widget.innertube.getSearchSuggestions('music');
      sw.stop();
      if (!mounted) return;
      setState(() {
        _netStatus = 'OK · ${sw.elapsedMilliseconds} ${tr("ms", "мс")}';
        _testingNet = false;
      });
    } catch (e) {
      sw.stop();
      if (!mounted) return;
      setState(() {
        _netStatus = tr('Error: $e', 'Ошибка: $e');
        _testingNet = false;
      });
    }
  }

  String _sleepBadgeText() {
    if (widget.player.sleepAfterTrack) return tr('⏱ TRACK', '⏱ ТРЕК');
    final rem = widget.player.sleepRemaining;
    if (rem != null) return '⏱ ${formatDuration(rem)}';
    return widget.player.state.eqPresetName;
  }

  String _viewTitle() => switch (_view) {
        _SettingsView.menu => tr('Settings', 'Настройки'),
        _SettingsView.sync => tr('LAN Sync', 'Синхронизация в сети'),
        _SettingsView.playback => tr('Audio & player', 'Звук и плеер'),
        _SettingsView.account => tr('Account & network', 'Аккаунт и сеть'),
        _SettingsView.appearance => tr('Appearance', 'Вид и интерфейс'),
        _SettingsView.storage => tr('Storage & backup', 'Хранилище и бэкап'),
        _SettingsView.logs => tr('Logs & diagnostics', 'Логи и диагностика'),
        _SettingsView.about => tr('Controls & about', 'Управление и о BPMine'),
      };

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.configStore,
        widget.logs,
        widget.player,
        widget.lanSync,
      ]),
      builder: (context, _) {
        final cfg = widget.configStore.config;
        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= kDesktopBreakpoint;
            final isRoot = _view == _SettingsView.menu;
            return Padding(
              padding: EdgeInsets.fromLTRB(
                isDesktop ? kGutterLg : kGutterMd,
                isDesktop ? kGutterMd : kGutterSm,
                isDesktop ? kGutterLg : kGutterMd,
                0,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1040),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          if (!isRoot) ...[
                            MetroTile(
                              width: 36,
                              height: 36,
                              color: colors.surfaceVariant,
                              hoverColor: colors.surfaceHover,
                              hoverBorder: Border.all(
                                color: colors.primary.withValues(alpha: 0.7),
                                width: 1,
                              ),
                              tooltip: tr('Back', 'Назад'),
                              onTap: () => setState(() => _view = _SettingsView.menu),
                              child: Icon(Icons.arrow_back, size: 18, color: colors.onSurface),
                            ),
                            const SizedBox(width: kGutterSm),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _viewTitle(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: isDesktop ? 28 : 22,
                                    fontWeight: FontWeight.w300,
                                    color: colors.onSurface,
                                  ),
                                ),
                                if (isRoot)
                                  Text(
                                    'BPMine · ${cfg.isDark ? tr("Dark", "Тёмная") : tr("Light", "Светлая")} · ${widget.isAuthenticated ? "YouTube Music" : tr("Guest", "Гость")}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: monoStyle(fontSize: 10, color: colors.onSurfaceVariant),
                                  ),
                              ],
                            ),
                          ),
                          if (isRoot) ...[
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                              tooltip: cfg.isDark
                                  ? tr('Light theme', 'Светлая тема')
                                  : tr('Dark theme', 'Тёмная тема'),
                              icon: MetroIconSwap(
                                icon: cfg.isDark
                                    ? Icons.dark_mode_outlined
                                    : Icons.light_mode_outlined,
                                size: 19,
                                color: colors.primary,
                              ),
                              onPressed: widget.onToggleTheme,
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                              tooltip: tr('Dynamic accent', 'Автоакцент'),
                              icon: Icon(
                                Icons.auto_awesome_outlined,
                                size: 19,
                                color: cfg.useDynamicAccent
                                    ? colors.primary
                                    : colors.onSurfaceVariant,
                              ),
                              onPressed: widget.onToggleDynamicAccent,
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                              tooltip: widget.player.hasSleepTimer
                                  ? tr('Cancel sleep timer', 'Снять таймер сна')
                                  : tr('Sleep timer: 30 min', 'Таймер сна: 30 мин'),
                              icon: Icon(
                                Icons.bedtime_outlined,
                                size: 19,
                                color: widget.player.hasSleepTimer
                                    ? colors.primary
                                    : colors.onSurfaceVariant,
                              ),
                              onPressed: () {
                                if (widget.player.hasSleepTimer) {
                                  widget.player.cancelSleepTimer();
                                  widget.toast.show(tr('Sleep timer cancelled', 'Таймер сна снят'));
                                } else {
                                  widget.player.setSleepTimer(const Duration(minutes: 30));
                                  widget.toast.show(tr('Sleep timer: 30 min', 'Таймер сна: 30 мин'));
                                }
                              },
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                              tooltip: _cacheBytes == null
                                  ? tr('Clear cache', 'Очистить кэш')
                                  : '${tr("Clear cache", "Очистить кэш")} (${formatBytes(_cacheBytes!)})',
                              icon: Icon(
                                Icons.cleaning_services_outlined,
                                size: 19,
                                color: colors.danger,
                              ),
                              onPressed: () async {
                                await widget.onClearCache();
                                await _refreshCacheSize();
                                widget.toast.show(tr('Cache cleared', 'Кэш очищен'));
                              },
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: kGutterMd),
                      Expanded(
                        child: MetroSubViewTransition(
                          viewKey: _view.name,
                          child: switch (_view) {
                            _SettingsView.menu => _buildMenuBlocks(colors, cfg, isDesktop),
                            _SettingsView.sync => LanSyncView(
                                colors: colors,
                                lanSync: widget.lanSync,
                                configStore: widget.configStore,
                                toast: widget.toast,
                              ),
                            _SettingsView.playback => _buildPlaybackTab(colors, cfg),
                            _SettingsView.account => _buildAccountTab(colors),
                            _SettingsView.appearance => _buildAppearanceTab(colors, cfg),
                            _SettingsView.storage => _buildStorageTab(colors, cfg),
                            _SettingsView.logs => _buildLogsTab(colors),
                            _SettingsView.about => _buildAboutTab(colors, cfg),
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _sectionLabel(MetroColors colors, String text) {
    return Row(
      children: [
        Container(width: 3, height: 14, color: colors.primary),
        const SizedBox(width: 8),
        Text(text, style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant)),
      ],
    );
  }

  Widget _buildMenuBlocks(MetroColors colors, AppConfig cfg, bool isDesktop) {
    final logLines = widget.logs.formatAll(maxLines: 300);
    final lines = logLines.isEmpty ? const <String>[] : logLines.split('\n');
    final logCount = lines.length;
    final errCount = lines.where((l) => l.contains('[ERROR]')).length;

    final peers = widget.lanSync.peers;
    final syncOn = widget.lanSync.isRunning;
    final syncSubtitle = !syncOn
        ? tr('Off · tap to configure', 'Выключена · нажмите для настройки')
        : peers.isEmpty
            ? tr('Active · searching devices…', 'Активна · поиск устройств в сети…')
            : '${tr("Online", "В сети")}: ${pluralCount(peers.length, enOne: "device", enMany: "devices", ruOne: "устройство", ruFew: "устройства", ruMany: "устройств")}';

    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        MetroTile(
          color: colors.surfaceVariant,
          hoverColor: colors.surfaceHover,
          hoverBorder: Border.all(color: colors.primary.withValues(alpha: 0.7), width: 1),
          padding: const EdgeInsets.all(kGutterMd),
          onTap: () {
            widget.lanSync.scanNow();
            setState(() => _view = _SettingsView.sync);
          },
          child: Row(
            children: [
              Icon(
                Icons.devices,
                size: 22,
                color: syncOn ? colors.primary : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Sync', 'Синхронизация'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w400,
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      syncSubtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: syncOn
                    ? tr('Sync is enabled', 'Синхронизация включена')
                    : tr('Sync is off', 'Синхронизация выключена'),
                child: Icon(
                  syncOn ? Icons.wifi_tethering : Icons.wifi_tethering_off,
                  size: 18,
                  color: syncOn ? colors.success : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, size: 18, color: colors.onSurfaceVariant),
            ],
          ),
        ),
        const SizedBox(height: kGutterSm),
        GridView.count(
          crossAxisCount: isDesktop ? 3 : 2,
          crossAxisSpacing: kGutterSm,
          mainAxisSpacing: kGutterSm,
          childAspectRatio: isDesktop ? 1.65 : 1.15,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            MetroStaggerEntrance(
              index: 0,
              child: _settingsBlock(
                colors: colors,
                icon: Icons.tune,
                title: tr('Audio & player', 'Звук и плеер'),
                description: tr('Sleep timer, EQ, wave', 'Таймер сна, EQ, волна'),
                badge: _sleepBadgeText(),
                badgeColor:
                    widget.player.hasSleepTimer ? colors.primary : colors.onSurfaceVariant,
                onTap: () => setState(() => _view = _SettingsView.playback),
              ),
            ),
            MetroStaggerEntrance(
              index: 1,
              child: _settingsBlock(
                colors: colors,
                icon: Icons.person_outline,
                title: tr('Account & network', 'Аккаунт и сеть'),
                description: tr('YouTube Music, proxy, cookies', 'YouTube Music, прокси, cookies'),
                badge: '',
                badgeIcon: widget.isAuthenticated
                    ? Icons.cloud_done_outlined
                    : Icons.cloud_off_outlined,
                badgeColor: widget.isAuthenticated ? colors.success : colors.onSurfaceVariant,
                onTap: () => setState(() => _view = _SettingsView.account),
              ),
            ),
            MetroStaggerEntrance(
              index: 2,
              child: _settingsBlock(
                colors: colors,
                icon: Icons.palette_outlined,
                title: tr('Appearance', 'Вид и интерфейс'),
                description: tr(
                  'Theme, language, colors, animations',
                  'Тема, язык, цвета, анимации',
                ),
                badge: cfg.locale.toUpperCase(),
                badgeIcon: cfg.isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
                swatch: colors.primary,
                onTap: () => setState(() => _view = _SettingsView.appearance),
              ),
            ),
            MetroStaggerEntrance(
              index: 3,
              child: _settingsBlock(
                colors: colors,
                icon: Icons.storage_outlined,
                title: tr('Storage & backup', 'Хранилище и бэкап'),
                description: tr('Cache, folders, JSON backup', 'Кэш, папки, JSON-бэкап'),
                badge: _cacheBytes == null ? '…' : formatBytes(_cacheBytes!),
                onTap: () => setState(() => _view = _SettingsView.storage),
              ),
            ),
            MetroStaggerEntrance(
              index: 4,
              child: _settingsBlock(
                colors: colors,
                icon: Icons.terminal,
                title: tr('Logs & diagnostics', 'Логи и диагностика'),
                description: tr('Events, filters, status', 'События, фильтры, статус'),
                badge: errCount > 0 ? '$logCount · $errCount ERR' : '$logCount',
                badgeColor: errCount > 0 ? colors.danger : colors.onSurfaceVariant,
                onTap: () => setState(() => _view = _SettingsView.logs),
              ),
            ),
            MetroStaggerEntrance(
              index: 5,
              child: _settingsBlock(
                colors: colors,
                icon: Icons.keyboard_outlined,
                title: tr('Controls & about', 'Управление и о BPMine'),
                description: tr('Shortcuts, gestures, stats', 'Клавиши, жесты, статистика'),
                badge: 'v1.0',
                onTap: () => setState(() => _view = _SettingsView.about),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _settingsBlock({
    required MetroColors colors,
    required IconData icon,
    required String title,
    required String description,
    required String badge,
    IconData? badgeIcon,
    Color? badgeColor,
    Color? swatch,
    required VoidCallback onTap,
  }) {
    return MetroTile(
      color: colors.surfaceVariant,
      hoverColor: colors.surfaceHover,
      hoverBorder: Border.all(color: colors.primary.withValues(alpha: 0.7), width: 1),
      padding: const EdgeInsets.all(kGutterMd),
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, size: 22, color: colors.primary),
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (swatch != null) ...[
                      Container(width: 12, height: 12, color: swatch),
                      const SizedBox(width: 6),
                    ],
                    if (badgeIcon != null)
                      Icon(badgeIcon, size: 16, color: badgeColor ?? colors.onSurfaceVariant)
                    else
                      Flexible(
                        child: Text(
                          badge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: monoStyle(
                            fontSize: 10,
                            color: badgeColor ?? colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w400,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _toggleRow({
    required MetroColors colors,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required VoidCallback onTap,
  }) {
    return MetroTile(
      color: colors.surfaceVariant,
      hoverColor: colors.surfaceHover,
      border: Border.all(color: value ? colors.primary : colors.outline, width: 1),
      padding: const EdgeInsets.symmetric(horizontal: kGutterMd, vertical: 12),
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: 20, color: value ? colors.primary : colors.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: colors.onSurface),
                ),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: value ? colors.primary : colors.surface,
              border: Border.all(
                color: value ? colors.primary : colors.outline,
                width: 1,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              value ? Icons.check : Icons.remove,
              size: 16,
              color: value ? colors.onPrimary : colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _chipOption({
    required MetroColors colors,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return MetroTile(
      height: 32,
      color: active ? colors.primary : colors.surface,
      hoverColor: active ? colors.primary : colors.surfaceHover,
      border: Border.all(color: active ? colors.primary : colors.outline, width: 1),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      onTap: onTap,
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? colors.onPrimary : colors.onSurface,
          ),
        ),
      ),
    );
  }

  Widget _buildPlaybackTab(MetroColors colors, AppConfig cfg) {
    final st = widget.player.state;
    final rem = widget.player.sleepRemaining;
    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        _sectionLabel(colors, tr('SLEEP TIMER', 'ТАЙМЕР СНА')),
        const SizedBox(height: kGutterXs),
        Container(
          padding: const EdgeInsets.all(kGutterMd),
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            border: Border.all(color: colors.outline, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.bedtime_outlined, size: 18, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.player.sleepAfterTrack
                          ? tr('Stop at end of current track', 'Остановка в конце текущего трека')
                          : rem != null
                              ? '${tr("Remaining", "Осталось")}: ${formatDuration(rem)}'
                              : tr('Timer off', 'Таймер выключен'),
                      style: monoStyle(
                        fontSize: 12,
                        color: widget.player.hasSleepTimer ? colors.primary : colors.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: kGutterSm),
              Wrap(
                spacing: kGutterXs,
                runSpacing: kGutterXs,
                children: [
                  _chipOption(
                    colors: colors,
                    label: tr('Off', 'Выкл'),
                    active: !widget.player.hasSleepTimer,
                    onTap: widget.player.cancelSleepTimer,
                  ),
                  for (final mins in const [15, 30, 45, 60])
                    _chipOption(
                      colors: colors,
                      label: '$mins ${tr("min", "мин")}',
                      active: false,
                      onTap: () {
                        widget.player.setSleepTimer(Duration(minutes: mins));
                        widget.toast.show(
                        tr('Sleep timer: $mins min', 'Таймер сна: $mins мин'),
                      );
                      },
                    ),
                  _chipOption(
                    colors: colors,
                    label: tr('End of track', 'Конец трека'),
                    active: widget.player.sleepAfterTrack,
                    onTap: () {
                      widget.player.setSleepAfterTrack();
                      widget.toast.show(
                      tr(
                        'Playback will stop after this track',
                        'Остановка после текущего трека',
                      ),
                    );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: kGutterMd),
        _sectionLabel(colors, tr('EQUALIZER & VOLUME', 'ЭКВАЛАЙЗЕР И ГРОМКОСТЬ')),
        const SizedBox(height: kGutterXs),
        Container(
          padding: const EdgeInsets.all(kGutterMd),
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            border: Border.all(color: colors.outline, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: kGutterXs,
                runSpacing: kGutterXs,
                children: [
                  for (final preset in kEqPresets)
                    _chipOption(
                      colors: colors,
                      label: preset.name,
                      active: st.eqPresetName == preset.name,
                      onTap: () => widget.player.applyEqPreset(preset),
                    ),
                ],
              ),
              const SizedBox(height: kGutterSm),
              MetroSlider(
                colors: colors,
                icon: Icons.graphic_eq,
                tooltip: tr('Preamp', 'Преамп'),
                value: st.preampDb,
                min: -6.0,
                max: 6.0,
                step: 0.5,
                defaultValue: 0.0,
                label: '${st.preampDb >= 0 ? "+" : ""}${st.preampDb.toStringAsFixed(1)} ${tr("dB", "дБ")}',
                onChanged: widget.player.setPreampDb,
              ),
              MetroSlider(
                colors: colors,
                icon: Icons.speed,
                tooltip: tr('Speed', 'Скорость'),
                value: st.speed,
                min: 0.5,
                max: 2.0,
                step: 0.05,
                defaultValue: 1.0,
                label: '${st.speed.toStringAsFixed(2)}x',
                onChanged: widget.player.setSpeed,
              ),
              const SizedBox(height: kGutterXs),
              Wrap(
                spacing: kGutterXs,
                runSpacing: kGutterXs,
                children: [
                  MetroTile(
                    height: 36,
                    color: colors.primary,
                    hoverColor: colors.surfaceHover,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    onTap: () => showEqualizerSheet(
                      context: context,
                      colors: colors,
                      player: widget.player,
                      targetTrack: widget.player.state.currentTrack,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.equalizer, size: 16, color: colors.onPrimary),
                        const SizedBox(width: 6),
                        Text(
                          tr('Open equalizer', 'Открыть эквалайзер'),
                          style: TextStyle(fontSize: 12, color: colors.onPrimary),
                        ),
                      ],
                    ),
                  ),
                  if (cfg.trackEq.isNotEmpty)
                    MetroTile(
                      height: 36,
                      color: colors.surface,
                      hoverColor: colors.surfaceHover,
                      border: Border.all(color: colors.danger, width: 1),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      onTap: () async {
                        await widget.player.clearAllTrackEq();
                        widget.toast.show(
                          tr('Track EQs cleared', 'Индивидуальные EQ сброшены'),
                        );
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.restart_alt, size: 16, color: colors.danger),
                          const SizedBox(width: 6),
                          Text(
                            '${tr("Reset track EQs", "Сбросить EQ треков")} (${cfg.trackEq.length})',
                            style: TextStyle(fontSize: 12, color: colors.danger),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: kGutterMd),
        _sectionLabel(colors, tr('PLAYBACK', 'ВОСПРОИЗВЕДЕНИЕ')),
        const SizedBox(height: kGutterXs),
        Container(
          padding: const EdgeInsets.all(kGutterMd),
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            border: Border.all(color: colors.outline, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.network_check, size: 18, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Quality / network', 'Качество / сеть'),
                      style: TextStyle(fontSize: 13, color: colors.onSurface),
                    ),
                  ),
                  for (final opt in [
                    ('auto', Icons.auto_mode, tr('Auto (network adaptive)', 'Авто (адаптивно по сети)')),
                    ('low', Icons.signal_cellular_alt_1_bar, tr('Data Saver (~56 kbps)', 'Экономия (~56 кбит/с)')),
                    ('medium', Icons.signal_cellular_alt_2_bar, tr('Medium (~85 kbps)', 'Среднее (~85 кбит/с)')),
                    ('high', Icons.signal_cellular_alt, tr('High (~145 kbps)', 'Высокое (~145 кбит/с)')),
                    ('max', Icons.high_quality_outlined, tr('Max (up to 256+ kbps)', 'Максимум (до 256+ кбит/с)')),
                  ]) ...[
                    const SizedBox(width: 4),
                    MetroTile(
                      width: 34,
                      height: 34,
                      color: cfg.audioQuality == opt.$1 ? colors.primary : colors.surface,
                      hoverColor: cfg.audioQuality == opt.$1 ? colors.primary : colors.surfaceHover,
                      border: Border.all(
                        color: cfg.audioQuality == opt.$1 ? colors.primary : colors.outline,
                        width: 1,
                      ),
                      tooltip: opt.$3,
                      onTap: () async {
                        await widget.configStore.update((c) => c.copyWith(audioQuality: opt.$1));
                        widget.player.cacheServer.resolver.clearCache();
                        widget.toast.show('${tr("Quality", "Качество")}: ${opt.$3}');
                      },
                      child: Center(
                        child: Icon(
                          opt.$2,
                          size: 16,
                          color: cfg.audioQuality == opt.$1
                              ? colors.onPrimary
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: kGutterXs),
              ListenableBuilder(
                listenable: widget.player.cacheServer,
                builder: (context, _) {
                  final cache = widget.player.cacheServer;
                  final selected = StreamQuality.fromString(cfg.audioQuality);
                  final isAuto = selected == StreamQuality.auto;
                  final activeTier = isAuto ? cache.autoSelectedTier : selected;
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border(
                        left: BorderSide(color: colors.primary, width: 2),
                        top: BorderSide(color: colors.outline, width: 1),
                        right: BorderSide(color: colors.outline, width: 1),
                        bottom: BorderSide(color: colors.outline, width: 1),
                      ),
                    ),
                    child: Row(
                      children: [
                        MetroQualityBars(
                          colors: colors,
                          quality: activeTier,
                          height: 12,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isAuto
                                ? '${tr("Auto", "Авто")} → ${activeTier.detail}'
                                : activeTier.detailRu,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: colors.onSurface),
                          ),
                        ),
                        if (isAuto) ...[
                          if (cache.recentStalls > 0) ...[
                            Tooltip(
                              message: tr(
                                  'Network stalls detected (${cache.recentStalls})',
                                  'Обнаружены задержки сети (${cache.recentStalls})',
                                ),
                              child: const Icon(
                                Icons.warning_amber,
                                size: 13,
                                color: Color(0xFFFA6800),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Text(
                            cache.hasNetworkSample
                                ? cache.formattedThroughput
                                : tr('Measuring network…', 'Оценка сети…'),
                            style: monoStyle(
                              fontSize: 10,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: kGutterXs),
        _toggleRow(
          colors: colors,
          icon: Icons.fast_forward_outlined,
          title: tr('Prefetch next track', 'Предзагрузка следующего трека'),
          subtitle: tr(
            'Cache the start of the next track ahead',
            'Кэшировать начало следующего трека заранее',
          ),
          value: cfg.prefetchNextTrack,
          onTap: () => widget.configStore
              .update((c) => c.copyWith(prefetchNextTrack: !cfg.prefetchNextTrack)),
        ),
        const SizedBox(height: kGutterXs),
        _toggleRow(
          colors: colors,
          icon: Icons.waves,
          title: tr('Auto-continue Wave', 'Автопродолжение Волны'),
          subtitle: tr(
            'Load similar tracks at the end of queue',
            'Подгружать похожие треки в конце очереди',
          ),
          value: cfg.autoRadio,
          onTap: () => widget.configStore.update((c) => c.copyWith(autoRadio: !c.autoRadio)),
        ),
        const SizedBox(height: kGutterXs),
        _toggleRow(
          colors: colors,
          icon: Icons.restore,
          title: tr('Restore queue', 'Восстанавливать очередь'),
          subtitle: tr(
            'Restore your last queue on startup',
            'Возвращать последнюю очередь при запуске',
          ),
          value: cfg.restoreQueueOnStart,
          onTap: () => widget.configStore
              .update((c) => c.copyWith(restoreQueueOnStart: !c.restoreQueueOnStart)),
        ),
        const SizedBox(height: kGutterXs),
        Container(
          padding: const EdgeInsets.all(kGutterMd),
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            border: Border.all(color: colors.outline, width: 1),
          ),
          child: Row(
            children: [
              Icon(Icons.fast_forward_outlined, size: 18, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Seek step', 'Шаг перемотки'),
                  style: TextStyle(fontSize: 14, color: colors.onSurface),
                ),
              ),
              Wrap(
                spacing: 4,
                children: [
                  for (final sec in const [5, 10, 15, 30])
                    _chipOption(
                      colors: colors,
                      label: '$sec${tr("s", "с")}',
                      active: cfg.seekStepSeconds == sec,
                      onTap: () =>
                          widget.configStore.update((c) => c.copyWith(seekStepSeconds: sec)),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAccountTab(MetroColors colors) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        Container(
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            border: Border(
              left: BorderSide(
                color: widget.isAuthenticated ? colors.success : colors.outline,
                width: 4,
              ),
              top: BorderSide(color: colors.outline, width: 1),
              right: BorderSide(color: colors.outline, width: 1),
              bottom: BorderSide(color: colors.outline, width: 1),
            ),
          ),
          padding: const EdgeInsets.all(kGutterMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.isAuthenticated
                              ? tr('YouTube Music connected', 'YouTube Music подключён')
                              : tr('Guest mode', 'Гостевой режим'),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.isAuthenticated
                              ? tr(
                                'Subscription sync and restriction bypass active',
                                'Синхронизация подписок и обход ограничений активны',
                              )
                              : tr(
                                'Sign in for reliable playback and sync',
                                'Войдите для стабильного воспроизведения и синхронизации',
                              ),
                          style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: kGutterSm),
              Wrap(
                spacing: kGutterXs,
                runSpacing: kGutterXs,
                children: [
                  MetroTile(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    color: colors.primary,
                    hoverColor: colors.surfaceHover,
                    onTap: widget.onSignInYouTube,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.isAuthenticated ? Icons.refresh : Icons.login,
                          size: 16,
                          color: colors.onPrimary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          widget.isAuthenticated
                              ? tr('Refresh session', 'Обновить сессию')
                              : tr('Sign in', 'Войти'),
                          style: TextStyle(fontSize: 12, color: colors.onPrimary),
                        ),
                      ],
                    ),
                  ),
                  MetroTile(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    color: colors.surface,
                    hoverColor: colors.surfaceHover,
                    border: Border.all(color: colors.outline, width: 1),
                    onTap: _testingNet ? null : _testNetwork,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.network_check, size: 16, color: colors.primary),
                        const SizedBox(width: 6),
                        Text(
                          _testingNet ? tr('Checking…', 'Проверка…') : tr('Test network', 'Тест сети'),
                          style: TextStyle(fontSize: 12, color: colors.onSurface),
                        ),
                      ],
                    ),
                  ),
                  if (widget.isAuthenticated)
                    MetroTile(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      color: colors.surface,
                      hoverColor: colors.surfaceHover,
                      border: Border.all(color: colors.danger, width: 1),
                      onTap: widget.onSignOutYouTube,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.logout, size: 16, color: colors.danger),
                          const SizedBox(width: 6),
                          Text(tr('Sign out', 'Выйти'), style: TextStyle(fontSize: 12, color: colors.danger)),
                        ],
                      ),
                    ),
                ],
              ),
              if (_netStatus != null) ...[
                const SizedBox(height: kGutterXs),
                Text(
                  _netStatus!,
                  style: monoStyle(
                    fontSize: 11,
                    color: _netStatus!.startsWith('OK') ? colors.success : colors.danger,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: kGutterMd),
        _sectionLabel(colors, tr('NETWORK & COOKIES', 'СЕТЬ И COOKIES')),
        const SizedBox(height: kGutterXs),
        Container(
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            border: Border.all(color: colors.outline, width: 1),
          ),
          padding: const EdgeInsets.all(kGutterMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _proxyCtrl,
                style: TextStyle(color: colors.onSurface, fontSize: 14),
                decoration: InputDecoration(
                  labelText: tr('Proxy server', 'Прокси-сервер'),
                  hintText: 'http://host:port',
                  hintStyle: TextStyle(color: colors.onSurfaceVariant),
                  prefixIcon: Icon(Icons.vpn_key_outlined, size: 18, color: colors.onSurfaceVariant),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
              const SizedBox(height: kGutterSm),
              TextField(
                controller: _cookiesCtrl,
                style: TextStyle(color: colors.onSurface, fontSize: 14),
                decoration: InputDecoration(
                  labelText: tr('Path to cookies.txt', 'Путь к cookies.txt'),
                  hintText: 'C:\\path\\to\\cookies.txt',
                  hintStyle: TextStyle(color: colors.onSurfaceVariant),
                  prefixIcon: Icon(Icons.cookie_outlined, size: 18, color: colors.onSurfaceVariant),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
              const SizedBox(height: kGutterSm),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  MetroTile(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    color: colors.surface,
                    hoverColor: colors.surfaceHover,
                    border: Border.all(color: colors.outline, width: 1),
                    onTap: () {
                      _proxyCtrl.clear();
                      _cookiesCtrl.clear();
                    },
                    child: Center(
                      child: Text(tr('Clear', 'Очистить'), style: TextStyle(fontSize: 12, color: colors.onSurface)),
                    ),
                  ),
                  const SizedBox(width: kGutterXs),
                  MetroTile(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    color: colors.primary,
                    hoverColor: colors.surfaceHover,
                    onTap: () async {
                      await widget.onSaveNetworkSettings(
                        _proxyCtrl.text.trim(),
                        _cookiesCtrl.text.trim(),
                      );
                      widget.toast.show(tr('Saved', 'Сохранено'));
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check, size: 16, color: colors.onPrimary),
                        const SizedBox(width: 6),
                        Text(tr('Save', 'Сохранить'), style: TextStyle(fontSize: 12, color: colors.onPrimary)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _themePreviewCard({
    required MetroColors colors,
    required bool dark,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final bg = dark ? const Color(0xFF000000) : const Color(0xFFF3F3F3);
    final tile = dark ? const Color(0xFF1D1D1D) : const Color(0xFFE6E6E6);
    final fg = dark ? Colors.white : Colors.black;
    return Expanded(
      child: MetroTile(
        height: 92,
        color: colors.surfaceVariant,
        hoverColor: colors.surfaceHover,
        border: Border.all(
          color: selected ? colors.primary : colors.outline,
          width: selected ? 2 : 1,
        ),
        padding: const EdgeInsets.all(10),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                color: bg,
                padding: const EdgeInsets.all(6),
                child: Row(
                  children: [
                    Container(width: 24, color: colors.primary),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(child: Container(color: tile)),
                          const SizedBox(height: 4),
                          Expanded(
                            child: Container(
                              color: fg.withValues(alpha: 0.14),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  dark ? tr('Dark', 'Тёмная') : tr('Light', 'Светлая'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: colors.onSurface,
                  ),
                ),
                if (selected) Icon(Icons.check, size: 16, color: colors.primary),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAppearanceTab(MetroColors colors, AppConfig cfg) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        _sectionLabel(colors, tr('LANGUAGE', 'ЯЗЫК')),
        const SizedBox(height: kGutterXs),
        Row(
          children: [
            for (final loc in AppLocale.values) ...[
              if (loc != AppLocale.values.first) const SizedBox(width: kGutterSm),
              Expanded(
                child: MetroTile(
                  height: 48,
                  color: cfg.locale == loc.code ? colors.primary : colors.surfaceVariant,
                  hoverColor:
                      cfg.locale == loc.code ? colors.primary : colors.surfaceHover,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  onTap: () async {
                    await widget.configStore.update((c) => c.copyWith(locale: loc.code));
                    widget.toast.show(
                      loc == AppLocale.ru ? 'Язык: Русский' : 'Language: English',
                    );
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        loc.nativeName,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: cfg.locale == loc.code
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: cfg.locale == loc.code
                              ? colors.onPrimary
                              : colors.onSurface,
                        ),
                      ),
                      if (cfg.locale == loc.code)
                        Icon(Icons.check, size: 18, color: colors.onPrimary),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: kGutterMd),
        _sectionLabel(colors, tr('THEME', 'ТЕМА')),
        const SizedBox(height: kGutterXs),
        Row(
          children: [
            _themePreviewCard(
              colors: colors,
              dark: true,
              selected: cfg.isDark,
              onTap: () {
                if (!cfg.isDark) widget.onToggleTheme();
              },
            ),
            const SizedBox(width: kGutterSm),
            _themePreviewCard(
              colors: colors,
              dark: false,
              selected: !cfg.isDark,
              onTap: () {
                if (cfg.isDark) widget.onToggleTheme();
              },
            ),
          ],
        ),
        const SizedBox(height: kGutterMd),
        _sectionLabel(colors, tr('ACCENT COLOR', 'АКЦЕНТНЫЙ ЦВЕТ')),
        const SizedBox(height: kGutterXs),
        _toggleRow(
          colors: colors,
          icon: Icons.auto_awesome_outlined,
          title: tr('Dynamic accent from cover art', 'Автоакцент из обложки'),
          subtitle: tr(
            'Match interface color to the current track',
            'Подстраивать цвет интерфейса под текущий трек',
          ),
          value: cfg.useDynamicAccent,
          onTap: widget.onToggleDynamicAccent,
        ),
        const SizedBox(height: kGutterXs),
        Row(
          children: List.generate(kMetroAccentPresets.length, (i) {
            final c = kMetroAccentPresets[i];
            final selected = !cfg.useDynamicAccent && cfg.accentColor == c.toARGB32();
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : kGutterXs),
                child: MetroTile(
                  height: 52,
                  color: c,
                  border: selected ? Border.all(color: colors.onSurface, width: 2) : null,
                  onTap: () => widget.onSelectAccent(c),
                  child: selected
                      ? const MetroIconSwap(
                          icon: Icons.check,
                          size: 20,
                          color: Colors.white,
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: kGutterMd),
        _sectionLabel(colors, tr('EFFECTS', 'ЭФФЕКТЫ')),
        const SizedBox(height: kGutterXs),
        _toggleRow(
          colors: colors,
          icon: Icons.animation,
          title: tr('Interface animations', 'Анимации интерфейса'),
          subtitle: tr(
            'Smooth transitions, waves, and tile response',
            'Плавные переходы, волны и отклик плиток',
          ),
          value: cfg.animationsEnabled,
          onTap: () => widget.configStore
              .update((c) => c.copyWith(animationsEnabled: !c.animationsEnabled)),
        ),
        const SizedBox(height: kGutterXs),
        _toggleRow(
          colors: colors,
          icon: Icons.graphic_eq,
          title: tr('Cover spectrum visualizer', 'Спектроанализатор на обложке'),
          subtitle: tr(
            'Live equalizer bars over track artwork',
            'Живые полосы эквалайзера поверх обложки трека',
          ),
          value: cfg.showVisualizer,
          onTap: () =>
              widget.configStore.update((c) => c.copyWith(showVisualizer: !c.showVisualizer)),
        ),
      ],
    );
  }

  Widget _buildStorageTab(MetroColors colors, AppConfig cfg) {
    final suggested = _suggestedFolders(cfg);
    final used = _cacheBytes ?? 0;
    final limit = cfg.audioCacheMaxBytes > 0 ? cfg.audioCacheMaxBytes : 1;
    final usageFrac = (used / limit).clamp(0.0, 1.0);
    final cacheLimits = <(String, int)>[
      (tr('512 MB', '512 МБ'), 512 * 1024 * 1024),
      (tr('1 GB', '1 ГБ'), 1024 * 1024 * 1024),
      (tr('2 GB', '2 ГБ'), 2 * 1024 * 1024 * 1024),
      (tr('4 GB', '4 ГБ'), 4 * 1024 * 1024 * 1024),
      (tr('8 GB', '8 ГБ'), 8 * 1024 * 1024 * 1024),
    ];

    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        _sectionLabel(colors, tr('AUDIO CACHE', 'КЭШ АУДИО')),
        const SizedBox(height: kGutterXs),
        Container(
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            border: Border.all(color: colors.outline, width: 1),
          ),
          padding: const EdgeInsets.all(kGutterMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.cached, size: 22, color: colors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ListenableBuilder(
                      listenable: widget.player.cacheServer,
                      builder: (context, _) {
                        final cache = widget.player.cacheServer;
                        return Text(
                          _cacheBytes == null
                              ? '…'
                              : '${formatBytes(used)} / ${formatBytes(cfg.audioCacheMaxBytes)} · ${cache.cachedTrackCount}',
                          style: monoStyle(fontSize: 15, color: colors.onSurface),
                        );
                      },
                    ),
                  ),
                  MetroTile(
                    width: 36,
                    height: 36,
                    color: colors.surface,
                    hoverColor: colors.surfaceHover,
                    border: Border.all(color: colors.outline, width: 1),
                    hoverBorder: Border.all(color: colors.primary, width: 1),
                    tooltip: tr('Optimize database', 'Оптимизировать базу данных'),
                    onTap: () async {
                      await widget.db.optimizeStorage();
                      await _refreshCacheSize();
                      widget.toast.show(
                        tr('Database optimized', 'База данных оптимизирована'),
                      );
                    },
                    child: Center(
                      child: Icon(Icons.speed, size: 17, color: colors.primary),
                    ),
                  ),
                  const SizedBox(width: kGutterXs),
                  MetroTile(
                    width: 36,
                    height: 36,
                    color: colors.surface,
                    hoverColor: colors.surfaceHover,
                    border: Border.all(color: colors.danger, width: 1),
                    tooltip: tr('Clear cache', 'Очистить кэш'),
                    onTap: () async {
                      await widget.onClearCache();
                      await _refreshCacheSize();
                      widget.toast.show('Кэш очищен');
                    },
                    child: Center(
                      child: Icon(Icons.delete_outline, size: 17, color: colors.danger),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: kGutterSm),
              SizedBox(
                height: 6,
                child: Stack(
                  children: [
                    Container(color: colors.surface),
                    FractionallySizedBox(
                      widthFactor: usageFrac,
                      child: Container(color: colors.primary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: kGutterSm),
              Wrap(
                spacing: kGutterXs,
                runSpacing: kGutterXs,
                children: [
                  for (final (label, bytes) in cacheLimits)
                    _chipOption(
                      colors: colors,
                      label: label,
                      active: cfg.audioCacheMaxBytes == bytes,
                      onTap: () => widget.onSetCacheLimit(bytes),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: kGutterMd),
        _sectionLabel(colors, tr('LOCAL FOLDERS', 'ЛОКАЛЬНЫЕ ПАПКИ')),
        const SizedBox(height: kGutterXs),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _folderCtrl,
                style: TextStyle(fontSize: 14, color: colors.onSurface),
                decoration: InputDecoration(
                  hintText: tr('Music folder…', 'Папка с музыкой…'),
                  hintStyle: TextStyle(color: colors.onSurfaceVariant),
                  prefixIcon: Icon(Icons.folder_outlined, size: 18, color: colors.onSurfaceVariant),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
                onSubmitted: (v) {
                  if (v.trim().isNotEmpty) {
                    _folderCtrl.clear();
                    _scan(v);
                  }
                },
              ),
            ),
            const SizedBox(width: kGutterXs),
            MetroTile(
              width: 48,
              height: 46,
              color: colors.primary,
              hoverColor: colors.surfaceHover,
              tooltip: tr('Scan', 'Сканировать'),
              onTap: _scanning
                  ? null
                  : () {
                      final f = _folderCtrl.text.trim();
                      if (f.isNotEmpty) {
                        _folderCtrl.clear();
                        _scan(f);
                      }
                    },
              child: _scanning
                  ? Center(
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: colors.onPrimary),
                      ),
                    )
                  : Icon(Icons.refresh, size: 20, color: colors.onPrimary),
            ),
          ],
        ),
        if (cfg.localFolders.isNotEmpty || suggested.isNotEmpty) ...[
          const SizedBox(height: kGutterXs),
          for (final f in [...cfg.localFolders, ...suggested]) ...[
            MetroTile(
              height: 54,
              color: colors.surfaceVariant,
              hoverColor: colors.surfaceHover,
              border: Border.all(color: colors.outline, width: 1),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              onTap: () => _scan(f),
              child: Row(
                children: [
                  Icon(
                    cfg.localFolders.contains(f)
                        ? Icons.folder_outlined
                        : Icons.create_new_folder_outlined,
                    size: 18,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.basename(f),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: colors.onSurface),
                        ),
                        Text(
                          f,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: monoStyle(fontSize: 10, color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  if (cfg.localFolders.contains(f))
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: tr('Remove from list', 'Удалить из списка'),
                      icon: Icon(Icons.close, size: 16, color: colors.onSurfaceVariant),
                      onPressed: () => widget.onRemoveFolder(f),
                    )
                  else
                    Icon(Icons.refresh, size: 16, color: colors.onSurfaceVariant),
                ],
              ),
            ),
            const SizedBox(height: kGutterXs),
          ],
        ],
        const SizedBox(height: kGutterMd),
        _sectionLabel(colors, tr('BACKUP & DATA', 'РЕЗЕРВНОЕ КОПИРОВАНИЕ И ДАННЫЕ')),
        const SizedBox(height: kGutterXs),
        Container(
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            border: Border.all(color: colors.outline, width: 1),
          ),
          padding: const EdgeInsets.all(kGutterMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                BackupService.defaultBackupPath(widget.configStore.configDir),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: monoStyle(fontSize: 10, color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: kGutterSm),
              Wrap(
                spacing: kGutterXs,
                runSpacing: kGutterXs,
                children: [
                  MetroTile(
                    height: 36,
                    color: colors.primary,
                    hoverColor: colors.surfaceHover,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    onTap: () async {
                      try {
                        final path = await BackupService.exportToFile(
                          db: widget.db,
                          configStore: widget.configStore,
                        );
                        widget.toast.show(tr('Backup saved: ${p.basename(path)}', 'Бэкап сохранён: ${p.basename(path)}'));
                      } catch (e) {
                        widget.toast.show(tr('Export error: $e', 'Ошибка экспорта: $e'), isError: true);
                      }
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.upload_file_outlined, size: 16, color: colors.onPrimary),
                        const SizedBox(width: 6),
                        Text(tr('Export JSON', 'Экспорт JSON'), style: TextStyle(fontSize: 12, color: colors.onPrimary)),
                      ],
                    ),
                  ),
                  MetroTile(
                    height: 36,
                    color: colors.surface,
                    hoverColor: colors.surfaceHover,
                    border: Border.all(color: colors.outline, width: 1),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    onTap: () async {
                      try {
                        final res = await BackupService.importFromFile(
                          path: BackupService.defaultBackupPath(widget.configStore.configDir),
                          db: widget.db,
                        );
                        widget.toast.show(
                          tr(
                        'Imported: ${res.songs} tracks, ${res.playlists} playlists, ${res.artists} artists',
                        'Импорт: ${res.songs} тр., ${res.playlists} пл., ${res.artists} арт.',
                      ),
                        );
                      } catch (e) {
                        widget.toast.show(tr('Import error: $e', 'Ошибка импорта: $e'), isError: true);
                      }
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.download_outlined, size: 16, color: colors.primary),
                        const SizedBox(width: 6),
                        Text(tr('Import JSON', 'Импорт JSON'), style: TextStyle(fontSize: 12, color: colors.onSurface)),
                      ],
                    ),
                  ),
                  MetroTile(
                    height: 36,
                    color: colors.surface,
                    hoverColor: colors.surfaceHover,
                    border: Border.all(color: colors.outline, width: 1),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    onTap: () async {
                      await widget.db.clearSearchHistory();
                      widget.toast.show(tr('Search history cleared', 'История поиска очищена'));
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.history, size: 16, color: colors.onSurfaceVariant),
                        const SizedBox(width: 6),
                        Text(tr('Clear history', 'Очистить историю'), style: TextStyle(fontSize: 12, color: colors.onSurface)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLogsTab(MetroColors colors) {
    final raw = widget.logs.formatAll(maxLines: 300);
    final lines = raw.isEmpty ? const <String>[] : raw.split('\n');
    final infoCount = lines.where((l) => l.contains('[INFO]')).length;
    final warnCount = lines.where((l) => l.contains('[WARN]')).length;
    final errCount = lines.where((l) => l.contains('[ERROR]')).length;
    final q = _logQuery.trim().toLowerCase();
    final filtered = lines.where((l) {
      final levelOk = _logFilter == 'ALL' || l.contains('[$_logFilter]');
      final queryOk = q.isEmpty || l.toLowerCase().contains(q);
      return levelOk && queryOk;
    }).toList();

    final levels = <(String, int, Color)>[
      ('ALL', lines.length, colors.primary),
      ('INFO', infoCount, colors.primary),
      ('WARN', warnCount, const Color(0xFFFA6800)),
      ('ERROR', errCount, colors.danger),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: colors.surfaceVariant,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            '127.0.0.1:${widget.proxyPort}  ·  ${Platform.operatingSystem}  ·  ${widget.configStore.configDir}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: monoStyle(fontSize: 10, color: colors.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: kGutterXs),
        SizedBox(
          height: 38,
          child: TextField(
            controller: _logSearchCtrl,
            onChanged: (v) => setState(() => _logQuery = v),
            style: TextStyle(fontSize: 13, color: colors.onSurface),
            decoration: InputDecoration(
              hintText: tr('Search logs…', 'Поиск по логам…'),
              hintStyle: TextStyle(color: colors.onSurfaceVariant),
              prefixIcon: Icon(Icons.search, size: 16, color: colors.onSurfaceVariant),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              suffixIcon: _logQuery.isEmpty
                  ? null
                  : IconButton(
                      icon: Icon(Icons.close, size: 15, color: colors.onSurfaceVariant),
                      onPressed: () {
                        _logSearchCtrl.clear();
                        setState(() => _logQuery = '');
                      },
                    ),
            ),
          ),
        ),
        const SizedBox(height: kGutterXs),
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: levels.map((entry) {
                    final (lvl, count, accent) = entry;
                    final active = _logFilter == lvl;
                    return Padding(
                      padding: const EdgeInsets.only(right: kGutterXs),
                      child: MetroTile(
                        height: 34,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        color: active ? accent : colors.surfaceVariant,
                        hoverColor: active ? accent : colors.surfaceHover,
                        border: Border.all(
                          color: active ? accent : colors.outline,
                          width: 1,
                        ),
                        onTap: () => setState(() => _logFilter = lvl),
                        child: Center(
                          child: Text(
                            '$lvl · $count',
                            style: monoStyle(
                              fontSize: 11,
                              color: active
                                  ? (lvl == 'ERROR' || lvl == 'WARN'
                                      ? Colors.white
                                      : colors.onPrimary)
                                  : colors.onSurface,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(width: kGutterXs),
            MetroTile(
              width: 34,
              height: 34,
              color: colors.surfaceVariant,
              hoverColor: colors.surfaceHover,
              border: Border.all(color: colors.outline, width: 1),
              hoverBorder: Border.all(color: colors.primary, width: 1),
              tooltip: tr('Copy', 'Копировать'),
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: filtered.join('\n')));
                widget.toast.show(tr('Copied', 'Скопировано'));
              },
              child: Icon(Icons.copy, size: 16, color: colors.onSurfaceVariant),
            ),
            const SizedBox(width: kGutterXs),
            MetroTile(
              width: 34,
              height: 34,
              color: colors.surfaceVariant,
              hoverColor: colors.surfaceHover,
              border: Border.all(color: colors.outline, width: 1),
              hoverBorder: Border.all(color: colors.danger, width: 1),
              tooltip: tr('Clear', 'Очистить'),
              onTap: widget.logs.clear,
              child: Icon(Icons.delete_outline, size: 16, color: colors.danger),
            ),
          ],
        ),
        const SizedBox(height: kGutterXs),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: colors.surfaceVariant,
              border: Border.all(color: colors.outline, width: 1),
            ),
            padding: const EdgeInsets.all(12),
            child: SingleChildScrollView(
              child: filtered.isEmpty
                  ? Text('—', style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant))
                  : SelectableText.rich(
                      TextSpan(
                        children: [
                          for (var i = 0; i < filtered.length; i++)
                            TextSpan(
                              text: i == filtered.length - 1 ? filtered[i] : '${filtered[i]}\n',
                              style: monoStyle(
                                fontSize: 11,
                                color: filtered[i].contains('[ERROR]')
                                    ? colors.danger
                                    : filtered[i].contains('[WARN]')
                                        ? const Color(0xFFFA6800)
                                        : colors.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAboutTab(MetroColors colors, AppConfig cfg) {
    final shortcuts = <(String, String)>[
      ('Space', tr('Play / pause', 'Воспроизведение / пауза')),
      ('← / →', tr('Seek by step', 'Перемотка на выбранный шаг')),
      ('Shift + ← / →', tr('Previous / next track', 'Предыдущий / следующий трек')),
      ('↑ / ↓', tr('Volume ±5%', 'Громкость ±5%')),
      ('M', tr('Mute / unmute', 'Выключить / включить звук')),
      ('L', tr('Add to favorites', 'Добавить в любимое')),
      ('E', tr('Open equalizer', 'Открыть эквалайзер')),
      ('Ctrl + F', tr('Open search', 'Открыть поиск')),
      ('1 / 2 / 3', tr('Switch tabs', 'Переключение окон')),
    ];

    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        _sectionLabel(colors, tr('KEYBOARD SHORTCUTS', 'ГОРЯЧИЕ КЛАВИШИ')),
        const SizedBox(height: kGutterXs),
        Container(
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            border: Border.all(color: colors.outline, width: 1),
          ),
          padding: const EdgeInsets.all(kGutterMd),
          child: Column(
            children: [
              for (var i = 0; i < shortcuts.length; i++) ...[
                Row(
                  children: [
                    Container(
                      width: 120,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      color: colors.surface,
                      child: Text(
                        shortcuts[i].$1,
                        style: monoStyle(fontSize: 11, color: colors.primary),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        shortcuts[i].$2,
                        style: TextStyle(fontSize: 13, color: colors.onSurface),
                      ),
                    ),
                  ],
                ),
                if (i < shortcuts.length - 1) const SizedBox(height: 6),
              ],
            ],
          ),
        ),
        const SizedBox(height: kGutterMd),
        _sectionLabel(colors, tr('ABOUT', 'О ПРИЛОЖЕНИИ')),
        const SizedBox(height: kGutterXs),
        Container(
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            border: Border.all(color: colors.outline, width: 1),
          ),
          padding: const EdgeInsets.all(kGutterMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'BPMine v1.0',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w300,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Flutter · Dart · libmpv · Drift SQLite  ·  ${tr("Track EQs", "EQ треков")}: ${cfg.trackEq.length}',
                style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: kGutterSm),
              MetroTile(
                height: 36,
                color: colors.surface,
                hoverColor: colors.surfaceHover,
                border: Border.all(color: colors.danger, width: 1),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                onTap: () async {
                  await widget.onResetDefaults();
                  widget.toast.show(tr('Settings reset', 'Настройки сброшены'));
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.restore, size: 16, color: colors.danger),
                    const SizedBox(width: 6),
                    Text(
                      tr('Reset settings', 'Сбросить настройки'),
                      style: TextStyle(fontSize: 12, color: colors.danger),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
