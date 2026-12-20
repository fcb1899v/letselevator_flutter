// Checks the menu notice: its layout in six languages, its events, its taps and its reading for screen readers.
// The video comes from the test fixtures, the store and the analytics are replaced by fakes.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letselevator/analytics_manager.dart';
import 'package:letselevator/l10n/app_localizations.dart';
import 'package:letselevator/promo/promo_banner.dart';
import 'package:letselevator/promo/promo_card_text.dart';
import 'package:letselevator/promo/promo_layout.dart';
import 'package:letselevator/promo/promo_store.dart';
import 'package:letselevator/promo/promo_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Map<String, Uint8List> _assets = {};
final List<Map<String, Object?>> _events = [];
final List<String> _nativeCalls = [];
final List<Uri> _launched = [];
bool _nativeOk = true;
bool _urlOk = true;

/// The heading, the store name and the button text of each language, from the arb files.
const Map<String, List<String>> _texts = {
  'ja': ['おすすめ', 'レッツ・エレベーター・アドベンチャー', '詳しく見る'],
  'en': ['Recommended', 'LETS ELEVATOR ADVENTURE', 'Learn more'],
  'fr': ['Recommandé', 'LETS ELEVATOR ADVENTURE', 'Découvrir'],
  'ko': ['추천 앱', '렛츠 엘리베이터 어드벤처', '더 알아보기'],
  'zh': ['你可能还喜欢', '操作乐趣电梯冒险', '了解更多'],
  'es': ['Recomendado', 'LETS ELEVATOR ADVENTURE', 'Ver más'],
};

/// The full body and the short body of each language, from the arb files.
const Map<String, List<String>> _bodies = {
  'ja': [
    '好きなだけ、呼んで、乗って、ボタンを押して、高層ビルを冒険できる超リアルな3Dエレベーターシミュレーター',
    '超リアルな3Dエレベーターシミュレーター',
  ],
  'en': [
    'Call it, ride it and press the buttons as much as you like on a skyscraper adventure. A realistic 3D elevator simulator.',
    'A realistic 3D elevator simulator',
  ],
  'fr': [
    "Appelez l'ascenseur, montez, appuyez sur les boutons à volonté et partez à l'aventure dans un gratte-ciel. Simulateur 3D ultra-réaliste.",
    "Simulateur d'ascenseur 3D ultra-réaliste",
  ],
  'ko': [
    '마음껏 호출하고, 타고, 버튼을 눌러 고층 빌딩에서 모험하는 정말 리얼한 3D 엘리베이터 시뮬레이터',
    '정말 리얼한 3D 엘리베이터 시뮬레이터',
  ],
  'zh': [
    '尽情呼叫、乘坐、按下按钮，在摩天大楼里冒险的超逼真3D电梯模拟器',
    '超逼真3D电梯模拟器',
  ],
  'es': [
    'Llama al ascensor, súbete y toca los botones cuanto quieras en una aventura por un rascacielos. Simulador 3D ultrarrealista.',
    'Simulador de ascensor 3D ultrarrealista',
  ],
};

/// The text read aloud for each language: heading, name and button (no body in this layout).
const Map<String, String> _labels = {
  'ja': 'おすすめ、レッツ・エレベーター・アドベンチャー、詳しく見る',
  'en': 'Recommended, LETS ELEVATOR ADVENTURE, Learn more',
  'zh': '你可能还喜欢，操作乐趣电梯冒险，了解更多',
};

/// The font family each language's text uses, as `context.font()` picks it.
String _familyFor(String locale) => switch (locale) {
  'ja' => 'notoJP',
  'zh' => 'notoSC',
  'ko' => 'bmDohyeon',
  _ => 'roboto',
};

/// Loads the app's own fonts, so the line counts match the device.
Future<void> _loadFonts() async {
  const files = {
    'roboto': 'assets/fonts/Roboto-Bold.ttf',
    'notoJP': 'assets/fonts/NotoSansJP-Bold.ttf',
    'notoSC': 'assets/fonts/NotoSansSC-Bold.ttf',
    'bmDohyeon': 'assets/fonts/bm-dohyeon.regular.ttf',
  };
  for (final entry in files.entries) {
    final loader = FontLoader(entry.key)
      ..addFont(rootBundle.load(entry.value));
    await loader.load();
  }
}

Future<Uint8List> _load(String name) async => _assets[name]!;

Widget _app(Widget child, {String locale = 'ja'}) {
  return MaterialApp(
    locale: Locale(locale),
    localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: Center(child: child)),
  );
}

