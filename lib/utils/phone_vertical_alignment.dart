import 'dart:math' as math;

double phoneTiltFromPortraitVerticalDegrees({
  required double x,
  required double y,
  required double z,
}) {
  final perpendicularGravity = math.sqrt(x * x + z * z);
  return math.atan2(perpendicularGravity, y.abs()) * 180 / math.pi;
}
