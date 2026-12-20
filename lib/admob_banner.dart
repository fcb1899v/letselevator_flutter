import 'dart:async' show unawaited;
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'extension.dart';
import 'main.dart';
import 'constant.dart';
import 'plan_provider.dart';
import 'splash_hold.dart';
import 'analytics_manager.dart';

// Shared one-shot start of the Mobile Ads SDK, called by every ad load after canRequestAds.
// Dropped on failure so a later request can retry; returns null, never throws.
Future<InitializationStatus?>? _mobileAdsInitialization;

Future<InitializationStatus?> initializeMobileAds() =>
  _mobileAdsInitialization ??= _startMobileAds();

Future<InitializationStatus?> _startMobileAds() async {
  try {
    return await MobileAds.instance.initialize();
  } catch (e) {
    _mobileAdsInitialization = null;
    "MobileAds initialize failed: $e".debugPrint();
    return null;
  }
}

// ===== AdBannerWidget: bottom anchored banner =====
// No npa flag on the request: whether it must be non personalized is the SDK's call
class AdBannerWidget extends HookConsumerWidget {
  const AdBannerWidget({super.key, required this.placement});

  // The screen hosting this banner, sent with the load and impression events.
  final String placement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Read before the hooks below and acted on only after them.
    // A conditional early return above a hook changes the hook order.
    final isPremium = ref.watch(planProvider).isPremium;
    final adLoaded = useState(false);
    final retryAttempt = useRef(0);
    final bannerAd = useState<BannerAd?>(null);
    // Refs, not state: callbacks can land after dispose.
    final isLoadingAd = useRef(false);
    final isAdRequested = useRef(false);
    // Inline adaptive: Google picks a height under the cap below; the row is as tall as the cap.
    // The cap follows the screen height and never exceeds the row.
    int adMaxHeight() => math.min(context.admobHeight(), inlineBannerMaxHeight.toDouble()).truncate();
    final adHeight = useState(adMaxHeight().toDouble());
    // final testIdentifiers = ['2793ca2a-5956-45a2-96c0-16fafddc1a15'];

    // Resolved in constant.dart so this placement and the rewarded one cannot drift apart.
    // Debug builds get Google's demo unit there.
    String bannerUnitId() => bannerAdUnitID;