/// The card for [layout] and [plan]; the video comes from the fixtures.
PromoMenuBanner _bannerWith(
  PromoLayout layout,
  PromoCardPlan plan, {
  bool isPremium = false,
  bool stillOnly = false,
  String firstPattern = 'p1',
  VoidCallback? onDismiss,
}) {
  return PromoMenuBanner(
    layout: layout,
    plan: plan,
    isPremium: isPremium,
    patterns: const ['p1', 'p2', 'p3'],
    firstPattern: firstPattern,
    stillOnly: stillOnly,
    onDismiss: onDismiss ?? () {},
  );
}

/// A card on a 375x667 screen with the heading of [locale] and no body.
PromoMenuBanner _banner({
  String locale = 'ja',
  bool isPremium = false,
  bool stillOnly = false,
  String firstPattern = 'p1',
}) {
  const layout = PromoLayout(
    screenWidth: 375,
    screenHeight: 667,
    topInset: 20,
    bottomRowHeight: 58,
  );
  final plan = PromoCardPlan(
    showCard: true,
    gap: 10,
    heading: _texts[locale]![0],
    headingLines: 1,
  );
  return _bannerWith(
    layout,
    plan,
    isPremium: isPremium,
    stillOnly: stillOnly,
    firstPattern: firstPattern,
  );
}

/// Lets the preferences and the image decoding finish, which need real time.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

