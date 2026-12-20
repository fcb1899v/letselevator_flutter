// These shared tests run unchanged in three packages with different names.
// ignore_for_file: avoid_relative_lib_imports

// Tests the car's operation with fake time: arrivals, departures, the doors and the first-floor emergency.
import 'dart:async';

import '../lib/elevator_operation.dart';
import '../lib/operation_rules.dart' show carCallOpenTime;
import '../lib/ride_sounds.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a new speech does to the speech still playing: nothing, ends its wait at once (Android), or never ends it (iOS before the fix).
enum _Interrupt { none, completes, hangs }

/// The operation with the speech and the sounds replaced by fixed-length waits.
class _Rider with ElevatorOperation {
  _Rider([this.interrupt = _Interrupt.none]) {
    startOperation();
  }

  final _Interrupt interrupt;
  final arrivals = <DoorState>[];

  @override
  void arrived() => arrivals.add(door);
  // The speech in progress, if the interruption is simulated.
  Completer<void>? _speech;
  Timer? _speechTimer;

  // Every sound, speech and log step, in order.
  final events = <String>[];
  final ride = <String>[];
  int Function() now = () => 0;

  @override
  void playRide(RideCue cue) => ride.add('${now()} ${cue.label}');

  @override
  void stopRide() => ride.add('${now()} stop');

  // Whether someone stands in the doorway, which keeps the open doors open.
  bool occupied = false;
  @override
  bool get doorwayOccupied => occupied;

  @override
  int get initialCarFloor => 1;
  @override
  int get initialRiderFloor => 1;
  @override
  bool get initialOutside => false;

  @override
  int get bottom => -12;
  @override
  int get top => 163;
  @override
  void interruptAnnouncement() => events.add('interrupt');

  @override
  Future<void> say(String key, bool on, String Function() text) async {
    if (!on) return;
    events.add(key);
    final length = key.startsWith('opening_') ? const Duration(seconds: 4) : const Duration(seconds: 2);
    if (interrupt == _Interrupt.none) {
      await Future.delayed(length);
      return;
    }
    // The app stops the speech before every new one.
    final previous = _speech;
    _speechTimer?.cancel();
    if (interrupt == _Interrupt.completes && previous != null && !previous.isCompleted) previous.complete();
    final current = Completer<void>();
    _speech = current;
    _speechTimer = Timer(length, () {
      if (!current.isCompleted) current.complete();
    });
    await current.future;
  }

  @override
  Future<void> playSound(String name) async {
    events.add(name);
    await Future.delayed(name == 'open' ? const Duration(seconds: 2) : const Duration(seconds: 1));
  }

  @override
  void log(String s) => events.add(s);

  @override
  double floorPosition(int floor) => floor.toDouble();
}

Future<void> _elapse(WidgetTester tester, int ms) => tester.pump(Duration(milliseconds: ms));

/// Flush pending callbacks after invalidating the car's timers.
Future<void> _finish(WidgetTester tester, _Rider rider) async {
  rider.disposeOperation();
  await _elapse(tester, 120000);
}

/// Measure the first stop at 4 with millisecond precision.
Future<int> _arrivalAt4(WidgetTester tester) async {
  final rider = _Rider();
  unawaited(rider.floorSelected(4, true));
  var arrival = -1;
  for (var t = 1; t <= 600000; t++) {
    await _elapse(tester, 1);
    if (rider.counter == 4 && !rider.isMoving) {
      arrival = t;
      break;
    }
  }
  await _finish(tester, rider);
  expect(arrival, greaterThan(0), reason: 'the car never arrived at 4');
  return arrival;
}

/// Opens the doors on 1F and waits until they stand fully open.
Future<void> _openDoorsAt1(WidgetTester tester, _Rider rider) async {
  unawaited(rider.doorsOpening());
  await _elapse(tester, 10000);
  expect(rider.door, DoorState.opened, reason: 'the doors should be fully open');
}

