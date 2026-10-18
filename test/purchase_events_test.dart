// A cancelled or failed purchase or restore is logged with its source, flow and reason; a cancel is not a failure.
// The store is a fake behind the RevenueCat channel, so the real buyPremium runs end to end.

import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letselevator/analytics_manager.dart';
import 'package:letselevator/constant.dart';
import 'package:letselevator/purchase_manager.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('purchases_flutter');

final _offerings = () {
  final package = {
    'identifier': r'$rc_lifetime',
    'packageType': 'LIFETIME',
    'product': {
      'identifier': 'premium_product',
      'description': 'Premium',
      'title': 'Premium',
      'price': 5.0,
      'priceString': r'$5.00',
      'currencyCode': 'USD',
    },
    'presentedOfferingContext': {'offeringIdentifier': 'default'},
  };
  final offering = {
    'identifier': 'default',
    'serverDescription': 'default',
    'metadata': <String, dynamic>{},
    'availablePackages': [package],
    'lifetime': package,
  };
  return {'all': {'default': offering}, 'current': offering};
}();

PlatformException _storeError(PurchasesErrorCode code, String method) =>
  PlatformException(code: code.index.toString(), message: method);

/// The store answers getOfferings with [offerings], and fails every other call with [code]
void storeFailsWith(PurchasesErrorCode code, {bool offerings = true}) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
    if (call.method == 'isConfigured') return true;
    if (call.method == 'getOfferings' && offerings) return _offerings;
    throw _storeError(code, call.method);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final events = <String>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(envString: "$revenueCatApiKey=test_key");
    PurchaseManager.resetStore();
    events.clear();
    AnalyticsManager.send = (name, parameters) async => events.add("$name ${parameters ?? {}}");
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
    PurchaseManager.resetStore();
  });

  test("a cancelled purchase logs upgrade_cancelled and returns false", () async {
    storeFailsWith(PurchasesErrorCode.purchaseCancelledError);
    expect(await PurchaseManager.buyPremium(isRestore: false, source: "menu"), isFalse);
    expect(events, [
      "upgrade_started {source: menu}",
      "upgrade_cancelled {source: menu}",
    ]);
  });

  test("a purchase the store rejects logs upgrade_failed with the error name, then throws", () async {
    storeFailsWith(PurchasesErrorCode.paymentPendingError);
    await expectLater(PurchaseManager.buyPremium(isRestore: false, source: "settings"), throwsA(isA<PlatformException>()));
    expect(events, [
      "upgrade_started {source: settings}",
      "upgrade_failed {source: settings, flow: purchase, reason: paymentPendingError}",
    ]);
  });

  test("nothing to sell logs upgrade_failed as store_unavailable", () async {
    storeFailsWith(PurchasesErrorCode.networkError, offerings: false);
    await expectLater(PurchaseManager.buyPremium(isRestore: false, source: "menu"), throwsA(isA<StoreUnavailableException>()));
    expect(events.last, "upgrade_failed {source: menu, flow: purchase, reason: store_unavailable}");
  });

  test("a restore the store rejects logs upgrade_failed for the restore flow", () async {
    storeFailsWith(PurchasesErrorCode.networkError);
    await expectLater(PurchaseManager.buyPremium(isRestore: true, source: "menu"), throwsA(isA<PlatformException>()));
    expect(events, [
      "upgrade_failed {source: menu, flow: restore, reason: networkError}",
    ]);
  });
}
