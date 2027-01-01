import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config_store.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/sync/lan_sync_service.dart';
import '../theme/metro_theme.dart';
import 'metro_toast.dart';

/// Clean, icon-first, Windows 8 / Metro flat LAN Sync view.
/// Responsive two-zone layout on desktop (`>= 740px`) and stacked list on mobile.
class LanSyncView extends StatefulWidget {
  const LanSyncView({
    super.key,
    required this.colors,
    required this.lanSync,
    required this.configStore,
    required this.toast,
  });

  final MetroColors colors;
  final LanSyncService lanSync;
  final ConfigStore configStore;
  final MetroToastController toast;

  @override
  State<LanSyncView> createState() => _LanSyncViewState();
}

class _LanSyncViewState extends State<LanSyncView> {
  bool _editingName = false;
  late final TextEditingController _nameCtrl;
  bool _showManualConnect = false;
  bool _showAllIps = false;
  final _manualCtrl = TextEditingController();
  bool _probing = false;
  double _scanTurns = 0;
  String? _busyPeerId;
  final Map<String, String> _peerPins = {};

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.lanSync.deviceName);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _manualCtrl.dispose();
    super.dispose();
  }

  IconData _platformIcon(String platform) => switch (platform.toLowerCase()) {
        'android' => Icons.phone_android,
        'windows' => Icons.desktop_windows,
        _ => Icons.laptop,
      };

  String _localPlatformLabel() {
    if (Platform.isAndroid) return 'Android';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isLinux) return 'Linux';
    return Platform.operatingSystem;
  }

  IconData _localPlatformIcon() {
    if (Platform.isAndroid) return Icons.phone_android;
    if (Platform.isWindows) return Icons.desktop_windows;
    return Icons.laptop;
  }

  Future<void> _toggleSync(AppConfig cfg) async {
    final next = !cfg.lanSyncEnabled;
    await widget.configStore.update((c) => c.copyWith(lanSyncEnabled: next));
    if (next) {
      await widget.lanSync.start();
    } else {
      await widget.lanSync.stop();
    }
  }

  Future<void> _saveDeviceName() async {
    final trimmed = _nameCtrl.text.trim();
    if (trimmed.isNotEmpty) {
      await widget.lanSync.renameDevice(trimmed);
      widget.toast.show(tr('Device name updated', 'Имя устройства обновлено'));
    } else {
      _nameCtrl.text = widget.lanSync.deviceName;
    }
    if (mounted) setState(() => _editingName = false);
  }

  Future<void> _triggerScan() async {
    if (!widget.lanSync.isRunning) return;
    setState(() => _scanTurns += 1.0);
    await widget.lanSync.scanNow();
  }

  Future<void> _probeManual() async {
    if (_probing) return;
    final raw = _manualCtrl.text.trim();
    final parts = raw.split(':');
    final port = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (parts.length != 2 || port == null || port <= 0) {
      widget.toast.show(tr('Format: IP:PORT', 'Формат: IP:ПОРТ'), isError: true);
      return;
    }
    setState(() => _probing = true);
    try {
      final peer = await widget.lanSync.probePeer(parts[0].trim(), port);
      _manualCtrl.clear();
      if (mounted) setState(() => _showManualConnect = false);
      widget.toast.show(tr('Found: ${peer.name}', 'Найдено: ${peer.name}'));
    } catch (e) {
      widget.toast.show(tr('Could not connect: $e', 'Не удалось подключиться: $e'), isError: true);
    } finally {
      if (mounted) setState(() => _probing = false);
    }
  }

  Future<String?> _askPinDialog(LanPeer peer) async {
    final cached = _peerPins[peer.id] ?? '';
    final pin = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (_) => _MetroPinDialog(
        colors: widget.colors,
        peer: peer,
        platformIcon: _platformIcon(peer.platform),
        initialPin: cached,
      ),
    );
    if (pin != null && pin.isNotEmpty) {
      _peerPins[peer.id] = pin;
    }
    return pin;
  }

  Future<void> _syncPeer(LanPeer peer) async {
    if (_busyPeerId != null) return;
    final pin = await _askPinDialog(peer);
    if (pin == null || pin.isEmpty) return;
    setState(() => _busyPeerId = peer.id);
    try {
      final res = await widget.lanSync.syncWithPeer(peer, pin: pin);
      widget.toast.show(
        tr(
          'Synced: ↓${res.pulledSongs} ↑${res.pushedSongs} tracks',
          'Синхронизация: ↓${res.pulledSongs} ↑${res.pushedSongs} тр.',
        ),
      );
    } on LanSyncAuthException {
      _peerPins.remove(peer.id);
      widget.toast.show(tr('Invalid PIN', 'Неверный PIN'), isError: true);
    } catch (e) {
      widget.toast.show(_friendlyError(e, peer), isError: true);
    } finally {
      if (mounted) setState(() => _busyPeerId = null);
    }
  }

  String _friendlyError(Object e, [LanPeer? peer]) {
    if (e is SocketException || e is TimeoutException) {
      if (peer != null) {
        return tr(
          'No response from ${peer.name} (${peer.host}) — check Wi-Fi and Windows Firewall',
          'Нет ответа от ${peer.name} (${peer.host}) — проверьте Wi-Fi и брандмауэр Windows',
        );
      }
      return tr(
          'No response — check Wi-Fi and Windows Firewall',
          'Нет ответа — проверьте Wi-Fi и брандмауэр Windows',
        );
    }
    return tr('Error: $e', 'Ошибка: $e');
  }

  Future<void> _sendPlayback(LanPeer peer) async {
    if (_busyPeerId != null) return;
    final pin = await _askPinDialog(peer);
    if (pin == null || pin.isEmpty) return;
    setState(() => _busyPeerId = peer.id);
    try {
      await widget.lanSync.sendPlaybackToPeer(peer, pin: pin);
      widget.toast.show(tr('Sent to ${peer.name}', 'Передано на ${peer.name}'));
    } on LanSyncAuthException {
      _peerPins.remove(peer.id);
      widget.toast.show(tr('Invalid PIN', 'Неверный PIN'), isError: true);
    } catch (e) {
      widget.toast.show(_friendlyError(e, peer), isError: true);
    } finally {
      if (mounted) setState(() => _busyPeerId = null);
    }
  }

  Future<void> _pullPlayback(LanPeer peer) async {
    if (_busyPeerId != null) return;
    final pin = await _askPinDialog(peer);
    if (pin == null || pin.isEmpty) return;
    setState(() => _busyPeerId = peer.id);
    try {
      final ok = await widget.lanSync.pullPlaybackFromPeer(peer, pin: pin);
      widget.toast.show(
        ok
            ? tr('Playback resumed', 'Воспроизведение продолжено')
            : tr('Nothing is playing on that device', 'На устройстве ничего не играет'),
      );
    } on LanSyncAuthException {
      _peerPins.remove(peer.id);
      widget.toast.show(tr('Invalid PIN', 'Неверный PIN'), isError: true);
    } catch (e) {
      widget.toast.show(_friendlyError(e, peer), isError: true);
    } finally {
      if (mounted) setState(() => _busyPeerId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.lanSync, widget.configStore]),
      builder: (context, _) {
        final cfg = widget.configStore.config;
        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 740;
            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 320,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: _buildIdentityCard(colors, cfg),
                    ),
                  ),
                  const SizedBox(width: kGutterMd),
                  Expanded(
                    child: _buildPeersStage(colors, cfg, scrollable: true),
                  ),
                ],
              );
            }
            return ListView(
              padding: const EdgeInsets.only(bottom: 20),
              children: [
                _buildIdentityCard(colors, cfg),
                const SizedBox(height: kGutterMd),
                _buildPeersStage(colors, cfg, scrollable: false),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildIdentityCard(MetroColors colors, AppConfig cfg) {
    final syncOn = widget.lanSync.isRunning;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final pin = widget.lanSync.syncPin.padRight(4, '•');
    final ips = widget.lanSync.localIps;
    final primaryAddress =
        ips.isNotEmpty ? '${ips.first}:${widget.lanSync.httpPort}' : tr('Offline', 'Не в сети');
    final deviceLabel = widget.lanSync.deviceName.isNotEmpty
        ? widget.lanSync.deviceName
        : 'BPMine';

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        border: Border(
          top: BorderSide(color: syncOn ? colors.primary : colors.outline, width: 2),
          left: BorderSide(color: colors.outline, width: 1),
          right: BorderSide(color: colors.outline, width: 1),
          bottom: BorderSide(color: colors.outline, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(kGutterMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header row: platform icon + name + power toggle
                Row(
                  children: [
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: Stack(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: colors.surface,
                              border: Border.all(color: colors.outline, width: 1),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              _localPlatformIcon(),
                              size: 22,
                              color: syncOn ? colors.primary : colors.onSurfaceVariant,
                            ),
                          ),
                          Positioned(
                            right: 3,
                            bottom: 3,
                            child: Container(
                              width: 7,
                              height: 7,
                              color: syncOn ? colors.success : colors.outline,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _editingName
                          ? Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _nameCtrl,
                                    autofocus: true,
                                    style: TextStyle(fontSize: 14, color: colors.onSurface),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      contentPadding:
                                          EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    ),
                                    onSubmitted: (_) => _saveDeviceName(),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: tr('Save', 'Сохранить'),
                                  icon: Icon(Icons.check, size: 18, color: colors.primary),
                                  onPressed: _saveDeviceName,
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: tr('Cancel', 'Отмена'),
                                  icon: Icon(Icons.close, size: 18, color: colors.onSurfaceVariant),
                                  onPressed: () => setState(() {
                                    _nameCtrl.text = widget.lanSync.deviceName;
                                    _editingName = false;
                                  }),
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        deviceLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w400,
                                          color: colors.onSurface,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                      tooltip: tr('Rename', 'Переименовать'),
                                      icon: Icon(
                                        Icons.edit_outlined,
                                        size: 16,
                                        color: colors.onSurfaceVariant,
                                      ),
                                      onPressed: () {
                                        _nameCtrl.text = widget.lanSync.deviceName;
                                        setState(() => _editingName = true);
                                      },
                                    ),
                                  ],
                                ),
                                Text(
                                  '${_localPlatformLabel()} · ${syncOn ? tr("Online", "В сети") : tr("Off", "Выключено")}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: syncOn ? colors.success : colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(width: 8),
                    MetroTile(
                      width: 38,
                      height: 38,
                      color: syncOn ? colors.primary : colors.surface,
                      hoverColor: syncOn ? colors.primary : colors.surfaceHover,
                      border: Border.all(
                        color: syncOn ? colors.primary : colors.outline,
                        width: 1,
                      ),
                      tooltip: syncOn
                        ? tr('Turn sync off', 'Выключить синхронизацию')
                        : tr('Turn sync on', 'Включить синхронизацию'),
                      onTap: () => _toggleSync(cfg),
                      child: Center(
                        child: MetroIconSwap(
                          icon: syncOn ? Icons.wifi_tethering : Icons.wifi_tethering_off,
                          size: 19,
                          color: syncOn ? colors.onPrimary : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: kGutterMd),
                // PIN showcase
                AnimatedOpacity(
                  duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 180),
                  opacity: syncOn ? 1.0 : 0.4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text(
                            tr('PIN CODE', 'PIN-КОД'),
                            style: monoStyle(
                              fontSize: 10,
                              color: colors.onSurfaceVariant,
                              letterSpacing: 1.2,
                            ),
                          ),
                          const Spacer(),
                          MetroTile(
                            width: 28,
                            height: 28,
                            color: colors.surface,
                            hoverColor: colors.surfaceHover,
                            border: Border.all(color: colors.outline, width: 1),
                            hoverBorder: Border.all(color: colors.primary, width: 1),
                            tooltip: tr('Copy PIN', 'Копировать PIN'),
                            onTap: () async {
                              await Clipboard.setData(ClipboardData(text: widget.lanSync.syncPin));
                              widget.toast.show(tr('PIN copied', 'PIN скопирован'));
                            },
                            child: Icon(Icons.content_copy, size: 14, color: colors.onSurfaceVariant),
                          ),
                          const SizedBox(width: 4),
                          MetroTile(
                            width: 28,
                            height: 28,
                            color: colors.surface,
                            hoverColor: colors.surfaceHover,
                            border: Border.all(color: colors.outline, width: 1),
                            hoverBorder: Border.all(color: colors.primary, width: 1),
                            tooltip: tr('New PIN', 'Новый PIN'),
                            onTap: () async {
                              await widget.lanSync.regeneratePin();
                              widget.toast.show(tr('PIN updated', 'PIN обновлён'));
                            },
                            child: Icon(Icons.refresh, size: 15, color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: List.generate(4, (i) {
                          return Expanded(
                            child: Container(
                              height: 50,
                              margin: EdgeInsets.only(right: i < 3 ? 6 : 0),
                              decoration: BoxDecoration(
                                color: colors.surface,
                                border: Border(
                                  top: BorderSide(color: colors.outline, width: 1),
                                  left: BorderSide(color: colors.outline, width: 1),
                                  right: BorderSide(color: colors.outline, width: 1),
                                  bottom: BorderSide(
                                    color: syncOn ? colors.primary : colors.outline,
                                    width: syncOn ? 2 : 1,
                                  ),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                pin[i],
                                style: monoStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w500,
                                  color: colors.onSurface,
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: colors.outline),
          // Discreet network address footer
          MetroTile(
            color: colors.surface,
            hoverColor: colors.surfaceHover,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            tooltip: tr('Copy address', 'Копировать адрес'),
            onTap: ips.isEmpty
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: primaryAddress));
                    widget.toast.show(tr('Address copied', 'Адрес скопирован'));
                  },
            child: Row(
              children: [
                Icon(Icons.lan_outlined, size: 15, color: colors.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    primaryAddress,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle(fontSize: 12, color: colors.onSurface),
                  ),
                ),
                if (ips.length > 1) ...[
                  GestureDetector(
                    onTap: () => setState(() => _showAllIps = !_showAllIps),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      color: _showAllIps ? colors.primary : colors.surfaceVariant,
                      child: Text(
                        _showAllIps ? '−' : '+${ips.length - 1}',
                        style: monoStyle(
                          fontSize: 10,
                          color: _showAllIps ? colors.onPrimary : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                if (ips.isNotEmpty)
                  Icon(Icons.content_copy, size: 13, color: colors.onSurfaceVariant),
              ],
            ),
          ),
          if (_showAllIps && ips.length > 1)
            Container(
              color: colors.surface,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 1; i < ips.length; i++) ...[
                    Divider(height: 1, thickness: 1, color: colors.outline.withValues(alpha: 0.45)),
                    MetroTile(
                      color: colors.surface,
                      hoverColor: colors.surfaceHover,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      tooltip: tr('Copy address', 'Копировать адрес'),
                      onTap: () async {
                        final addr = '${ips[i]}:${widget.lanSync.httpPort}';
                        await Clipboard.setData(ClipboardData(text: addr));
                        widget.toast.show(tr('Address copied', 'Адрес скопирован'));
                      },
                      child: Row(
                        children: [
                          const SizedBox(width: 23),
                          Expanded(
                            child: Text(
                              '${ips[i]}:${widget.lanSync.httpPort}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant),
                            ),
                          ),
                          Icon(Icons.content_copy, size: 12, color: colors.onSurfaceVariant),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPeersStage(MetroColors colors, AppConfig cfg, {required bool scrollable}) {
    final peers = widget.lanSync.peers;
    final syncOn = widget.lanSync.isRunning;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final toolbar = Row(
      children: [
        Container(width: 3, height: 14, color: colors.primary),
        const SizedBox(width: 8),
        Text(
          tr('NEARBY DEVICES', 'УСТРОЙСТВА РЯДОМ'),
          style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant),
        ),
        if (peers.isNotEmpty) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            color: colors.primary,
            child: Text(
              '${peers.length}',
              style: monoStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: colors.onPrimary,
              ),
            ),
          ),
        ],
        const Spacer(),
        MetroTile(
          width: 32,
          height: 32,
          color: _showManualConnect ? colors.surfaceHover : colors.surfaceVariant,
          hoverColor: colors.surfaceHover,
          border: Border.all(
            color: _showManualConnect ? colors.primary : colors.outline,
            width: 1,
          ),
          hoverBorder: Border.all(color: colors.primary, width: 1),
          tooltip: tr('Connect by IP', 'Подключить по IP'),
          onTap: () => setState(() => _showManualConnect = !_showManualConnect),
          child: Center(
            child: Icon(Icons.add_link, size: 16, color: colors.primary),
          ),
        ),
        const SizedBox(width: kGutterXs),
        MetroTile(
          width: 32,
          height: 32,
          color: colors.surfaceVariant,
          hoverColor: colors.surfaceHover,
          border: Border.all(color: colors.outline, width: 1),
          hoverBorder: Border.all(color: colors.primary, width: 1),
          tooltip: tr('Scan devices', 'Искать устройства'),
          onTap: syncOn ? _triggerScan : null,
          child: Center(
            child: AnimatedRotation(
              turns: disableAnimations ? 0 : _scanTurns,
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              child: Icon(
                Icons.radar,
                size: 16,
                color: syncOn ? colors.primary : colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );

    final manualBar = AnimatedSize(
      duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: _showManualConnect
          ? Padding(
              padding: const EdgeInsets.only(top: kGutterXs),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colors.surfaceVariant,
                  border: Border.all(color: colors.primary, width: 1),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _manualCtrl,
                        autofocus: true,
                        style: monoStyle(fontSize: 13, color: colors.onSurface),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '192.168.1.10:54321',
                          hintStyle: TextStyle(color: colors.onSurfaceVariant),
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        ),
                        onSubmitted: (_) => _probeManual(),
                      ),
                    ),
                    const SizedBox(width: kGutterXs),
                    MetroTile(
                      width: 38,
                      height: 38,
                      color: colors.primary,
                      hoverColor: colors.primary,
                      tooltip: tr('Connect', 'Подключиться'),
                      onTap: _probing ? null : _probeManual,
                      child: Center(
                        child: _probing
                            ? SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colors.onPrimary,
                                ),
                              )
                            : Icon(Icons.arrow_forward, size: 17, color: colors.onPrimary),
                      ),
                    ),
                    const SizedBox(width: kGutterXs),
                    MetroTile(
                      width: 38,
                      height: 38,
                      color: colors.surface,
                      hoverColor: colors.surfaceHover,
                      border: Border.all(color: colors.outline, width: 1),
                      tooltip: tr('Close', 'Закрыть'),
                      onTap: () => setState(() => _showManualConnect = false),
                      child: Icon(Icons.close, size: 17, color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            )
          : const SizedBox.shrink(),
    );

    final Widget body;
    if (!syncOn) {
      body = _buildDisabledState(colors, cfg);
    } else if (peers.isEmpty) {
      body = _buildRadarEmptyState(colors);
    } else {
      body = LayoutBuilder(
        builder: (context, constraints) {
          final twoCols = constraints.maxWidth >= 560 && peers.length > 1;
          if (!twoCols) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < peers.length; i++) ...[
                  MetroStaggerEntrance(
                    index: i,
                    child: _buildPeerCard(colors, peers[i]),
                  ),
                  if (i < peers.length - 1) const SizedBox(height: kGutterSm),
                ],
              ],
            );
          }
          final cardWidth = (constraints.maxWidth - kGutterSm) / 2;
          return Wrap(
            spacing: kGutterSm,
            runSpacing: kGutterSm,
            children: [
              for (var i = 0; i < peers.length; i++)
                SizedBox(
                  width: cardWidth,
                  child: MetroStaggerEntrance(
                    index: i,
                    child: _buildPeerCard(colors, peers[i]),
                  ),
                ),
            ],
          );
        },
      );
    }

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        toolbar,
        manualBar,
        const SizedBox(height: kGutterSm),
        body,
      ],
    );

    if (scrollable) {
      return SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 20),
        child: content,
      );
    }
    return content;
  }

  Widget _buildDisabledState(MetroColors colors, AppConfig cfg) {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        border: Border.all(color: colors.outline, width: 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border.all(color: colors.outline, width: 1),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.wifi_tethering_off, size: 26, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: kGutterMd),
          Text(
            tr('Sync is off', 'Синхронизация выключена'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w400, color: colors.onSurface),
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              'Enable to discover BPMine devices on your Wi-Fi network',
              'Включите, чтобы находить устройства BPMine в вашей Wi-Fi сети',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: kGutterMd),
          MetroTile(
            width: 44,
            height: 44,
            color: colors.primary,
            hoverColor: colors.primary,
            tooltip: tr('Turn sync on', 'Включить синхронизацию'),
            onTap: () => _toggleSync(cfg),
            child: Center(
              child: Icon(Icons.wifi_tethering, size: 22, color: colors.onPrimary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRadarEmptyState(MetroColors colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: kGutterMd, vertical: 28),
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        border: Border.all(color: colors.outline, width: 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _MetroRadarPulse(colors: colors),
          const SizedBox(height: kGutterMd),
          Text(
            tr('Searching for devices…', 'Поиск устройств в сети…'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w400, color: colors.onSurface),
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              'Open BPMine on another device on the same Wi-Fi / LAN',
              'Откройте BPMine на другом устройстве в той же Wi-Fi / LAN',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: kGutterMd),
          MetroTile(
            width: 36,
            height: 36,
            color: colors.surface,
            hoverColor: colors.surfaceHover,
            border: Border.all(color: colors.outline, width: 1),
            hoverBorder: Border.all(color: colors.primary, width: 1),
            tooltip: tr('Connect manually by IP', 'Подключить по IP вручную'),
            onTap: () => setState(() => _showManualConnect = true),
            child: Center(
              child: Icon(Icons.add_link, size: 18, color: colors.primary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPeerCard(MetroColors colors, LanPeer peer) {
    final busy = _busyPeerId == peer.id;
    return Container(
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
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: colors.surface,
                  border: Border.all(color: colors.outline, width: 1),
                ),
                alignment: Alignment.center,
                child: Icon(_platformIcon(peer.platform), size: 20, color: colors.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      peer.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: colors.onSurface,
                      ),
                    ),
                    Text(
                      peer.host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Wrap(
                spacing: 8,
                runSpacing: 2,
                children: [
                  _statPill(colors, Icons.music_note, peer.songsCount),
                  _statPill(colors, Icons.queue_music, peer.playlistsCount),
                  _statPill(colors, Icons.person_outline, peer.artistsCount),
                ],
              ),
            ],
          ),
          if (peer.nowPlaying.isNotEmpty) ...[
            const SizedBox(height: kGutterSm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.10),
                border: Border(
                  left: BorderSide(color: colors.primary, width: 2),
                ),
              ),
              child: Row(
                children: [
                  MetroPlayingBars(color: colors.primary, isPlaying: true, size: 12),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      peer.nowPlaying,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: colors.onSurface),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: kGutterSm),
          Row(
            children: [
              Expanded(
                child: MetroTile(
                  height: 36,
                  color: colors.primary,
                  hoverColor: colors.primary,
                  tooltip: tr('Sync library', 'Синхронизировать библиотеку'),
                  onTap: busy || _busyPeerId != null ? null : () => _syncPeer(peer),
                  child: Center(
                    child: busy
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.onPrimary,
                            ),
                          )
                        : Icon(Icons.sync, size: 18, color: colors.onPrimary),
                  ),
                ),
              ),
              const SizedBox(width: kGutterXs),
              MetroTile(
                width: 36,
                height: 36,
                color: colors.surface,
                hoverColor: colors.surfaceHover,
                border: Border.all(color: colors.outline, width: 1),
                hoverBorder: Border.all(color: colors.primary, width: 1),
                tooltip: tr('Send playback', 'Передать воспроизведение'),
                onTap: _busyPeerId != null ? null : () => _sendPlayback(peer),
                child: Icon(Icons.cast_connected, size: 16, color: colors.primary),
              ),
              const SizedBox(width: kGutterXs),
              MetroTile(
                width: 36,
                height: 36,
                color: colors.surface,
                hoverColor: colors.surfaceHover,
                border: Border.all(color: colors.outline, width: 1),
                hoverBorder: Border.all(color: colors.primary, width: 1),
                tooltip: tr('Pull playback', 'Забрать воспроизведение'),
                onTap: _busyPeerId != null ? null : () => _pullPlayback(peer),
                child: Icon(Icons.download_outlined, size: 16, color: colors.primary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statPill(MetroColors colors, IconData icon, int count) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: colors.onSurfaceVariant),
        const SizedBox(width: 2),
        Text(
          '$count',
          style: monoStyle(fontSize: 11, color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// Geometric expanding square Metro radar pulse (0px corners, reduced-motion safe).
class _MetroRadarPulse extends StatefulWidget {
  const _MetroRadarPulse({required this.colors});

  final MetroColors colors;

  @override
  State<_MetroRadarPulse> createState() => _MetroRadarPulseState();
}

class _MetroRadarPulseState extends State<_MetroRadarPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.disableAnimationsOf(context);
    final colors = widget.colors;
    return SizedBox(
      width: 140,
      height: 140,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              return CustomPaint(
                size: const Size(140, 140),
                painter: _RadarPainter(
                  progress: disable ? 0.35 : _ctrl.value,
                  ringColor: colors.primary,
                  axisColor: colors.outline,
                  animate: !disable,
                ),
              );
            },
          ),
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border.all(color: colors.primary, width: 1),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.wifi_tethering, size: 24, color: colors.primary),
          ),
        ],
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({
    required this.progress,
    required this.ringColor,
    required this.axisColor,
    required this.animate,
  });

  final double progress;
  final Color ringColor;
  final Color axisColor;
  final bool animate;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final axisPaint = Paint()
      ..color = axisColor.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, center.dy), Offset(size.width, center.dy), axisPaint);
    canvas.drawLine(Offset(center.dx, 0), Offset(center.dx, size.height), axisPaint);

    const minHalf = 24.0;
    final maxHalf = size.width / 2 - 2;
    for (var i = 0; i < 3; i++) {
      final t = animate ? (progress + i / 3) % 1.0 : (i + 1) / 3.5;
      final half = minHalf + (maxHalf - minHalf) * t;
      final alpha = (1.0 - t) * (animate ? 0.55 : 0.32);
      final paint = Paint()
        ..color = ringColor.withValues(alpha: alpha.clamp(0.0, 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25;
      canvas.drawRect(
        Rect.fromCenter(center: center, width: half * 2, height: half * 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_RadarPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.ringColor != ringColor ||
      oldDelegate.animate != animate;
}

/// Clean 4-box segmented Metro PIN entry dialog.
class _MetroPinDialog extends StatefulWidget {
  const _MetroPinDialog({
    required this.colors,
    required this.peer,
    required this.platformIcon,
    required this.initialPin,
  });

  final MetroColors colors;
  final LanPeer peer;
  final IconData platformIcon;
  final String initialPin;

  @override
  State<_MetroPinDialog> createState() => _MetroPinDialogState();
}

class _MetroPinDialogState extends State<_MetroPinDialog> {
  late final TextEditingController _ctrl;
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialPin);
    _ctrl.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _ctrl.text.trim();
    if (text.length == 4) {
      Navigator.of(context).pop(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final text = _ctrl.text;
    final ready = text.length == 4;
    final activeIndex = text.length.clamp(0, 3);

    return Dialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: BorderSide(color: colors.outline, width: 1),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.all(kGutterMd),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(widget.platformIcon, size: 20, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.peer.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w400,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: tr('Close', 'Закрыть'),
                    icon: Icon(Icons.close, size: 18, color: colors.onSurfaceVariant),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                tr(
                  'Enter the 4-digit PIN shown on the device',
                  'Введите 4-значный PIN с экрана устройства',
                ),
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: kGutterMd),
              GestureDetector(
                onTap: () => _focusNode.requestFocus(),
                child: SizedBox(
                  height: 56,
                  child: Stack(
                    children: [
                      Row(
                        children: List.generate(4, (i) {
                          final hasDigit = i < text.length;
                          final isActive = i == activeIndex && _focusNode.hasFocus;
                          return Expanded(
                            child: Container(
                              height: 56,
                              margin: EdgeInsets.only(right: i < 3 ? 8 : 0),
                              decoration: BoxDecoration(
                                color: colors.surfaceVariant,
                                border: Border.all(
                                  color: isActive ? colors.primary : colors.outline,
                                  width: isActive ? 2 : 1,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                hasDigit ? text[i] : '–',
                                style: monoStyle(
                                  fontSize: 24,
                                  color: hasDigit ? colors.onSurface : colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                      Positioned.fill(
                        child: Opacity(
                          opacity: 0,
                          child: TextField(
                            controller: _ctrl,
                            focusNode: _focusNode,
                            autofocus: true,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            maxLength: 4,
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              counterText: '',
                            ),
                            onSubmitted: (_) => _submit(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: kGutterMd),
              Row(
                children: [
                  if (text.isNotEmpty) ...[
                    MetroTile(
                      width: 40,
                      height: 40,
                      color: colors.surfaceVariant,
                      hoverColor: colors.surfaceHover,
                      border: Border.all(color: colors.outline, width: 1),
                      tooltip: tr('Clear', 'Очистить'),
                      onTap: () => _ctrl.clear(),
                      child: Icon(Icons.backspace_outlined, size: 16, color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(width: kGutterXs),
                  ],
                  Expanded(
                    child: MetroTile(
                      height: 40,
                      color: ready ? colors.primary : colors.surfaceVariant,
                      hoverColor: ready ? colors.primary : colors.surfaceVariant,
                      border: Border.all(
                        color: ready ? colors.primary : colors.outline,
                        width: 1,
                      ),
                      tooltip: tr('Connect', 'Подключить'),
                      onTap: ready ? _submit : null,
                      child: Center(
                        child: Icon(
                          Icons.check,
                          size: 20,
                          color: ready ? colors.onPrimary : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