    // slotWidth comes from LayoutBuilder: the slot's real width once the menu button takes its share.
    Future<void> loadAdBanner(int slotWidth) async {
      // Callers wait on consent or a retry timer, so the screen may already be gone.
      if (!context.mounted) return;
      // Re-read the plan, because isPremium was captured at build time.
      // A premium user must never get a request, since nothing would dispose that BannerAd.
      if (ref.read(planProvider).isPremium) return;
      // A pending retry and a fresh consent callback can both land here.
      // A second BannerAd would orphan the first.
      if (isLoadingAd.value) return;
      isLoadingAd.value = true;
      final maxHeight = adMaxHeight();
      // Inline adaptive reports height 0 here; only getPlatformAdSize knows what was served.
      // Large anchored pins height to width / 3.2 with no cap: too tall for this row.
      final size = AdSize.getInlineAdaptiveBannerAdSize(slotWidth, maxHeight);
      final adBanner = BannerAd(
        adUnitId: bannerUnitId(),
        size: size,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (Ad ad) async {
            'Ad: $ad loaded.'.debugPrint();
            isLoadingAd.value = false;
            AnalyticsManager.bannerLoaded(placement, slotWidth);
            // A callback after unmount must not write state: a disposed notifier asserts.
            if (!context.mounted) return;
            // Mount the AdWidget first, because awaiting the size call delays the impression.
            adLoaded.value = true;
            // Then fit the ad to the size the server returned; the request caps the height, so it only shrinks.
            final served = await (ad as BannerAd).getPlatformAdSize();
            'AdSize served: ${served?.width} x ${served?.height} (slot: $slotWidth, cap: $maxHeight)'.debugPrint();
            // That await can land after unmount, where a write asserts on a disposed notifier.
            if (!context.mounted) return;
            if (served != null) adHeight.value = served.height.toDouble();
          },
          onAdImpression: (Ad ad) => AnalyticsManager.bannerImpression(placement, slotWidth),
          /// Retries with exponential backoff, capped attempts.
          onAdFailedToLoad: (ad, error) {
            'Ad: $ad failed to load: $error'.debugPrint();
            isLoadingAd.value = false;
            // A failed auto refresh reports here too while the SDK keeps refreshing.
            // So an ad that already reached the screen is left alone.
            if (adLoaded.value) return;
            ad.dispose();
            retryAttempt.value += 1;
            if (retryAttempt.value > bannerMaxRetry) return;
            final backoffSec = math.min(
              bannerRetryBaseSec * (1 << (retryAttempt.value - 1)),
              bannerRetryMaxSec,
            );
            Future.delayed(Duration(seconds: backoffSec), () {
              // loadAdBanner re-checks the plan, since premium can flip during the wait.
              if (adLoaded.value || !context.mounted) return;
              loadAdBanner(slotWidth);
            });
          },
        ),
      );
      try {
        await adBanner.load();
      } catch (e) {
        // The callbacks never fire for a failed call, so release the claim here.
        'Banner load threw: $e'.debugPrint();
        isLoadingAd.value = false;
        adBanner.dispose();
        return;
      }
      // Unmounted during the await: the cleanup ran before this ad was stored, so release it here.
      if (!context.mounted) {
        adBanner.dispose();
        return;
      }
      bannerAd.value = adBanner;
    }

    // The single gate for the ad request.
    // canRequestAds is the SDK's verdict (region, TCF, Additional Consent); do not read ConsentStatus.
    Future<void> requestAdIfAllowed(int slotWidth) async {
      // A premium user is never sent an ad request at all.
      // Hiding the widget alone would still cost them an impression request and a consent form.
      if (ref.read(planProvider).isPremium) return;
      if (isAdRequested.value) return;
      if (!await ConsentInformation.instance.canRequestAds()) return;
      // Both callers race across that await, so claim with no await in between.
      // Whoever resumes second sees the flag, and no second BannerAd is created.
      if (isAdRequested.value) return;
      isAdRequested.value = true;
      if (await initializeMobileAds() == null) {
        // Release the claim, or this slot stays empty for the rest of the screen's life.
        isAdRequested.value = false;
        return;
      }
      await loadAdBanner(slotWidth);
    }

    // The slot width is only known inside LayoutBuilder.
    // The consent flow must start once, not per layout pass, so the width goes to a ref the effect waits on.
    final slotWidthRef = useRef<int>(0);
    final hasWidth = useState(false);

    useEffect(() {
      if (!hasWidth.value) return null;
      if (isPremium) return null;
      final slotWidth = slotWidthRef.value;
      // The ad request and the consent form wait for the launch splash to go, so neither starts under it.
      Future<void> startAds() async {
        await splashHold.whenRemoved();
        if (!context.mounted) return;
        // Last session's consent is on the device, so this runs alongside the update below.
        requestAdIfAllowed(slotWidth);
        ConsentInformation.instance.requestConsentInfoUpdate(ConsentRequestParameters(
          // consentDebugSettings: ConsentDebugSettings(
          //   debugGeography: DebugGeography.debugGeographyEea,
          //   testIdentifiers: testIdentifiers,
          // ),
        ), () async {
          // The SDK decides whether a form is required, loads and presents it.
          // Doing that by hand re-implements rules Google changes.
          await ConsentForm.loadAndShowConsentFormIfRequired((formError) async {
            if (formError != null) {
              "formError: ${formError.errorCode}: ${formError.message}".debugPrint();
            }
            await requestAdIfAllowed(slotWidth);
          });
        }, (FormError error) async {
          // Do not stop on failure: consent from an earlier session can still let canRequestAds say yes.
          "error: ${error.errorCode}: ${error.message}".debugPrint();
          await requestAdIfAllowed(slotWidth);
        });
      }
      unawaited(startAds());
      "bannerAd: ${bannerAd.value}".debugPrint();
      return () => bannerAd.value?.dispose();      // Dispose ad on unmount
    }, [hasWidth.value]);

    // Premium removes the banner, so the row collapses to the height of the menu button beside it.
    if (isPremium) return const SizedBox.shrink();

    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      if (w.isFinite && w > 0 && slotWidthRef.value == 0) {
        slotWidthRef.value = w.truncate();
        // Set after this frame: hasWidth drives an effect, and flipping it during build rebuilds mid-build.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) hasWidth.value = true;
        });
      }
      // Which half of the gate below is still false when the slot stays empty
      if (kDebugMode) {
        'AdWidget gate: adLoaded=${adLoaded.value} bannerAd=${bannerAd.value != null}'.debugPrint();
      }
      // The row is as tall as the cap given to the ad, or a shorter creative would shift the layout above it.
      // The ad itself takes the height the server returned, centred in the row.
      return SizedBox(
        width: double.infinity,
        height: context.inlineBannerRowHeight(),
        // bannerAd is assigned after load returns, so onAdLoaded can fire first
        child: (adLoaded.value && bannerAd.value != null && !isTest)
            ? Align(
                alignment: Alignment.center,
                child: SizedBox(
                  width: double.infinity,
                  height: adHeight.value,
                  child: AdWidget(ad: bannerAd.value!),
                ),
              )
            : null,
      );
    });
  }
}