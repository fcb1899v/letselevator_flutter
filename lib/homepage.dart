// ===== HomePage: main elevator simulator interface =====
// State, initialization, elevator movement, door control, button handling, UI layout

import 'dart:async';
import 'ride_sounds.dart';
import 'elevator_operation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vibration/vibration.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'splash_hold.dart';
import 'common_widget.dart';
import 'extension.dart';
import 'constant.dart';
import 'plan_provider.dart';
import 'purchase_manager.dart';
import 'games_manager.dart';
import 'main.dart';
import 'menu.dart';
import 'audio_manager.dart';
import 'tts_manager.dart';
import 'promo/promo_prefs.dart';
import 'promo/promo_session.dart';

class HomePage extends HookConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {

    // --- State Management ---
    // Riverpod providers for app-wide state management
    final isShimada = ref.watch(isShimadaProvider);
    final isMenu = ref.watch(isMenuProvider);
    final isPremium = ref.watch(planProvider).isPremium;
    final floorNumbers = ref.watch(floorNumbersProvider);
    final floorStops = ref.watch(floorStopsProvider);
    final buttonShape = ref.watch(buttonShapeProvider);
    final buttonStyle = ref.watch(buttonStyleProvider);
    final backgroundStyle = ref.watch(backgroundStyleProvider);

    // --- Local State Variables ---
    // Elevator position and movement state

    // --- Manager Instances ---
    // Audio and text-to-speech managers for sound effects
    final ttsManager = useMemoized(() => TtsManager(context: context));
    final ride = useMemoized(() => RideAudio());
    final revision = useState(0);
    final car = useMemoized(() => PageOperation(min, max, 1, 1, false, ride));
    useEffect(() {
      return () {
        car.disposeOperation();
        ride.dispose();
      };
    }, [car]);
    final chimes = useMemoized(() => AudioManager());
    final audioManager = useMemoized(() => AudioManager());

    // --- Widget Instances ---
    // Common widgets and home-specific widget instances
    final common = CommonWidget(context: context);
    final home = HomeWidget(
      context: context,
      floorNumbers: floorNumbers,
      floorStops: floorStops,
      buttonStyle: buttonStyle,
      buttonShape: buttonShape
    );

    // TTS init and the first sound's load, in the background once launch settles.
    // Nothing waits on them: a first use waits on the same shared work instead
    Future<void> warmUpSound() async {
      await Future.delayed(soundWarmUpDelay);
      if (!context.mounted) return;
      "Launch: sound warm-up starts at ${launchClock.elapsedMilliseconds} ms".debugPrint();
      try {
        // One after the other, the tap sound first; the bound keeps a slow load from holding TTS
        await audioManager.warmUp(selectSound).timeout(AudioManager.warmUpWait, onTimeout: () {});
        "Launch: audio warm-up done at ${launchClock.elapsedMilliseconds} ms".debugPrint();
        final isReady = await ttsManager.warmUp();
        "Launch: TTS ready $isReady at ${launchClock.elapsedMilliseconds} ms".debugPrint();
      } catch (e) {
        "Launch: sound warm-up error: $e".debugPrint();
      }
    }

    // Games sign-in and best score, applied as each arrives; then the pending run resend
    Future<void> syncGames() async {
      try {
        await syncGamesAfterLaunch(
          onSignIn: (isSignedIn) {
            "Launch: games sign-in $isSignedIn at ${launchClock.elapsedMilliseconds} ms".debugPrint();
            if (context.mounted) ref.read(gamesSignInProvider.notifier).update(isSignedIn);
          },
          // Never lower: a challenge may have set a new best while this was pending
          onBestScore: (score) {
            "Launch: best score $score at ${launchClock.elapsedMilliseconds} ms".debugPrint();
            if (!context.mounted || score <= ref.read(bestScoreProvider)) return;
            ref.read(bestScoreProvider.notifier).update(score);
          },
        );
      } catch (e) {
        "Launch: games sync error: $e".debugPrint();
      }
      // Only with an unsent pending run; never in the launch path itself
      if (!context.mounted) return;
      try {
        await resendPendingRunAfterLaunch(() => context.mounted && ref.read(gamesSignInProvider));
      } catch (e) {
        "Launch: pending run resend error: $e".debugPrint();
      }
    }

