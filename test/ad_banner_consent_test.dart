// The banner starts the Mobile Ads SDK only after canRequestAds allows ads, and right before it loads.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letselevator/admob_banner.dart';
import 'package:letselevator/plan_provider.dart';
import 'package:letselevator/splash_hold.dart';

const _ump = 'plugins.flutter.io/google_mobile_ads/ump';
const _ads = 'plugins.flutter.io/google_mobile_ads';

/// A success envelope holding an empty InitializationStatus in the plugin's own codec.
/// The plugin unwraps the reply with `!`, so a null reply would make every start fail.
ByteData initializationStatusReply() {
  final buffer = WriteBuffer()
    ..putUint8(0) // success envelope
    ..putUint8(137) // InitializationStatus
    ..putUint8(13) // map
    ..putUint8(0); // with no adapters
  return buffer.done();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<String> calls;
  late bool canRequestAds;
  var premium = false;

  String methodOf(ByteData? message) => const StandardMessageCodec().readValue(ReadBuffer(message!)) as String;

  setUp(() {
    calls = [];
    canRequestAds = true;
    premium = false;
    splashHold.visible.value = false;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMessageHandler(_ump, (message) async {
      final method = methodOf(message);
      calls.add(method);
      return const StandardMethodCodec().encodeSuccessEnvelope(method == 'ConsentInformation#canRequestAds' ? canRequestAds : null);
    });
    messenger.setMockMessageHandler(_ads, (message) async {
      final method = methodOf(message);
      calls.add(method);
      return method == 'MobileAds#initialize' ? initializationStatusReply() : const StandardMethodCodec().encodeSuccessEnvelope(null);
    });
  });

  tearDown(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMessageHandler(_ump, null);
    messenger.setMockMessageHandler(_ads, null);
  });

  Future<void> pumpBanner(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [planProvider.overrideWith(() => PlanNotifier(PlanState(isPremium: premium)))],
      child: const MaterialApp(home: Scaffold(body: AdBannerWidget(placement: 'test'))),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  // The SDK start is one-shot for the whole file, so the denied case is declared first, before any start succeeds.
  testWidgets('without consent the SDK never starts and no banner is requested', (tester) async {
    canRequestAds = false;
    await pumpBanner(tester);
    expect(calls, contains('ConsentInformation#canRequestAds'));
    expect(calls, isNot(contains('MobileAds#initialize')));
    expect(calls, isNot(contains('loadBannerAd')));
  });

  // Premium is declared before the consented case, so no SDK start has succeeded yet when it runs.
  testWidgets('premium sends no consent check, no SDK start and no banner request', (tester) async {
    premium = true;
    await pumpBanner(tester);
    expect(calls, isEmpty);
  });

  testWidgets('with consent the SDK starts after the consent check and before the banner loads', (tester) async {
    await pumpBanner(tester);
    expect(calls, containsAllInOrder(['ConsentInformation#canRequestAds', 'MobileAds#initialize', 'loadBannerAd']));
  });
}
