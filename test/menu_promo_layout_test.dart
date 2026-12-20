// Checks the menu with the ADVENTURE notice under the tile grid, against the sizes PromoLayout gives.
// The notice sits in the free strip below the tiles; the gaps above and below it come from the same layout.

import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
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
import 'package:letselevator/promo/promo_layout.dart';
import 'package:letselevator/promo/promo_prefs.dart';
import 'package:letselevator/promo/promo_session.dart';
import 'package:letselevator/promo/promo_video.dart';
import 'package:letselevator/purchase_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

final Map<String, Uint8List> _assets = {};

Future<Uint8List> _load(String name) async => _assets[name]!;

/// Ad height as in `admobHeight()`.
double _admob(double h) => h < 600 ? 50 : (h < 1000 ? 50 + (h - 600) / 8 : 100);

/// One measured screen: the tiles, the notice (its visible card) and the links band.
class _Layout {
  _Layout({
    required this.tileWidth,
    required this.lastBottom,
    required this.band,
    required this.notice,
    required this.video,
  });

  final double tileWidth;
  final double lastBottom;
  final Rect band;

  /// The visible card, without the close area above it; null when no card is drawn.
  final Rect? notice;

  /// The video box of the card.
  final Rect? video;
}

/// Pumps the real menu with the given padding and price, and measures it.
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
  PromoSession.installedChecked.value = true;
  PurchaseManager.priceSource = () async => price.isEmpty ? null : price;
  addTearDown(PurchaseManager.resetPrice);

  // Start from an empty tree so the menu state of the last measurement does not carry over.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        planProvider.overrideWith(
          () => PlanNotifier(PlanState(priceString: price, isPremium: premium)),
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const MenuPage(isHome: true),
      ),
    ),
  );
  // Let the tile and link images decode and the close count be read before measuring them.
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pump();
  await tester.pump();
  await tester.pump();

  final hasPurchase = !premium && price.isNotEmpty;
  final tiles = hasPurchase
      ? [
          modeShimadaButton,
          mode1000Button,
          settingsButton,
          aboutShimadaButton,
          purchaseButton,
        ]
      : [modeShimadaButton, mode1000Button, settingsButton, aboutShimadaButton];
  final rects = [
    for (final asset in tiles) tester.getRect(find.image(AssetImage(asset))),
  ];
  final lastBottom = rects.map((r) => r.bottom).reduce((a, b) => a > b ? a : b);

  final logo = tester.element(find.byType(MenuPage)).linkLogos()[0];
  final band = tester.getRect(
    find
        .ancestor(
          of: find.image(AssetImage(logo)),
          matching: find.byType(Container),
        )
        .first,
  );

  final cardFinder = find.byKey(const ValueKey('promoCard'));
  final visibleNotice = cardFinder.evaluate().isEmpty
      ? null
      : tester.getRect(cardFinder);
  final videoFinder = find.byType(PromoVideo);
  return _Layout(
    tileWidth: rects.first.width,
    lastBottom: lastBottom,
    band: band,
    notice: visibleNotice,
    video: videoFinder.evaluate().isEmpty ? null : tester.getRect(videoFinder),
  );
}