    // Price prefetch after the splash and a delay, never in the launch path (iOS 1.5.24 launch crash).
    // The menu then opens with it.
    Future<void> prefetchPrice() async {
      if (!context.mounted || ref.read(planProvider).isPremium) return;
      "Launch: price prefetch scheduled at ${launchClock.elapsedMilliseconds} ms".debugPrint();
      try {
        await PurchaseManager.prefetchPrice();
      } catch (e) {
        "Launch: price prefetch error: $e".debugPrint();
      }
      "Launch: price answered at ${launchClock.elapsedMilliseconds} ms".debugPrint();
      // The latest answer, not the prefetch's: a refetch since may have changed it
      if (context.mounted) ref.read(planProvider.notifier).setPrice(PurchaseManager.knownPrice ?? "");
    }

    // Premium launch: check RevenueCat after the splash, so a refund removes the unlock
    Future<void> verifyPremium() async {
      await Future.delayed(pricePrefetchDelay);
      if (!context.mounted) return;
      final plan = ref.read(planProvider.notifier);
      await PurchaseManager.dropRevokedPremium(ref.read(planProvider).isPremium, () => plan.setCurrentPlan(false));
    }

    // --- Lifecycle Management ---
    // Initialize app on first build
    useEffect(() {
      WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) =>
        "Launch: first frame rasterized at ${launchClock.elapsedMilliseconds} ms".debugPrint());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // The frame is built, so the splash is released now: holding it until TTS and sign-in would leave a blank launch.
        // Not awaited: the flows below start at once, and the splash goes once 3 s have passed.
        unawaited(splashHold.removeWhenReady());
        // Independent flows: none waits on another, and each handles its own errors
        unawaited(warmUpSound());
        unawaited(syncGames());
        unawaited(prefetchPrice());
        unawaited(verifyPremium());
        unawaited(PromoSession.start(isPremium: () => ref.read(planProvider).isPremium));
      });
      return null;
    }, []);

    // Stop audio and TTS once the app is not visible; inactive (split screen, shade) keeps playing.
    // Called on the change itself: hidden and paused draw no frame, so an effect would not run
    useOnAppLifecycleStateChange((_, state) async {
      if (context.mounted) car.visibility(!notVisibleStates.contains(state));
      if (!context.mounted || !notVisibleStates.contains(state)) return;
      // Separately, so a failure in one cannot leave the other playing
      try {
        await Future.wait([audioManager.stopAudio(), chimes.stopAudio()]);
      } catch (e) {
        'Error stopping audio: $e'.debugPrint();
      }
      try {
        await ttsManager.stopTts();
      } catch (e) {
        'Error stopping TTS: $e'.debugPrint();
      }
    });


    car.arrival = () {
      unawaited(PromoPrefs.incrementRideCount());
    };
    car.redraw = () {
      if (context.mounted) revision.value++;
    };
    car.interrupt = () {
      unawaited(ttsManager.stopTts());
      unawaited(chimes.stopAudio());
    };
    car.effect = (name) async {
      final (asset, volume) = switch (name) {
        'open' => (openSound, 1.0),
        'close' => (closeSound, 1.0),
        'call' => (callSound, 1.0),
        'cancel' => (selectSound, 0.8),
        _ => (selectSound, 0.8),
      };
      final player = name == 'select' || name == 'cancel' ? audioManager : chimes;
      await player.playEffectSound(asset: asset, volume: volume);
    };
    car.speak = (key) async {
      if (!context.mounted) return;
      final sentence = switch (key) {
        'openingSound' => context.openingSound(car.counter, isShimada, car.counter == floorNumbers.last),
        'openDoor' => context.openDoor(),
        'closeDoor' => context.closeDoor(),
        'upFloor' => context.upFloor(),
        'downFloor' => context.downFloor(),
        'notStop' => context.notStop(),
        'pushNumber' => context.pushNumber(),
        'emergency' => context.emergency(),
        'return1st' => context.return1st(),
        _ => throw ArgumentError(key),
      };
      await ttsManager.speakText(sentence, true);
    };
    void buzz(bool enabled) {
      if (enabled) Vibration.vibrate(duration: vibTime, amplitude: vibAmp);
    }
    Future<void> floorSelected(int i, bool selectFlag, {bool isHallCall = false, bool vibrate = true}) async {
      buzz(vibrate);
      unawaited(ttsManager.ensureReady());
      await car.floorSelected(i, selectFlag, isHallCall: isHallCall);
    }
    Future<void> floorCanceled(int i, {bool vibrate = true}) async {
      buzz(vibrate);
      car.floorCanceled(i);
      car.refresh();
    }
    void operationLongPressEnd(int i) {
      car.opLamp[i] = false;
      car.refresh();
    }
    Future<void> pressedOpenAction(bool held, {bool vibrate = true}) async {
      buzz(vibrate);
      car.pressedOpenAction(held);
      car.refresh();
    }
    Future<void> pressedCloseAction(bool held, {bool vibrate = true}) async {
      buzz(vibrate);
      car.pressedCloseAction(held);
      car.refresh();
    }
    Future<void> pressedAlertAction(bool held, {bool vibrate = true}) async {
      buzz(vibrate);
      car.pressedAlertAction(held);
      car.refresh();
    }
    final above = List.generate(max + 1, car.selected.contains);
    final below = List.generate(1 - min, (i) => car.selected.contains(-i));
    // --- UI Layout ---
    // Main elevator interface layout with responsive design
    return Scaffold(
      backgroundColor: blackColor,
      body: Stack(alignment: Alignment.center,
        children: [
          // Background image with responsive sizing
          common.commonBackground(
            width: context.widthResponsible(),
            image: backgroundStyle.backGroundImage(),
          ),
          // Main content container with display and buttons
          Container(
            alignment: Alignment.center,
            width: context.displayWidth(),
            height: context.height(),
            child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
              // --- Display Panel ---
              // Elevator display with floor number and direction arrow
              Container(
                width: context.displayWidth(),
                height: context.displayHeight(),
                color: displayBackgroundColor[buttonStyle],
                child: Stack(alignment: Alignment.center,
                  children: [
                    if (isShimada) home.displayShimadaLogo(),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        home.displayArrow(car.counter.arrowImage(car.isMoving, car.nextFloor, buttonStyle)),
                        home.displayNumber(car.counter),
                      ]
                    )
                  ],
                ),
              ),
              // --- Operation Buttons ---
              // Open, close, and alert button row with gesture handling
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  GestureDetector(
                    onTap: () => pressedOpenAction(false),
                    onLongPress: () => pressedOpenAction(true),
                    onLongPressEnd: (_) => operationLongPressEnd(0),
                    child: home.operationButton(isShimada.operateBackGround(car.opLamp, buttonStyle)[0])
                  ),
                  GestureDetector(
                    onTap: () => pressedCloseAction(false),
                    onLongPress: () => pressedCloseAction(true),
                    onLongPressEnd: (_) => operationLongPressEnd(1),
                    child: home.operationButton(isShimada.operateBackGround(car.opLamp, buttonStyle)[1])
                  ),
                  SizedBox(width: context.operationButtonSize()),
                  GestureDetector(
                    onTap: () => pressedAlertAction(false),
                    onLongPress: () => pressedAlertAction(true),
                    onLongPressEnd: (_) => operationLongPressEnd(2),
                    child: home.operationButton(isShimada.operateBackGround(car.opLamp, buttonStyle)[2]),
                  ),
                ],
              ),
              // --- Floor Buttons Grid ---
              // Dynamic floor button grid with selection handling
              Column(children: floorNumbers.toReversedMatrix(4).asMap().entries.map((row) =>
                Column(children: [
                  SizedBox(height: context.buttonMargin()),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: row.value.asMap().entries.map((col) => Row(children: [
                      // Selects on touch: an onTap here would wait out the double-tap window first
                      Listener(
                        onPointerDown: (_) => floorSelected(col.value, floorStops.toReversedMatrix(4)[row.key][col.key]),
                        child: Semantics(
                          // Keeps the tap action that screen readers use, because the gesture detector has no onTap
                          onTap: () => floorSelected(col.value, floorStops.toReversedMatrix(4)[row.key][col.key]),
                          child: GestureDetector(
                            onLongPress: () => floorCanceled(col.value),
                            onDoubleTap: () => floorCanceled(col.value),
                            child: common.floorButtonImage(
                              image: col.value.floorButtonBackgroundImage(
                                shimada: isShimada,
                                row: row.key,
                                col: col.key,
                                up: above,
                                down: below,
                                style: buttonStyle,
                                shape: buttonShape,
                              ),
                              size: context.floorButtonSize(),
                              number: isShimada ? "": col.value.buttonNumber(col.value == floorNumbers.last),
                              fontSize: context.buttonNumberFontSize(),
                              color: col.value.floorButtonNumberColor(
                                up: above,
                                down: below,
                                style: buttonStyle,
                                shape: buttonShape,
                              ),
                              numberOffset: context.floorButtonNumberOffsetOf(buttonShape),
                            ),
                          ),
                        ),
                      ),
                    ])).toList(),
                  ),
                  if (row.key == floorNumbers.toReversedMatrix(4).length - 1) SizedBox(height: context.buttonMargin()),
                ])
              ).toList()),
              // Ad space reservation
              SizedBox(height: context.admobHeight()),
            ]),
          ),
          // --- Overlay Elements ---
          // Menu overlay when menu is active
          if (isMenu) const MenuPage(isHome: true),
          // Ad banner with menu toggle functionality
          common.commonAdBanner(
            placement: 'home',
            image: isMenu.buttonChanBackGround(),
            onTap: () async => ref.read(isMenuProvider.notifier).update(await isMenu.pressedMenu()),
            isPremium: isPremium,
          ),
        ]
      ),
    );
  }
}

