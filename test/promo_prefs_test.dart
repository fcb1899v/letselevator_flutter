// Checks the cross-promo stored values: the first launch date, the counts and the found flag.

import 'package:flutter_test/flutter_test.dart';
import 'package:letselevator/promo/promo_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('first launch date is written once and not changed on later launches', () async {
    await PromoPrefs.recordLaunch(now: DateTime(2026, 11, 12, 9));
    expect(await PromoPrefs.getFirstLaunchDate(), DateTime(2026, 11, 12));

    await PromoPrefs.recordLaunch(now: DateTime(2026, 11, 20, 9));
    expect(await PromoPrefs.getFirstLaunchDate(), DateTime(2026, 11, 12));
    expect(await PromoPrefs.getLaunchCount(), 2);
  });

  test('launch count adds 1 on every launch', () async {
    await PromoPrefs.recordLaunch(now: DateTime(2026, 11, 12));
    await PromoPrefs.recordLaunch(now: DateTime(2026, 11, 12));
    await PromoPrefs.recordLaunch(now: DateTime(2026, 11, 12));
    expect(await PromoPrefs.getLaunchCount(), 3);
  });

  test('ride count is read from PromoPrefs.rideCountKey and not written', () async {
    SharedPreferences.setMockInitialValues({PromoPrefs.rideCountKey: 7});
    expect(await PromoPrefs.getRideCount(), 7);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(PromoPrefs.rideCountKey), 7);
  });

  test('ride count adds 1 each time and is stored', () async {
    expect(await PromoPrefs.incrementRideCount(), 1);
    expect(await PromoPrefs.incrementRideCount(), 2);
    expect(await PromoPrefs.getRideCount(), 2);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(PromoPrefs.rideCountKey), 2);
  });

  test('menu shown count adds 1 each time', () async {
    expect(await PromoPrefs.incrementAdventureMenuShownCount(), 1);
    expect(await PromoPrefs.incrementAdventureMenuShownCount(), 2);
    expect(await PromoPrefs.getAdventureMenuShownCount(), 2);
  });

  test('next video pattern is stored and read back', () async {
    expect(await PromoPrefs.getAdventureVideoNextPattern(), isNull);
    await PromoPrefs.setAdventureVideoNextPattern('p2');
    expect(await PromoPrefs.getAdventureVideoNextPattern(), 'p2');
  });

  test('a tap stores the placement, the time and the pattern on screen', () async {
    final at = DateTime(2026, 11, 12, 10, 30);
    await PromoPrefs.recordAdventureTap(placement: 'menu', pattern: 'p3', now: at);
    expect(await PromoPrefs.getAdventureTapped(), 'menu');
    expect(await PromoPrefs.getAdventureTappedAt(), at);
    expect(await PromoPrefs.getAdventureLastTappedPattern(), 'p3');
  });

  test('found flag starts false and stays true once set', () async {
    expect(await PromoPrefs.isAdventureFoundLogged(), isFalse);
    await PromoPrefs.markAdventureFoundLogged();
    expect(await PromoPrefs.isAdventureFoundLogged(), isTrue);
    await PromoPrefs.markAdventureFoundLogged();
    expect(await PromoPrefs.isAdventureFoundLogged(), isTrue);
  });

  test('a close adds 1 to the dismiss count and writes the local day', () async {
    expect(await PromoPrefs.adventureNoticeAllowed(now: DateTime(2026, 11, 13, 9)), isTrue);

    final count = await PromoPrefs.recordAdventureDismiss(now: DateTime(2026, 11, 13, 23, 40));
    expect(count, 1);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PromoPrefs.adventureDismissedDateKey), '2026-11-13');
    expect(prefs.getInt(PromoPrefs.adventureDismissCountKey), 1);
    expect(
      await PromoPrefs.adventureNoticeAllowed(now: DateTime(2026, 11, 13, 23, 59)),
      isFalse,
    );
  });

  test('after a close the notice comes back on the next calendar day, even a few hours later', () async {
    await PromoPrefs.recordAdventureDismiss(now: DateTime(2026, 11, 13, 23, 40));
    // 00:10 the next day is only 30 minutes later, but it is a new day
    expect(await PromoPrefs.adventureNoticeAllowed(now: DateTime(2026, 11, 14, 0, 10)), isTrue);
  });

  test('the notice stays away for the rest of the day after a close', () async {
    await PromoPrefs.recordAdventureDismiss(now: DateTime(2026, 11, 13, 8));
    expect(await PromoPrefs.adventureNoticeAllowed(now: DateTime(2026, 11, 13, 22)), isFalse);
  });

  test('the notice never comes back after the third close', () async {
    await PromoPrefs.recordAdventureDismiss(now: DateTime(2026, 11, 13));
    await PromoPrefs.recordAdventureDismiss(now: DateTime(2026, 11, 14));
    expect(await PromoPrefs.recordAdventureDismiss(now: DateTime(2026, 11, 15)), 3);
    expect(await PromoPrefs.adventureNoticeAllowed(now: DateTime(2026, 11, 16)), isFalse);
    expect(await PromoPrefs.adventureNoticeAllowed(now: DateTime(2027, 6, 1)), isFalse);
  });

  test('dismissBlocks counts a day, not 24 hours, and the third close', () {
    expect(
      PromoPrefs.dismissBlocks(count: 1, dismissedDate: '2026-11-13', now: DateTime(2026, 11, 13, 23, 59)),
      isTrue,
    );
    expect(
      PromoPrefs.dismissBlocks(count: 1, dismissedDate: '2026-11-13', now: DateTime(2026, 11, 14)),
      isFalse,
    );
    expect(PromoPrefs.dismissBlocks(count: 2, dismissedDate: '', now: DateTime(2026, 11, 14)), isFalse);
    expect(PromoPrefs.dismissBlocks(count: 3, dismissedDate: '', now: DateTime(2026, 11, 14)), isTrue);
  });

  test('dayText writes yyyy-MM-dd with zero padding', () {
    expect(PromoPrefs.dayText(DateTime(2026, 1, 5, 7)), '2026-01-05');
  });
}
