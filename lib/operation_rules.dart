const initialWaitTime = 2, carCallOpenTime = 3, hallCallOpenTime = 5, emergencyWaitTime = 10;
const operationTime = Duration(milliseconds: 300);

const doorTravel = Duration(seconds: 2);

enum DoorState {
  opened, closed, opening, closing;

  bool get targetsClosed => this == closed || this == closing;
}

Duration floorSpeed(int count, int remaining) {
  if (count < 2 || remaining < 2) return const Duration(milliseconds: 2000);
  if (count < 5 || remaining < 5) return const Duration(milliseconds: 1000);
  if (count < 10 || remaining < 10) return const Duration(milliseconds: 500);
  if (count < 20 || remaining < 20) return const Duration(milliseconds: 250);
  return const Duration(milliseconds: 100);
}

extension OperationFloor on int {
  /// elevatorSpeed, in milliseconds, for the step that reaches this floor.
  int elevatorSpeed(int count, int nextFloor) => floorSpeed(count, (this - nextFloor).abs()).inMilliseconds;

  /// Whether this floor lies behind the car's direction of travel.
  /// A car with nothing to do has no direction; while it waits on arrival the ride's start gives it.
  bool isBehindCar({required int counter, required int nextFloor, required int departureFloor, required bool isMoving}) {
    if (!isMoving && counter == nextFloor) return false;
    final isUp = (counter != nextFloor) ? nextFloor > counter : counter > departureFloor;
    return isUp ? this < counter : this > counter;
  }

  /// The nearest selected floor beyond this one in the direction of travel, or null when there is none.
  int? nearestSelectedAhead(bool isUp, Set<int> selected, int floorMin, int floorMax) {
    for (var k = isUp ? this + 1 : this - 1; isUp ? k <= floorMax : k >= floorMin; k += isUp ? 1 : -1) {
      if (k != 0 && selected.contains(k)) return k;
    }
    return null;
  }

  /// Clears every selection at or below this floor (after arriving on the way up).
  void clearLowerFloor(Set<int> selected) => selected.removeWhere((f) => f <= this);

  /// Clears every selection at or above this floor (after arriving on the way down).
  void clearUpperFloor(Set<int> selected) => selected.removeWhere((f) => f >= this);

  /// Whether this floor is the only one selected.
  bool onlyTrue(Set<int> selected) => selected.length == 1 && selected.contains(this);

  /// upNextFloor: the nearest selection above; else the top if selected; else wrap to the floors below.
  int upNextFloor(Set<int> selected, int floorMin, int floorMax) {
    if (selected.isEmpty) return this;
    var next = floorMax;
    for (var k = this + 1; k < floorMax + 1; k++) {
      if (k < next && selected.contains(k)) next = k;
    }
    if (next == floorMax && !selected.contains(floorMax)) {
      next = floorMin;
      for (var k = floorMin; k < this; k++) {
        if (k > next && selected.contains(k)) next = k;
      }
      if (selected.contains(floorMin)) next = floorMin;
    }
    return next;
  }

  /// downNextFloor: the nearest selection below; else the bottom if selected; else wrap to the floors above.
  int downNextFloor(Set<int> selected, int floorMin, int floorMax) {
    if (selected.isEmpty) return this;
    var next = floorMin;
    for (var k = floorMin; k < this; k++) {
      if (k > next && selected.contains(k)) next = k;
    }
    if (next == floorMin && !selected.contains(floorMin)) {
      next = floorMax;
      for (var k = floorMax; k > this; k--) {
        if (k < next && selected.contains(k)) next = k;
      }
      if (selected.contains(floorMax)) next = floorMax;
    }
    return next;
  }
}
