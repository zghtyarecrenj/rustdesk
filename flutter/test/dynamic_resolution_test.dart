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
        const Size(4608, 4094));
    expect(DynamicResolutionModel.quantize(const Size(4608, 2472), 150),
        const Size(4608, 2472));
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

  test('only large windows get double pixels, at the same apparent scale', () {
    const large = Size(4608, 2472), laptop = Size(2936, 1786);
    expect(DynamicResolutionModel.pixelSizeFor(large, true), 2);
    expect(DynamicResolutionModel.pixelSizeFor(large, false), 1);
    expect(DynamicResolutionModel.pixelSizeFor(laptop, true), 1);
    expect(DynamicResolutionModel.quantize(large / 2, 100),
        const Size(2304, 1236));
    expect(DynamicResolutionModel.hostScale(125, 1), 125);
    expect(DynamicResolutionModel.hostScale(125, 2), 100);
    expect(DynamicResolutionModel.hostScale(250, 2), 125);
  });

  test('the image is drawn in whole pixels whatever the host scale', () {
    // 2930x1780 at 125% in a 1468 point wide Retina window
    expect(DynamicResolutionModel.snapToPixels(1468 / 2344, 2, 1.25), 0.625);
    // 2304x1236 with double pixels in a 2304 point wide Retina window
    expect(DynamicResolutionModel.snapToPixels(1, 2, 1), 1);
    expect(DynamicResolutionModel.snapToPixels(0.8, 2, 1), 0.8);
  });
}
