// Checks that the menu builds the ADVENTURE notice only after the launch checks are done.
// A user who already has ADVENTURE must never see the notice open, and no shown event is sent for it.

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:letselevator/analytics_manager.dart';
import 'package:letselevator/l10n/app_localizations.dart';
import 'package:letselevator/menu.dart';
import 'package:letselevator/plan_provider.dart';
import 'package:letselevator/promo/promo_banner.dart';
import 'package:letselevator/promo/promo_config.dart';
import 'package:letselevator/promo/promo_session.dart';
import 'package:letselevator/promo/promo_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Map<String, Uint8List> _assets = {};
final List<String> _events = [];

Future<Uint8List> _load(String name) async => _assets[name]!;

final _banner = find.byKey(const ValueKey('promoMenuBanner'));

/// Lets the preference reads and the pending calls finish, which need real time.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump();
  }
}

/// Starts the launch checks in real time and returns a wait for them to end.
Future<Future<void> Function()> _startChecks(WidgetTester tester, {required bool premium}) async {
  late Future<void> start;
  await tester.runAsync(() async {
    start = PromoSession.start(isPremium: () => premium);
  });
  return () async {
    await tester.runAsync(() => start);
  };
}

Future<void> _openMenu(WidgetTester tester, {required bool premium}) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1.0;
  tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
  tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 48);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      planProvider.overrideWith(() => PlanNotifier(PlanState(priceString: '¥500', isPremium: premium))),
    ],
    child: MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ja'),
      home: const MenuPage(isHome: true),
    ),
  ));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final originalNative = PromoStore.invokeNative;
  final originalPlatform = PromoStore.platformSource;
  final originalSend = AnalyticsManager.send;
  late Completer<bool> installedAnswer;

  setUpAll(() async {
    for (final name in ['p1', 'p1_still', 'p2', 'p2_still']) {
      _assets[name] = await File('test/fixtures/$name.webp').readAsBytes();
    }
    _assets['p3'] = _assets['p1']!;
    _assets['p3_still'] = _assets['p1_still']!;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _events.clear();
    installedAnswer = Completer<bool>();
    AnalyticsManager.send = (name, parameters) async => _events.add(name);
    PromoStore.platformSource = () => 'android';
    // The installed check answers only when the test says so
    PromoStore.invokeNative = (method, args) => installedAnswer.future;
    PromoSession.reset();
    PromoSession.platformSource = () => 'android';
    PromoMenuBanner.loadAsset = _load;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('vibration'), (_) async => null);
  });

  tearDown(() {
    PromoSession.reset();
    PromoConfig.reset();
    AnalyticsManager.send = originalSend;
    PromoStore.invokeNative = originalNative;
    PromoStore.platformSource = originalPlatform;
  });

  testWidgets('the installed check answers late with installed: the notice is never built and nothing is sent', (tester) async {
    final start = await _startChecks(tester, premium: true);
    await _openMenu(tester, premium: true);
    await _settle(tester);
    expect(_banner, findsNothing, reason: 'the notice is built while the installed check is pending');
    expect(_events, isNot(contains('cross_promo_shown')));

    installedAnswer.complete(true);
    await start();
    await _settle(tester);

    expect(PromoSession.installedChecked.value, isTrue);
    expect(PromoSession.adventureInstalled.value, isTrue);
    expect(_banner, findsNothing, reason: 'the notice is built for a user who has ADVENTURE');
    expect(_events, isNot(contains('cross_promo_shown')));
    expect(_events, isNot(contains('cross_promo_view_ended')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the installed check answers late with not installed: the notice is built once, then', (tester) async {
    final start = await _startChecks(tester, premium: false);
    await _openMenu(tester, premium: false);
    await _settle(tester);
    expect(_banner, findsNothing, reason: 'the notice is built while the installed check is pending');
    expect(_events, isNot(contains('cross_promo_shown')));

    installedAnswer.complete(false);
    await start();
    await _settle(tester);

    expect(_banner, findsOneWidget);
    expect(_events.where((e) => e == 'cross_promo_shown'), hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a check that never started keeps the notice away', (tester) async {
    await _openMenu(tester, premium: false);
    await _settle(tester);
    expect(PromoSession.installedChecked.value, isFalse);
    expect(_banner, findsNothing);
    expect(_events, isNot(contains('cross_promo_shown')));
  });
}
