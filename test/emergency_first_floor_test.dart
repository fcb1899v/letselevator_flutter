// A long press on the alert button that lands while the car passes 1F must still end the emergency.
// The ride goes B12 to 7F; the press starts at B1, so it is judged while the display shows 1.
// The next ride then starts at 1F, so a long press just after leaving 1F is too close to its start for an emergency.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:letselevator/audio_manager.dart';
import 'package:letselevator/homepage.dart';
import 'package:letselevator/l10n/app_localizations.dart';
import 'package:letselevator/plan_provider.dart';
import 'package:letselevator/purchase_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tts = MethodChannel("flutter_tts");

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
Finder _alertButton() => find.byWidgetPredicate((w) => w is GestureDetector && w.onLongPress != null && w.onDoubleTap == null).at(2);

Future<void> _pumpFor(WidgetTester tester, Duration total) async {
  for (var t = Duration.zero; t < total; t += const Duration(milliseconds: 10)) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Steps in 10 ms until the display shows [label]; false after [limit]
Future<bool> _waitDisplay(WidgetTester tester, String label, {Duration limit = const Duration(seconds: 90)}) async {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<String> spoken;

  setUp(() {
    spoken = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_tts, (call) async {
      if (call.method == "speak") spoken.add("${call.arguments}");
      return call.method == "getVoices" ? <Object>[] : 1;
    });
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
    AudioManager.createPlayer = AudioPlayer.new;
  });

  testWidgets("an emergency judged at 1F ends: the car answers the next floor button", (tester) async {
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

    // Down to B12 first, so that the next ride passes 1F with both ends more than 5 floors away
    await tester.tap(_floorButton("B12"));
    expect(await _waitDisplay(tester, "B12"), isTrue, reason: "the car reaches B12");
    await _pumpFor(tester, const Duration(milliseconds: 2100));
    await tester.tap(_floorButton("7"));
    expect(await _waitDisplay(tester, "B1"), isTrue, reason: "the car rises to B1");

    // Pressed at B1: the long press fires 500 ms later and is judged 300 ms after that, while 1F shows
    final press = await tester.startGesture(tester.getCenter(_alertButton()));
    await _pumpFor(tester, const Duration(milliseconds: 520));
    await press.up();
    await _pumpFor(tester, const Duration(seconds: 3));
    expect(spoken.any((s) => s.contains("Emergency stop")), isTrue, reason: "the press became an emergency");
    expect(_displayShows(tester, "1"), isTrue, reason: "the emergency was judged at 1F");

    // Inspection, the call to the first floor and the doors open and close again
    await _pumpFor(tester, const Duration(seconds: 40));
    expect(spoken.any((s) => s.contains("Returning to the first floor")), isTrue);

    // The ride now starts at 1F, so a long press just after leaving it is too close to the start for an emergency
    final stops = spoken.where((s) => s.contains("Emergency stop")).length;
    await tester.tap(_floorButton("B12"));
    expect(await _waitDisplay(tester, "B1", limit: const Duration(seconds: 60)), isTrue, reason: "the car leaves 1F downward");
    final early = await tester.startGesture(tester.getCenter(_alertButton()));
    await _pumpFor(tester, const Duration(milliseconds: 520));
    await early.up();
    await _pumpFor(tester, const Duration(seconds: 3));
    expect(spoken.where((s) => s.contains("Emergency stop")).length, stops, reason: "the car is still near 1F, where this ride began");
    expect(await _waitDisplay(tester, "B12", limit: const Duration(seconds: 90)), isTrue, reason: "the car carries on to B12");
    await _pumpFor(tester, const Duration(seconds: 15));

    // A further ride from B12 runs as usual
    await tester.tap(_floorButton("6"));
    expect(await _waitDisplay(tester, "6", limit: const Duration(seconds: 60)), isTrue, reason: "the car rides on from B12");
    await _pumpFor(tester, const Duration(seconds: 30));
  });
}
