import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

enum RideCue {
  open('door_open'), close('door_close'), start('start'), landing('landing'),
  one('run_1'), two('run_2'), three('run_3'), four('run_4'), five('run_5');

  const RideCue(this.file);
  final String file;
  bool get loop => index >= one.index;
  String get label => loop ? 'tier ${index - one.index + 1}' : file.replaceAll('_', ' ');
}

Future<void> _guard(Future<void> Function() action) async {
  try {
    await action();
  } catch (error) {
    debugPrint('Ride audio failed: $error');
  }
}

class _Voice {
  AudioPlayer? player;
  int revision = 0;
  bool started = false;
  double volume = 0;
  Future<void>? loading;

  Future<void> prepare(RideCue cue) => loading ??= _load(cue);

  Future<void> _load(RideCue cue) async {
    try {
      final p = player ??= RideSounds.createPlayer();
      if (cue.loop) await p.setLoopMode(LoopMode.one);
      started = false;
      await p.setAsset('assets/audios/ride_${cue.file}.wav');
    } catch (_) {
      loading = null;
      rethrow;
    }
  }

  void play(RideCue cue, int fadeMs) {
    final id = ++revision;
    unawaited(_guard(() async {
      await prepare(cue);
      if (revision != id) return;
      final p = player!;
      if (started) {
        await p.pause();
        if (revision != id) return;
        await p.seek(Duration.zero);
        if (revision != id) return;
      }
      started = true;
      volume = fadeMs == 0 ? 1 : 0;
      await p.setVolume(volume);
      if (revision != id) return;
      unawaited(_guard(p.play));
      if (fadeMs > 0) await _fade(id, 1, fadeMs);
    }));
  }

  Future<void> _fade(int id, double target, int ms) async {
    final from = volume;
    final steps = ms ~/ 10;
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (revision != id) return;
      volume = from + (target - from) * i / steps;
      unawaited(_guard(() => player!.setVolume(volume)));
    }
    if (target == 0) await player!.pause();
  }

  void fadeOut(int ms) {
    final id = ++revision;
    if (player != null) unawaited(_guard(() => _fade(id, 0, ms)));
  }

  Future<void> stop(bool dispose) {
    revision++;
    loading = null;
    return _guard(() async {
      if (dispose) {
        await player?.dispose();
      } else {
        await player?.stop();
      }
    });
  }
}

/// Each asset keeps its own transport so the next tier can overlap the last.
class RideSounds {
  @visibleForTesting
  static AudioPlayer Function() createPlayer = AudioPlayer.new;

  final _voices = <RideCue, _Voice>{};
  RideCue? _tier;
  bool _starting = false;
  bool _disposed = false;

  _Voice _voice(RideCue cue) => _voices.putIfAbsent(cue, _Voice.new);

  void prepare(RideCue cue) {
    if (!_disposed) unawaited(_guard(() => _voice(cue).prepare(cue)));
  }

  void play(RideCue cue) {
    if (_disposed) return;
    if (cue.loop) {
      if (_tier == cue) return;
      if (_tier != null) _voice(_tier!).fadeOut(80);
      _tier = cue;
      _voice(cue).play(cue, _starting ? 600 : 80);
      _starting = false;
      return;
    }
    if (cue == RideCue.start) _starting = true;
    if (cue == RideCue.landing) {
      if (_tier != null) _voice(_tier!).fadeOut(60);
      _tier = null;
    }
    if (cue == RideCue.open) _voices[RideCue.close]?.fadeOut(40);
    if (cue == RideCue.close) _voices[RideCue.open]?.fadeOut(40);
    _voice(cue).play(cue, 0);
  }

  void fadeStop() {
    _tier = null;
    _starting = false;
    for (final voice in _voices.values) {
      voice.fadeOut(80);
    }
  }

  Future<void> stop({bool dispose = false}) async {
    _disposed = _disposed || dispose;
    _tier = null;
    _starting = false;
    await Future.wait([for (final voice in _voices.values) voice.stop(dispose)]);
  }
}

/// Owns the page audio while the operation tracks motion and audibility.
class RideAudio {
  @visibleForTesting
  static RideSounds Function() createSounds = RideSounds.new;

  RideAudio([RideSounds? output]) : sounds = output ?? createSounds();

  final RideSounds sounds;

  void visibility(bool visible) {
    if (!visible) unawaited(sounds.stop());
  }

  void dispose() => unawaited(sounds.stop(dispose: true));
}

