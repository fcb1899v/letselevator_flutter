// ===== MenuPage: main menu interface =====
// State, initialization, menu navigation, saved settings, external links, UI layout

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:vibration/vibration.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'analytics_manager.dart';
import 'common_widget.dart';
import 'games_manager.dart';
import 'audio_manager.dart';
import 'buttons.dart';
import 'extension.dart';
import 'constant.dart';
import 'main.dart';
import 'homepage.dart';
import 'plan_provider.dart';
import 'premium_page.dart';
import 'promo/promo_banner.dart';
import 'promo/promo_card_text.dart';
import 'promo/promo_config.dart';
import 'promo/promo_layout.dart';
import 'promo/promo_prefs.dart';
import 'promo/promo_session.dart';
import 'purchase_manager.dart';
import 'settings.dart';

class MenuPage extends HookConsumerWidget {
  final bool isHome;
  const MenuPage({super.key, required this.isHome});

  @override
  Widget build(BuildContext context, WidgetRef ref) {

    // --- State Management ---
    // Riverpod providers for app-wide state
    final isShimada = ref.watch(isShimadaProvider);
    final isGamesSignIn = ref.watch(gamesSignInProvider);
    final isPremium = ref.watch(planProvider).isPremium;

    // --- Local State Variables ---
    // Loading state and app lifecycle management
    final isLoadingData = useState(false);
    // Set when the user closes the notice; the notice stays away until the next session
    final dismissed = useState(false);
    // null until the close count and the day are read; the notice waits for it
    final noticeAllowed = useState<bool?>(null);
    // Watched, so a prefetch that lands while the menu is open brings the tile in
    final storePrice = ref.watch(planProvider).priceString;
    final hasPurchase = !isPremium && storePrice.isNotEmpty;

    // --- Manager Instances ---
    // Audio manager for sound effects
    final audioManager = useMemoized(() => AudioManager());

    // --- Widget Instances ---
    // Common widgets and menu-specific widget instances
    final common = CommonWidget(context: context);
    final menu = MenuWidget(context: context);

    // --- Initialization Functions ---
    // Initialize games sign-in and best score data
    initState() async {
      isLoadingData.value = true;
      try {
        ref.read(gamesSignInProvider.notifier).update(await gamesSignIn(isGamesSignIn));
        ref.read(bestScoreProvider.notifier).update(await getBestScore(isGamesSignIn));
        isLoadingData.value = false;
      } catch (e) {
        "Error: $e".debugPrint();
        isLoadingData.value = false;
      }
    }

    // --- Lifecycle Management ---
    // Initialize app on first build
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await initState();
        // Reuses the home screen's prefetch, or joins it if the menu opened first
        if (ref.read(planProvider).isPremium) return;
        final price = await PurchaseManager.loadPrice();
        if (!context.mounted) return;
        ref.read(planProvider.notifier).setPrice(price ?? "");
      });
      return null;
    }, []);

    // Reads the close count and the day each time the menu opens, before the notice is built
    useEffect(() {
      // A failed read keeps the notice away: the menu never waits on it
      PromoPrefs.adventureNoticeAllowed().then((allowed) {
        if (context.mounted) noticeAllowed.value = allowed;
      }, onError: (_) {
        if (context.mounted) noticeAllowed.value = false;
      });
      return null;
    }, []);

    // Stop audio once the app is not visible (hidden/paused/detached), on the change itself.
    // Those states draw no frame, so an effect would not run.
    useOnAppLifecycleStateChange((_, state) {
      if (context.mounted && notVisibleStates.contains(state)) audioManager.stopAudio();
    });

    // --- Data Persistence ---
    // Retrieve saved floor numbers, stops, and button style settings
    getSavedData(bool isShimada) async {
      final prefs = await SharedPreferences.getInstance();
      final savedFloorNumbers = normalizedFloorNumbers(
        "numbersKey".getSharedPrefListInt(prefs, initialFloorNumbers));
      final savedFloorStops = normalizedFloorStops(
        "stopsKey".getSharedPrefListBool(prefs, initialFloorStops));
      final savedButtonStyle = "buttonStyleKey".getSharedPrefInt(prefs, initialButtonStyle);
      ref.read(floorNumbersProvider.notifier).update(isShimada ? shimadaFloorNumbers : savedFloorNumbers);
      ref.read(floorStopsProvider.notifier).update(isShimada ? initialFloorStops : savedFloorStops);
      ref.read(buttonStyleProvider.notifier).update(isShimada ? 0 : savedButtonStyle);
    }

    // --- Premium Purchase --- the fifth menu button

    /// Run the purchase or restore flow and report the result to the user
    Future<void> runPurchase({required bool isRestore}) async {
      isLoadingData.value = true;
      try {
        final purchased = await PurchaseManager.buyPremium(
          isRestore: isRestore,
          source: "menu",
        );
        if (!context.mounted) return;
        if (purchased) {
          await ref.read(planProvider.notifier).setCurrentPlan(true);
          if (!context.mounted) return;
          common.commonSnackBar(context.premiumThanks());
        } else if (isRestore) {
          common.commonSnackBar(context.premiumRestoreFailed());
        }
      } catch (e) {
        "Purchase error: $e".debugPrint();
        // Nothing to sell is not a failed purchase.
        // The reviewer sees this one while the product is still attached to the submission.
        if (context.mounted) {
          common.commonSnackBar((e is StoreUnavailableException)
            ? context.premiumUnavailable()
            : context.premiumFailed());
        }
      } finally {
        isLoadingData.value = false;
      }
    }

    /// Open the purchase page.
    /// The price is fetched again, since an offering or the network can drop meanwhile; with none, the tile goes and the tap is answered
    Future<void> openUpgrade() async {
      isLoadingData.value = true;
      final price = await PurchaseManager.fetchPrice();
      if (!context.mounted) return;
      isLoadingData.value = false;
      ref.read(planProvider.notifier).setPrice(price ?? "");
      if (price == null) {
        common.commonSnackBar(context.premiumUnavailable());
        return;
      }
      await AnalyticsManager.upgradeOffered("menu");
      if (!context.mounted) return;
      context.pushPage(PremiumPage(
        price: price,
        onBuy: () => runPurchase(isRestore: false),
        onRestore: () => runPurchase(isRestore: true),
        isPremium: () => ref.read(planProvider).isPremium,
      ));
    }

    // --- Menu Navigation Logic ---
    // Process menu button clicks with sound effects and navigation
    pressedMenuLink(int i) async {
      audioManager.playEffectSound(asset: selectSound, volume: 0.8);
      Vibration.vibrate(duration: vibTime, amplitude: vibAmp);
      if (i == 0) {
        // Toggle Shimada mode and return to home
        await getSavedData(!isShimada);
        ref.read(isShimadaProvider.notifier).update(!isShimada);
        if (context.mounted) context.pushFadeReplacement(HomePage());
      } else if (i == 1) {
        // Navigate to buttons page or show leaderboard
        await getSavedData(false);
        ref.read(isShimadaProvider.notifier).update(true);
        (!isHome && isGamesSignIn) ? await gamesShowLeaderboard(isGamesSignIn):
        (context.mounted) ? context.pushFadeReplacement(ButtonsPage()): null;
      } else if (i == 2) {
        // Navigate to settings page
        await getSavedData(false);
        ref.read(isShimadaProvider.notifier).update(true);
        if (context.mounted) context.pushFadeReplacement(SettingsPage());
      } else if (i == 3) {
        // Return to home and launch external link
        await getSavedData(false);
        ref.read(isShimadaProvider.notifier).update(false);
        if (context.mounted) context.pushFadeReplacement(HomePage());
        if (context.mounted) launchUrl(Uri.parse(context.shimaxLink()));
      } else if (i == 4) {
        // The purchase page keeps the menu underneath, so the menu stays open
        await openUpgrade();
        return;
      }
      ref.read(isMenuProvider.notifier).update(false);
    }

    // --- UI Layout ---
    // Every height of the notice's column comes from PromoLayout; the widgets below only place them.
    final menuRows = context.menuButtons(isHome, isShimada, isGamesSignIn, hasPurchase);
    final padBottom = MediaQuery.viewPaddingOf(context).bottom;
    final layout = PromoLayout(
      screenWidth: context.width(),
      screenHeight: context.height(),
      topInset: MediaQuery.paddingOf(context).top,
      // The card's formula: the ad height while unpaid, the paid bottom row when premium
      bottomRowHeight: isPremium
        ? 0.075 * (context.height() < 1000 ? context.height() : 1000) + padBottom
        : context.admobHeight(),
    );
    // The bottom row the menu draws; the difference from the formula goes into the gaps around the card
    final bottomRow = isPremium
      ? context.operationButtonSize() + padBottom
      : context.inlineBannerRowHeight();

    // One row of tiles: three with a gap of 0.06u, or two with 0.06u on each side (the same spots as the NEO grid)
    Widget tileRow(List<String> row, int rowIndex) {
      final gap = context.menuButtonGap();
      final tiles = [
        for (final col in row.asMap().entries)
          GestureDetector(
            onTap: () => pressedMenuLink(menuTileIndex(menuRows, rowIndex, col.key)),
            child: SizedBox(
              width: context.menuButtonSize(),
              height: context.menuButtonSize(),
              child: Image.asset(col.value),
            ),
          ),
      ];
      return Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: row.length == 3
          ? [
              tiles[0],
              SizedBox(width: gap),
              tiles[1],
              SizedBox(width: gap),
              tiles[2],
            ]
          : [
              for (final tile in tiles)
                Padding(padding: EdgeInsets.symmetric(horizontal: gap), child: tile),
            ],
      );
    }

    // The tile grid; [rowGap] is g with the notice, and 0.04 times the height without it
    Widget tileGrid(double rowGap) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in menuRows.asMap().entries) ...[
          if (row.key > 0) SizedBox(height: rowGap),
          tileRow(row.value, row.key),
        ],
      ],
    );

    return Scaffold(
      backgroundColor: blackColor,
      appBar: menu.menuAppBar(),
      // bottom is left out: HomePage draws its banner outside its own SafeArea.
      // The ad space this page reserves has to line up with it.
      body: SafeArea(
        bottom: false,
        child: Stack(alignment: Alignment.topCenter,
          children: [
            // Background image with responsive sizing
            common.commonBackground(
              width: context.width(),
              image: backgroundStyleList[0].backGroundImage(),
            ),
            // Main content: the grid, the notice in the free strip under it, the links and the bottom row
            Column(children: [
              Expanded(child: ListenableBuilder(
                listenable: Listenable.merge([PromoSession.adventureInstalled, PromoSession.installedChecked]),
                builder: (_, _) {
                  // The card is built only once every condition is known and met, so it is never built and then removed.
                  // The installed check must have ended; it runs after the Remote Config fetch.
                  final showCard = PromoSession.platformEnabled()
                      && PromoSession.installedChecked.value
                      && PromoConfig.menuEnabled
                      && !PromoSession.adventureInstalled.value
                      && !dismissed.value
                      && noticeAllowed.value == true;
                  final plan = showCard
                      ? planPromoCard(
                          layout: layout,
                          lang: context.lang(),
                          fontFamily: context.font(),
                          heading: context.promoHeading(),
                          body: context.promoBody(),
                          bodyShort: context.promoBodyShort(),
                        )
                      : const PromoCardPlan(showCard: false);
                  if (!plan.showCard) {
                    return Center(child: tileGrid(0.04 * context.height()));
                  }
                  // The column keeps the card's slot, so the grid and the bands stay put.
                  // The banner is laid over it, starting the close area's overhang above the slot.
                  final gapAboveCard = layout.gap + layout.remainder / 2;
                  final cardTop = layout.gap + layout.gridHeight + gapAboveCard;
                  return Stack(fit: StackFit.expand, children: [
                    Column(children: [
                      SizedBox(height: layout.gap),
                      tileGrid(layout.gap),
                      SizedBox(height: gapAboveCard),
                      SizedBox(height: layout.cardHeight),
                      const Expanded(child: SizedBox.shrink()),
                    ]),
                    Positioned(
                      top: cardTop - layout.closeAreaOverhang,
                      left: 0,
                      right: 0,
                      child: Center(child: PromoMenuBanner(
                        key: const ValueKey('promoMenuBanner'),
                        layout: layout,
                        plan: plan,
                        isPremium: isPremium,
                        patterns: PromoConfig.videoPatterns,
                        firstPattern: PromoSession.nextPattern ?? PromoConfig.videoPatterns.first,
                        stillOnly: !PromoConfig.videoEnabled,
                        onNextPattern: (p) => PromoSession.nextPattern = p,
                        onDismiss: () => dismissed.value = true,
                      )),
                    ),
                  ]);
                },
              )),
              // --- Bottom Navigation Links ---
              // External links and social media navigation, in the band PromoLayout gives
              SizedBox(
                height: layout.bottomLinkBandHeight,
                child: menu.menuBottomLinks(),
              ),
              // Space for what HomePage draws over this page.
              // The banner's fixed ceiling, or the menu button plus its inset once premium removes the banner.
              Container(
                color: blackColor,
                height: bottomRow,
              ),
            ]),
            // --- Overlay Elements ---
            // Loading indicator during data initialization
            if (isLoadingData.value) common.commonCircularProgressIndicator(),
          ]
        ),
      ),
    );
  }
}