// ===== HomeWidget: display widgets for the elevator interface =====
// Display arrow, display number, and Shimada logo

class HomeWidget {

  final BuildContext context;
  final List<int> floorNumbers;
  final List<bool> floorStops;
  final int buttonStyle;
  final String buttonShape;

  HomeWidget({
    required this.context,
    required this.floorNumbers,
    required this.floorStops,
    required this.buttonStyle,
    required this.buttonShape,
  });

  // --- Display Components ---
  // Direction arrow display for elevator movement indication
  Widget displayArrow(String image) => Container(
    width: context.displayArrowWidth(),
    height: context.displayArrowHeight(),
    margin: EdgeInsets.only(
      top: context.displayMargin(),
      left: context.displayMargin(),
    ),
    child: Image.asset(image),
  );

  // Floor number display with style-based formatting
  Widget displayNumber(int counter) => Container(
    alignment: Alignment.topRight,
    width: context.displayNumberWidth(),
    height: context.displayNumberHeight(),
    margin: EdgeInsets.only(
      top: context.displayNumberMargin(buttonStyle),
      right: context.displayMargin()
    ),
    child: useMemoized(() => HookBuilder(
      builder: (context) =>(buttonStyle == 0) ? Text(counter.displayNumber(counter == floorNumbers.last),
        style: TextStyle(
          color: displayNumberColor[buttonStyle],
          fontSize: context.displayNumberFontSize(),
          fontWeight: FontWeight.normal,
          fontFamily: numberFont[buttonStyle],
        ),
      ): Text.rich(textAlign: TextAlign.right,
        TextSpan(children: [
          TextSpan(
            text: counter.displayNumberHeader(counter == floorNumbers.last),
            style: TextStyle(
              color: displayNumberColor[buttonStyle],
              fontSize: context.displayNumberHeaderFontSize(),
              fontWeight: FontWeight.normal,
              fontFamily: alphabetFont[buttonStyle],
            ),
          ),
          TextSpan(
            text: " ",
            style: TextStyle(
              fontSize: context.displayNumberHeaderMargin(),
              fontFamily: numberFont[buttonStyle],
            ),
          ),
          TextSpan(
            text: "${counter.abs()}",
            style: TextStyle(
              color: displayNumberColor[buttonStyle],
              fontSize: context.displayNumberFontSize(),
              fontWeight: FontWeight.normal,
              fontFamily: numberFont[buttonStyle],
            ),
          ),
        ])
      ),
    ), [counter]),
  );

  // Shimada Electric brand logo display
  Widget displayShimadaLogo() => Container(
    margin: EdgeInsets.only(top: context.shimadaLogoTopMargin()),
    child: Image.asset(shimadaImage,
      height: context.shimadaLogoHeight(),
      color: transpDarkColor,
      colorBlendMode: BlendMode.darken,
    )
  );

  Widget operationButton(String image) => Container(
    width: context.operationButtonSize(),
    height: context.operationButtonSize(),
    margin: EdgeInsets.only(
      top: context.operationButtonMargin(),
    ),
    child: Image.asset(image),
  );
}