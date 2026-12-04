import 'package:flutter_test/flutter_test.dart';
import 'package:raasta/data/models/app_settings.dart';

void main() {
  test('wrong-way video test is off by default', () {
    expect(AppSettings.defaults.wrongWayVideoTest, isFalse);
  });

  test('copyWith turns video test on and keeps the other settings', () {
    const s = AppSettings(wrongWayDemoMode: true, signDetection: true);
    final on = s.copyWith(wrongWayVideoTest: true);
    expect(on.wrongWayVideoTest, isTrue);
    expect(on.wrongWayDemoMode, isTrue);
    expect(on.signDetection, isTrue);
    expect(on.copyWith(darkMode: true).wrongWayVideoTest, isTrue);
  });
}
