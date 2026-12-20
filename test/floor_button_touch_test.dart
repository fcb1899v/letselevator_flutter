// A floor button selects on touch, without waiting out the double-tap window, and a double tap still cancels.

import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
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

/// The lamp image of a floor button, which changes when the floor is selected
String _lampOf(WidgetTester tester, String label) {
  final images = find.descendant(of: _floorButton(label), matching: find.byType(Image));
  return tester.widgetList<Image>(images).map((w) => (w.image as AssetImage).assetName).join(",");
}

/// Runs [body] and returns what it printed
Future<List<String>> _printsOf(Future<void> Function() body) async {
  final lines = <String>[];
  await runZoned(body, zoneSpecification: ZoneSpecification(print: (_, _, _, line) => lines.add(line)));
  return lines;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_tts, (call) async =>
      call.method == "getVoices" ? <Object>[] : 1);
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

  /// Lets the ride and the doors run out, so no timer is left when the test ends
  Future<void> finish(WidgetTester tester) async {
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Future<void> pumpHome(WidgetTester tester) async {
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
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets("a touch selects the floor at once, before the double-tap window ends", (tester) async {
    await pumpHome(tester);
    final lines = await _printsOf(() async {
      final touch = await tester.startGesture(tester.getCenter(_floorButton("6")));
      await tester.pump(const Duration(milliseconds: 10));
      await touch.up();
    });
    expect(lines, contains("nextFloor: 6"), reason: "selected 10 ms after the touch, well inside the 300 ms double-tap window");
    await finish(tester);
  });

  testWidgets("a double tap cancels a selected floor that is not the next stop", (tester) async {
    await pumpHome(tester);
    final unlit = _lampOf(tester, "7");
    await tester.tap(_floorButton("7"));
    await tester.pump(const Duration(milliseconds: 500));
    final lit = _lampOf(tester, "7");
    expect(lit, isNot(unlit), reason: "7 is lit once selected");
    await tester.tap(_floorButton("6"));
    await tester.pump(const Duration(milliseconds: 500));
    final lines = await _printsOf(() async {
      await tester.tap(_floorButton("7"));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(_floorButton("7"));
      await tester.pump(const Duration(milliseconds: 500));
    });
    // Each touch selects first (no change, 7 is already selected), then the double tap cancels 7 and 6 stays next
    expect(lines.where((l) => l == "nextFloor: 6").length, 1, reason: "floorCanceled logged once for the double tap");
    // The lamps are redrawn when the car moves on, so let it pass a floor
    await tester.pump(const Duration(seconds: 10));
    expect(_lampOf(tester, "7"), unlit, reason: "7 is unlit again after the double tap");
    expect(_lampOf(tester, "6"), isNot(unlit), reason: "6 stays selected");
    await finish(tester);
  });

  testWidgets("a screen reader can still activate a floor button", (tester) async {
    final handle = tester.ensureSemantics();
    await pumpHome(tester);
    final node = tester.getSemantics(find.descendant(of: _floorButton("6"), matching: find.byType(Image)).first);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue, reason: "the tap action a screen reader's double tap uses");
    final lines = await _printsOf(() async {
      tester.semantics.tap(find.semantics.byLabel("6"));
      await tester.pump(const Duration(milliseconds: 10));
    });
    expect(lines, contains("nextFloor: 6"));
    handle.dispose();
    await finish(tester);
  });
}
