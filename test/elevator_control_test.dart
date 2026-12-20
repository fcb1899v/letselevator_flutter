// How the car answers its buttons: door time, floors behind the car, cancelling the next stop, and one ride loop at a time.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:letselevator/audio_manager.dart';
import 'package:letselevator/ride_sounds.dart';
import 'package:letselevator/operation_rules.dart';
import 'package:letselevator/homepage.dart';
import 'package:letselevator/l10n/app_localizations.dart';
import 'package:letselevator/plan_provider.dart';
import 'package:letselevator/purchase_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tts = MethodChannel("flutter_tts");

final _rideEvents = <RideCue>[];

class _TestSounds extends RideSounds {
  @override
  void play(RideCue cue) => _rideEvents.add(cue);
}

/// A player that starts and ends at once
class _QuietPlayer extends Fake implements AudioPlayer {
  @override
  bool get playing => false;
  @override
  Future<void> stop() async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<Duration?> setAsset(String assetPath, {bool preload = true, String? package, Duration? initialPosition, dynamic tag}) async => null;
  @override
  Future<void> play() async {}
  @override
  PlayerState get playerState => PlayerState(false, ProcessingState.idle);
}

Finder _floorButton(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((w) => w is GestureDetector && w.onDoubleTap != null),
);

/// Open, close, alert: the three buttons with a long press and no double tap
Finder _closeButton() => find.byWidgetPredicate((w) => w is GestureDetector && w.onLongPress != null && w.onDoubleTap == null).at(1);
Finder _alertButton() => find.byWidgetPredicate((w) => w is GestureDetector && w.onLongPress != null && w.onDoubleTap == null).at(2);

/// Taps [finder] and returns what the app printed while handling the touch
Future<List<String>> _tapLogged(WidgetTester tester, Finder finder) async {
  final logs = <String>[];
  await runZoned(() => tester.tap(finder), zoneSpecification: ZoneSpecification(
    print: (self, parent, zone, line) => logs.add(line),
  ));
  return logs;
}

/// The image under a floor button, which is how its lamp shows
String _lamp(WidgetTester tester, String label) {
  final image = tester.widget<Image>(find.descendant(of: _floorButton(label), matching: find.byType(Image)).first);
  return (image.image as AssetImage).assetName;
}