void main() {
  for (final mode in ['tap', 'hold', 'during prompt']) {
    testWidgets('reopen at 1F after full closure by $mode and depart', (tester) async {
      final r = _Rider(_Interrupt.completes)..setDoor(DoorState.opening);
      await _elapse(tester, 9999);
      expect(r.door, DoorState.closing);
      await _elapse(tester, 1);
      expect(r.door, DoorState.closed);
      expect(r.selected, isEmpty);
      if (mode == 'during prompt') {
        await _elapse(tester, 2500);
        expect(r.events.last, 'pushNumber');
      }
      r.pressedOpenAction(mode == 'hold');
      await _elapse(tester, 2000);
      expect(r.door, DoorState.opening);
      expect(r.opLamp.first, mode == 'hold');
      if (mode == 'hold') r.opLamp[0] = false;
      await _elapse(tester, 2000);
      expect(r.door, DoorState.opened);
      await r.floorSelected(4, true);
      await _elapse(tester, 14000);
      expect(r.events, contains('MOVE up'));
      expect(r.isMoving, isTrue);
      expect(r.door, DoorState.closed);
      await _finish(tester, r);
    });
  }

  testWidgets('a superseded opening request releases the next press', (tester) async {
    final r = _Rider()..pressedOpenAction(false);
    await _elapse(tester, 500);
    r.setDoor(DoorState.closed);
    await _elapse(tester, 1500);
    expect(r.door, DoorState.closed);
    r.pressedOpenAction(false);
    await _elapse(tester, 2000);
    expect(r.door, DoorState.opening);
    await _finish(tester, r);
  });

  testWidgets('disposing during dwell cancels the pending close timer', (tester) async {
    final r = _Rider()..setDoor(DoorState.opening);
    await _elapse(tester, 2000);
    expect(r.door, DoorState.opened);
    r.disposeOperation();
    await tester.pump();
    expect(r.events, isNot(contains('close')));
  });

  testWidgets('a moving car keeps its only stop when cancellation is requested', (tester) async {
    final r = _Rider();
    unawaited(r.floorSelected(6, true));
    await _elapse(tester, 6500);
    expect(r.isMoving, isTrue);
    r.floorCanceled(6);
    expect(r.selected, contains(6));
    expect(r.nextFloor, 6);
    await _finish(tester, r);
  });

  _Rider trip(WidgetTester tester, int target, {bool outside = false}) {
    final start = tester.binding.clock.now();
    final rider = _Rider()
      ..now = (() => tester.binding.clock.now().difference(start).inMilliseconds)
      ..nextFloor = target
      ..isOutside = outside
      ..currentFloor = outside ? 8 : 1;
    unawaited(rider.counterMove(true));
    return rider;
  }

  testWidgets('Adjacent landing follows the counter', (tester) async {
    final rider = trip(tester, 2);
    await _elapse(tester, 5999);
    expect(rider.counter, 1);
    expect(rider.ride, ['4000 start', '4000 tier 1']);
    await _elapse(tester, 1);
    expect(rider.counter, 2);
    expect(rider.ride.last, '6000 landing');
    await _finish(tester, rider);
  });

  testWidgets('Long trip follows every speed boundary', (tester) async {
    final rider = trip(tester, 100);
    await _elapse(tester, 33900);
    expect(rider.ride, [
      '4000 start', '4000 tier 1', '8000 tier 2', '11000 tier 3',
      '13500 tier 4', '16000 tier 5', '21900 tier 4', '24400 tier 3',
      '26900 tier 2', '29900 tier 1', '33900 landing',
    ]);
    await _finish(tester, rider);
  });

  testWidgets('Closer request changes the next segment', (tester) async {
    final rider = trip(tester, 100);
    await _elapse(tester, 16050);
    rider.nextFloor = 23;
    await _elapse(tester, 2050);
    expect(rider.ride.sublist(rider.ride.length - 2), ['16100 tier 1', '18100 landing']);
    await _finish(tester, rider);
  });

  testWidgets('Emergency fades without landing', (tester) async {
    final rider = trip(tester, 100);
    await _elapse(tester, 16000);
    unawaited(rider.pressedAlertAction(true));
    await _elapse(tester, 1000);
    expect(rider.ride.last, '16300 stop');
    expect(rider.ride.join(), isNot(contains('landing')));
    await _finish(tester, rider);
  });

  testWidgets('Other floors remain silent outside', (tester) async {
    final rider = trip(tester, 2, outside: true);
    await _elapse(tester, 2200);
    expect(rider.ride, isEmpty);
    await _finish(tester, rider);
  });

  testWidgets('Door cues begin with motion', (tester) async {
    final start = tester.binding.clock.now();
    final rider = _Rider()..now = () => tester.binding.clock.now().difference(start).inMilliseconds;
    rider.setDoor(DoorState.opening);
    await _elapse(tester, 2000);
    rider.setDoor(DoorState.closing);
    expect(rider.ride, ['0 door open', '2000 door close']);
    await _finish(tester, rider);
  });

  testWidgets('Hall departure fades and reentry restores the tier', (tester) async {
    final rider = trip(tester, 100);
    await _elapse(tester, 5000);
    rider.changeView(true);
    await _elapse(tester, 1000);
    expect(rider.ride.last, '6000 stop');
    rider.changeView(false);
    expect(rider.ride.last, '6000 tier 1');
    await _finish(tester, rider);
  });

  for (final interrupt in _Interrupt.values) {
    testWidgets('a press on 6 around the arrival at 4 opens the doors at 4 and never leaves the car moving with them open (${interrupt.name})', (tester) async {
      final arrival = await _arrivalAt4(tester);
      // A press from 3 s before to 4 s after the arrival, every 0.25 s.
      for (var offset = -3000; offset <= 4000; offset += 250) {
        final why = 'speech interruption ${interrupt.name}, press on 6 at ${offset}ms from the arrival';
        final rider = _Rider(interrupt);
        unawaited(rider.floorSelected(4, true));
        await _elapse(tester, arrival + offset);
        unawaited(rider.floorSelected(6, true));
        for (var t = 0; t < 120000; t += 50) {
          await _elapse(tester, 50);
          expect(
            rider.isMoving && rider.door != DoorState.closed,
            isFalse,
            reason: '$why: moving with the doors ${rider.door.name} at +$t ms',
          );
        }
        expect(rider.counter, 6, reason: why);
        expect(rider.events, contains('opening_6'), reason: why);
        // The doors open at 4 before the car leaves it for 6.
        final doorOpening = rider.events.indexOf('DOOR opening');
        final firstMove = rider.events.indexOf('MOVE up');
        final secondMove = firstMove < 0 ? -1 : rider.events.indexOf('MOVE up', firstMove + 1);
        expect(secondMove, greaterThan(firstMove), reason: '$why: the car never left 4 for 6');
        expect(doorOpening, inInclusiveRange(firstMove + 1, secondMove - 1), reason: '$why: the car left 4 without opening the doors');
        await _finish(tester, rider);
      }
    });
  }

  testWidgets('a press on 2 right after the arrival at 4 is registered and the car goes to 2', (tester) async {
    final arrival = await _arrivalAt4(tester);
    for (final delayMs in [0, 500]) {
      final rider = _Rider();
      unawaited(rider.floorSelected(4, true));
      await _elapse(tester, arrival + delayMs);
      unawaited(rider.floorSelected(2, true));
      expect(rider.selected, contains(2), reason: 'press on 2 at +$delayMs ms');
      await _elapse(tester, 120000);
      expect(rider.counter, 2, reason: 'press on 2 at +$delayMs ms');
      expect(rider.events, contains('opening_2'), reason: 'press on 2 at +$delayMs ms');
      await _finish(tester, rider);
    }
  });

  testWidgets('a ride from 1 to 4 plays the sounds, speech and door steps in order', (tester) async {
    final rider = _Rider();
    unawaited(rider.floorSelected(4, true));
    await _elapse(tester, 120000);
    expect(rider.arrivals, [DoorState.opening]);
    expect(rider.events.take(10).toList(), [
      'select',
      'upFloor',
      'MOVE up',
      'open',
      'opening_4',
      'DOOR opening',
      'close',
      'closeDoor',
      'DOOR closing',
      'DOOR closed',
    ]);
    await _finish(tester, rider);
  });

  testWidgets('the emergency button on a long press brings the car back to 1F and opens the doors', (tester) async {
    final rider = _Rider();
    // Going up to 154, far from 1F and from the next floor.
    unawaited(rider.floorSelected(154, true));
    var t = 0;
    while (rider.counter < 20 && t < 120000) {
      await _elapse(tester, 10);
      t += 10;
    }
    expect(rider.isMoving, isTrue, reason: 'the car should be moving up before the emergency');
    unawaited(rider.pressedAlertAction(true));
    t = 0;
    while (!rider.events.contains('opening_1') && t < 600000) {
      await _elapse(tester, 100);
      t += 100;
    }
    expect(rider.events, contains('call'));
    expect(rider.events, contains('return1st'));
    expect(rider.events, contains('opening_1'));
    expect(rider.counter, 1);
    expect(rider.isEmergency, isFalse);
    await _finish(tester, rider);
  });

  testWidgets('someone standing in the doorway keeps the open doors open for a long time', (tester) async {
    final rider = _Rider()..occupied = true;
    await _openDoorsAt1(tester, rider);
    await _elapse(tester, 60000);
    expect(rider.door, DoorState.opened);
    expect(rider.events, isNot(contains('close')));
    expect(rider.events, isNot(contains('closeDoor')));
    expect(rider.events, isNot(contains('DOOR closing')));
    await _finish(tester, rider);
  });

  testWidgets('after the doorway clears the doors close after the open time and the car then leaves for 4', (tester) async {
    final rider = _Rider()..occupied = true;
    await _openDoorsAt1(tester, rider);
    await _elapse(tester, 60000);
    unawaited(rider.floorSelected(4, true));
    await _elapse(tester, 5000);
    expect(rider.door, DoorState.opened);
    // Released now; the doors may not start to close before the car call open time.
    rider.occupied = false;
    var t = 0;
    var closeStart = -1;
    while (t < 120000 && !(rider.counter == 4 && !rider.isMoving)) {
      await _elapse(tester, 50);
      t += 50;
      if (closeStart < 0 && rider.events.contains('close')) closeStart = t;
      if (rider.isMoving) expect(rider.door, DoorState.closed, reason: 'the car moved with the doors ${rider.door.name}');
    }
    expect(closeStart, greaterThanOrEqualTo(carCallOpenTime * 1000));
    expect(rider.events, contains('DOOR closed'));
    expect(rider.events.indexOf('DOOR closed'), lessThan(rider.events.indexOf('MOVE up')));
    expect(rider.counter, 4);
    await _finish(tester, rider);
  });

  testWidgets('someone stepping in while the close speech plays keeps the doors open until they leave', (tester) async {
    final rider = _Rider();
    // Nobody in the doorway, so the doors start to close on their own; the speech is caught below.
    unawaited(rider.doorsOpening());
    var t = 0;
    while (!rider.events.contains('closeDoor') && t < 60000) {
      await _elapse(tester, 50);
      t += 50;
    }
    expect(rider.events, contains('closeDoor'));
    rider.occupied = true;
    await _elapse(tester, 10000);
    expect(rider.door, DoorState.opened);
    expect(rider.events, isNot(contains('DOOR closing')));
    rider.occupied = false;
    await _elapse(tester, 30000);
    expect(rider.events, contains('DOOR closing'));
    expect(rider.events, contains('DOOR closed'));
    await _finish(tester, rider);
  });

  testWidgets('the close button closes the doors right after the doorway clears, without waiting for the open time', (tester) async {
    final rider = _Rider()..occupied = true;
    await _openDoorsAt1(tester, rider);
    await _elapse(tester, 5000);
    rider.occupied = false;
    await _elapse(tester, 500);
    expect(rider.door, DoorState.opened);
    expect(rider.events, isNot(contains('DOOR closing')));
    rider.pressedCloseAction(false);
    // The close sound and speech take 3 s, so the doors start to close 3.5 s after the person left.
    // Without the button they would start only after the open time and the same 3 s, 6 s after.
    await _elapse(tester, 4000);
    expect(rider.events, contains('DOOR closing'));
    await _elapse(tester, 30000);
    expect(rider.door, DoorState.closed);
    await _finish(tester, rider);
  });

  testWidgets('the close button does not close the doors while someone stands in the doorway', (tester) async {
    final rider = _Rider()..occupied = true;
    await _openDoorsAt1(tester, rider);
    rider.pressedCloseAction(false);
    await _elapse(tester, 60000);
    expect(rider.door, DoorState.opened);
    expect(rider.events, isNot(contains('closeDoor')));
    expect(rider.events, isNot(contains('DOOR closing')));
    await _finish(tester, rider);
  });

  testWidgets('a close press while the doors wait to close automatically announces the close only once', (tester) async {
    final rider = _Rider();
    unawaited(rider.doorsOpening());
    var t = 0;
    while (rider.door != DoorState.opened && t < 60000) {
      await _elapse(tester, 50);
      t += 50;
    }
    expect(rider.door, DoorState.opened);
    // The automatic close starts 3 s after the doors open, so this press comes before it.
    await _elapse(tester, 1000);
    rider.pressedCloseAction(false);
    await _elapse(tester, 60000);
    expect(rider.events.where((e) => e == 'closeDoor'), hasLength(1));
    expect(rider.events.where((e) => e == 'close'), hasLength(1));
    expect(rider.events.where((e) => e == 'DOOR closing'), hasLength(1));
    expect(rider.door, DoorState.closed);
    await _finish(tester, rider);
  });

  testWidgets('a second close press during the close speech does not repeat the speech', (tester) async {
    final rider = _Rider();
    unawaited(rider.doorsOpening());
    var t = 0;
    while (rider.door != DoorState.opened && t < 60000) {
      await _elapse(tester, 50);
      t += 50;
    }
    expect(rider.door, DoorState.opened);
    await _elapse(tester, 1000);
    rider.pressedCloseAction(false);
    t = 0;
    while (!rider.events.contains('closeDoor') && t < 60000) {
      await _elapse(tester, 50);
      t += 50;
    }
    expect(rider.events, contains('closeDoor'));
    rider.pressedCloseAction(false);
    await _elapse(tester, 60000);
    expect(rider.events.where((e) => e == 'closeDoor'), hasLength(1));
    expect(rider.events.where((e) => e == 'close'), hasLength(1));
    await _finish(tester, rider);
  });

  testWidgets('landing, chime, floor announcement and motion have separate waits', (tester) async {
    final r = trip(tester, 2);
    await _elapse(tester, 7999);
    expect(r.events, isNot(contains('open')));
    await _elapse(tester, 1);
    expect(r.events.last, 'open');
    await _elapse(tester, 2000);
    expect(r.events.last, 'opening_2');
    await _elapse(tester, 3999);
    expect(r.door, DoorState.closed);
    await _elapse(tester, 1);
    expect(r.ride.last, '14000 door open');
    await _elapse(tester, 2000);
    expect(r.door, DoorState.opened);
    unawaited(r.floorSelected(3, true));
    await _elapse(tester, 6000);
    expect(r.ride.last, '22000 door close');
    await _elapse(tester, 2000);
    expect(r.door, DoorState.closed);
    await _elapse(tester, 3999);
    expect(r.events.last, 'DOOR closed');
    await _elapse(tester, 1);
    expect(r.events.last, 'upFloor');
    await _elapse(tester, 2000);
    expect(r.ride, contains('30000 start'));
    await _finish(tester, r);
  });

  for (final elapsed in [2500, 3500, 4500]) {
    testWidgets('open after $elapsed ms renews the dwell and cancels any warning', (tester) async {
      final r = _Rider()..setDoor(DoorState.opening);
      await _elapse(tester, 2000 + elapsed);
      r.pressedOpenAction(false);
      expect(r.events.contains('interrupt'), elapsed >= 3000);
      await _elapse(tester, 2999);
      expect(r.door, DoorState.opened);
      expect(r.events.where((e) => e == 'close').length, elapsed >= 3000 ? 1 : 0);
      await _elapse(tester, 1);
      expect(r.events.last, 'close');
      expect(r.ride, hasLength(1));
      await _finish(tester, r);
    });
  }

  testWidgets('open reverses motion immediately and prevents stale departure', (tester) async {
    final r = _Rider()..nextFloor = 2..setDoor(DoorState.opening);
    await _elapse(tester, 8500);
    expect(r.door, DoorState.closing);
    r.pressedOpenAction(false);
    expect(r.door, DoorState.opening);
    expect(r.events.last, 'openDoor');
    await _elapse(tester, 6000);
    expect(r.events, isNot(contains('upFloor')));
    await _finish(tester, r);
  });

  testWidgets('a short close warning supersedes unfinished opening', (tester) async {
    final r = _Rider()..isOutside = true..currentFloor = 3..setDoor(DoorState.opening);
    await _elapse(tester, 500);
    r.pressedCloseAction(false);
    await _elapse(tester, 1500);
    expect(r.door, DoorState.closing);
    await _elapse(tester, 500);
    expect(r.door, DoorState.closed);
    expect(r.ride, isEmpty);
    await _finish(tester, r);
  });

  testWidgets('a hall call gives five full seconds after opening', (tester) async {
    final r = _Rider()..changeView(true)..pressedWaitUp();
    await _elapse(tester, 8999);
    expect(r.door, DoorState.opened);
    expect(r.events, isNot(contains('close')));
    await _elapse(tester, 1);
    expect(r.events.last, 'close');
    await _finish(tester, r);
  });

  testWidgets('first-floor emergency waits for the alarm, inspection and return speech', (tester) async {
    final r = _Rider()
      ..currentFloor = -10
      ..nextFloor = 20
      ..isMoving = true
      ..selected.add(20);
    unawaited(r.pressedAlertAction(true));
    await _elapse(tester, 3300);
    expect(r.events.last, 'emergency');
    await _elapse(tester, 2000);
    expect(r.selected, isEmpty);
    await _elapse(tester, 9999);
    expect(r.events.last, 'emergency');
    await _elapse(tester, 1);
    expect(r.events.last, 'return1st');
    await _elapse(tester, 6000);
    expect(r.events.last, 'open');
    expect(r.arrivals, isEmpty);
    await _elapse(tester, 4000);
    expect(r.arrivals, [DoorState.opening]);
    expect(r.door, DoorState.opening);
    await _finish(tester, r);
  });

  testWidgets('reopening after full closure cancels the pending direction', (tester) async {
    final r = _Rider()
      ..nextFloor = 2
      ..setDoor(DoorState.opened);
    unawaited(r.doorsClosing());
    await _elapse(tester, 7500);
    r.pressedOpenAction(false);
    await _elapse(tester, 1999);
    expect(r.door, DoorState.closed);
    expect(r.events, isNot(contains('upFloor')));
    await _elapse(tester, 1);
    expect(r.door, DoorState.opening);
    await _finish(tester, r);
  });
}
