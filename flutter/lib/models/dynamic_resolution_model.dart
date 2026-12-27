import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// Keeps the host's virtual display the same size as this window, or as the screen on mobile.
///
/// Works only with hosts that advertise [kPlatformAdditionsDynamicResolution], i.e. Linux hosts
/// running the rustdesk-vdisplay daemon. On by default there; the choice is stored per peer.
class DynamicResolutionModel {
  static const _kOption = 'dynamic-resolution';
  static const _kScaleOption = 'dynamic-resolution-scale';
  // The host rounds scales to quarter steps.
  static const kScaleStep = 25;
  static const kScaleMin = 100;
  static const kScaleMax = 300;
  static const _kDoubleOption = 'dynamic-resolution-double-pixels';
  // About where the host's display link stops reaching 60 Hz.
  static const _kLargeWindow = 6000000;
  // Longer on mobile, where the system bars come and go around the soft keyboard.
  static final _kDebounce = Duration(milliseconds: isMobile ? 800 : 500);

  // Must match normalize() in the daemon's helper, or the display never compares equal.
  static const _kMin = ui.Size(800, 600);
  static const _kMax = ui.Size(4608, 4094);

  final WeakReference<FFI> _parent;
  Timer? _timer;
  bool _enabled = false;
  // Percent. Null follows the pixel ratio of this window.
  int? _scale;
  bool _doublePixels = false;
  // Physical pixels, as last requested. Null until something was sent on this connection.
  ui.Size? _requested;
  int _sentPercent = 0;
  // The user may look at another monitor, so follow the virtual display only when it appears.
  bool _followed = false;

  DynamicResolutionModel(this._parent);

  bool get enabled => _enabled;

  bool get isAutoScale => _scale == null;

  int get scalePercent =>
      _scale ??
      (ui.window.devicePixelRatio * 100).round().clamp(50, 500).toInt();

  bool get doublePixels => _doublePixels;

  /// How many pixels of this window, per side, show one pixel of the host.
  int get pixelSize {
    final view = _parent.target?.canvasModel.getSize() ?? ui.Size.zero;
    return pixelSizeFor(view * ui.window.devicePixelRatio, _doublePixels);
  }

  bool get supported {
    final ffi = _parent.target;
    return ffi != null &&
        (isDesktop || isMobile) &&
        ffi.connType == ConnType.defaultConn &&
        ffi.ffiModel.pi.platformAdditions[
                kPlatformAdditionsDynamicResolution] ==
            true;
  }

  /// A connection was made, or remade. The host may have forgotten what we asked for.
  Future<void> onPeerInfo() async {
    _timer?.cancel();
    _requested = null;
    _followed = false;
    final ffi = _parent.target;
    if (ffi == null || !supported) {
      _enabled = false;
      return;
    }
    final saved = await bind.sessionGetFlutterOption(
        sessionId: ffi.sessionId, k: _kOption);
    _scale = parseScale(await bind.sessionGetFlutterOption(
        sessionId: ffi.sessionId, k: _kScaleOption));
    _doublePixels = await bind.sessionGetFlutterOption(
            sessionId: ffi.sessionId, k: _kDoubleOption) ==
        'Y';
    _enabled = saved != 'N';
    onViewChanged();
  }

  Future<void> setEnabled(bool value) async {
    final ffi = _parent.target;
    if (ffi == null) return;
    _enabled = value;
    _requested = null;
    _followed = false;
    _timer?.cancel();
    await bind.sessionSetFlutterOption(
        sessionId: ffi.sessionId, k: _kOption, v: value ? 'Y' : 'N');
    onViewChanged();
    await ffi.canvasModel.updateViewStyle();
  }

  /// Null goes back to the pixel ratio of this window.
  Future<void> setScale(int? percent) async {
    final ffi = _parent.target;
    if (ffi == null) return;
    _scale = percent;
    onViewChanged();
    await bind.sessionSetFlutterOption(
        sessionId: ffi.sessionId, k: _kScaleOption, v: '${percent ?? ''}');
  }

  Future<void> setDoublePixels(bool value) async {
    final ffi = _parent.target;
    if (ffi == null) return;
    _doublePixels = value;
    onViewChanged();
    await bind.sessionSetFlutterOption(
        sessionId: ffi.sessionId, k: _kDoubleOption, v: value ? 'Y' : 'N');
  }

  /// The window size or its pixel ratio may have changed.
  void onViewChanged() {
    if (!_enabled) return;
    _timer?.cancel();
    _timer = Timer(_kDebounce, _send);
  }

