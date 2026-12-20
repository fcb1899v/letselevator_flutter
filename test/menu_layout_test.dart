// Draws the real menu at small screen sizes and fails on any overflow.
// The purchase tile sits in a three-tile row, which keeps the grid two rows tall; this keeps it fitting.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:letselevator/l10n/app_localizations.dart';
import 'package:letselevator/constant.dart';
import 'package:letselevator/extension.dart';
import 'package:letselevator/menu.dart';
import 'package:letselevator/plan_provider.dart';
import 'package:letselevator/purchase_manager.dart';

const _sizes = [Size(320, 568), Size(360, 640), Size(375, 667), Size(768, 1024)];
const _tallSizes = [Size(375, 667), Size(402, 874)];

/// Pumps the real menu at [size]; an empty [price] means no store price, so the purchase tile is left out.
Future<void> _pumpMenu(WidgetTester tester, Size size, {required String price}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  PurchaseManager.priceSource = () async => price.isEmpty ? null : price;
  addTearDown(PurchaseManager.resetPrice);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      planProvider.overrideWith(() => PlanNotifier(PlanState(priceString: price))),
    ],
    child: MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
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
}

/// The drawn rectangle of the tile showing [asset].
Rect _tileRect(WidgetTester tester, String asset) =>
    tester.getRect(find.image(AssetImage(asset)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final size in _sizes) {
    testWidgets("the menu fits at ${size.width.toInt()}x${size.height.toInt()}",
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // The tile is drawn only with a store price, so give it one.
      // The store lookup agrees, so the menu's own fetch cannot take the tile away during runAsync below.
      PurchaseManager.priceSource = () async => "¥500";
      addTearDown(PurchaseManager.resetPrice);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          planProvider.overrideWith(() => PlanNotifier(const PlanState(priceString: "¥500"))),
        ],
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const MenuPage(isHome: true),
        ),
      ));
      // Let the tile and link images decode.
      // Before that the link logos are zero high and the grid looks roomier than it is.
      await tester.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          final image = (e.widget as Image).image;
          await precacheImage(image, e);
        }
      });
      await tester.pump();

      expect(tester.takeException(), isNull,
        reason: "the menu overflows at $size");
      expect(find.image(const AssetImage(purchaseButton)), findsOneWidget,
        reason: "the purchase tile, the tallest layout, is not drawn");
    });
  }

  for (final size in _tallSizes) {
    testWidgets("with a price, the five tiles keep 0.255u size in rows of three at ${size.width.toInt()}x${size.height.toInt()}",
        (tester) async {
      await _pumpMenu(tester, size, price: "¥500");

      final side = (size.width < size.height / 2 ? size.width : size.height / 2) * 0.255;
      final mode = _tileRect(tester, modeShimadaButton);
      final challenge = _tileRect(tester, mode1000Button);
      final settings = _tileRect(tester, settingsButton);
      final about = _tileRect(tester, aboutShimadaButton);
      final purchase = _tileRect(tester, purchaseButton);

      for (final r in [mode, challenge, settings, about, purchase]) {
        expect(r.width, closeTo(side, 0.5), reason: "a tile shrank at $size");
      }
      // First row: mode, challenge, settings. Second row: about, purchase.
      expect(challenge.top, closeTo(mode.top, 0.5));
      expect(settings.top, closeTo(mode.top, 0.5));
      expect(about.top, greaterThan(mode.bottom));
      expect(purchase.top, closeTo(about.top, 0.5));
      expect(mode.left, lessThan(challenge.left));
      expect(challenge.left, lessThan(settings.left));
      expect(about.left, lessThan(purchase.left));
    });

    testWidgets("without a price, the four tiles keep 0.255u size in rows of two at ${size.width.toInt()}x${size.height.toInt()}",
        (tester) async {
      await _pumpMenu(tester, size, price: "");

      final side = (size.width < size.height / 2 ? size.width : size.height / 2) * 0.255;
      final mode = _tileRect(tester, modeShimadaButton);
      final challenge = _tileRect(tester, mode1000Button);
      final settings = _tileRect(tester, settingsButton);
      final about = _tileRect(tester, aboutShimadaButton);

      for (final r in [mode, challenge, settings, about]) {
        expect(r.width, closeTo(side, 0.5), reason: "a tile changed size at $size");
      }
      expect(find.image(const AssetImage(purchaseButton)), findsNothing);
      // First row: mode, challenge. Second row: settings, about.
      expect(challenge.top, closeTo(mode.top, 0.5));
      expect(settings.top, greaterThan(mode.bottom));
      expect(about.top, closeTo(settings.top, 0.5));
      expect(settings.left, lessThan(about.left));
    });
  }

  test("with the purchase tile, the five tiles are numbered 0 to 4 in display order", () {
    final rows = menuTileRows(modeShimadaButton, mode1000Button, true);
    expect(rows, [
      [modeShimadaButton, mode1000Button, settingsButton],
      [aboutShimadaButton, purchaseButton],
    ]);
    expect(menuTileIndex(rows, 0, 0), 0);
    expect(menuTileIndex(rows, 0, 1), 1);
    expect(menuTileIndex(rows, 0, 2), 2);
    expect(menuTileIndex(rows, 1, 0), 3);
    expect(menuTileIndex(rows, 1, 1), 4);
  });

  test("without the purchase tile, the four tiles are numbered 0 to 3 in display order", () {
    final rows = menuTileRows(modeNormalButton, rankingButton, false);
    expect(rows, [
      [modeNormalButton, rankingButton],
      [settingsButton, aboutShimadaButton],
    ]);
    expect(menuTileIndex(rows, 0, 0), 0);
    expect(menuTileIndex(rows, 0, 1), 1);
    expect(menuTileIndex(rows, 1, 0), 2);
    expect(menuTileIndex(rows, 1, 1), 3);
  });
}
