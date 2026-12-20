// ===== HomePage: main elevator simulator interface =====
// State, initialization, elevator movement, door control, button handling, UI layout

import 'dart:async';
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
    final counter = useState(1);
    final departureFloor = useState(1); // Floor the current ride started from
    final currentFloor = useState(1);
    final nextFloor = useState(1);
    final isMoving = useState(false);
    final isEmergency = useState(false);
    final isDoorState = useState(closedState); //[opened, closed, opening, closing]
    final isPressedOperationButtons = useState([false, false, false]);  //open, close, alert
    final isAboveSelectedList = useState(List.generate(max + 1, (_) => false));
    final isUnderSelectedList = useState(List.generate(min * (-1) + 1, (_) => false));
    final waitTime = useState(initialWaitTime);
    final openTime = useState(carCallOpenTime);

    // --- Manager Instances ---
    // Audio and text-to-speech managers for sound effects
    final ttsManager = useMemoized(() => TtsManager(context: context));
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
      if (!context.mounted || !notVisibleStates.contains(state)) return;
      // Separately, so a failure in one cannot leave the other playing
      try {
        await audioManager.stopAudio();
      } catch (e) {
        'Error stopping audio: $e'.debugPrint();
      }
      try {
        await ttsManager.stopTts();
      } catch (e) {
        'Error stopping TTS: $e'.debugPrint();
      }
    });

    // --- Elevator Movement Logic ---
    // Move elevator upward to target floor with speed calculation
    counterUp() async {
      if (!isMoving.value && isDoorState.value == closedState) {
        await Future.delayed(Duration(seconds: waitTime.value)).then((_) async {
          // The next floor may have changed during the wait, so the direction is checked again
          if (!isMoving.value && isDoorState.value == closedState && counter.value < nextFloor.value) {
            isMoving.value = true;
            departureFloor.value = counter.value;
            int count = 0;
            if (context.mounted) await ttsManager.speakText(context.upFloor(), true);
            // One floor per step, reading the next floor each time, so a changed destination is followed
            while (isMoving.value && counter.value < nextFloor.value && counter.value < max) {
              final i = counter.value + 1;
              await Future.delayed(Duration(milliseconds: i.elevatorSpeed(count, nextFloor.value)));
              if (!isMoving.value) return;
              count++;
              counter.value = (i == 0) ? 1 : i;
            }
            if (isMoving.value && (counter.value == nextFloor.value || counter.value == max)) {
              if (context.mounted) ttsManager.speakText(context.openingSound(counter.value, isShimada, counter.value == floorNumbers.last), true);
              counter.value.clearLowerFloor(isAboveSelectedList.value, isUnderSelectedList.value);
              nextFloor.value = counter.value.upNextFloor(up: isAboveSelectedList.value, down: isUnderSelectedList.value);
              currentFloor.value = counter.value;
              "currentFloor: ${currentFloor.value}, nextFloor: ${nextFloor.value}".debugPrint();
              isMoving.value = false;
              isEmergency.value = false;
              audioManager.playEffectSound(asset: openSound, volume: 1.0);
              isDoorState.value = openingState;
              unawaited(PromoPrefs.incrementRideCount());
              "isDoorState: ${isDoorState.value}".debugPrint();
            }
          }
        });
      }
    }

    // Move elevator downward to target floor with speed calculation
    counterDown() async {
      if (!isMoving.value && isDoorState.value == closedState) {
        await Future.delayed(Duration(seconds: waitTime.value)).then((_) async {
          // The next floor may have changed during the wait, so the direction is checked again
          if (!isMoving.value && isDoorState.value == closedState && counter.value > nextFloor.value) {
            isMoving.value = true;
            departureFloor.value = counter.value;
            int count = 0;
            if (context.mounted) await ttsManager.speakText(context.downFloor(), true);
            // One floor per step, reading the next floor each time, so a changed destination is followed
            while (isMoving.value && counter.value > nextFloor.value && counter.value > min) {
              final i = counter.value - 1;
              await Future.delayed(Duration(milliseconds: i.elevatorSpeed(count, nextFloor.value)));
              if (!isMoving.value) return;
              count++;
              counter.value = (i == 0) ? -1 : i;
            }
            if (isMoving.value && (counter.value == nextFloor.value || counter.value == min)) {
              if (context.mounted) ttsManager.speakText(context.openingSound(counter.value, isShimada, counter.value == floorNumbers.last), true);
              counter.value.clearUpperFloor(isAboveSelectedList.value, isUnderSelectedList.value);
              nextFloor.value = counter.value.downNextFloor(up: isAboveSelectedList.value, down: isUnderSelectedList.value);
              currentFloor.value = counter.value;
              "currentFloor: ${currentFloor.value}, nextFloor: ${nextFloor.value}".debugPrint();
              isMoving.value = false;
              isEmergency.value = false;
              audioManager.playEffectSound(asset: openSound, volume: 1.0);
              isDoorState.value = openingState;
              unawaited(PromoPrefs.incrementRideCount());
              "isDoorState: ${isDoorState.value}".debugPrint();
            }
          }
        });
      }
    }

    // --- Floor Selection Logic ---
    // Handle floor button selection with validation and movement logic
    floorSelected(int i, bool selectFlag) async {
      // A ride will speak: start the shared TTS init now if the warm-up has not
      unawaited(ttsManager.ensureReady());
      audioManager.playEffectSound(asset: selectSound, volume: 0.8);
      Vibration.vibrate(duration: vibTime, amplitude: vibAmp);
      if (!isEmergency.value) {
        if (i == counter.value) {
          if (context.mounted && !isMoving.value && i == nextFloor.value) ttsManager.speakText(context.pushNumber(), true);
        } else if (!selectFlag) {
          if (context.mounted) ttsManager.speakText(context.notStop(), true);
        } else if (i.isBehindCar(counter: counter.value, nextFloor: nextFloor.value, departureFloor: departureFloor.value, isMoving: isMoving.value)) {
          "Behind the car, not registered: $i".debugPrint();
        } else if (!i.isSelected(up: isAboveSelectedList.value, down: isUnderSelectedList.value)) {
          i.trueSelected(up: isAboveSelectedList.value, down: isUnderSelectedList.value);
          if (counter.value < i && i < nextFloor.value) nextFloor.value = i;
          if (counter.value > i && i > nextFloor.value) nextFloor.value = i;
          if (i.onlyTrue(up: isAboveSelectedList.value, down: isUnderSelectedList.value)) nextFloor.value = i;
          "nextFloor: ${nextFloor.value}".debugPrint();
          await Future.delayed(Duration(seconds: waitTime.value)).then((_) async {
            if (!isMoving.value && !isEmergency.value && isDoorState.value == closedState) {
              (counter.value < nextFloor.value) ? counterUp() :
              (counter.value > nextFloor.value) ? counterDown() :
              (context.mounted) ? ttsManager.speakText(context.pushNumber(), true): null;
            }
          });
        }
      }
    }

    // Handle floor button deselection with next floor recalculation
    // The next stop moves on to the nearest selected floor beyond it; a moving car with none keeps its stop
    floorCanceled(int i) async {
      audioManager.playEffectSound(asset: selectSound, volume: 0.8);
      Vibration.vibrate(duration: vibTime, amplitude: vibAmp);
      if (i.isSelected(up: isAboveSelectedList.value, down: isUnderSelectedList.value) && i != counter.value) {
        if (i == nextFloor.value) {
          final isUp = nextFloor.value > counter.value;
          final next = i.nearestSelectedAhead(isUp: isUp, up: isAboveSelectedList.value, down: isUnderSelectedList.value);
          // A moving car must still stop at a selected floor
          if (next == null && isMoving.value) return;
          i.falseSelected(up: isAboveSelectedList.value, down: isUnderSelectedList.value);
          // A stopped car with nothing ahead turns to a floor still selected behind it, or stays
          nextFloor.value = next ?? counter.value.nearestSelectedAhead(isUp: !isUp, up: isAboveSelectedList.value, down: isUnderSelectedList.value) ?? counter.value;
          if (next == null && nextFloor.value != counter.value) {
            await Future.delayed(Duration(seconds: waitTime.value)).then((_) {
              if (!isMoving.value && !isEmergency.value && isDoorState.value == closedState) {
                (counter.value < nextFloor.value) ? counterUp() : (counter.value > nextFloor.value) ? counterDown() : null;
              }
            });
          }
        } else {
          i.falseSelected(up: isAboveSelectedList.value, down: isUnderSelectedList.value);
        }
        "nextFloor: ${nextFloor.value}".debugPrint();
      }
    }

    // --- Door Control Logic ---
    // Functions for managing elevator door states and operations

    // Open elevator doors with state management and movement continuation
    doorsOpening() async {
      if (!isMoving.value && !isEmergency.value && isDoorState.value != openedState && isDoorState.value != openingState) {
        if (context.mounted) ttsManager.speakText(context.openDoor(), true);
        isDoorState.value = openingState;
        "isDoorState: ${isDoorState.value}".debugPrint();
        await Future.delayed(Duration(seconds: waitTime.value)).then((_) {
          if (!isMoving.value && !isEmergency.value && isDoorState.value == openingState) {
            isDoorState.value = openedState;
            "isDoorState: ${isDoorState.value}".debugPrint();
          }
        });
      }
    }

    // Close elevator doors with state management and movement continuation
    doorsClosing() async {
      if (!isMoving.value && !isEmergency.value && isDoorState.value != closedState && isDoorState.value != closingState) {
        await audioManager.playEffectSound(asset: closeSound, volume: 1.0);
        if (context.mounted) await ttsManager.speakText(context.closeDoor(), true);
        isDoorState.value = closingState;
        "isDoorState: ${isDoorState.value}".debugPrint();
        await Future.delayed(Duration(seconds: waitTime.value)).then((_) {
          if (!isMoving.value && !isEmergency.value && isDoorState.value == closingState) {
            isDoorState.value = closedState;
            "isDoorState: ${isDoorState.value}".debugPrint();
            (counter.value < nextFloor.value) ? counterUp():
            (counter.value > nextFloor.value) ? counterDown():
            (context.mounted) ? ttsManager.speakText(context.pushNumber(), true): null;
          }
        });
      }
    }

    // --- Operation Button Logic ---
    // Handle open button press with door opening logic
    pressedOpenAction(bool isLongPressed) async {
      if (!isPressedOperationButtons.value[0] && !isMoving.value) {
        audioManager.playEffectSound(asset: selectSound, volume: 0.8);
        Vibration.vibrate(duration: vibTime, amplitude: vibAmp);
        if (!isMoving.value && !isEmergency.value) {
          isPressedOperationButtons.value = isPressedOperationButtons.value.setOperationButtonLamp(true, 0);
          Future.delayed(const Duration(milliseconds: operationTime)).then((_) {
            if (!isLongPressed) isPressedOperationButtons.value = isPressedOperationButtons.value.setOperationButtonLamp(false, 0);
            doorsOpening();
          });
        }
      }
    }

    // Handle close button press with door closing logic
    pressedCloseAction(bool isLongPressed) async {
      if (!isPressedOperationButtons.value[1]) {
        audioManager.playEffectSound(asset: selectSound, volume: 0.8);
        Vibration.vibrate(duration: vibTime, amplitude: vibAmp);
        if (!isMoving.value && !isEmergency.value) {
          isPressedOperationButtons.value = isPressedOperationButtons.value.setOperationButtonLamp(true, 1);
          if (!isMoving.value && !isEmergency.value) {
            Future.delayed(const Duration(milliseconds: operationTime)).then((_) {
              if (!isLongPressed) isPressedOperationButtons.value = isPressedOperationButtons.value.setOperationButtonLamp(false, 1);
              doorsClosing();
            });
          }
        }
      }
    }

    // Handle alert button press with emergency logic and return to first floor
    pressedAlertAction(bool isLongPressed) async {
      isPressedOperationButtons.value = isPressedOperationButtons.value.setOperationButtonLamp(true, 2);
      audioManager.playEffectSound(asset: selectSound, volume: 0.8);
      Vibration.vibrate(duration: vibTime, amplitude: vibAmp);
      Future.delayed(const Duration(milliseconds: operationTime)).then((_) async {
        if (isLongPressed) {
          if (isMoving.value && !isEmergency.value && ((currentFloor.value - counter.value).abs() > 5) && ((nextFloor.value - counter.value).abs() > 5)) {
            isEmergency.value = true;
            isMoving.value = false;
            await audioManager.playEffectSound(asset: callSound, volume: 1.0);
            await Future.delayed(Duration(seconds: waitTime.value)).then((_) {
              if (context.mounted) ttsManager.speakText(context.emergency(), true);
              nextFloor.value = counter.value;
              counter.value.clearLowerFloor(isAboveSelectedList.value, isUnderSelectedList.value);
              counter.value.clearUpperFloor(isAboveSelectedList.value, isUnderSelectedList.value);
            });
            await Future.delayed(const Duration(seconds: emergencyWaitTime)).then((_) async {
              if (context.mounted) ttsManager.speakText(context.return1st(), true);
            });
            await Future.delayed(Duration(seconds: waitTime.value)).then((_) async {
              if (counter.value != 1) {
                nextFloor.value = 1;
                "nextFloor: ${nextFloor.value}".debugPrint();
                (counter.value < nextFloor.value) ? counterUp() : counterDown();
              } else {
                // Already at 1F: no arrival will clear the emergency or move the start floor, so do both here
                currentFloor.value = counter.value;
                isEmergency.value = false;
                if (context.mounted) ttsManager.speakText(context.openDoor(), true);
                isDoorState.value = openingState;
                "isDoorState: ${isDoorState.value}".debugPrint();
              }
            });
          }
        } else {
          isPressedOperationButtons.value = isPressedOperationButtons.value.setOperationButtonLamp(false, 2);
        }
      });
    }

    // --- Door State Management ---
    // Automatic door state transitions and timing management
    useEffect(() {
      if (isDoorState.value == openingState) {
        Future.delayed(Duration(seconds: waitTime.value)).then((_) {
          isDoorState.value = openedState;
          "isDoorState: ${isDoorState.value}".debugPrint();
          if (!isMoving.value && !isEmergency.value && isDoorState.value == openedState) {
            Future.delayed(Duration(seconds: openTime.value)).then((_) async => doorsClosing());
          }
        });
      } else if (isDoorState.value == closingState) {
        doorsClosing();
      }
      return null;
    }, [isDoorState.value]);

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
                        home.displayArrow(counter.value.arrowImage(isMoving.value, nextFloor.value, buttonStyle)),
                        home.displayNumber(counter.value),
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
                    onLongPressStart: (_) => isPressedOperationButtons.value = isPressedOperationButtons.value.setOperationButtonLamp(!isMoving.value && !isEmergency.value, 0),
                    onLongPressEnd:(_) => isPressedOperationButtons.value = isPressedOperationButtons.value.setOperationButtonLamp(false, 0),
                    child: home.operationButton(isShimada.operateBackGround(isPressedOperationButtons.value, buttonStyle)[0])
                  ),
                  GestureDetector(
                    onTap: () => pressedCloseAction(false),
                    onLongPress: () => pressedCloseAction(true),
                    onLongPressStart: (_) => isPressedOperationButtons.value = isPressedOperationButtons.value.setOperationButtonLamp(!isMoving.value && !isEmergency.value, 1),
                    onLongPressEnd:(_) => isPressedOperationButtons.value = isPressedOperationButtons.value.setOperationButtonLamp(false, 1),
                    child: home.operationButton(isShimada.operateBackGround(isPressedOperationButtons.value, buttonStyle)[1])
                  ),
                  SizedBox(width: context.operationButtonSize()),
                  GestureDetector(
                    onTap: () => pressedAlertAction(false),
                    onLongPress: () => pressedAlertAction(true),
                    onLongPressStart: (_) => isPressedOperationButtons.value = isPressedOperationButtons.value.setOperationButtonLamp(!isEmergency.value, 2),
                    onLongPressEnd:(_) => isPressedOperationButtons.value = isPressedOperationButtons.value.setOperationButtonLamp(false, 2),
                    child: home.operationButton(isShimada.operateBackGround(isPressedOperationButtons.value, buttonStyle)[2]),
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
                                up: isAboveSelectedList.value,
                                down: isUnderSelectedList.value,
                                style: buttonStyle,
                                shape: buttonShape,
                              ),
                              size: context.floorButtonSize(),
                              number: isShimada ? "": col.value.buttonNumber(col.value == floorNumbers.last),
                              fontSize: context.buttonNumberFontSize(),
                              color: col.value.floorButtonNumberColor(
                                up: isAboveSelectedList.value,
                                down: isUnderSelectedList.value,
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