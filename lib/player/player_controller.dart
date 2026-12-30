import 'dart:async';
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
  EqPreset('Deep Bass', '+4.5 dB', [0.82, 0.78, 0.68, 0.56, 0.50, 0.50, 0.52, 0.54, 0.56, 0.55]),
  EqPreset('Electronic', 'V-Curve', [0.76, 0.70, 0.56, 0.44, 0.42, 0.48, 0.60, 0.72, 0.78, 0.74]),
  EqPreset('Vocal Clear', '+2.0 dB', [0.44, 0.46, 0.52, 0.60, 0.70, 0.76, 0.74, 0.66, 0.54, 0.48]),
  EqPreset('Late Night', 'DRC On', [0.40, 0.44, 0.52, 0.58, 0.62, 0.62, 0.58, 0.52, 0.46, 0.42]),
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
    Player? mpvPlayer,
  }) : _player = mpvPlayer ?? Player() {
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
  final Player _player;

  late PlayerState _state;
  final List<StreamSubscription<dynamic>> _subs = [];

  PlayerState get state => _state;

  void _emit(PlayerState next) {
    _state = next;
    notifyListeners();
  }

  void _bindStreams() {
    _subs.add(_player.stream.playing.listen((playing) {
      _emit(_state.copyWith(isPlaying: playing));
    }));
    _subs.add(_player.stream.buffering.listen((buffering) {
      _emit(_state.copyWith(isBuffering: buffering));
    }));
    _subs.add(_player.stream.position.listen((pos) {
      _emit(_state.copyWith(position: pos));
    }));
    _subs.add(_player.stream.duration.listen((dur) {
      _emit(_state.copyWith(duration: dur));
    }));
    _subs.add(_player.stream.completed.listen((done) {
      if (done) {
        next();
      }
    }));
    _subs.add(_player.stream.error.listen((err) {
      if (err.isNotEmpty) {
        logs?.error('mpv error: $err');
        _emit(_state.copyWith(errorMessage: err));
      }
    }));
  }

  Future<void> _applyInitialAudioSettings() async {
    try {
      await _player.setVolume(_state.volume * 100);
      await _player.setRate(_state.speed);
      await _applyEqFilter(_state.eqBands);
    } catch (_) {}
  }

  Future<void> playQueue(List<TrackItem> tracks, int startIndex) async {
    if (tracks.isEmpty) return;
    final idx = startIndex.clamp(0, tracks.length - 1);
    final q = List<TrackItem>.from(tracks);
    _emit(_state.copyWith(queue: q, currentIndex: idx, clearError: true));
    await _loadAndPlay(q[idx]);
  }

  Future<void> _loadAndPlay(TrackItem track) async {
    await db.upsertSong(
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
    );
    if (!track.isLocal || track.localPath.isEmpty) {
      try {
        await cacheServer.resolver.resolve(track.id);
      } catch (e) {
        logs?.error('resolve failed for ${track.title}: $e');
        _emit(_state.copyWith(errorMessage: e.toString()));
        return;
      }
    }
    final uri = track.isLocal && track.localPath.isNotEmpty
        ? track.localPath
        : cacheServer.streamUrl(track.id);
    logs?.info('playing: ${track.title} ($uri)');
    await _player.open(Media(uri), play: true);
  }

  Future<void> togglePlayPause() async {
    if (_state.currentTrack == null) return;
    await _player.playOrPause();
  }

  Future<void> play() async {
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
      } else {
        await _player.stop();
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
    await _player.seek(position);
    _emit(_state.copyWith(position: position));
  }

  Future<void> setVolume(double volume) async {
    final v = volume.clamp(0.0, 1.0);
    await _player.setVolume(v * 100);
    _emit(_state.copyWith(volume: v));
    await configStore.update((c) => c.copyWith(volume: v));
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
      return;
    }
    final at = (_state.currentIndex + 1).clamp(0, q.length);
    q.insert(at, track);
    _emit(_state.copyWith(queue: q));
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _state.queue.length) return;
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
  }

  void clearQueueExceptCurrent() {
    final cur = _state.currentTrack;
    if (cur == null) {
      _emit(_state.copyWith(queue: const [], currentIndex: -1));
      return;
    }
    _emit(_state.copyWith(queue: [cur], currentIndex: 0));
  }

  Future<void> setEqBand(int index, double normValue) async {
    if (index < 0 || index >= 10) return;
    final bands = List<double>.from(_state.eqBands);
    bands[index] = normValue.clamp(0.0, 1.0);
    _emit(_state.copyWith(eqBands: bands, eqPresetName: 'Custom'));
    await _applyEqFilter(bands);
    await configStore.update((c) => c.copyWith(eqBands: bands, eqPreset: 'Custom'));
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

  Future<void> _applyEqFilter(List<double> bands) async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    final isFlat = bands.every((b) => (b - 0.5).abs() < 0.02);
    if (isFlat) {
      await platform.setProperty('af', '');
      return;
    }
    final filters = <String>[];
    for (var i = 0; i < 10 && i < bands.length; i++) {
      final gainDb = ((bands[i] - 0.5) * 24.0).toStringAsFixed(1);
      filters.add('equalizer=f=${kEqFreqs[i]}:t=q:w=1.4:g=$gainDb');
    }
    final af = 'lavfi=[${filters.join(',')}]';
    try {
      await platform.setProperty('af', af);
    } catch (e) {
      logs?.warn('failed to apply EQ filter: $e');
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }
}
