import 'dart:io';

import 'package:letselevator/elevator_operation.dart' show PageOperation;
import 'package:letselevator/audio_manager.dart';
import 'package:letselevator/ride_sounds.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

class _Player extends Fake implements AudioPlayer {
  final levels = <double>[];
  LoopMode mode = LoopMode.off;
  String asset = '';
  @override
  bool playing = false;
  bool stopped = false;

  @override
  PlayerState get playerState => PlayerState(playing, ProcessingState.ready);
  @override
  Future<void> setLoopMode(LoopMode value) async => mode = value;
  @override
  Future<void> setVolume(double value) async => levels.add(value);
  @override
  Future<Duration?> setAsset(String path, {String? package, bool preload = true,
      Duration? initialPosition, dynamic tag}) async {
    asset = path;
    return null;
  }
  @override
  Future<void> seek(Duration? position, {int? index}) async {}
  @override
  Future<void> play() async => playing = true;
  @override
  Future<void> pause() async => playing = false;
  @override
  Future<void> stop() async {
    stopped = true;
    playing = false;
  }
}

void main() {
  sequenceTests();
  testWidgets('Independent chime, looping crossfade and full stop', (tester) async {
    final factory = RideSounds.createPlayer;
    final effects = AudioManager.createPlayer;
    addTearDown(() {
      RideSounds.createPlayer = factory;
      AudioManager.createPlayer = effects;
    });
    final players = <_Player>[];
    final chime = _Player();
    AudioManager.createPlayer = () => chime;
    RideSounds.createPlayer = () {
      final player = _Player();
      players.add(player);
      return player;
    };
    AudioManager().playEffectSound(asset: 'pingpong.mp3', volume: .6);
    final sounds = RideSounds()..play(RideCue.one);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(players.single.mode, LoopMode.one);
    expect(players.single.levels.last, 1);
    sounds.play(RideCue.two);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(players.first.levels.last, .5);
    expect(players.last.levels.last, .5);
    await tester.pump(const Duration(milliseconds: 40));
    expect(players.first.playing, isFalse);
    expect(players.last.levels.last, 1);
    sounds.play(RideCue.open);
    await tester.pump();
    expect(players.last.mode, LoopMode.off);
    expect(players.where((p) => p.playing), hasLength(2));
    sounds.stop();
    await tester.pump();
    expect(players.every((p) => p.stopped), isTrue);
    expect(chime.playing, isTrue);
  });

  test('Nine mono PCM assets have the required lengths', () {
    expect(RideCue.values, hasLength(9));
    for (final cue in RideCue.values) {
      final bytes = File('assets/audios/ride_${cue.file}.wav').readAsBytesSync();
      final data = bytes.buffer.asByteData();
      int word(int i) => bytes[i] + bytes[i + 1] * 256;
      expect(String.fromCharCodes(bytes.take(4)), 'RIFF');
      expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
      expect(word(20), 1);
      expect(word(22), 1);
      expect(word(24) + word(26) * 65536, 44100);
      expect(word(34), 16);
      final seconds = cue.loop ? (cue == RideCue.one ? 4 : 3)
          : (cue == RideCue.open || cue == RideCue.close ? 2 : 1);
      expect(data.lengthInBytes, 44 + seconds * 88200);
    }
  });
}

class _Recorder extends RideSounds {
  final events = <String>[];

  @override
  void play(RideCue cue) => events.add(cue.name);

  @override
  void fadeStop() => events.add('fade');

  @override
  Future<void> stop({bool dispose = false}) async => events.add('stop');
}

void sequenceTests() {
  testWidgets('Hall listener hears only the car at their floor', (tester) async {
    final log = _Recorder();
    final car = PageOperation(1, 10, 1, 2, true, RideAudio(log))
      ..redraw = () {}
      ..effect = (_) async {}
      ..speak = (_) async {};
    final selection = car.floorSelected(4, true);
    await tester.pump(Duration.zero);
    await selection;
    await tester.pump(const Duration(milliseconds: 1999));
    expect(log.events, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(log.events, ['one']);
    await tester.pump(const Duration(seconds: 2));
    expect(log.events, ['one', 'fade']);
    await tester.pump(const Duration(seconds: 20));
    expect(car.counter, 4);
    expect(log.events, ['one', 'fade']);
    car.disposeOperation();
  });
}
