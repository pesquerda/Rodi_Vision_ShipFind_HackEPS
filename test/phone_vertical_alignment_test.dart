import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/utils/phone_vertical_alignment.dart';

void main() {
  test('returns zero when gravity is aligned with portrait vertical', () {
    expect(
      phoneTiltFromPortraitVerticalDegrees(x: 0, y: 9.81, z: 0),
      closeTo(0, 0.001),
    );
  });

  test('detects forward/backward and sideways tilt', () {
    expect(
      phoneTiltFromPortraitVerticalDegrees(x: 0, y: 9.81, z: 0.86),
      closeTo(5, 0.2),
    );
    expect(
      phoneTiltFromPortraitVerticalDegrees(x: 0.86, y: 9.81, z: 0),
      closeTo(5, 0.2),
    );
  });
}
