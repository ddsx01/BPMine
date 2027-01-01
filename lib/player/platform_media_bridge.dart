import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:smtc_windows/smtc_windows.dart';

import '../core/log_buffer.dart';
import 'player_controller.dart';

/// Unified OS media controls bridge (Android MediaSession, Windows SMTC, Linux MPRIS).
class PlatformMediaBridge {
  PlatformMediaBridge({
    required this.controller,
    this.logs,
  });

  final PlayerController controller;
  final LogBuffer? logs;

  SMTCWindows? _smtc;
  StreamSubscription<PressedButton>? _smtcSub;
  _BPMineAudioHandler? _audioHandler;
  bool _initialized = false;
  bool? _lastSmtcPlaying;
  String? _lastSmtcMetaKey;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    if (Platform.isWindows) {
      try {
        await SMTCWindows.initialize();
        _smtc = SMTCWindows(
          config: const SMTCConfig(
            fastForwardEnabled: false,
            nextEnabled: true,
            pauseEnabled: true,
            playEnabled: true,
            rewindEnabled: false,
            prevEnabled: true,
            stopEnabled: false,
          ),
        );
        _smtcSub = _smtc!.buttonPressStream.listen((button) {
          switch (button) {
            case PressedButton.play:
              controller.play();
            case PressedButton.pause:
              controller.pause();
            case PressedButton.next:
              controller.next();
            case PressedButton.previous:
              controller.previous();
            default:
              break;
          }
        });
        controller.addListener(_syncWindowsSmtc);
        logs?.info('Windows SMTC initialized');
      } catch (e) {
        logs?.warn('Windows SMTC init failed: $e');
      }
      return;
    }

    if (Platform.isAndroid || Platform.isLinux) {
      try {
        _audioHandler = await AudioService.init(
          builder: () => _BPMineAudioHandler(controller),
          config: const AudioServiceConfig(
            androidNotificationChannelId: 'app.bpmine.android.playback',
            androidNotificationChannelName: 'BPMine Playback',
            androidNotificationOngoing: true,
            androidStopForegroundOnPause: true,
          ),
        );
        controller.addListener(_syncAudioService);
        logs?.info('audio_service initialized');
      } catch (e) {
        logs?.warn('audio_service init failed: $e');
      }
    }
  }

  void _syncWindowsSmtc() {
    final smtc = _smtc;
    if (smtc == null) return;
    final st = controller.state;
    final tr = st.currentTrack;
    if (st.isPlaying != _lastSmtcPlaying) {
      _lastSmtcPlaying = st.isPlaying;
      smtc.setPlaybackStatus(st.isPlaying ? PlaybackStatus.playing : PlaybackStatus.paused);
    }
    if (tr != null) {
      final metaKey = '${tr.id}|${tr.title}|${tr.artists}|${tr.thumbnailUrl}';
      if (metaKey != _lastSmtcMetaKey) {
        _lastSmtcMetaKey = metaKey;
        smtc.updateMetadata(
          MusicMetadata(
            title: tr.title,
            artist: tr.artists,
            thumbnail: tr.thumbnailUrl.isNotEmpty ? tr.thumbnailUrl : null,
          ),
        );
      }
    }
  }

  void _syncAudioService() {
    _audioHandler?.syncFromController();
  }

  void dispose() {
    controller.removeListener(_syncWindowsSmtc);
    controller.removeListener(_syncAudioService);
    _smtcSub?.cancel();
    _smtc?.dispose();
  }
}

class _BPMineAudioHandler extends BaseAudioHandler with SeekHandler {
  _BPMineAudioHandler(this._controller) {
    syncFromController();
  }

  final PlayerController _controller;
  String? _lastMediaKey;
  String? _lastPlaybackKey;

  void syncFromController() {
    final st = _controller.state;
    final tr = st.currentTrack;
    if (tr != null) {
      final mediaKey = '${tr.id}|${tr.title}|${tr.artists}|${tr.durationMs}|${tr.thumbnailUrl}';
      if (mediaKey != _lastMediaKey) {
        _lastMediaKey = mediaKey;
        mediaItem.add(
          MediaItem(
            id: tr.id,
            title: tr.title,
            artist: tr.artists,
            duration: Duration(milliseconds: tr.durationMs),
            artUri: tr.thumbnailUrl.isNotEmpty ? Uri.tryParse(tr.thumbnailUrl) : null,
          ),
        );
      }
    }
    final playbackKey =
        '${tr?.id}|${st.isPlaying}|${st.isBuffering}|${st.speed}|${_controller.seekRevision}';
    if (playbackKey != _lastPlaybackKey) {
      _lastPlaybackKey = playbackKey;
      playbackState.add(
        PlaybackState(
          controls: [
            MediaControl.skipToPrevious,
            st.isPlaying ? MediaControl.pause : MediaControl.play,
            MediaControl.skipToNext,
          ],
          systemActions: const {
            MediaAction.seek,
            MediaAction.playPause,
            MediaAction.skipToNext,
            MediaAction.skipToPrevious,
          },
          processingState: st.isBuffering
              ? AudioProcessingState.buffering
              : (tr != null ? AudioProcessingState.ready : AudioProcessingState.idle),
          playing: st.isPlaying,
          updatePosition: st.position,
          speed: st.speed,
        ),
      );
    }
  }

  @override
  Future<void> play() => _controller.play();

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> skipToNext() => _controller.next();

  @override
  Future<void> skipToPrevious() => _controller.previous();

  @override
  Future<void> seek(Duration position) => _controller.seek(position);
}
