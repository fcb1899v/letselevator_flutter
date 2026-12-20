// The rewarded preload starts the Mobile Ads SDK only after canRequestAds allows ads, and right before it loads.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letselevator/admob_rewarded.dart';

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

/// Mounts the rewarded hook the way the settings screen does; its effect preloads an ad.
class _RewardedHost extends HookWidget {
  const _RewardedHost({required this.isPremium, this.onHandle});

  final bool Function() isPremium;
  final void Function(RewardedAdHandle handle)? onHandle;

  @override
  Widget build(BuildContext context) {
    final handle = useRewardedAd(isPremium: isPremium);
    onHandle?.call(handle);
    return const SizedBox();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<String> calls;
  late bool canRequestAds;
  var premium = false;
  RewardedAdHandle? handle;

  String methodOf(ByteData? message) => const StandardMessageCodec().readValue(ReadBuffer(message!)) as String;

  setUp(() {
    calls = [];
    canRequestAds = true;
    premium = false;
    handle = null;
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

  Future<void> pumpRewarded(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: _RewardedHost(isPremium: () => premium, onHandle: (h) => handle = h),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  // The SDK start is one-shot for the whole file, so the denied case is declared first, before any start succeeds.
  testWidgets('without consent the SDK never starts and no rewarded ad is requested', (tester) async {
    canRequestAds = false;
    await pumpRewarded(tester);
    expect(calls, contains('ConsentInformation#canRequestAds'));
    expect(calls, isNot(contains('MobileAds#initialize')));
    expect(calls, isNot(contains('loadRewardedAd')));
  });

  // Premium is declared before the consented case, so no SDK start has succeeded yet when it runs.
  testWidgets('premium sends no request at all, even with consent', (tester) async {
    premium = true;
    canRequestAds = true;
    await pumpRewarded(tester);
    expect(calls, isEmpty);
  });

  testWidgets('premium prepare does not run the consent update or any request', (tester) async {
    premium = true;
    await pumpRewarded(tester);
    final ad = await handle!.prepare();
    expect(ad, isNull);
    expect(calls, isNot(contains('ConsentInformation#requestConsentInfoUpdate')));
    expect(calls, isEmpty);
  });

  testWidgets('with consent the SDK starts after the consent check and before the rewarded ad loads', (tester) async {
    await pumpRewarded(tester);
    expect(calls, containsAllInOrder(['ConsentInformation#canRequestAds', 'MobileAds#initialize', 'loadRewardedAd']));
  });
}