  void _send() {
    final ffi = _parent.target;
    if (ffi == null || !_enabled || !supported) return;
    // The host ignores resolution requests from clients without control permission.
    if (!ffi.ffiModel.keyboard || ffi.ffiModel.viewOnly) return;
    // The soft keyboard only covers the image. Hiding it changes the view again.
    if (isMobile && _softKeyboardVisible(ffi)) return;
    final view = ffi.canvasModel.getSize();
    // Minimized, or not laid out yet.
    if (view.width < 100 || view.height < 100) return;
    // The mobile page itself only refreshes the canvas on rotation, not in split screen.
    if (isMobile && view != ffi.canvasModel.size) {
      unawaited(ffi.canvasModel.updateViewStyle());
    }

    final dpr = ui.window.devicePixelRatio;
    final pixels = pixelSizeFor(view * dpr, _doublePixels);
    final percent = hostScale(scalePercent, pixels);
    final size = quantize(view * dpr / pixels.toDouble(), percent);
    if (size == _requested && percent == _sentPercent) return;
    _requested = size;
    _sentPercent = percent;
    final current = ffi.ffiModel.pi.currentDisplay;
    bind.sessionChangeResolution(
      sessionId: ffi.sessionId,
      display: current >= 0 && current != kAllDisplayValue ? current : 0,
      width: size.width.toInt(),
      height: encodeHeight(size.height.toInt(), percent),
    );
    onDisplaysChanged();
  }

  static bool _softKeyboardVisible(FFI ffi) =>
      ffi.cursorModel.lastKeyboardIsVisible || ui.window.viewInsets.bottom > 0;

  /// Switches to the virtual display when it first appears. It is the one the host puts at the
  /// origin, in the size we asked for.
  void onDisplaysChanged() {
    final ffi = _parent.target;
    final size = _requested;
    if (ffi == null || size == null || !_enabled) return;
    final pi = ffi.ffiModel.pi;
    if (pi.displays.length < 2) {
      _followed = false;
      return;
    }
    if (_followed || pi.currentDisplay == kAllDisplayValue) return;
    final index = pi.displays.indexWhere((d) =>
        d.x == 0 && d.y == 0 && d.width == size.width && d.height == size.height);
    if (index < 0) return;
    _followed = true;
    if (index != pi.currentDisplay) {
      openMonitorInTheSameTab(index, ffi, pi, recordSelection: false);
    }
  }

  /// The requested size is rounded down by a few pixels, which "Scale adaptive" would stretch
  /// back into a blurry image. Show it in whole pixels instead.
  double snapScale(double scale, double devicePixelRatio) {
    if (!_enabled || devicePixelRatio <= 0) return scale;
    return snapToPixels(scale, devicePixelRatio, displayScale);
  }

  /// Scale of the host's display on screen.
  double get displayScale {
    final displays = _parent.target?.ffiModel.pi.getCurDisplays() ?? [];
    return displays.isEmpty ? 1.0 : displays.first.scale;
  }

  /// The view scale applies to the host's logical size, hence [displayScale].
  @visibleForTesting
  static double snapToPixels(
      double scale, double devicePixelRatio, double displayScale) {
    for (final pixels in [1, 2]) {
      final exact = pixels * displayScale / devicePixelRatio;
      if ((scale / exact - 1).abs() < 0.015) return exact;
    }
    return scale;
  }

  void dispose() {
    _timer?.cancel();
    _enabled = false;
  }

  /// GNOME takes scales in quarter steps, and only if the logical size comes out whole. A scale of
  /// a/b (reduced) needs multiples of a, and the display signal needs even numbers.
  @visibleForTesting
  static ui.Size quantize(ui.Size s, int percent) {
    final quarters = (percent / 25).round().clamp(4, 16).toInt();
    final a = quarters ~/ quarters.gcd(4);
    final step = a.isEven ? a : a * 2;
    double round(double v, double min, double max) =>
        (v.clamp(min, max).floor() ~/ step * step).toDouble();
    return ui.Size(round(s.width, _kMin.width, _kMax.width),
        round(s.height, _kMin.height, _kMax.height));
  }

  @visibleForTesting
  static int pixelSizeFor(ui.Size window, bool doublePixels) =>
      doublePixels &&
              window.width * window.height > _kLargeWindow &&
              window.width >= _kMin.width * 2 &&
              window.height >= _kMin.height * 2
          ? 2
          : 1;

  /// Larger pixels already enlarge everything, and GNOME does not scale below 100%.
  @visibleForTesting
  static int hostScale(int percent, int pixels) => pixels == 1
      ? percent
      : ((percent / pixels / kScaleStep).round() * kScaleStep)
          .clamp(kScaleMin, kScaleMax)
          .toInt();

  @visibleForTesting
  static int? parseScale(String? saved) {
    final percent = int.tryParse(saved ?? '');
    if (percent == null) return null;
    return ((percent / kScaleStep).round() * kScaleStep)
        .clamp(kScaleMin, kScaleMax)
        .toInt();
  }

  /// See src/platform/linux_vdisplay.rs.
  @visibleForTesting
  static int encodeHeight(int height, int percent) => percent << 16 | height;
}
