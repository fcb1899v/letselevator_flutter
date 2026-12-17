// Checks that each font license text added to the assets loads and names its font's author or license, and that pubspec.yaml does not list the Cornerstone font.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('OFL_NotoSansJP.txt is bundled and names the SIL Open Font License', (tester) async {
    final text = await rootBundle.loadString('assets/fonts/OFL_NotoSansJP.txt');
    expect(text, contains('SIL Open Font License'));
  });

  testWidgets('OFL_NotoSansSC.txt is bundled and names the SIL Open Font License', (tester) async {
    final text = await rootBundle.loadString('assets/fonts/OFL_NotoSansSC.txt');
    expect(text, contains('SIL Open Font License'));
  });

  testWidgets('OFL_Roboto.txt is bundled and names The Roboto Project Authors', (tester) async {
    final text = await rootBundle.loadString('assets/fonts/OFL_Roboto.txt');
    expect(text, contains('The Roboto Project Authors'));
  });

  testWidgets('OFL_BMDoHyeon.txt is bundled and names BM DoHyeon', (tester) async {
    final text = await rootBundle.loadString('assets/fonts/OFL_BMDoHyeon.txt');
    expect(text, contains('BM DoHyeon'));
  });

  testWidgets('OFL_DSEG7Classic.txt is bundled and names keshikan', (tester) async {
    final text = await rootBundle.loadString('assets/fonts/OFL_DSEG7Classic.txt');
    expect(text, contains('keshikan'));
  });

  testWidgets('LICENSE_5x8LCD.txt is bundled and names vader381', (tester) async {
    final text = await rootBundle.loadString('assets/fonts/LICENSE_5x8LCD.txt');
    expect(text, contains('vader381'));
  });

  test('pubspec.yaml does not list the Cornerstone font', () {
    final pubspec = File('pubspec.yaml').readAsStringSync().toLowerCase();
    expect(pubspec, isNot(contains('cornerstone')));
  });

  testWidgets('LICENSE_KaisuSegment.txt is bundled and names Nakajima Masao App Studio', (tester) async {
    final text = await rootBundle.loadString('assets/fonts/LICENSE_KaisuSegment.txt');
    expect(text, contains('Nakajima Masao App Studio'));
  });
}
