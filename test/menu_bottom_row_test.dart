// Checks that the menu's links band stays clear of the row the home screen draws over the menu's bottom:
// the ad banner and the round menu button when unpaid, the round button and the system inset when premium.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:letselevator/admob_banner.dart';
import 'package:letselevator/common_widget.dart';
import 'package:letselevator/constant.dart';
import 'package:letselevator/extension.dart';
import 'package:letselevator/l10n/app_localizations.dart';
import 'package:letselevator/menu.dart';
import 'package:letselevator/plan_provider.dart';
import 'package:letselevator/purchase_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The screens of the design, with the top and bottom padding of each.
final _screens = <({String name, Size size, double top, double bottom})>[
  (name: 'iPhone SE 1st 320x568', size: const Size(320, 568), top: 20, bottom: 0),
  (name: 'iPhone SE 2nd/3rd 375x667', size: const Size(375, 667), top: 20, bottom: 0),
  (name: 'iPhone 13 mini 375x812', size: const Size(375, 812), top: 50, bottom: 34),
  (name: 'iPhone 16e 390x844', size: const Size(390, 844), top: 47, bottom: 34),
  (name: 'iPhone 17 Pro 402x874', size: const Size(402, 874), top: 62, bottom: 34),
  (name: 'iPhone 11 414x896', size: const Size(414, 896), top: 48, bottom: 34),
  (name: 'iPhone 17 Pro Max 440x956', size: const Size(440, 956), top: 62, bottom: 34),
  (name: 'iPad 768x1024', size: const Size(768, 1024), top: 24, bottom: 20),
  (name: 'iPad A16 820x1180', size: const Size(820, 1180), top: 24, bottom: 20),
  (name: 'iPad Pro 12.9 1024x1366', size: const Size(1024, 1366), top: 24, bottom: 20),
  (name: 'Android 360x640', size: const Size(360, 640), top: 24, bottom: 48),
  (name: 'Android 360x800', size: const Size(360, 800), top: 24, bottom: 48),
  (name: 'Android 412x915', size: const Size(412, 915), top: 24, bottom: 48),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  for (final c in _screens) {
    for (final premium in [false, true]) {
      final state = premium ? 'purchased' : 'unpaid';
      testWidgets('the links band stays clear of the ad row and the round button at ${c.name}, $state', (tester) async {
        tester.view.physicalSize = c.size;
        tester.view.devicePixelRatio = 1.0;
        tester.view.padding = FakeViewPadding(top: c.top, bottom: c.bottom);
        tester.view.viewPadding = FakeViewPadding(top: c.top, bottom: c.bottom);
        addTearDown(tester.view.reset);
        PurchaseManager.priceSource = () async => '¥500';
        addTearDown(PurchaseManager.resetPrice);

        // The menu under the home screen's ad row, as the home screen stacks them
        await tester.pumpWidget(ProviderScope(
          overrides: [
            planProvider.overrideWith(() => PlanNotifier(PlanState(priceString: '¥500', isPremium: premium))),
          ],
          child: MaterialApp(
            localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Stack(alignment: Alignment.center, children: [
                const MenuPage(isHome: true),
                Builder(builder: (context) => CommonWidget(context: context).commonAdBanner(
                  placement: 'home',
                  image: buttonChan,
                  onTap: () {},
                  isPremium: premium,
                )),
              ]),
            ),
          ),
        ));
        await tester.runAsync(() async {
          for (final e in find.byType(Image).evaluate()) {
            await precacheImage((e.widget as Image).image, e);
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'the screen overflows at ${c.name}');

        final context = tester.element(find.byType(MenuPage));
        final logo = context.linkLogos()[0];
        final band = tester.getRect(find.ancestor(
          of: find.image(AssetImage(logo)),
          matching: find.byType(Container),
        ).first);
        final button = tester.getRect(find.image(AssetImage(buttonChan)));
        expect(button.height, closeTo(context.operationButtonSize(), 0.5));

        if (premium) {
          // The row is the round button and the system inset under it
          final row = Rect.fromLTRB(0, button.top, c.size.width, c.size.height);
          expect(band.overlaps(row.deflate(0.01)), isFalse,
              reason: 'the links band $band meets the premium row $row at ${c.name}');
          expect(band.bottom, lessThanOrEqualTo(row.top + 0.5), reason: 'the band reaches the round button at ${c.name}');
        } else {
          final ad = tester.getRect(find.byType(AdBannerWidget));
          // The ad row is as tall as the cap given to the ad, and sits at the bottom of the screen
          expect(ad.height, closeTo(context.inlineBannerRowHeight(), 0.5), reason: 'ad row height at ${c.name}');
          expect(ad.bottom, closeTo(c.size.height, 0.5), reason: 'ad row bottom at ${c.name}');
          expect(band.overlaps(ad.deflate(0.01)), isFalse, reason: 'the links band $band meets the ad row $ad at ${c.name}');
          expect(band.overlaps(button.deflate(0.01)), isFalse, reason: 'the links band $band meets the round button $button at ${c.name}');
          // The round button is inside the ad row
          expect(button.top, greaterThanOrEqualTo(ad.top - 0.5), reason: 'the round button is above the ad row at ${c.name}');
          expect(button.bottom, lessThanOrEqualTo(ad.bottom + 0.5), reason: 'the round button is below the ad row at ${c.name}');
          expect(band.bottom, lessThanOrEqualTo(ad.top + 0.5), reason: 'the band reaches the ad row at ${c.name}');
        }
        // ignore: avoid_print
        print('ROW ${c.name} $state: band bottom ${band.bottom.toStringAsFixed(1)}, '
            'button ${button.top.toStringAsFixed(1)}-${button.bottom.toStringAsFixed(1)} (${button.height.toStringAsFixed(1)})'
            '${premium ? '' : ', ad row ${tester.getRect(find.byType(AdBannerWidget)).top.toStringAsFixed(1)}-${tester.getRect(find.byType(AdBannerWidget)).bottom.toStringAsFixed(1)}'}');
      });
    }
  }
}
