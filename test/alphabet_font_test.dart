// Checks that the alphabet font is Kaisu Segment and that no letsgo font is left in the app.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letselevator/constant.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('alphabetFont is lcd, kaisu, kaisu', () {
    expect(alphabetFont, ['lcd', 'kaisu', 'kaisu']);
  });

  test('pubspec.yaml declares the kaisu family and its font file, and no letsgo', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('family: kaisu'));
    expect(pubspec, contains('assets/fonts/KaisuSegment-Regular.ttf'));
    expect(pubspec.toLowerCase(), isNot(contains('letsgo')));
  });

  test('no Dart file under lib mentions letsgo', () {
    final offenders = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => file.readAsStringSync().toLowerCase().contains('letsgo'))
        .map((file) => file.path)
        .toList();
    expect(offenders, isEmpty, reason: 'Files that mention letsgo: ${offenders.join(', ')}');
  });

  test('the letsgo font file is gone from assets', () {
    expect(File('assets/fonts/letsgodigital.ttf').existsSync(), isFalse);
  });

  testWidgets('KaisuSegment-Regular.ttf is bundled and not empty', (tester) async {
    final data = await rootBundle.load('assets/fonts/KaisuSegment-Regular.ttf');
    expect(data.lengthInBytes, greaterThan(0));
  });
}
