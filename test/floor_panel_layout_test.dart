// Draws the real floor panel at small screen sizes and fails on any overflow.
// floor_test.dart only checks the arithmetic; this checks the widget, so Transform.scale would fail here.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letselevator/constant.dart';
import 'package:letselevator/l10n/app_localizations.dart';
import 'package:letselevator/settings.dart';

// Each size gets its own tree: reusing one reports only the first overflow
const _sizes = [
  Size(320, 568), Size(360, 640), Size(375, 667), Size(412, 915),
];

void main() {
  for (final size in _sizes) {
    testWidgets("the floor panel fits at ${size.width.toInt()}x${size.height.toInt()}",
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: Builder(builder: (context) => SettingsWidget(
            context: context,
            floorNumbers: initialFloorNumbers,
            floorStops: initialFloorStops,
            buttonStyle: initialButtonStyle,
            buttonShape: initialButtonShape,
            backgroundStyle: initialBackgroundStyle,
            isPremium: false,
          ).settingsButtonNumberWidget(
            isButtonOn: List.generate(4, (_) => List.filled(4, false)),
            floorLockList: initialFloorLock,
            changeButtonNumber: (_, _) {},
            changeFloorStopFlag: (_, _, _) {},
            showRewardAdAlertDialog: (_) {},
            onBuy: () {},
          )),
        ),
      ));
      await tester.pump();

      expect(tester.takeException(), isNull,
        reason: "the floor panel overflows at $size");
    });
  }
}