Future<void> _pumpFor(WidgetTester tester, Duration total) async {
  for (var t = Duration.zero; t < total; t += const Duration(milliseconds: 10)) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Steps in 10 ms until the display shows [label]; false after [limit]
Future<bool> _waitDisplay(WidgetTester tester, String label, {Duration limit = const Duration(seconds: 60)}) async {
  for (var t = Duration.zero; t < limit; t += const Duration(milliseconds: 10)) {
    if (_displayShows(tester, label)) return true;
    await tester.pump(const Duration(milliseconds: 10));
  }
  return false;
}

/// The display text is the one outside every floor button
bool _displayShows(WidgetTester tester, String label) {
  final all = find.text(label).evaluate().length;
  final inButtons = find.descendant(of: find.byWidgetPredicate((w) => w is GestureDetector && w.onDoubleTap != null), matching: find.text(label)).evaluate().length;
  return all > inButtons;
}

Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<String> spoken;

  int count(String text) => spoken.where((s) => s.contains(text)).length;

  setUp(() {
    spoken = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_tts, (call) async {
      if (call.method == "speak") spoken.add("${call.arguments}");
      return call.method == "getVoices" ? <Object>[] : 1;
    });
    _rideEvents.clear();
    RideAudio.createSounds = _TestSounds.new;
    AudioManager.createPlayer = _QuietPlayer.new;
    SharedPreferences.setMockInitialValues({});
    PurchaseManager.resetPrice();
    PurchaseManager.priceSource = () async => "";
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(
      "plugins.flutter.io/google_mobile_ads/ump", (message) async {
        final method = const StandardMessageCodec().readValue(ReadBuffer(message!));
        return (method == "ConsentInformation#canRequestAds")
          ? const StandardMethodCodec().encodeSuccessEnvelope(false)
          : const StandardMethodCodec().encodeErrorEnvelope(code: "0", message: "no UMP in tests");
      },
    );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_tts, null);
    PurchaseManager.resetPrice();
    RideAudio.createSounds = RideSounds.new;
    AudioManager.createPlayer = AudioPlayer.new;
  });

  Future<void> openHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [planProvider.overrideWith(() => PlanNotifier(PlanState(isPremium: true)))],
      child: MaterialApp(
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const HomePage(),
      ),
    ));
    await _pumpFor(tester, const Duration(seconds: 1));
  }

  group("floor helpers", () {
    test("nothing is behind a car with nothing to do", () {
      expect(2.isBehindCar(counter: 5, nextFloor: 5, departureFloor: 1, isMoving: false), isFalse);
      expect(8.isBehindCar(counter: 5, nextFloor: 5, departureFloor: 1, isMoving: false), isFalse);
    });
    test("on the way up, floors below are behind and floors above are not", () {
      expect(2.isBehindCar(counter: 5, nextFloor: 8, departureFloor: 1, isMoving: true), isTrue);
      expect(7.isBehindCar(counter: 5, nextFloor: 8, departureFloor: 1, isMoving: true), isFalse);
    });
    test("on the way down, floors above are behind", () {
      expect(7.isBehindCar(counter: 5, nextFloor: 2, departureFloor: 8, isMoving: true), isTrue);
      expect(3.isBehindCar(counter: 5, nextFloor: 2, departureFloor: 8, isMoving: true), isFalse);
    });
    test("while the car waits on arrival, the ride's start gives the direction", () {
      expect(3.isBehindCar(counter: 5, nextFloor: 5, departureFloor: 1, isMoving: true), isTrue);
      expect(3.isBehindCar(counter: 5, nextFloor: 5, departureFloor: 9, isMoving: true), isFalse);
    });
    test("a stopped car with a stop ahead keeps that direction", () {
      expect(2.isBehindCar(counter: 5, nextFloor: 8, departureFloor: 1, isMoving: false), isTrue);
    });
    test("the nearest selected floor ahead skips floor 0 and stops at none", () {
      final selected = {7, -2};
      expect(4.nearestSelectedAhead(true, selected, -12, 163), 7);
      expect(7.nearestSelectedAhead(true, selected, -12, 163), isNull);
      expect(4.nearestSelectedAhead(false, selected, -12, 163), -2);
      expect((-2).nearestSelectedAhead(false, selected, -12, 163), isNull);
    });
  });

  testWidgets("after a car call stop the doors start closing about 3 s after they open", (tester) async {
    await openHome(tester);
    await tester.tap(_floorButton("3"));
    expect(await _waitDisplay(tester, "3"), isTrue);
    expect(count("Doors opening"), 0);
    await _pumpFor(tester, const Duration(milliseconds: 2100));
    expect(count("Doors opening"), 1, reason: "the arrival announcement");
    var waited = Duration.zero;
    while (count("Doors closing") == 0 && waited < const Duration(seconds: 20)) {
      await tester.pump(const Duration(milliseconds: 10));
      waited += const Duration(milliseconds: 10);
    }
    // 2 s of opening and 3 s open; it was 2 s and 10 s
    expect(waited, greaterThan(const Duration(milliseconds: 4500)));
    expect(waited, lessThan(const Duration(milliseconds: 7000)));
    await _pumpFor(tester, const Duration(seconds: 10));
    expect(_rideEvents, containsAllInOrder([
      RideCue.start, RideCue.one, RideCue.landing, RideCue.open, RideCue.close,
    ]));
  });

  testWidgets("a floor behind the rising car does not light; one ahead does", (tester) async {
    await openHome(tester);
    final unlit = _lamp(tester, "B1");
    await tester.tap(_floorButton("8"));
    expect(await _waitDisplay(tester, "4"), isTrue);
    await tester.tap(_floorButton("2"));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(_floorButton("7"));
    // The lamps are redrawn with the next floor step
    expect(await _waitDisplay(tester, "5"), isTrue);
    expect(_lamp(tester, "2"), unlit, reason: "2F is behind the car");
    expect(_lamp(tester, "7"), isNot(unlit), reason: "7F is ahead");
    expect(await _waitDisplay(tester, "7"), isTrue);
    expect(await _waitDisplay(tester, "8"), isTrue);
    await _pumpFor(tester, const Duration(seconds: 15));
  });

  testWidgets("cancelling the next stop sends the car on to the next lit floor", (tester) async {
    await openHome(tester);
    final unlit = _lamp(tester, "B1");
    await tester.tap(_floorButton("4"));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(_floorButton("7"));
    expect(await _waitDisplay(tester, "2"), isTrue);
    await _doubleTap(tester, _floorButton("4"));
    expect(await _waitDisplay(tester, "3"), isTrue);
    expect(_lamp(tester, "4"), unlit, reason: "the stop was cancelled");
    expect(await _waitDisplay(tester, "7"), isTrue, reason: "the car goes on to 7F");
    await _pumpFor(tester, const Duration(milliseconds: 2100));
    expect(count("Doors opening"), 1, reason: "no stop at 4F on the way");
    await _pumpFor(tester, const Duration(seconds: 15));
  });

  testWidgets("a moving car keeps its only stop ahead when it is cancelled", (tester) async {
    await openHome(tester);
    final unlit = _lamp(tester, "B1");
    await tester.tap(_floorButton("4"));
    expect(await _waitDisplay(tester, "2"), isTrue);
    await _doubleTap(tester, _floorButton("4"));
    expect(await _waitDisplay(tester, "3"), isTrue);
    expect(_lamp(tester, "4"), isNot(unlit), reason: "nothing else to go to, so the stop stays");
    expect(await _waitDisplay(tester, "4"), isTrue);
    await _pumpFor(tester, const Duration(seconds: 15));
  });

  testWidgets("cancelling while the car waits to depart leaves it where it is", (tester) async {
    await openHome(tester);
    await tester.tap(_floorButton("4"));
    // Past the 2 s wait after the press: the car now waits inside its own departure wait
    await _pumpFor(tester, const Duration(milliseconds: 2500));
    await _doubleTap(tester, _floorButton("4"));
    await _pumpFor(tester, const Duration(seconds: 10));
    expect(_displayShows(tester, "1"), isTrue, reason: "the car never left 1F");
    expect(count("Going up"), 0);
  });

  testWidgets("a car with nothing to do takes a floor below it", (tester) async {
    await openHome(tester);
    final logs = await _tapLogged(tester, _floorButton("B1"));
    expect(logs.where((l) => l.contains("Behind the car")), isEmpty);
    expect(await _waitDisplay(tester, "B1"), isTrue);
    await _pumpFor(tester, const Duration(seconds: 15));
  });

  testWidgets("repeated cancels never leave the car stuck", (tester) async {
    await openHome(tester);
    await tester.tap(_floorButton("4"));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(_floorButton("7"));
    expect(await _waitDisplay(tester, "2"), isTrue);
    await _doubleTap(tester, _floorButton("4"));
    await _doubleTap(tester, _floorButton("7"));
    await tester.tap(_floorButton("8"));
    await tester.pump(const Duration(milliseconds: 50));
    await _doubleTap(tester, _floorButton("7"));
    expect(await _waitDisplay(tester, "8"), isTrue, reason: "the car goes on to 8F");
    await _pumpFor(tester, const Duration(seconds: 15));
    await tester.tap(_floorButton("2"));
    expect(await _waitDisplay(tester, "2"), isTrue, reason: "the car still answers after the cancels");
    await _pumpFor(tester, const Duration(seconds: 15));
  });

  testWidgets("an emergency waits 10 s before the return to 1F is announced", (tester) async {
    await openHome(tester);
    await tester.tap(_floorButton("100"));
    expect(await _waitDisplay(tester, "9"), isTrue);
    final press = await tester.startGesture(tester.getCenter(_alertButton()));
    await _pumpFor(tester, const Duration(milliseconds: 520));
    await press.up();
    var waited = Duration.zero;
    while (count("Emergency stop") == 0 && waited < const Duration(seconds: 10)) {
      await tester.pump(const Duration(milliseconds: 10));
      waited += const Duration(milliseconds: 10);
    }
    expect(count("Emergency stop"), 1);
    waited = Duration.zero;
    while (count("Returning to the first floor") == 0 && waited < const Duration(seconds: 20)) {
      await tester.pump(const Duration(milliseconds: 10));
      waited += const Duration(milliseconds: 10);
    }
    expect(waited, greaterThan(const Duration(milliseconds: 9500)));
    expect(waited, lessThan(const Duration(milliseconds: 10500)));
    await _pumpFor(tester, const Duration(seconds: 60));
  });

  testWidgets("a ride after the stop moved nearer arrives once, one floor at a time", (tester) async {
    await openHome(tester);
    await tester.tap(_floorButton("8"));
    expect(await _waitDisplay(tester, "2"), isTrue);
    await tester.tap(_floorButton("3"));
    expect(await _waitDisplay(tester, "3"), isTrue, reason: "the nearer stop is taken");
    await _pumpFor(tester, const Duration(milliseconds: 2100));
    // The next ride starts while the first ride's steps toward 8F would still be due
    await tester.tap(_floorButton("6"));
    await _pumpFor(tester, const Duration(milliseconds: 500));
    await tester.tap(_closeButton());
    final before = count("Doors opening");
    expect(await _waitDisplay(tester, "4"), isTrue);
    expect(await _waitDisplay(tester, "5"), isTrue);
    expect(await _waitDisplay(tester, "6"), isTrue);
    await _pumpFor(tester, const Duration(seconds: 6));
    expect(_displayShows(tester, "6"), isTrue, reason: "the car stays at 6F");
    expect(count("Doors opening") - before, 1, reason: "one arrival at 6F, not two");
    await _pumpFor(tester, const Duration(seconds: 15));
  });
}