void _useSize(WidgetTester tester, double width, double height) {
  tester.view.physicalSize = Size(width * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

List<Map<String, Object?>> _named(String name) =>
    _events.where((event) => event['name'] == name).toList();

void main() {
  setUpAll(() async {
    await _loadFonts();
    for (final name in ['p1', 'p1_still', 'p2', 'p2_still']) {
      _assets[name] = await File('test/fixtures/$name.webp').readAsBytes();
    }
    // The fixtures have two patterns; the third one reuses the first.
    _assets['p3'] = _assets['p1']!;
    _assets['p3_still'] = _assets['p1_still']!;
    for (final entry in {
      'roboto': 'assets/fonts/Roboto-Bold.ttf',
      'notoJP': 'assets/fonts/NotoSansJP-Bold.ttf',
      'notoSC': 'assets/fonts/NotoSansSC-Bold.ttf',
      'bmDohyeon': 'assets/fonts/bm-dohyeon.regular.ttf',
    }.entries) {
      await (FontLoader(
        entry.key,
      )..addFont(rootBundle.load(entry.value))).load();
    }
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _events.clear();
    _nativeCalls.clear();
    _launched.clear();
    _nativeOk = true;
    _urlOk = true;
    AnalyticsManager.send = (name, parameters) async =>
        _events.add({'name': name, 'params': parameters});
    PromoStore.invokeNative = (method, args) async {
      _nativeCalls.add(method);
      return _nativeOk;
    };
    PromoStore.urlLauncher = (uri) async {
      _launched.add(uri);
      return _urlOk;
    };
    PromoStore.platformSource = () => 'android';
    PromoStore.storeClosedListener = null;
    PromoMenuBanner.loadAsset = _load;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('vibration'),
          (_) async => null,
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('vibration'), null);
  });

  group('layout', () {
    // The card on a real screen: the plan from planPromoCard with the app's own fonts, once per language.
    final screens = <(double, double)>[(402, 874), (375, 667)];
    for (final screen in screens) {
      for (final locale in _texts.keys) {
        testWidgets(
          '${locale.toUpperCase()} card fits at ${screen.$1.toInt()}x${screen.$2.toInt()}',
          (tester) async {
            _useSize(tester, screen.$1, screen.$2);
            final layout = PromoLayout(
              screenWidth: screen.$1,
              screenHeight: screen.$2,
              topInset: 20,
              bottomRowHeight: 58,
            );
            final plan = planPromoCard(
              layout: layout,
              lang: locale,
              fontFamily: _familyFor(locale),
              heading: _texts[locale]![0],
              body: _bodies[locale]![0],
              bodyShort: _bodies[locale]![1],
            );
            expect(plan.showCard, isTrue, reason: 'the card must show');
            expect(plan.gap, greaterThanOrEqualTo(0.04 * layout.u), reason: 'G must be at least 0.04u');

            await tester.pumpWidget(_app(_bannerWith(layout, plan), locale: locale));
            await tester.pump();
            expect(tester.takeException(), isNull);

            final button = tester.renderObject<RenderParagraph>(
              find.text(_texts[locale]![2]),
            );
            expect(button.didExceedMaxLines, isFalse, reason: 'button text must stay on one line');
          },
        );
      }
    }

    testWidgets('the logo box is the column width up to 0.35u at the title image ratio', (tester) async {
      _useSize(tester, 402, 874);
      const layout = PromoLayout(
        screenWidth: 402,
        screenHeight: 874,
        topInset: 20,
        bottomRowHeight: 58,
      );
      final plan = planPromoCard(
        layout: layout,
        lang: 'ja',
        fontFamily: _familyFor('ja'),
        heading: _texts['ja']![0],
        body: _bodies['ja']![0],
        bodyShort: _bodies['ja']![1],
      );
      await tester.pumpWidget(_app(_bannerWith(layout, plan)));
      await tester.pump();

      final logo = find.byWidgetPredicate((w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName.endsWith('adventure_logo.png'));
      expect(logo, findsOneWidget);
      // The SizedBox that directly holds the logo Image.
      final box = tester.element(logo).findAncestorWidgetOfExactType<SizedBox>()!;
      final width = math.min(layout.columnWidth, 0.35 * layout.u);
      expect(box.width!, closeTo(width, 0.01));
      expect(box.height!, closeTo(width / (9577 / 2244), 0.01));
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('shows once per opening and counts the opening', (tester) async {
    _useSize(tester, 402, 874);
    await tester.pumpWidget(_app(_banner()));
    await _settle(tester);

    final shown = _named('cross_promo_shown');
    expect(shown, hasLength(1));
    expect(shown.single['params'], {
      'target': 'adventure',
      'placement': 'menu',
      'is_premium': 0,
      'lang': 'ja',
      'launch_count': '1',
      'ride_count': '0',
      'days_since_first_launch': '0',
      'shown_count': '1',
      'first_pattern': 'p1',
      'video_mode': 'video',
      'body_form': 'none',
    });
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('still only is reported as video_mode still', (tester) async {
    _useSize(tester, 402, 874);
    await tester.pumpWidget(_app(_banner(stillOnly: true)));
    await _settle(tester);

    expect(
      _named('cross_promo_shown').single['params'] as Map,
      containsPair('video_mode', 'still'),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tap opens the store once and reports the tap', (tester) async {
    _useSize(tester, 402, 874);
    await tester.pumpWidget(_app(_banner()));
    await _settle(tester);

    await tester.tap(find.text(_texts['ja']![2]));
    await _settle(tester);

    expect(_nativeCalls, ['openPlay']);
    expect(_launched, isEmpty);
    final tapped = _named('cross_promo_tapped');
    expect(tapped, hasLength(1));
    final params = tapped.single['params'] as Map;
    expect(params['opened'], 1);
    expect(params['open_method'], 'market');
    expect(params['target_area'], 'button');
    expect(params['video_pattern'], 'p1');
    expect(params['patterns_seen'], '1');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a second tap while the store is opening does nothing', (
    tester,
  ) async {
    _useSize(tester, 402, 874);
    final release = Completer<bool>();
    PromoStore.invokeNative = (method, args) {
      _nativeCalls.add(method);
      return release.future;
    };
    await tester.pumpWidget(_app(_banner()));
    await _settle(tester);

    await tester.tap(find.text(_texts['ja']![2]));
    await tester.tap(find.text(_texts['ja']![2]));
    release.complete(true);
    await _settle(tester);

    expect(_nativeCalls, hasLength(1));
    expect(_named('cross_promo_tapped'), hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tap after the store was opened opens it again', (
    tester,
  ) async {
    _useSize(tester, 402, 874);
    await tester.pumpWidget(_app(_banner()));
    await _settle(tester);

    await tester.tap(find.text(_texts['ja']![2]));
    await _settle(tester);
    await tester.tap(find.text(_texts['ja']![2]));
    await _settle(tester);

    expect(_nativeCalls, ['openPlay', 'openPlay']);
    expect(_named('cross_promo_tapped'), hasLength(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('when both ways fail, nothing opens and a message shows', (
    tester,
  ) async {
    _useSize(tester, 402, 874);
    _nativeOk = false;
    _urlOk = false;
    await tester.pumpWidget(_app(_banner()));
    await _settle(tester);

    await tester.tap(find.text(_texts['ja']![2]));
    await _settle(tester);
    await tester.pump();

    expect(find.byType(SnackBar), findsOneWidget);
    final params = _named('cross_promo_tapped').single['params'] as Map;
    expect(params['opened'], 0);
    expect(params['open_method'], 'none');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('leaving the menu reports the view with the tap state', (
    tester,
  ) async {
    _useSize(tester, 402, 874);
    await tester.pumpWidget(_app(_banner()));
    await _settle(tester);
    await tester.pumpWidget(const SizedBox());
    await _settle(tester);

    final ended = _named('cross_promo_view_ended');
    expect(ended, hasLength(1));
    expect(ended.single['params'] as Map, containsPair('tapped', 0));
  });

  testWidgets('leaving the menu after a tap reports tapped 1', (tester) async {
    _useSize(tester, 402, 874);
    await tester.pumpWidget(_app(_banner()));
    await _settle(tester);
    await tester.tap(find.text(_texts['ja']![2]));
    await _settle(tester);
    await tester.pumpWidget(const SizedBox());
    await _settle(tester);

    final ended = _named('cross_promo_view_ended');
    expect(ended, hasLength(1));
    expect(ended.single['params'] as Map, containsPair('tapped', 1));
  });

  for (final tap in [
    ('the video', (WidgetTester t) => find.byType(PromoVideo), 'video'),
    ('the heading', (WidgetTester t) => find.text(_texts['ja']![0]), 'text'),
    ('the logo', (WidgetTester t) => find.byWidgetPredicate((w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName.endsWith('adventure_logo.png')), 'text'),
  ]) {
    testWidgets('a tap on ${tap.$1} reports target_area ${tap.$3}', (
      tester,
    ) async {
      _useSize(tester, 402, 874);
      await tester.pumpWidget(_app(_banner()));
      await _settle(tester);

      await tester.tap(tap.$2(tester));
      await _settle(tester);

      final params = _named('cross_promo_tapped').single['params'] as Map;
      expect(params['target_area'], tap.$3);
      await tester.pumpWidget(const SizedBox());
    });
  }

  group('close button', () {
    const layout = PromoLayout(
      screenWidth: 375,
      screenHeight: 667,
      topInset: 20,
      bottomRowHeight: 58,
    );
    final plan = PromoCardPlan(
      showCard: true,
      gap: 10,
      heading: _texts['ja']![0],
      headingLines: 1,
    );

    testWidgets('a tap on the round mark closes the notice once', (tester) async {
      _useSize(tester, 375, 667);
      var dismissed = 0;
      await tester.pumpWidget(_app(_bannerWith(layout, plan, onDismiss: () => dismissed++)));
      await tester.pump();
      final card = tester.getRect(find.byKey(const ValueKey('promoCard')));
      final u = layout.u;
      final inset = layout.cardInset;
      await tester.tapAt(Offset(
        card.left + layout.cardWidth - inset - 0.03 * u,
        card.top + inset + 0.03 * u,
      ));
      await tester.pump();
      expect(dismissed, 1);
    });

    testWidgets('a tap above the card, inside the close area, closes the notice', (tester) async {
      _useSize(tester, 375, 667);
      var dismissed = 0;
      await tester.pumpWidget(_app(_bannerWith(layout, plan, onDismiss: () => dismissed++)));
      await tester.pump();
      final card = tester.getRect(find.byKey(const ValueKey('promoCard')));
      final close = tester.getRect(find.byKey(const ValueKey('promoClose')));
      expect(close.top, lessThan(card.top - 1), reason: 'the close area must reach above the card');
      await tester.tapAt(Offset(close.center.dx, (close.top + card.top) / 2));
      await tester.pump();
      expect(dismissed, 1, reason: 'the part of the close area above the card must take the tap');
    });

    testWidgets('a tap beside the card, inside the close area, closes the notice', (tester) async {
      _useSize(tester, 375, 667);
      var dismissed = 0;
      await tester.pumpWidget(_app(_bannerWith(layout, plan, onDismiss: () => dismissed++)));
      await tester.pump();
      final card = tester.getRect(find.byKey(const ValueKey('promoCard')));
      final close = tester.getRect(find.byKey(const ValueKey('promoClose')));
      expect(close.right, greaterThan(card.right + 1), reason: 'the close area must reach past the card edge');
      await tester.tapAt(Offset(close.right - 1, card.top + layout.cardInset + 0.03 * layout.u));
      await tester.pump();
      expect(dismissed, 1, reason: 'the part of the close area beside the card must take the tap');
    });

    testWidgets('a tap on the card just under the close area opens the store', (tester) async {
      _useSize(tester, 375, 667);
      var dismissed = 0;
      await tester.pumpWidget(_app(_bannerWith(layout, plan, onDismiss: () => dismissed++)));
      await _settle(tester);
      final close = tester.getRect(find.byKey(const ValueKey('promoClose')));
      await tester.tapAt(Offset(close.center.dx, close.bottom + 2));
      await _settle(tester);
      expect(dismissed, 0);
      expect(_named('cross_promo_tapped'), hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });
  });

  for (final locale in ['ja', 'en', 'zh']) {
    testWidgets('screen readers read one button in $locale', (tester) async {
      _useSize(tester, 402, 874);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_app(_banner(locale: locale), locale: locale));
      await _settle(tester);

      final node = tester.getSemantics(find.bySemanticsLabel(_labels[locale]!));
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.label, _labels[locale]);
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
    });
  }
}
