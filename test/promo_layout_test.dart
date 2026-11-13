// Checks the notice card sizes against the values in the menu notice spec, section 7.

import 'package:flutter_test/flutter_test.dart';
import 'package:letselevator/promo/promo_layout.dart';

class _Device {
  const _Device(this.name, this.width, this.height, this.top, this.bottom);

  final String name;
  final double width;
  final double height;
  final double top;

  /// Bottom inset of the device (home indicator or Android navigation band).
  final double bottom;
}

/// Ad height as in `admobHeight()` of `lib/size_extension.dart`.
double _admobHeight(double h) => h < 600 ? 50 : (h < 1000 ? 50 + (h - 600) / 8 : 100);

/// Paid bottom row height: 0.075 × min(height, 1000) plus the bottom inset.
double _paidBottomRow(_Device d) => 0.075 * (d.height < 1000 ? d.height : 1000) + d.bottom;

class _Row {
  const _Row(
    this.device,
    this.cardWidth,
    this.unpaidVideoWidth,
    this.unpaidVideoHeight,
    this.unpaidColumn,
    this.paidVideoWidth,
    this.paidVideoHeight,
    this.paidColumn,
  );

  final _Device device;
  final double cardWidth;
  final double unpaidVideoWidth;
  final double unpaidVideoHeight;
  final double unpaidColumn;
  final double paidVideoWidth;
  final double paidVideoHeight;
  final double paidColumn;
}

const _tolerance = 1.0;

final _rows = <_Row>[
  _Row(const _Device('iPhone SE 1st', 320, 568, 20, 0), 308.6,
      163.2, 217.5, 123.6, 168.7, 224.9, 118.1),
  _Row(const _Device('iPhone SE 2nd/3rd', 375, 667, 20, 0), 361.7,
      194.5, 259.3, 141.5, 200.7, 267.6, 135.2),
  _Row(const _Device('iPhone 13 mini', 375, 812, 50, 34), 358.8,
      222.8, 297.0, 105.9, 216.5, 288.7, 112.1),
  _Row(const _Device('iPhone 16e', 390, 844, 47, 34), 373.1,
      231.7, 308.9, 110.1, 229.7, 306.3, 112.1),
  _Row(const _Device('iPhone 17 Pro', 402, 874, 62, 34), 384.5,
      238.7, 318.2, 113.5, 229.8, 306.4, 122.4),
  _Row(const _Device('iPhone 11', 414, 896, 48, 34), 396.1,
      246.0, 327.9, 116.9, 246.0, 327.9, 116.9),
  _Row(const _Device('iPhone 17 Pro Max', 440, 956, 62, 34), 420.9,
      261.3, 348.3, 124.2, 257.9, 343.9, 127.5),
  _Row(const _Device('iPad 5th/6th, mini 5th', 768, 1024, 20, 0), 558.1,
      298.8, 398.4, 219.9, 317.5, 423.4, 201.1),
  _Row(const _Device('iPad (A16)', 820, 1180, 24, 20), 643.1,
      355.0, 473.4, 242.6, 358.8, 478.4, 238.9),
  _Row(const _Device('iPad Pro 12.9', 1024, 1366, 24, 20), 744.5,
      425.7, 567.5, 266.2, 429.4, 572.5, 262.5),
  _Row(const _Device('Android 360x640', 360, 640, 24, 48), 347.2,
      183.8, 245.0, 138.8, 153.0, 204.0, 169.6),
  _Row(const _Device('Android 360x800', 360, 800, 24, 48), 344.0,
      213.0, 284.1, 101.6, 213.0, 284.1, 101.6),
  _Row(const _Device('Android 412x915', 412, 915, 24, 48), 393.7,
      243.8, 325.1, 116.3, 243.8, 325.1, 116.3),
  _Row(const _Device('Pixel 10 Pro (placeholder)', 1280 / 3, 2856 / 3, 52, 24), 407.6,
      252.3, 336.5, 120.5, 252.3, 336.5, 120.5),
];

void main() {
  for (final row in _rows) {
    final d = row.device;

    test('${d.name}: unpaid card, video and column match the spec', () {
      final layout = PromoLayout(
        screenWidth: d.width,
        screenHeight: d.height,
        topInset: d.top,
        bottomRowHeight: _admobHeight(d.height),
      );
      expect(layout.cardWidth, closeTo(row.cardWidth, _tolerance));
      expect(layout.videoWidth, closeTo(row.unpaidVideoWidth, _tolerance));
      expect(layout.videoHeight, closeTo(row.unpaidVideoHeight, _tolerance));
      expect(layout.columnWidth, closeTo(row.unpaidColumn, _tolerance));
    });

    test('${d.name}: paid video and column match the spec', () {
      final layout = PromoLayout(
        screenWidth: d.width,
        screenHeight: d.height,
        topInset: d.top,
        bottomRowHeight: _paidBottomRow(d),
      );
      expect(layout.videoWidth, closeTo(row.paidVideoWidth, _tolerance));
      expect(layout.videoHeight, closeTo(row.paidVideoHeight, _tolerance));
      expect(layout.columnWidth, closeTo(row.paidColumn, _tolerance));
    });

    test('${d.name}: video is 3:4 and nothing is negative', () {
      final layout = PromoLayout(
        screenWidth: d.width,
        screenHeight: d.height,
        topInset: d.top,
        bottomRowHeight: _admobHeight(d.height),
      );
      expect(layout.videoWidth / layout.videoHeight, closeTo(0.75, 1e-9));
      expect(layout.columnWidth, greaterThanOrEqualTo(layout.columnMinWidth - 1e-9));
      expect(layout.remainder, greaterThanOrEqualTo(-1e-9));
      expect(layout.cardWidth, lessThanOrEqualTo(d.width));
    });
  }
}
