// Checks the menu with the ADVENTURE notice under the tile grid.
// The notice sits in the free strip below the tiles, and the grid moves up only when that strip is short.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:letselevator/analytics_manager.dart';
import 'package:letselevator/constant.dart';
import 'package:letselevator/extension.dart';
import 'package:letselevator/l10n/app_localizations.dart';
import 'package:letselevator/menu.dart';
import 'package:letselevator/plan_provider.dart';
import 'package:letselevator/promo/promo_banner.dart';
import 'package:letselevator/promo/promo_config.dart';
import 'package:letselevator/promo/promo_session.dart';
import 'package:letselevator/purchase_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Map<String, Uint8List> _assets = {};

Future<Uint8List> _load(String name) async => _assets[name]!;

/// One measured screen: the tiles, the notice and the links band.
class _Layout {
  _Layout({
    required this.tileWidth,
    required this.firstTop,
    required this.lastBottom,
    required this.band,
    required this.notice,
  });

  final double tileWidth;
  final double firstTop;
  final double lastBottom;
  final Rect band;
  final Rect? notice;
}

/// Pumps the real menu with the given padding and price, and measures it.
/// A [notice] of false turns the notice off in the config, which is the layout as it was before the notice.
Future<_Layout> _measure(
  WidgetTester tester, {
  required Size size,
  required double top,
  required double bottom,
  required String price,
  bool premium = false,
  bool notice = true,
  bool installed = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.view.padding = FakeViewPadding(top: top, bottom: bottom);
  tester.view.viewPadding = FakeViewPadding(top: top, bottom: bottom);
  addTearDown(tester.view.reset);

  PromoConfig.menuEnabled = notice;
  PromoSession.adventureInstalled.value = installed;
  PurchaseManager.priceSource = () async => price.isEmpty ? null : price;
  addTearDown(PurchaseManager.resetPrice);

  // Start from an empty tree so the menu state of the last measurement does not carry over.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(ProviderScope(
    overrides: [
      planProvider.overrideWith(() => PlanNotifier(PlanState(priceString: price, isPremium: premium))),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: const MenuPage(isHome: true),
    ),
  ));
  // Let the tile and link images decode before measuring them.
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await tester.pump();
  await tester.pump();

  final hasPurchase = !premium && price.isNotEmpty;
  final tiles = hasPurchase
      ? [modeShimadaButton, mode1000Button, settingsButton, aboutShimadaButton, purchaseButton]
      : [modeShimadaButton, mode1000Button, settingsButton, aboutShimadaButton];
  final rects = [for (final asset in tiles) tester.getRect(find.image(AssetImage(asset)))];
  final firstTop = rects.map((r) => r.top).reduce((a, b) => a < b ? a : b);
  final lastBottom = rects.map((r) => r.bottom).reduce((a, b) => a > b ? a : b);

  final logo = tester.element(find.byType(MenuPage)).linkLogos()[0];
  final band = tester.getRect(find.ancestor(
    of: find.image(AssetImage(logo)),
    matching: find.byType(Container),
  ).first);

  final noticeFinder = find.byKey(const ValueKey('promoMenuBanner'));
  return _Layout(
    tileWidth: rects.first.width,
    firstTop: firstTop,
    lastBottom: lastBottom,
    band: band,
    notice: noticeFinder.evaluate().isEmpty ? null : tester.getRect(noticeFinder),
  );
}

