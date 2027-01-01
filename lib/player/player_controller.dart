import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import '../core/config_store.dart';
import '../core/db/app_database.dart';
import '../core/log_buffer.dart';
import '../data/cache/range_cache_server.dart';
import '../data/innertube/innertube_client.dart';

enum RepeatMode { off, queue, track }

class EqPreset {
  final String name;
  final String subtitle;
  final List<double> values;

  const EqPreset(this.name, this.subtitle, this.values);
}

const kEqFreqs = <int>[31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
const kEq10Labels = <String>['31', '62', '125', '250', '500', '1K', '2K', '4K', '8K', '16K'];
const kEq5Labels = <String>['60', '230', '910', '3.6K', '14K'];
const kEq5Indices = <int>[1, 3, 5, 7, 9];

const kEqPresets = <EqPreset>[
  EqPreset('Studio Flat', '0.0 dB', [0.50, 0.50, 0.50, 0.50, 0.50, 0.50, 0.50, 0.50, 0.50, 0.50]),
  EqPreset('Deep Bass', '+4.5 dB', [0.82, 0.78, 0.68, 0.56, 0.50, 0.50, 0.52, 0.54, 0.56, 0.55]),
  EqPreset('Electronic', 'V-Curve', [0.76, 0.70, 0.56, 0.44, 0.42, 0.48, 0.60, 0.72, 0.78, 0.74]),
  EqPreset('Vocal Clear', '+2.0 dB', [0.44, 0.46, 0.52, 0.60, 0.70, 0.76, 0.74, 0.66, 0.54, 0.48]),
  EqPreset('Late Night', 'DRC On', [0.40, 0.44, 0.52, 0.58, 0.62, 0.62, 0.58, 0.52, 0.46, 0.42]),
  EqPreset('Bass + Treble', '+3.5 dB', [0.74, 0.68, 0.54, 0.46, 0.44, 0.46, 0.52, 0.64, 0.74, 0.76]),
];

class PlayerState {
  final List<TrackItem> queue;
  final int currentIndex;
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final double volume;
  final double speed;
  final double preampDb;
  final RepeatMode repeatMode;
  final List<double> eqBands;
  final String eqPresetName;
  final String? errorMessage;

  const PlayerState({
    this.queue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 1.0,
    this.speed = 1.0,
    this.preampDb = 0.0,
    this.repeatMode = RepeatMode.queue,
    this.eqBands = const [0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
    this.eqPresetName = 'Studio Flat',
    this.errorMessage,
  });

  TrackItem? get currentTrack =>
      (currentIndex >= 0 && currentIndex < queue.length) ? queue[currentIndex] : null;

  PlayerState copyWith({
    List<TrackItem>? queue,
    int? currentIndex,
    bool? isPlaying,
    bool? isBuffering,
    Duration? position,
    Duration? duration,
    double? volume,
    double? speed,
    double? preampDb,
    RepeatMode? repeatMode,
    List<double>? eqBands,
    String? eqPresetName,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PlayerState(
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
      speed: speed ?? this.speed,
      preampDb: preampDb ?? this.preampDb,
      repeatMode: repeatMode ?? this.repeatMode,
      eqBands: eqBands ?? this.eqBands,
      eqPresetName: eqPresetName ?? this.eqPresetName,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class PlayerController extends ChangeNotifier {
  PlayerController({
    required this.db,
    required this.cacheServer,
    required this.configStore,
    this.logs,
    InnertubeClient? innertube,
    Player? mpvPlayer,
  })  : _innertube = innertube,
        _player = mpvPlayer ?? Player() {
    final cfg = configStore.config;
    _state = PlayerState(
      volume: cfg.volume,
      speed: cfg.speed,
      eqBands: List<double>.from(cfg.eqBands),
      eqPresetName: cfg.eqPreset,
    );
    _bindStreams();
    _applyInitialAudioSettings();
  }

  final AppDatabase db;
  final RangeCacheServer cacheServer;
  final ConfigStore configStore;
  final LogBuffer? logs;
  final InnertubeClient? _innertube;
  final Player _player;

  late PlayerState _state;
  final List<StreamSubscription<dynamic>> _subs = [];
  final ValueNotifier<Duration> positionNotifier = ValueNotifier(Duration.zero);
  bool _uiSuspended = false;
  DateTime _lastPosNotifyAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _seekRevision = 0;
  int get seekRevision => _seekRevision;

  void setUiSuspended(bool suspended) {
    if (_uiSuspended == suspended) return;
    _uiSuspended = suspended;
    if (!suspended) {
      positionNotifier.value = _state.position;
    }
  }

  int _loadGen = 0;
  int _retriedGen = -1;
  String? _loadedTrackId;
  bool _isLoadingTrack = false;
  Future<void> _playerOpLock = Future.value();
  double _lastNonZeroVolume = 1.0;

  Future<T> _runPlayerOp<T>(Future<T> Function() fn) {
    final prev = _playerOpLock;
    final completer = Completer<T>();
    _playerOpLock = prev.whenComplete(() async {
      try {
        completer.complete(await fn());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }
  Timer? _persistTimer;
  Timer? _volumeSaveTimer;
  Timer? _eqApplyTimer;
  Timer? _configSaveTimer;
  Timer? _prefetchTimer;
  Timer? _sleepTimer;
  Timer? _sleepTickTimer;
  DateTime? _sleepEndAt;
  bool _sleepAfterTrack = false;
  VoidCallback? onSleepTimerExpired;
  String? _lastError;
  DateTime _lastErrorAt = DateTime.fromMillisecondsSinceEpoch(0);
  String? _radioContinuation;
  String? _radioSeedId;
  String? _playTimeSongId;
  int _playTimeLastPosMs = 0;
  int _playTimeAccMs = 0;

  bool get sleepAfterTrack => _sleepAfterTrack;
  bool get hasSleepTimer => _sleepAfterTrack || _sleepEndAt != null;

  Duration? get sleepRemaining {
    final end = _sleepEndAt;
    if (end == null) return null;
    final diff = end.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTickTimer?.cancel();
    _sleepTimer = null;
    _sleepTickTimer = null;
    _sleepAfterTrack = false;
    if (duration == null || duration <= Duration.zero) {
      _sleepEndAt = null;
      notifyListeners();
      return;
    }
    _sleepEndAt = DateTime.now().add(duration);
    _sleepTimer = Timer(duration, () async {
      _sleepTimer?.cancel();
      _sleepTickTimer?.cancel();
      _sleepEndAt = null;
      _sleepAfterTrack = false;
      logs?.info('sleep timer expired — playback paused');
      await pause();
      onSleepTimerExpired?.call();
      notifyListeners();
    });
    _sleepTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      notifyListeners();
    });
    notifyListeners();
  }

  void setSleepAfterTrack() {
    _sleepTimer?.cancel();
    _sleepTickTimer?.cancel();
    _sleepTimer = null;
    _sleepTickTimer = null;
    _sleepEndAt = null;
    _sleepAfterTrack = true;
    notifyListeners();
  }

  void cancelSleepTimer() {
    setSleepTimer(null);
  }

  /// Computes the effective mpv volume percentage (`0..200`) combining [volume] (`0..1`)
  /// and [preampDb] (`-6..+6 dB`), avoiding the uncompiled FFmpeg `volume` filter.
  static double effectiveVolumePercent(double volume, double preampDb) {
    final base = volume.clamp(0.0, 1.0) * 100.0;
    final gain = pow(10.0, preampDb.clamp(-6.0, 6.0) / 20.0).toDouble();
    return (base * gain).clamp(0.0, 200.0);
  }

  /// Builds the `lavfi` audio filter string using ONLY FFmpeg's `equalizer` filter
  /// (which is compiled into `media_kit_libs_audio`). Returns `''` when flat.
  static String buildEqAudioFilter(List<double> bands) {
    final filters = <String>[];
    for (var i = 0; i < 10 && i < bands.length; i++) {
      if ((bands[i] - 0.5).abs() < 0.02) continue;
      final gainDb = ((bands[i] - 0.5) * 24.0).toStringAsFixed(1);
      filters.add('equalizer=f=${kEqFreqs[i]}:width_type=q:w=1.4:g=$gainDb');
    }
    if (filters.isEmpty) return '';
    return 'lavfi=[${filters.join(',')}]';
  }

  PlayerState get state => _state;

  void _emit(PlayerState next) {
    _state = next;
    notifyListeners();
  }

  void _bindStreams() {
    _subs.add(_player.stream.playing.listen((playing) {
      if (_isLoadingTrack) return;
      _emit(_state.copyWith(isPlaying: playing));
    }));
    _subs.add(_player.stream.buffering.listen((buffering) {
      _emit(_state.copyWith(isBuffering: buffering));
    }));
    _subs.add(_player.stream.position.listen((pos) {
      if (_isLoadingTrack) return;
      final cur = _state.currentTrack;
      if (_state.isPlaying && cur != null) {
        final posMs = pos.inMilliseconds;
        if (_playTimeSongId != cur.id) {
          _playTimeSongId = cur.id;
          _playTimeLastPosMs = posMs;
          _playTimeAccMs = 0;
        } else {
          final delta = posMs - _playTimeLastPosMs;
          if (delta > 0 && delta < 3000) {
            _playTimeAccMs += delta;
          }
          _playTimeLastPosMs = posMs;
          if (_playTimeAccMs >= 15000) {
            final flush = _playTimeAccMs;
            _playTimeAccMs = 0;
            db.incrementPlayTime(cur.id, flush).catchError((_) {});
          }
        }
      }
      _state = _state.copyWith(position: pos);
      if (!_uiSuspended) {
        final now = DateTime.now();
        final elapsedMs = now.difference(_lastPosNotifyAt).inMilliseconds;
        if (elapsedMs >= 250 ||
            (pos.inSeconds != positionNotifier.value.inSeconds && elapsedMs >= 120)) {
          _lastPosNotifyAt = now;
          positionNotifier.value = pos;
        }
      }
    }));
    _subs.add(_player.stream.duration.listen((dur) {
      if (_isLoadingTrack) return;
      _emit(_state.copyWith(duration: dur));
    }));
    _subs.add(_player.stream.completed.listen((done) {
      if (done) {
        if (_isLoadingTrack || _loadedTrackId != _state.currentTrack?.id) {
          return;
        }
        if (_sleepAfterTrack) {
          _sleepAfterTrack = false;
          logs?.info('sleep timer (end of track) — playback paused');
          pause();
          onSleepTimerExpired?.call();
          notifyListeners();
          return;
        }
        next();
      }
    }));
    _subs.add(_player.stream.error.listen((err) {
      if (err.isNotEmpty) {
        final track = _state.currentTrack;
        if (err.contains('Failed to open') &&
            track != null &&
            (!track.isLocal || track.localPath.isEmpty) &&
            _retriedGen != _loadGen) {
          final gen = _loadGen;
          _retriedGen = gen;
          logs?.warn('retrying track after mpv open error: ${track.title}');
          cacheServer.resolver.invalidate(track.id);
          Future<void>.delayed(const Duration(milliseconds: 300), () {
            if (gen == _loadGen) {
              _loadAndPlay(track, isRetry: true);
            }
          });
          return;
        }
        final now = DateTime.now();
        if (err == _lastError &&
            now.difference(_lastErrorAt) < const Duration(milliseconds: 1500)) {
          return;
        }
        _lastError = err;
        _lastErrorAt = now;
        logs?.error('mpv error: $err');
        _emit(_state.copyWith(errorMessage: err));
      }
    }));
  }

  Future<void> _applyInitialAudioSettings() async {
    try {
      final platform = _player.platform;
      if (platform is NativePlayer) {
        final isMobile = Platform.isAndroid || Platform.isIOS;
        try {
          await platform.setProperty('vid', 'no');
        } catch (_) {}
        try {
          await platform.setProperty('volume-max', '200');
        } catch (_) {}
        try {
          await platform.setProperty('network-timeout', '25');
        } catch (_) {}
        try {
          await platform.setProperty('cache', 'yes');
        } catch (_) {}
        try {
          await platform.setProperty('demuxer-max-bytes', isMobile ? '6MiB' : '12MiB');
        } catch (_) {}
        try {
          await platform.setProperty('demuxer-max-back-bytes', isMobile ? '2MiB' : '3MiB');
        } catch (_) {}
        try {
          await platform.setProperty('demuxer-readahead-secs', isMobile ? '15' : '20');
        } catch (_) {}
        try {
          await platform.setProperty('cache-pause', 'yes');
        } catch (_) {}
        try {
          await platform.setProperty('cache-pause-wait', '1');
        } catch (_) {}
        try {
          await platform.setProperty(
            'stream-lavf-o',
            'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5',
          );
        } catch (_) {}
      }
      await _applyEffectiveVolume();
      await _player.setRate(_state.speed);
      await _applyEqFilter(_state.eqBands);
    } catch (_) {}
  }

  Future<void> playQueue(List<TrackItem> tracks, int startIndex) async {
    if (tracks.isEmpty) return;
    final idx = startIndex.clamp(0, tracks.length - 1);
    final q = List<TrackItem>.from(tracks);
    _emit(_state.copyWith(queue: q, currentIndex: idx, clearError: true));
    _schedulePersistQueue();
    await _loadAndPlay(q[idx]);
  }

  /// Restores the last saved queue from SQLite without auto-playing.
  Future<void> restoreQueue() async {
    try {
      final saved = await db.loadQueue();
      if (saved.queue.isEmpty) return;
      final pos = Duration(milliseconds: saved.seekMs);
      positionNotifier.value = pos;
      _emit(_state.copyWith(
        queue: saved.queue,
        currentIndex: saved.currentIndex,
        position: pos,
        clearError: true,
      ));
    } catch (e) {
      logs?.warn('failed to restore queue: $e');
    }
  }

  void _schedulePersistQueue() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 600), () {
      db
          .saveQueue(_state.queue, _state.currentIndex, _state.position.inMilliseconds)
          .catchError((Object e) => logs?.warn('failed to save queue: $e'));
    });
  }

  Future<void> retryCurrent() async {
    final tr = _state.currentTrack;
    if (tr == null) return;
    cacheServer.resolver.invalidate(tr.id);
    _emit(_state.copyWith(clearError: true));
    await _loadAndPlay(tr);
  }

  /// Launches a fresh Wave queue immediately, replacing any previous queue.
  Future<int> launchFreshWave(
    List<TrackItem> tracks, {
    String? radioSeedId,
    String? continuation,
  }) async {
    if (tracks.isEmpty) return 0;
    _radioSeedId = radioSeedId;
    _radioContinuation = continuation;
    await playQueue(tracks, 0);
    return tracks.length;
  }

  /// Launches a fresh Wave queue seeded from [seed] via YouTube Music Up Next.
  Future<int> launchWaveFromSeed(TrackItem seed, InnertubeClient innertube) async {
    final page = await innertube.getUpNextPage(seed.id);
    final filtered = page.items.where((t) => t.id != seed.id).toList();
    final wave = <TrackItem>[seed, ...filtered];
    _radioSeedId = seed.id;
    _radioContinuation = page.continuation;
    await playQueue(wave, 0);
    return wave.length;
  }

  /// Starts YouTube Music Radio / Up Next from [seed] without interrupting playback if active.
  Future<int> startRadio(TrackItem seed, InnertubeClient innertube) async {
    if (seed.isLocal) return 0;
    final page = await innertube.getUpNextPage(seed.id);
    _radioSeedId = seed.id;
    _radioContinuation = page.continuation;
    final filtered = page.items.where((t) => t.id != seed.id).toList();
    if (filtered.isEmpty) return 0;
    if (_state.queue.isEmpty) {
      await playQueue([seed, ...filtered], 0);
      return filtered.length;
    }
    final existingIds = _state.queue.map((t) => t.id).toSet();
    final unique = filtered.where((t) => !existingIds.contains(t.id)).toList();
    if (unique.isEmpty) return 0;
    final q = List<TrackItem>.from(_state.queue);
    final insertAt = (_state.currentIndex + 1).clamp(0, q.length);
    q.insertAll(insertAt, unique);
    _emit(_state.copyWith(queue: q));
    _schedulePersistQueue();
    return unique.length;
  }

  /// Appends the next page of YouTube Music Radio / Up Next tracks to the queue.
  Future<int> loadMoreRadio(InnertubeClient innertube) async {
    final existingIds = _state.queue.map((t) => t.id).toSet();
    String? token = _radioContinuation;
    String seedId = _radioSeedId ?? '';

    if (token == null || token.isEmpty) {
      TrackItem? seed;
      for (var i = _state.queue.length - 1; i >= 0; i--) {
        if (!_state.queue[i].isLocal) {
          seed = _state.queue[i];
          break;
        }
      }
      if (seed == null) return 0;
      seedId = seed.id;
      _radioSeedId = seedId;
    }

    var unique = <TrackItem>[];
    for (var hop = 0; hop < 2; hop++) {
      final page = await innertube.getUpNextPage(seedId, continuation: token);
      token = page.continuation;
      _radioContinuation = token;
      unique = page.items.where((t) => existingIds.add(t.id)).toList();
      if (unique.isNotEmpty || token == null || token.isEmpty) break;
    }

    if (unique.isEmpty) return 0;
    final q = List<TrackItem>.from(_state.queue)..addAll(unique);
    _emit(_state.copyWith(queue: q));
    _schedulePersistQueue();
    return unique.length;
  }

  Future<void> _loadAndPlay(TrackItem track, {bool isRetry = false}) async {
    final gen = ++_loadGen;
    if (!isRetry) _retriedGen = -1;
    _prefetchTimer?.cancel();
    _isLoadingTrack = true;
    _loadedTrackId = null;
    _emit(_state.copyWith(
      isPlaying: false,
      isBuffering: true,
      position: Duration.zero,
      duration: Duration.zero,
      clearError: true,
    ));

    try {
      try {
        await _runPlayerOp(() => _player.stop().timeout(const Duration(seconds: 3)));
      } catch (e) {
        logs?.warn('stop before load failed: $e');
      }
      if (gen != _loadGen) return;

      // Persist metadata in background without blocking audio startup.
      unawaited(
        db
            .upsertSong(
              SongsCompanion.insert(
                id: track.id,
                title: track.title,
                artistsText: Value(track.artists),
                durationMs: Value(track.durationMs),
                thumbnailUrl: Value(track.thumbnailUrl),
                explicit: Value(track.explicit),
                isLocal: Value(track.isLocal),
                localPath: Value(track.localPath),
                createdAt: DateTime.now().millisecondsSinceEpoch,
              ),
            )
            .catchError((_) {}),
      );

      final needsResolve =
          (!track.isLocal || track.localPath.isEmpty) && !cacheServer.isCached(track.id);
      if (needsResolve) {
        try {
          await cacheServer.resolver.resolve(track.id);
        } catch (e) {
          if (gen != _loadGen) return;
          logs?.error('resolve failed for ${track.title}: $e');
          _emit(_state.copyWith(
            isPlaying: false,
            isBuffering: false,
            errorMessage: e.toString(),
          ));
          return;
        }
        if (gen != _loadGen) return;
      }

      final uri = track.isLocal && track.localPath.isNotEmpty
          ? track.localPath
          : cacheServer.streamUrl(track.id);
      final trackBands = eqBandsFor(track.id);
      _emit(_state.copyWith(eqBands: trackBands));
      await _applyEqFilter(trackBands);
      if (gen != _loadGen) return;

      logs?.info('playing: ${track.title} ($uri)');
      await _runPlayerOp(() async {
        if (gen != _loadGen) return;
        _loadedTrackId = track.id;
        _isLoadingTrack = false;
        try {
          await _player.open(Media(uri), play: true);
        } catch (e) {
          if (gen == _loadGen) _loadedTrackId = null;
          rethrow;
        }
        if (gen != _loadGen) {
          _loadedTrackId = null;
          await _player.stop();
          return;
        }
        try {
          final ps = _player.state;
          if (ps.playing != _state.isPlaying ||
              ps.buffering != _state.isBuffering ||
              (ps.duration > Duration.zero && ps.duration != _state.duration)) {
            _emit(_state.copyWith(
              isPlaying: ps.playing,
              isBuffering: ps.buffering,
              duration: ps.duration > Duration.zero ? ps.duration : _state.duration,
            ));
          }
        } catch (_) {}
        _schedulePrefetchNext();
      });
    } finally {
      if (gen == _loadGen) {
        _isLoadingTrack = false;
        if (_loadedTrackId != track.id && _state.isBuffering) {
          _emit(_state.copyWith(isBuffering: false));
        }
      }
    }
  }

  Future<void> togglePlayPause() async {
    final cur = _state.currentTrack;
    if (cur == null) return;
    if (_isLoadingTrack) return;
    if (_loadedTrackId != cur.id) {
      await _loadAndPlay(cur);
      return;
    }
    await _player.playOrPause();
  }

  Future<void> play() async {
    final cur = _state.currentTrack;
    if (cur != null && !_isLoadingTrack && _loadedTrackId != cur.id) {
      await _loadAndPlay(cur);
      return;
    }
    await _player.play();
  }

  Future<void> pause() async {
    await _player.pause();
  }

  Future<void> next() async {
    final q = _state.queue;
    if (q.isEmpty) return;
    if (_state.repeatMode == RepeatMode.track && _state.currentIndex >= 0) {
      await _loadAndPlay(q[_state.currentIndex]);
      return;
    }
    var nextIdx = _state.currentIndex + 1;
    if (nextIdx >= q.length) {
      if (_state.repeatMode == RepeatMode.queue) {
        nextIdx = 0;
      } else if (configStore.config.autoRadio && _innertube != null) {
        try {
          final added = await loadMoreRadio(_innertube);
          if (added > 0 && nextIdx < _state.queue.length) {
            _emit(_state.copyWith(currentIndex: nextIdx, clearError: true));
            await _loadAndPlay(_state.queue[nextIdx]);
            return;
          }
        } catch (e) {
          logs?.warn('auto-radio loadMore failed: $e');
        }
        _loadedTrackId = null;
        await _runPlayerOp(() => _player.stop());
        return;
      } else {
        _loadedTrackId = null;
        await _runPlayerOp(() => _player.stop());
        return;
      }
    }
    _emit(_state.copyWith(currentIndex: nextIdx, clearError: true));
    await _loadAndPlay(q[nextIdx]);
  }

  Future<void> previous() async {
    final q = _state.queue;
    if (q.isEmpty) return;
    if (_state.position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }
    var prevIdx = _state.currentIndex - 1;
    if (prevIdx < 0) {
      prevIdx = _state.repeatMode == RepeatMode.queue ? q.length - 1 : 0;
    }
    _emit(_state.copyWith(currentIndex: prevIdx, clearError: true));
    await _loadAndPlay(q[prevIdx]);
  }

  Future<void> seek(Duration position) async {
    _seekRevision++;
    positionNotifier.value = position;
    await _player.seek(position);
    _emit(_state.copyWith(position: position));
  }

  Future<void> seekRelative(Duration delta) async {
    final targetMs = (_state.position.inMilliseconds + delta.inMilliseconds)
        .clamp(0, _state.duration.inMilliseconds > 0 ? _state.duration.inMilliseconds : 1 << 30);
    await seek(Duration(milliseconds: targetMs));
  }

  Future<void> _applyEffectiveVolume() async {
    await _player.setVolume(effectiveVolumePercent(_state.volume, _state.preampDb));
  }

  Future<void> setVolume(double volume) async {
    final v = volume.clamp(0.0, 1.0);
    if (v > 0.01) _lastNonZeroVolume = v;
    _emit(_state.copyWith(volume: v));
    await _applyEffectiveVolume();
    _volumeSaveTimer?.cancel();
    _volumeSaveTimer = Timer(const Duration(milliseconds: 250), () {
      configStore.update((c) => c.copyWith(volume: v));
    });
  }

  Future<void> toggleMute() async {
    if (_state.volume > 0.01) {
      _lastNonZeroVolume = _state.volume;
      await setVolume(0.0);
    } else {
      await setVolume(_lastNonZeroVolume > 0.05 ? _lastNonZeroVolume : 0.8);
    }
  }

  Future<void> setSpeed(double speed) async {
    final s = speed.clamp(0.5, 2.0);
    await _player.setRate(s);
    _emit(_state.copyWith(speed: s));
    await configStore.update((c) => c.copyWith(speed: s));
  }

  void shuffle() {
    final q = List<TrackItem>.from(_state.queue);
    if (q.length <= 2) return;
    if (_state.currentIndex > 0 && _state.currentIndex < q.length) {
      final cur = q.removeAt(_state.currentIndex);
      q.shuffle(Random());
      q.insert(0, cur);
      _emit(_state.copyWith(queue: q, currentIndex: 0));
    } else {
      q.shuffle(Random());
      _emit(_state.copyWith(queue: q));
    }
  }

  void cycleRepeat() {
    final nextMode = switch (_state.repeatMode) {
      RepeatMode.off => RepeatMode.queue,
      RepeatMode.queue => RepeatMode.track,
      RepeatMode.track => RepeatMode.off,
    };
    _emit(_state.copyWith(repeatMode: nextMode));
  }

  void insertNext(TrackItem track) {
    final q = List<TrackItem>.from(_state.queue);
    if (q.isEmpty || _state.currentIndex < 0) {
      q.add(track);
      _emit(_state.copyWith(queue: q, currentIndex: q.isEmpty ? -1 : 0));
      _schedulePersistQueue();
      return;
    }
    final at = (_state.currentIndex + 1).clamp(0, q.length);
    q.insert(at, track);
    _emit(_state.copyWith(queue: q));
    _schedulePersistQueue();
  }

  void insertAllNext(List<TrackItem> tracks) {
    if (tracks.isEmpty) return;
    final q = List<TrackItem>.from(_state.queue);
    if (q.isEmpty || _state.currentIndex < 0) {
      q.addAll(tracks);
      _emit(_state.copyWith(queue: q, currentIndex: 0));
      _schedulePersistQueue();
      return;
    }
    final at = (_state.currentIndex + 1).clamp(0, q.length);
    q.insertAll(at, tracks);
    _emit(_state.copyWith(queue: q));
    _schedulePersistQueue();
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _state.queue.length) return;
    if (newIndex > oldIndex) newIndex--;
    newIndex = newIndex.clamp(0, _state.queue.length - 1);
    if (oldIndex == newIndex) return;
    final q = List<TrackItem>.from(_state.queue);
    final item = q.removeAt(oldIndex);
    q.insert(newIndex, item);
    int cur = _state.currentIndex;
    if (cur == oldIndex) {
      cur = newIndex;
    } else if (oldIndex < cur && newIndex >= cur) {
      cur--;
    } else if (oldIndex > cur && newIndex <= cur) {
      cur++;
    }
    _emit(_state.copyWith(queue: q, currentIndex: cur));
    _schedulePersistQueue();
  }

  void moveQueueItem(int index, int delta) {
    final target = (index + delta).clamp(0, _state.queue.length - 1);
    if (target == index) return;
    final q = List<TrackItem>.from(_state.queue);
    final item = q.removeAt(index);
    q.insert(target, item);
    int cur = _state.currentIndex;
    if (cur == index) {
      cur = target;
    } else if (cur == target) {
      cur = index;
    }
    _emit(_state.copyWith(queue: q, currentIndex: cur));
    _schedulePersistQueue();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _state.queue.length) return;
    final oldCur = _state.currentIndex;
    final q = List<TrackItem>.from(_state.queue)..removeAt(index);
    int cur = _state.currentIndex;
    if (q.isEmpty) {
      cur = -1;
    } else if (index < cur) {
      cur--;
    } else if (cur >= q.length) {
      cur = q.length - 1;
    }
    _emit(_state.copyWith(queue: q, currentIndex: cur));
    if (index == oldCur) {
      _loadedTrackId = null;
      _runPlayerOp(() => _player.stop()).catchError((_) {});
    }
    _schedulePersistQueue();
  }

  void clearQueueExceptCurrent() {
    final cur = _state.currentTrack;
    if (cur == null) {
      _emit(_state.copyWith(queue: const [], currentIndex: -1));
      _schedulePersistQueue();
      return;
    }
    _emit(_state.copyWith(queue: [cur], currentIndex: 0));
    _schedulePersistQueue();
  }

  Future<void> setPreampDb(double db) async {
    final clamped = db.clamp(-6.0, 6.0);
    _emit(_state.copyWith(preampDb: clamped));
    await _applyEffectiveVolume();
  }

  bool hasCustomEq(String? trackId) {
    if (trackId == null || trackId.isEmpty) return false;
    return configStore.config.trackEq.containsKey(trackId);
  }

  List<double> eqBandsFor(String? trackId) {
    if (trackId != null && trackId.isNotEmpty) {
      final custom = configStore.config.trackEq[trackId];
      if (custom != null && custom.length == 10) {
        return List<double>.from(custom);
      }
    }
    return List<double>.from(configStore.config.eqBands);
  }

  Future<void> setEqBandFor(String? trackId, int index, double normValue) async {
    if (index < 0 || index >= 10) return;
    if (trackId == null || trackId.isEmpty) {
      await setEqBand(index, normValue);
      return;
    }
    final bands = eqBandsFor(trackId);
    bands[index] = normValue.clamp(0.0, 1.0);
    final nextMap = Map<String, List<double>>.from(configStore.config.trackEq)
      ..[trackId] = bands;
    if (_state.currentTrack?.id == trackId) {
      _emit(_state.copyWith(eqBands: bands, eqPresetName: 'Custom'));
      _scheduleApplyEq(bands);
    } else {
      notifyListeners();
    }
    _scheduleConfigSave(() => configStore.update((c) => c.copyWith(trackEq: nextMap)));
  }

  Future<void> applyEqPresetFor(String? trackId, EqPreset preset) async {
    if (trackId == null || trackId.isEmpty) {
      await applyEqPreset(preset);
      return;
    }
    final bands = List<double>.from(preset.values);
    final nextMap = Map<String, List<double>>.from(configStore.config.trackEq)
      ..[trackId] = bands;
    await configStore.update((c) => c.copyWith(trackEq: nextMap));
    if (_state.currentTrack?.id == trackId) {
      _emit(_state.copyWith(eqBands: bands, eqPresetName: preset.name));
      await _applyEqFilter(bands);
    } else {
      notifyListeners();
    }
  }

  Future<void> resetEqFor(String? trackId) async {
    if (trackId == null || trackId.isEmpty) {
      await resetEq();
      return;
    }
    final nextMap = Map<String, List<double>>.from(configStore.config.trackEq)
      ..remove(trackId);
    await configStore.update((c) => c.copyWith(trackEq: nextMap));
    if (_state.currentTrack?.id == trackId) {
      final global = List<double>.from(configStore.config.eqBands);
      _emit(_state.copyWith(eqBands: global, eqPresetName: configStore.config.eqPreset));
      await _applyEqFilter(global);
    } else {
      notifyListeners();
    }
  }

  Future<void> setEqBand(int index, double normValue) async {
    if (index < 0 || index >= 10) return;
    final bands = List<double>.from(_state.eqBands);
    bands[index] = normValue.clamp(0.0, 1.0);
    _emit(_state.copyWith(eqBands: bands, eqPresetName: 'Custom'));
    _scheduleApplyEq(bands);
    _scheduleConfigSave(
      () => configStore.update((c) => c.copyWith(eqBands: bands, eqPreset: 'Custom')),
    );
  }

  Future<void> applyEqPreset(EqPreset preset) async {
    final bands = List<double>.from(preset.values);
    _emit(_state.copyWith(eqBands: bands, eqPresetName: preset.name));
    await _applyEqFilter(bands);
    await configStore.update((c) => c.copyWith(eqBands: bands, eqPreset: preset.name));
  }

  Future<void> resetEq() async {
    const flat = [0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5];
    _emit(_state.copyWith(eqBands: flat, eqPresetName: 'Studio Flat'));
    await _applyEqFilter(flat);
    await configStore.update((c) => c.copyWith(eqBands: flat, eqPreset: 'Studio Flat'));
  }

  Future<void> clearAllTrackEq() async {
    await configStore.update((c) => c.copyWith(trackEq: const {}));
    final global = List<double>.from(configStore.config.eqBands);
    _emit(_state.copyWith(eqBands: global, eqPresetName: configStore.config.eqPreset));
    await _applyEqFilter(global);
  }

  void _scheduleApplyEq(List<double> bands) {
    _eqApplyTimer?.cancel();
    _eqApplyTimer = Timer(const Duration(milliseconds: 60), () {
      _applyEqFilter(bands);
    });
  }

  void _scheduleConfigSave(Future<void> Function() fn) {
    _configSaveTimer?.cancel();
    _configSaveTimer = Timer(const Duration(milliseconds: 300), () {
      fn();
    });
  }

  Future<void> _applyEqFilter(List<double> bands) async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    final af = buildEqAudioFilter(bands);
    try {
      await platform.setProperty('af', af);
    } catch (e) {
      logs?.warn('failed to apply EQ filter: $e');
    }
  }

  void _schedulePrefetchNext() {
    _prefetchTimer?.cancel();
    if (!configStore.config.prefetchNextTrack) return;
    final nextIdx = _state.currentIndex + 1;
    if (nextIdx < 0 || nextIdx >= _state.queue.length) return;
    final nextTrack = _state.queue[nextIdx];
    if (nextTrack.isLocal || cacheServer.isCached(nextTrack.id)) return;
    _prefetchTimer = Timer(const Duration(milliseconds: 2500), () {
      if (!configStore.config.prefetchNextTrack) return;
      unawaited(cacheServer.prefetchTrack(nextTrack.id));
    });
  }

  @override
  void dispose() {
    _persistTimer?.cancel();
    _volumeSaveTimer?.cancel();
    _eqApplyTimer?.cancel();
    _configSaveTimer?.cancel();
    _prefetchTimer?.cancel();
    _sleepTimer?.cancel();
    _sleepTickTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    positionNotifier.dispose();
    _player.dispose();
    super.dispose();
  }
}
