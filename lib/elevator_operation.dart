import 'dart:async';

import 'operation_rules.dart';
import 'ride_sounds.dart';

export 'operation_rules.dart' show DoorState, doorTravel;

mixin ElevatorOperation {
  int get bottom;
  int get top;
  String label(int floor) => '$floor';
  String line(String key) => key;
  void interruptAnnouncement();
  void refresh() {}
  void stepStarted(bool up, int ms) {}
  void stepEnded() {}
  void arrived() {}
  bool active = true;
  int _cycle = 0;
  int _openLamp = 0;
  bool _openingRequest = false;
  bool _closingAnnounced = false;
  bool _valid(int id) => active && id == _cycle;
  final _waits = <Timer, Completer<void>>{};

  void disposeOperation() {
    active = false;
    _cycle++;
    _openingRequest = _closingAnnounced = isArriving = isMoving = false;
    for (final entry in _waits.entries) {
      entry.key.cancel();
      entry.value.complete();
    }
    _waits.clear();
  }

  int get initialCarFloor;
  int get initialRiderFloor;
  bool get initialOutside;

  // Forwarded to the page: the speech and sound playback, the log, and the floor's position.
  Future<void> say(String key, bool on, String Function() text);
  void playRide(RideCue cue);
  void stopRide();

  RideCue? _running;
  RideCue? _audible;

  void syncRide() {
    final cue = soundOn ? _running : null;
    if (cue == _audible) return;
    _audible = cue;
    if (cue == null) {
      stopRide();
    } else {
      playRide(cue);
    }
  }

  void suspendRide() {
    _audible = null;
  }

  Future<void> playSound(String name);
  void log(String s);
  double floorPosition(int floor);

  // The car's position in floor indexes (0 = lowest floor); fractional while travelling.
  late double carPos;
  // The travel segment in progress: from and to floor indexes, start time, and duration.
  ({double from, double to, DateTime start, Duration dur})? segment;

  late int counter; // the car's floor
  late int departureFloor;
  late int currentFloor; // the rider's floor
  late int nextFloor;
  late bool isOutside;
  bool isMoving = false, isEmergency = false;
  DoorState door = DoorState.closed;
  final selected = <int>{};
  bool isWaitingUp = false, isWaitingDown = false;
  // Whether the car stopped for a hall call, which keeps the doors open longer.
  bool isHallCallStop = false;
  String nextDirection = 'none';
  // Lamps of the open, close and emergency buttons.
  final opLamp = [false, false, false];
  // True from the arrival until the doors start to open, while the arrival sound and speech play.
  bool isArriving = false;
  /// Whether someone stands in the doorway, which keeps the doors open; the page overrides this.
  bool get doorwayOccupied => false;

  /// Sets the car and the rider to their start floors; the page calls this first in initState.
  void startOperation() {
    carPos = floorPosition(initialCarFloor);
    counter = initialCarFloor;
    departureFloor = initialCarFloor;
    currentFloor = initialRiderFloor;
    nextFloor = initialCarFloor;
    isOutside = initialOutside;
  }

  Duration get waitTime => Duration(seconds: (isOutside && counter != currentFloor) ? 0 : initialWaitTime);
  // The doors stay open 5 s after a hall call stop and 3 s after a car call stop.
  Duration get openTime => Duration(seconds: isHallCallStop ? hallCallOpenTime : carCallOpenTime);
  // Car sounds and announcements are heard inside, or outside when the car is at the rider's floor.
  bool get soundOn => !isOutside || currentFloor == counter;

  Future<void> delay(Duration d) {
    refresh();
    if (!active) return Future<void>.value();
    final done = Completer<void>();
    late final Timer timer;
    timer = Timer(d, () {
      _waits.remove(timer);
      done.complete();
    });
    _waits[timer] = done;
    return done.future;
  }

  /// The next floor is read at every step, so a destination changed on the way is followed.
  Future<void> counterMove(bool up) async {
    // No departure while the doors are not yet open after an arrival.
    final id = _cycle;
    if (!active || _openingRequest || isMoving || door != DoorState.closed || isArriving) return;
    await delay(waitTime);
    // The next floor may have changed during the wait, so the direction is checked again.
    // No departure while the arrival sound and speech play before the doors open.
    if (!_valid(id) || isMoving || door != DoorState.closed || isArriving || (up ? counter >= nextFloor : counter <= nextFloor)) {
      return;
    }
    isMoving = true;
    isHallCallStop = false;
    departureFloor = counter;
    var count = 0;
    refresh();
    await say(up ? 'upFloor' : 'downFloor', soundOn, () => line(up ? 'upFloor' : 'downFloor'));
    if (!_valid(id) || !isMoving) return;
    log(up ? 'MOVE up' : 'MOVE down');
    while (isMoving &&
        door == DoorState.closed &&
        (up ? counter < nextFloor && counter < top : counter > nextFloor && counter > bottom)) {
      final step = up ? (counter + 1 == 0 ? 1 : counter + 1) : (counter - 1 == 0 ? -1 : counter - 1);
      final dur = Duration(milliseconds: (up ? counter + 1 : counter - 1).elevatorSpeed(count, nextFloor));
      if (count == 0 && soundOn) playRide(RideCue.start);
      _running = switch (dur.inMilliseconds) {
        2000 => RideCue.one,
        1000 => RideCue.two,
        500 => RideCue.three,
        250 => RideCue.four,
        _ => RideCue.five,
      };
      syncRide();
      segment = (from: floorPosition(counter), to: floorPosition(step), start: DateTime.now(), dur: dur);
      stepStarted(up, dur.inMilliseconds);
      await delay(dur);
      if (!_valid(id) || !isMoving) return;
      stepEnded();
      count++;
      segment = null;
      counter = step;
      carPos = floorPosition(counter);
    }
    _running = null;
    if (isMoving && soundOn && door == DoorState.closed && counter == nextFloor) {
      _audible = null;
      playRide(RideCue.landing);
    } else {
      syncRide();
    }
    if (!(isMoving && door == DoorState.closed && (counter == nextFloor || counter == (up ? top : bottom)))) return;
    await delay(waitTime);
    if (!_valid(id) || !isMoving) return;
    isHallCallStop = isOutside && counter == currentFloor && (isWaitingUp || isWaitingDown);
    up ? counter.clearLowerFloor(selected) : counter.clearUpperFloor(selected);
    nextFloor = up ? counter.upNextFloor(selected, bottom, top) : counter.downNextFloor(selected, bottom, top);
    if (!isOutside) currentFloor = counter;
    if (isOutside && counter == currentFloor) {
      isWaitingUp = false;
      isWaitingDown = false;
    }
    if (isEmergency) {
      await delay(waitTime);
      if (!_valid(id)) return;
      isEmergency = false;
    }
    isArriving = true;
    isMoving = false;
    refresh();
    if (soundOn) await playSound('open');
    if (!_valid(id)) return;
    await say('opening_${label(counter)}', soundOn, () => line('openingSound'));
    if (!_valid(id)) return;
    isArriving = false;
    setDoor(DoorState.opening);
    arrived();
  }

  Future<void> floorSelected(int i, bool selectFlag, {bool isHallCall = false}) async {
    unawaited(playSound('select'));
    if (!active || isEmergency || i < bottom || i > top || i == 0) return;
    if ((isMoving || isArriving || _closingAnnounced || _openingRequest) && (i == counter || !selectFlag)) return;
    if (i == counter) {
      if (!isMoving && i == nextFloor) await say('pushNumber', true, () => line('pushNumber'));
    } else if (!selectFlag) {
      await say('notStop', true, () => line('notStop'));
    } else if (!isHallCall &&
        i.isBehindCar(counter: counter, nextFloor: nextFloor, departureFloor: departureFloor, isMoving: isMoving)) {
      return;
    } else if (!selected.contains(i)) {
      selected.add(i);
      if (counter < i && i < nextFloor) nextFloor = i;
      if (counter > i && i > nextFloor) nextFloor = i;
      if (i.onlyTrue(selected)) {
        nextFloor = i;
        if (!isOutside) nextDirection = counter < nextFloor ? 'up' : 'down';
      }
      refresh();
      if (isMoving || isArriving || door != DoorState.closed || _openingRequest) return;
      final id = _cycle;
      await delay(waitTime);
      if (!_valid(id) || isMoving || isArriving || door != DoorState.closed) return;
      if (counter < nextFloor) {
        counterMove(true);
      } else if (counter > nextFloor) {
        counterMove(false);
      } else {
        await say('pushNumber', soundOn, () => line('pushNumber'));
      }
    }
  }

  void floorCanceled(int i) {
    unawaited(playSound('cancel'));
    if (isEmergency || !selected.contains(i) || i == counter) return;
    if (i == nextFloor) {
      final isUp = nextFloor > counter;
      final next = i.nearestSelectedAhead(isUp, selected, bottom, top);
      if (next == null && isMoving) return;
      selected.remove(i);
      // A stopped car with nothing ahead turns to a floor still selected behind it, or stays.
      nextFloor = next ?? counter.nearestSelectedAhead(!isUp, selected, bottom, top) ?? counter;
      if (!isMoving && door == DoorState.closed && !_openingRequest && !isArriving && !isEmergency) {
        final id = ++_cycle;
        delay(waitTime).then((_) {
          if (_valid(id) && !isMoving && !isEmergency && door == DoorState.closed && counter != nextFloor) counterMove(counter < nextFloor);
        });
      }
    } else {
      selected.remove(i);
    }
  }

  // Door motion and dwell have separate deadlines.
  void setDoor(DoorState s) {
    final id = ++_cycle;
    final changed = door != s;
    door = s;
    if (changed && soundOn) {
      if (s == DoorState.opening) playRide(RideCue.open);
      if (s == DoorState.closing) playRide(RideCue.close);
    }
    log('DOOR ${s.name}');
    refresh();
    if (s != DoorState.opening) return;
    delay(doorTravel).then((_) {
      if (!_valid(id) || door != DoorState.opening) return;
      door = DoorState.opened;
      refresh();
      if (!_closingAnnounced) unawaited(_hold());
    });
  }

  Future<void> _hold() async {
    final id = ++_cycle;
    while (doorwayOccupied) {
      await delay(const Duration(milliseconds: 200));
      if (!_valid(id)) return;
    }
    await delay(openTime);
    if (_valid(id) && door == DoorState.opened) await doorsClosing();
  }

  Future<void> doorsOpening() async {
    if (!active || isMoving || isEmergency || isArriving || _openingRequest) return;
    if (_closingAnnounced) {
      _closingAnnounced = false;
      interruptAnnouncement();
    }
    if (door == DoorState.opened) {
      unawaited(_hold());
      return;
    }
    if (door == DoorState.opening) return;
    if (door == DoorState.closing) {
      setDoor(DoorState.opening);
      unawaited(say('openDoor', soundOn, () => line('openDoor')));
      return;
    }
    final id = ++_cycle;
    _openingRequest = true;
    try {
      await say('openDoor', soundOn, () => line('openDoor'));
    } finally {
      _openingRequest = false;
    }
    if (!_valid(id)) return;
    setDoor(DoorState.opening);
  }

  int _announcement = 0;
  Future<void> doorsClosing() async {
    if (!active || isEmergency) return;
    if ((isWaitingUp || isWaitingDown) && !selected.contains(currentFloor)) {
      unawaited(floorSelected(currentFloor, true, isHallCall: true));
    }
    if (isMoving || isArriving || _closingAnnounced || door == DoorState.closed || door == DoorState.closing) return;
    if (doorwayOccupied) {
      if (door == DoorState.opened) unawaited(_hold());
      return;
    }
    final ticket = ++_announcement;
    _closingAnnounced = true;
    bool current() => active && ticket == _announcement && _closingAnnounced;
    if (soundOn) await playSound('close');
    if (!current()) return;
    await say('closeDoor', soundOn, () => line('closeDoor'));
    if (!current()) return;
    _closingAnnounced = false;
    if (doorwayOccupied) {
      if (door == DoorState.opened) unawaited(_hold());
      return;
    }
    setDoor(DoorState.closing);
    final closing = _cycle;
    await delay(doorTravel);
    if (!_valid(closing)) return;
    setDoor(DoorState.closed);
    final closed = _cycle;
    await delay(waitTime);
    if (!_valid(closed) || isMoving || isEmergency) return;
    if (counter != nextFloor) {
      unawaited(counterMove(counter < nextFloor));
    } else {
      await say('pushNumber', soundOn, () => line('pushNumber'));
    }
    if (_valid(closed) && isOutside && counter != nextFloor && !isWaitingDown && !isWaitingUp) nextDirection = 'none';
    refresh();
  }

  void pressedOpenAction(bool isLongPressed) {
    if (!active || isMoving || isEmergency || isArriving) return;
    unawaited(playSound('select'));
    final lamp = ++_openLamp;
    opLamp[0] = true;
    delay(operationTime).then((_) {
      if (!active || lamp != _openLamp) return;
      if (!isLongPressed) opLamp[0] = false;
      refresh();
    });
    unawaited(doorsOpening());
  }

  void pressedCloseAction(bool isLongPressed) {
    if (opLamp[1] || isMoving || isEmergency || isArriving) return;
    unawaited(playSound('select'));
    opLamp[1] = true;
    delay(operationTime).then((_) {
      if (!active) return;
      if (!isLongPressed) opLamp[1] = false;
      refresh();
    });
    unawaited(doorsClosing());
  }

  Future<void> pressedAlertAction(bool isLongPressed) async {
    opLamp[2] = true;
    unawaited(playSound('select'));
    final press = _cycle;
    await delay(operationTime);
    if (!active) return;
    if (!isLongPressed) {
      opLamp[2] = false;
      refresh();
      return;
    }
    if (!_valid(press) || !(isMoving && !isEmergency && (currentFloor - counter).abs() > 5 && (nextFloor - counter).abs() > 5)) return;
    final id = ++_cycle;
    segment = null;
    carPos = floorPosition(counter);
    isEmergency = true;
    isMoving = false;
    refresh();
    _running = null;
    syncRide();
    await playSound('call');
    if (!_valid(id)) return;
    await delay(waitTime);
    if (!_valid(id)) return;
    await say('emergency', soundOn, () => line('emergency'));
    if (!_valid(id)) return;
    nextFloor = counter;
    counter.clearLowerFloor(selected);
    counter.clearUpperFloor(selected);
    await delay(const Duration(seconds: emergencyWaitTime));
    if (!_valid(id)) return;
    await say('return1st', soundOn, () => line('return1st'));
    if (!_valid(id)) return;
    await delay(waitTime);
    if (!_valid(id)) return;
    if (counter != 1) {
      nextFloor = 1;
      counterMove(counter < nextFloor);
    } else {
      // Already at 1F: no arrival will clear the emergency, so end it here, as an arrival does.
      if (!isOutside) currentFloor = counter;
      await delay(waitTime);
      if (!_valid(id)) return;
      // No departure while the arrival sound and speech play before the doors open.
      isArriving = true;
      isEmergency = false;
      if (soundOn) await playSound('open');
      if (!_valid(id)) return;
      if (currentFloor == counter) await say('openDoor', soundOn, () => line('openDoor'));
      if (!_valid(id)) return;
      isArriving = false;
      setDoor(DoorState.opening);
      arrived();
    }
  }

  void changeView(bool outside) {
    opLamp.fillRange(0, 3, false);
    _openLamp++;
    isOutside = outside;
    if (outside) currentFloor = counter;
    syncRide();
    if (counter != nextFloor) nextDirection = counter < nextFloor ? 'up' : 'down';
  }

  void pressedWaitUp() {
    if (isEmergency) return;
    if (counter != currentFloor) {
      isWaitingUp = true;
      if (nextDirection == 'none') nextDirection = 'up';
      if (door == DoorState.opening || door == DoorState.opened) {
        pressedCloseAction(false);
      } else {
        doorsClosing();
      }
    } else {
      isHallCallStop = true;
      doorsOpening();
    }
  }

  void pressedWaitDown() {
    if (isEmergency) return;
    if (counter != currentFloor) {
      isWaitingDown = true;
      if (nextDirection == 'none') nextDirection = 'down';
      if (door == DoorState.opening || door == DoorState.opened) {
        pressedCloseAction(false);
      } else {
        doorsClosing();
      }
    } else {
      isHallCallStop = true;
      doorsOpening();
    }
  }
}