/// The gap the spec calls g: half the gap between two rows of tiles, for the screen's height.
double _gap(Size size) => (size.height < 1000 ? size.height : 1000) * 0.035 / 2;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    for (final name in ['p1', 'p1_still', 'p2', 'p2_still']) {
      _assets[name] = await File('test/fixtures/$name.webp').readAsBytes();
    }
    _assets['p3'] = _assets['p1']!;
    _assets['p3_still'] = _assets['p1_still']!;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PromoSession.platformOverride = () => true;
    PromoMenuBanner.loadAsset = _load;
    AnalyticsManager.send = (name, parameters) async {};
  });

  tearDown(() {
    PromoSession.reset();
    PromoConfig.reset();
  });

  // Each case: the screen, its padding, the tile price state, the notice height, and the rise of the grid if given.
  final cases = <({
    String name,
    Size size,
    double top,
    double bottom,
    String price,
    bool premium,
    double height,
    double? rise,
  })>[
    (name: '375x667 five tiles', size: const Size(375, 667), top: 20, bottom: 0, price: '¥500', premium: false, height: 114.7, rise: null),
    (name: '375x667 four tiles, purchased', size: const Size(375, 667), top: 20, bottom: 0, price: '¥500', premium: true, height: 114.7, rise: 57.4),
    (name: '402x874 five tiles', size: const Size(402, 874), top: 62, bottom: 34, price: '¥500', premium: false, height: 123.0, rise: null),
    (name: '402x874 four tiles, purchased', size: const Size(402, 874), top: 62, bottom: 34, price: '¥500', premium: true, height: 123.0, rise: 39.2),
    (name: '820x1180 five tiles', size: const Size(820, 1180), top: 24, bottom: 20, price: '¥500', premium: false, height: 183.5, rise: null),
  ];

  for (final c in cases) {
    testWidgets('the notice shows at ${c.name}, with the spec height and gaps', (tester) async {
      final base = await _measure(tester,
          size: c.size, top: c.top, bottom: c.bottom, price: c.price, premium: c.premium, notice: false);
      final m = await _measure(tester,
          size: c.size, top: c.top, bottom: c.bottom, price: c.price, premium: c.premium);

      expect(tester.takeException(), isNull, reason: 'the menu overflows at ${c.name}');
      expect(m.notice, isNotNull, reason: 'the notice is not drawn at ${c.name}');
      expect(m.notice!.height, closeTo(c.height, 5), reason: 'notice height at ${c.name}');
      expect(m.tileWidth, closeTo(base.tileWidth, 0.5), reason: 'a tile changed size at ${c.name}');

      final g = _gap(c.size);
      expect(m.lastBottom + g, lessThanOrEqualTo(m.notice!.top + 0.01),
          reason: 'the tiles touch the notice at ${c.name}');
      expect(m.notice!.bottom + g, lessThanOrEqualTo(m.band.top + 0.01),
          reason: 'the notice touches the links band at ${c.name}');

      if (c.rise != null) {
        expect(base.firstTop - m.firstTop, closeTo(c.rise!, 5), reason: 'grid rise at ${c.name}');
      }
    });
  }

  testWidgets('no notice at 375x667 with four tiles and no price; the grid stays where it was', (tester) async {
    final base = await _measure(tester,
        size: const Size(375, 667), top: 20, bottom: 0, price: '', notice: false);
    final m = await _measure(tester,
        size: const Size(375, 667), top: 20, bottom: 0, price: '');

    expect(tester.takeException(), isNull);
    expect(m.notice, isNull);
    expect(m.firstTop, closeTo(base.firstTop, 0.5));
    expect(m.tileWidth, closeTo(base.tileWidth, 0.5));
  });

  testWidgets('the notice goes when ADVENTURE is installed, and when the config turns it off', (tester) async {
    final installed = await _measure(tester,
        size: const Size(375, 667), top: 20, bottom: 0, price: '¥500', installed: true);
    expect(installed.notice, isNull);

    final off = await _measure(tester,
        size: const Size(375, 667), top: 20, bottom: 0, price: '¥500', notice: false);
    expect(off.notice, isNull);
  });

  testWidgets('the notice goes at once when ADVENTURE is found while the menu is open', (tester) async {
    final m = await _measure(tester,
        size: const Size(375, 667), top: 20, bottom: 0, price: '¥500');
    expect(m.notice, isNotNull);

    PromoSession.adventureInstalled.value = true;
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('promoMenuBanner')), findsNothing);
  });

  testWidgets('no notice on a platform where the promo is off', (tester) async {
    PromoSession.platformOverride = () => false;
    final m = await _measure(tester,
        size: const Size(375, 667), top: 20, bottom: 0, price: '¥500');
    expect(m.notice, isNull);
  });
}
