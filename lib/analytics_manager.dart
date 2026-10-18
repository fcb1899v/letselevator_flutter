// AnalyticsManager: the purchase funnel, locked feature -> offer -> started -> purchased, with cancelled and failed as the ways out.
// Funnel event and parameter names match NEO exactly; renaming one here splits the funnel in two.

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/foundation.dart';
import 'extension.dart';

class AnalyticsManager {

  /// The real sender, replaced in tests with a recorder, since widget tests never start Firebase
  @visibleForTesting
  static Future<void> Function(String name, Map<String, Object>? parameters) send =
      (name, parameters) => FirebaseAnalytics.instance.logEvent(name: name, parameters: parameters);

  // --- Internal Helper ---

  /// Log an event and swallow any failure so analytics never breaks the app
  static Future<void> _log(String name, [Map<String, Object>? params]) async {
    try {
      await send(name, params);
      "Analytics: $name ${params ?? ""}".debugPrint();
    } catch (e) {
      "Analytics error: $name: $e".debugPrint();
    }
  }

  // --- Banner Events ---

  /// Log that a banner ad finished loading, for the show rate by screen and slot width
  static Future<void> bannerLoaded(String placement, int slotWidth) =>
      _log("banner_loaded", {"placement": placement, "slot_width": slotWidth});

  /// Log that a banner ad counted an impression
  static Future<void> bannerImpression(String placement, int slotWidth) =>
      _log("banner_impression", {"placement": placement, "slot_width": slotWidth});

  // --- Unlock Funnel Events ---

  /// Log that a user faced a locked feature: the core demand signal
  /// `feature` identifies which lock was hit, so pricing can be tuned per feature
  ///
  /// This app has no point currency: a lock opens by watching a rewarded ad.
  /// Button shapes and styles also open at a Game Center best score of 100, and for those the two parameters carry that threshold and the user's own score.
  /// Backgrounds and floors do not open on a score, so they send a required_point of 0
  static Future<void> unlockBlocked({
    required String feature,
    required int requiredPoint,
    required int currentPoint,
  }) => _log("unlock_blocked", {
    "feature": feature,
    "required_point": requiredPoint,
    "current_point": currentPoint,
    "shortage": (requiredPoint - currentPoint).clamp(0, requiredPoint),
  });

  // --- Purchase Events ---

  /// Log that the upgrade dialog was shown, with the trigger that opened it
  static Future<void> upgradeOffered(String source) =>
      _log("upgrade_offered", {"source": source});

  /// Log that the user started the purchase flow
  static Future<void> upgradeStarted(String source) =>
      _log("upgrade_started", {"source": source});

  /// Log a completed purchase
  static Future<void> upgradePurchased(String source) =>
      _log("upgrade_purchased", {"source": source});

  /// Log that the user closed the store sheet without buying
  static Future<void> upgradeCancelled(String source) =>
      _log("upgrade_cancelled", {"source": source});

  /// Log a purchase or restore that threw, with a short fixed reason
  static Future<void> upgradeFailed({
    required String source,
    required String flow,
    required String reason,
  }) => _log("upgrade_failed", {"source": source, "flow": flow, "reason": reason});

  /// Log a restore attempt and whether it granted the entitlement
  static Future<void> upgradeRestored(bool isPremium) =>
      _log("upgrade_restored", {"is_premium": isPremium ? 1 : 0});
}