/// Adapter for pages that redraw on state changes.
class PageOperation with ElevatorOperation {
  PageOperation(this.bottom, this.top, this.initialCarFloor,
      this.initialRiderFloor, this.initialOutside, this.audio) {
    startOperation();
  }
  @override
  final int bottom, top, initialCarFloor, initialRiderFloor;
  @override
  final bool initialOutside;
  final RideAudio audio;
  late void Function() redraw, interrupt;
  late Future<void> Function(String) effect, speak;
  void Function(bool, int)? animate;
  void Function()? progress, arrival;
  bool visible = true;
  void visibility(bool value) {
    if (visible == value) return;
    visible = value;
    audio.visibility(value);
    suspendRide();
    if (value) {
      syncRide();
    }
  }
  @override
  void refresh() {
    if (active) redraw();
  }
  @override
  void interruptAnnouncement() => interrupt();
  @override
  void log(String s) {}
  @override
  double floorPosition(int floor) => floor.toDouble();
  @override
  void playRide(RideCue cue) {
    if (active && visible) audio.sounds.play(cue);
  }
  @override
  void stopRide() => audio.sounds.fadeStop();
  @override
  Future<void> playSound(String name) async {
    if (active && visible) await effect(name);
  }
  @override
  Future<void> say(String key, bool on, String Function() text) async {
    if (active && visible && on) await speak(text());
  }
  @override
  void stepStarted(bool up, int ms) => animate?.call(up, ms);
  @override
  void stepEnded() => progress?.call();
  @override
  void arrived() => arrival?.call();
}