/// The layout for a screen with the bottom row the menu draws: the ad height unpaid, the paid row when premium.
PromoLayout _layoutFor(Size s, double top, double bottom, bool premium) {
  final bottomRow = premium
      ? 0.075 * (s.height < 1000 ? s.height : 1000) + bottom
      : _admob(s.height);
  return PromoLayout(
    screenWidth: s.width,
    screenHeight: s.height,
    topInset: top,
    bottomRowHeight: bottomRow,
  );
}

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

  // Each case: the screen, its padding, the price state and the premium state.
  final cases =
      <
        ({
          String name,
          Size size,
          double top,
          double bottom,
          String price,
          bool premium,
        })
      >[
        (
          name: '375x667 five tiles',
          size: const Size(375, 667),
          top: 20,
          bottom: 0,
          price: '¥500',
          premium: false,
        ),
        (
          name: '375x667 four tiles, purchased',
          size: const Size(375, 667),
          top: 20,
          bottom: 0,
          price: '¥500',
          premium: true,
        ),
        (
          name: '402x874 five tiles',
          size: const Size(402, 874),
          top: 62,
          bottom: 34,
          price: '¥500',
          premium: false,
        ),
        (
          name: '402x874 four tiles, purchased',
          size: const Size(402, 874),
          top: 62,
          bottom: 34,
          price: '¥500',
          premium: true,
        ),
        (
          name: '820x1180 five tiles',
          size: const Size(820, 1180),
          top: 24,
          bottom: 20,
          price: '¥500',
          premium: false,
        ),
      ];

  for (final c in cases) {
    testWidgets(
      'the notice shows at ${c.name}, with the sizes and gaps of the layout',
      (tester) async {
        final layout = _layoutFor(c.size, c.top, c.bottom, c.premium);
        final m = await _measure(
          tester,
          size: c.size,
          top: c.top,
          bottom: c.bottom,
          price: c.price,
          premium: c.premium,
        );

        expect(
          tester.takeException(),
          isNull,
          reason: 'the menu overflows at ${c.name}',
        );
        expect(
          m.notice,
          isNotNull,
          reason: 'the notice is not drawn at ${c.name}',
        );
        expect(
          m.notice!.width,
          closeTo(layout.cardWidth, 1),
          reason: 'card width at ${c.name}',
        );
        expect(
          m.notice!.height,
          closeTo(layout.videoHeight + 2 * layout.cardInset, 1),
          reason: 'card height at ${c.name}',
        );
        expect(
          m.video!.width,
          closeTo(layout.videoWidth, 1),
          reason: 'video width at ${c.name}',
        );
        expect(
          m.video!.height,
          closeTo(layout.videoHeight, 1),
          reason: 'video height at ${c.name}',
        );
        expect(
          m.tileWidth,
          closeTo(layout.gridButtonSize, 0.5),
          reason: 'a tile is not 0.255u at ${c.name}',
        );

        // The gap above the card is g + remainder/2, and the card never reaches the grid
        final above = m.notice!.top - m.lastBottom;
        expect(
          above,
          closeTo(layout.gap + layout.remainder / 2, 1),
          reason: 'gap above the card at ${c.name}',
        );
        expect(
          m.notice!.bottom + layout.gap + layout.remainder / 2,
          lessThanOrEqualTo(m.band.top + 1),
          reason: 'the card touches the links band at ${c.name}',
        );
      },
    );
  }

  testWidgets(
    'with four tiles and no price the tiles keep their size and the notice shows',
    (tester) async {
      final m = await _measure(
        tester,
        size: const Size(375, 667),
        top: 20,
        bottom: 0,
        price: '',
      );

      expect(tester.takeException(), isNull);
      expect(m.notice, isNotNull);
      expect(m.tileWidth, closeTo(0.255 * 333.5, 0.5));
    },
  );

  testWidgets(
    'the notice goes when ADVENTURE is installed, and when the config turns it off',
    (tester) async {
      final installed = await _measure(
        tester,
        size: const Size(375, 667),
        top: 20,
        bottom: 0,
        price: '¥500',
        installed: true,
      );
      expect(installed.notice, isNull);

      final off = await _measure(
        tester,
        size: const Size(375, 667),
        top: 20,
        bottom: 0,
        price: '¥500',
        notice: false,
      );
      expect(off.notice, isNull);
    },
  );

  testWidgets('the notice stays away on the day it was closed', (tester) async {
    SharedPreferences.setMockInitialValues({
      PromoPrefs.adventureDismissCountKey: 1,
      PromoPrefs.adventureDismissedDateKey: PromoPrefs.dayText(DateTime.now()),
    });
    final m = await _measure(
      tester,
      size: const Size(375, 667),
      top: 20,
      bottom: 0,
      price: '¥500',
    );
    expect(m.notice, isNull);
  });

  testWidgets(
    'the notice goes when its close button is pressed, and the grid is centred',
    (tester) async {
      final shown = await _measure(
        tester,
        size: const Size(402, 874),
        top: 62,
        bottom: 34,
        price: '¥500',
      );
      expect(shown.notice, isNotNull);
      final layout = _layoutFor(const Size(402, 874), 62, 34, false);
      final card = tester.getRect(find.byKey(const ValueKey('promoCard')));
      await tester.tapAt(
        Offset(
          card.left + layout.cardWidth - layout.cardInset - 0.03 * layout.u,
          card.top + layout.cardInset + 0.03 * layout.u,
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const ValueKey('promoMenuBanner')), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(PromoPrefs.adventureDismissCountKey), 1);
      expect(
        prefs.getString(PromoPrefs.adventureDismissedDateKey),
        PromoPrefs.dayText(DateTime.now()),
      );
    },
  );

  // The close button's tap area on the screens of the design, with five tiles and with four.
  // Each: the screen, its top and bottom padding, and the name.
  final closeScreens = <({String name, Size size, double top, double bottom})>[
    (
      name: 'iPhone SE 1st 320x568',
      size: const Size(320, 568),
      top: 20,
      bottom: 0,
    ),
    (
      name: 'iPhone SE 2nd/3rd 375x667',
      size: const Size(375, 667),
      top: 20,
      bottom: 0,
    ),
    (
      name: 'iPhone 13 mini 375x812',
      size: const Size(375, 812),
      top: 50,
      bottom: 34,
    ),
    (
      name: 'iPhone 16e 390x844',
      size: const Size(390, 844),
      top: 47,
      bottom: 34,
    ),
    (
      name: 'iPhone 17 Pro 402x874',
      size: const Size(402, 874),
      top: 62,
      bottom: 34,
    ),
    (
      name: 'iPhone 11 414x896',
      size: const Size(414, 896),
      top: 48,
      bottom: 34,
    ),
    (
      name: 'iPhone 17 Pro Max 440x956',
      size: const Size(440, 956),
      top: 62,
      bottom: 34,
    ),
    (name: 'iPad 768x1024', size: const Size(768, 1024), top: 24, bottom: 20),
    (
      name: 'iPad A16 820x1180',
      size: const Size(820, 1180),
      top: 24,
      bottom: 20,
    ),
    (
      name: 'iPad Pro 12.9 1024x1366',
      size: const Size(1024, 1366),
      top: 24,
      bottom: 20,
    ),
    (name: 'Android 360x640', size: const Size(360, 640), top: 24, bottom: 48),
    (name: 'Android 360x800', size: const Size(360, 800), top: 24, bottom: 48),
    (name: 'Android 412x915', size: const Size(412, 915), top: 24, bottom: 48),
  ];

  /// True when [target] is on the hit path of a press at [point].
  bool hits(WidgetTester tester, Offset point, RenderObject target) {
    final result = HitTestResult();
    tester.binding.hitTestInView(result, point, tester.view.viewId);
    return result.path.any((entry) => entry.target == target);
  }

  for (final c in closeScreens) {
    for (final premium in [false, true]) {
      final tileKind = premium ? 'four tiles, purchased' : 'five tiles';
      testWidgets(
        'the close area is a 0.155u square that keeps off the heading, the video and the tiles at ${c.name}, $tileKind',
        (tester) async {
          final layout = _layoutFor(c.size, c.top, c.bottom, premium);
          final m = await _measure(
            tester,
            size: c.size,
            top: c.top,
            bottom: c.bottom,
            price: '¥500',
            premium: premium,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'the menu overflows at ${c.name}',
          );
          expect(
            m.notice,
            isNotNull,
            reason: 'the notice is not drawn at ${c.name}',
          );

          final u = layout.u;
          final closeFinder = find.byKey(const ValueKey('promoClose'));
          final close = tester.getRect(closeFinder);
          final card = m.notice!;

          // The size: a 0.155u square
          expect(
            close.width,
            closeTo(0.155 * u, 1),
            reason: 'close area width at ${c.name}',
          );
          expect(
            close.height,
            closeTo(0.155 * u, 1),
            reason: 'close area height at ${c.name}',
          );

          // The right edge: the circle's centre plus 0.0775u, or the screen's right edge
          final circleCenterX = card.right - layout.cardInset - 0.03 * u;
          expect(
            close.right,
            closeTo(math.min(circleCenterX + 0.0775 * u, c.size.width), 1),
            reason: 'close area right edge at ${c.name}',
          );
          expect(close.left, greaterThanOrEqualTo(0));
          expect(close.right, lessThanOrEqualTo(c.size.width + 0.01));

          // The bottom edge: the top of the heading
          final context = tester.element(find.byType(MenuPage));
          final heading = tester.getRect(
            find
                .ancestor(
                  of: find.text(context.promoHeading()),
                  matching: find.byType(SizedBox),
                )
                .first,
          );
          expect(
            close.bottom,
            closeTo(heading.top, 1),
            reason: 'close area bottom edge at ${c.name}',
          );

          // It reaches above the card by the overhang, and the box is not clipped by the gap above the card
          expect(
            close.top,
            closeTo(card.top - layout.closeAreaOverhang, 1),
            reason: 'close area top at ${c.name}',
          );

          // No overlap with the heading, the video or any tile
          expect(
            close.overlaps(heading.deflate(0.01)),
            isFalse,
            reason: 'close area meets the heading at ${c.name}',
          );
          expect(
            close.overlaps(m.video!.deflate(0.01)),
            isFalse,
            reason: 'close area meets the video at ${c.name}',
          );
          final tiles = premium
              ? [
                  modeShimadaButton,
                  mode1000Button,
                  settingsButton,
                  aboutShimadaButton,
                ]
              : [
                  modeShimadaButton,
                  mode1000Button,
                  settingsButton,
                  aboutShimadaButton,
                  purchaseButton,
                ];
          final closeObject = tester.renderObject(closeFinder);
          var nearest = double.infinity;
          for (final asset in tiles) {
            final tile = tester.getRect(find.image(AssetImage(asset)));
            expect(
              close.overlaps(tile.deflate(0.01)),
              isFalse,
              reason: 'close area meets a tile at ${c.name}',
            );
            if (tile.bottom > close.top) {
              nearest = math.min(nearest, close.left - tile.right);
            }
            // Every edge and corner of the tile, one point inside, goes to the tile and not to the close button
            final tileObject = tester.renderObject(
              find
                  .ancestor(
                    of: find.image(AssetImage(asset)),
                    matching: find.byType(GestureDetector),
                  )
                  .first,
            );
            for (final dx in [1.0, tile.width / 2, tile.width - 1]) {
              for (final dy in [1.0, tile.height / 2, tile.height - 1]) {
                final point = tile.topLeft + Offset(dx, dy);
                expect(
                  hits(tester, point, tileObject),
                  isTrue,
                  reason: 'a tile does not take a press at $point at ${c.name}',
                );
                expect(
                  hits(tester, point, closeObject),
                  isFalse,
                  reason:
                      'the close button takes a press on a tile at $point at ${c.name}',
                );
              }
            }
          }
          // ignore: avoid_print
          print(
            'CLOSE ${c.name} $tileKind: ${close.width.toStringAsFixed(1)}x${close.height.toStringAsFixed(1)} '
            'overhang ${layout.closeAreaOverhang.toStringAsFixed(1)} gap to the nearest tile ${nearest.toStringAsFixed(1)}',
          );

          // Every part of the square takes a press, including the part beyond the card's edge and above the card
          for (final point in [
            close.topLeft + const Offset(1, 1),
            close.topRight + const Offset(-1, 1),
            close.bottomLeft + const Offset(1, -1),
            close.bottomRight + const Offset(-1, -1),
            close.center,
          ]) {
            expect(
              hits(tester, point, closeObject),
              isTrue,
              reason:
                  'the close area does not take a press at $point at ${c.name}',
            );
          }

          // A press in the part above the card, at its top right corner, closes the notice
          await tester.tapAt(close.topRight + const Offset(-1, 1));
          await tester.pump();
          await tester.pump();
          expect(
            find.byKey(const ValueKey('promoMenuBanner')),
            findsNothing,
            reason:
                'the notice stays after a press at the top right of the close area at ${c.name}',
          );
        },
      );
    }
  }
}