// ===== MenuWidget: menu interface components =====
// AppBar with title, and bottom links to external resources

class MenuWidget {

  final BuildContext context;

  MenuWidget({
    required this.context,
  });

  // --- AppBar Component ---
  // Menu header with responsive title and styling
  AppBar menuAppBar() => AppBar(
    toolbarHeight: context.menuAppBarHeight(),
    backgroundColor: blackColor,
    centerTitle: true,
    shadowColor: darkBlackColor,
    iconTheme: IconThemeData(color: whiteColor),
    title: Text(context.menu(),
      style: TextStyle(
        color: whiteColor,
        fontSize: context.menuAppBarFontSize(),
        fontFamily: context.font(),
      ),
    ),
  );

  /// A plain Row, not a BottomNavigationBar: the bar added its own padding under the labels, which left a gap above the ad banner.
  /// There is always something reserved below this row, so it never takes the system inset itself
  Widget menuBottomLinks() => Container(
    color: blackColor,
    // Top and bottom get the same padding, a fraction of the menu unit.
    padding: EdgeInsets.symmetric(vertical: context.menuLinksPadding()),
    // The bar clamped text scaling and ellipsized; without both, a large system font overflows the row.
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.0,
      child: Row(
        // Expanded, as the bar's tiles were: the whole share is tappable
        children: List.generate(context.linkLogos().length, (i) => Expanded(
          child: Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => launchUrl(Uri.parse(context.linkLinks()[i])),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: context.menuLinksLogoSize(),
                    height: context.menuLinksLogoSize(),
                    child: Image.asset(context.linkLogos()[i], fit: BoxFit.contain),
                  ),
                  SizedBox(height: context.menuLinksTitleMargin()),
                  // One line is 1.42 times the font size, the height the band gives it
                  SizedBox(
                    height: context.menuLinksTitleSize() * 1.42,
                    child: Text(
                      context.linkTitles()[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: lampColor,
                        fontSize: context.menuLinksTitleSize(),
                        fontWeight: FontWeight.bold,
                        height: 1.42,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        )),
      ),
    ),
  );
}
