import 'dart:ui';

import 'package:flutter_hbb/models/dynamic_resolution_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sizes are rounded and limited the way the host helper does it', () {
    expect(DynamicResolutionModel.quantize(const Size(1727.4, 1013.9), 100),
        const Size(1726, 1012));
    expect(DynamicResolutionModel.quantize(const Size(1604, 1003), 150),
        const Size(1602, 1002));
    expect(DynamicResolutionModel.quantize(const Size(1920, 1080), 175),
        const Size(1918, 1078));
    expect(DynamicResolutionModel.quantize(const Size(300, 200), 100),
        const Size(800, 600));
    expect(DynamicResolutionModel.quantize(const Size(9999, 9999), 200),
        const Size(4088, 4094));
  });

  test('the scale travels in the upper half of the height', () {
    final h = DynamicResolutionModel.encodeHeight(1572, 125);
    expect(h & 0xffff, 1572);
    expect(h >> 16, 125);
  });

  test('a saved scale is one the slider can show, and none means automatic', () {
    expect(DynamicResolutionModel.parseScale(null), null);
    expect(DynamicResolutionModel.parseScale(''), null);
    expect(DynamicResolutionModel.parseScale('125'), 125);
    expect(DynamicResolutionModel.parseScale('130'), 125);
    expect(DynamicResolutionModel.parseScale('900'), 300);
  });
}
