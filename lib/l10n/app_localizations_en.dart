// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get letsElevator => 'LETS ELEVATOR';

  @override
  String get menu => 'MENU';

  @override
  String get settings => 'Settings';

  @override
  String get start => 'START';

  @override
  String get back => 'BACK';

  @override
  String get ok => 'OK';

  @override
  String get cancel => 'CANCEL';

  @override
  String get basement => 'basement ';

  @override
  String floor(Object NUMBER) {
    return '$NUMBER floor, ';
  }

  @override
  String get ground => 'Ground floor, ';

  @override
  String get openDoor => 'Doors opening. ';

  @override
  String get closeDoor => 'Doors closing. ';

  @override
  String get pushNumber => 'Please press the button for the desired floor';

  @override
  String get upFloor => 'Going up. ';

  @override
  String get downFloor => 'Going down. ';

  @override
  String get notStop => 'Sorry, this floor is restricted. ';

  @override
  String get emergency => 'Emergency stop for inspection. ';

  @override
  String get return1st =>
      'Elevator status check complete. Returning to the first floor. ';

  @override
  String get bypass => 'Restricted';

  @override
  String get stop => 'Stop';

  @override
  String get changeNumber => 'Change floor number';

  @override
  String get changeBasementNumber => 'Change basement floor number';

  @override
  String get rooftop => 'The top floor, ';

  @override
  String get vip => 'VIP floor, ';

  @override
  String get spa => 'Spa floor, ';

  @override
  String get parking => 'Parking floor, ';

  @override
  String get platform => 'Platform floor, ';

  @override
  String get paradise => 'Paradise floor, ';

  @override
  String get dog => 'Dog floor, ';

  @override
  String get unlock => 'Unlock';

  @override
  String get unlockTitle => 'Watch to unlock\nthe new button!';

  @override
  String get unlockDesc =>
      '\nWatch until the end\nto use the new button.\nPlease Tap OK!';

  @override
  String get rewardAdUnavailable =>
      '\nThe video cannot be played now.\nPlease check your ad consent setting,\nor try again in a moment.';

  @override
  String get unlockByScore => 'Score 100+ in the 30-second challenge';

  @override
  String get challenge => '30s Challenge';

  @override
  String get best => 'BEST';

  @override
  String get yourScore => 'SCORE';

  @override
  String get newRecord => 'NEW RECORD!!';

  @override
  String get termsAndPrivacyPolicy => 'Terms and privacy policy';

  @override
  String get terms => 'Terms';

  @override
  String get officialPage => 'Official Page';

  @override
  String get officialShop => 'Official Shop';

  @override
  String get ranking => 'RANKING';

  @override
  String get premiumTitle => 'Premium Pack';

  @override
  String get premiumNoAds => 'No more ads';

  @override
  String get premiumUnlockAll =>
      'Every design and feature,\nyours right now\nno video ads, no 30-second challenge';

  @override
  String get premiumOneTime => 'A one-time purchase';

  @override
  String premiumPrice(Object PRICE) {
    return 'Buy for $PRICE';
  }

  @override
  String get premiumBuy => 'Buy';

  @override
  String get premiumRestore => 'Restore';

  @override
  String get premiumThanks => 'Thank you! Everything is unlocked.';

  @override
  String get premiumFailed => 'The purchase could not be completed.';

  @override
  String get premiumRestoreFailed => 'No purchase was found to restore.';

  @override
  String get premiumUnavailable =>
      'Purchases are unavailable right now.\nPlease try again later.';

  @override
  String get promoHeading => 'Recommended';

  @override
  String get promoBody =>
      'Call it, ride it and press the buttons as much as you like on a skyscraper adventure. A realistic 3D elevator simulator.';

  @override
  String get promoBodyShort => 'A realistic 3D elevator simulator';

  @override
  String get promoButton => 'Learn more';

  @override
  String get promoClose => 'Close';

  @override
  String get promoAdventureName => 'LETS ELEVATOR ADVENTURE';
}
