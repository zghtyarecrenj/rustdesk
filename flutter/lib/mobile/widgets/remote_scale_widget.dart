import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/dynamic_resolution_model.dart';
import 'package:flutter_hbb/models/model.dart';

/// Scale of the host's virtual display while it matches this screen.
class MobileRemoteScaleControls extends StatefulWidget {
  final FFI ffi;
  const MobileRemoteScaleControls({super.key, required this.ffi});

  @override
  State<MobileRemoteScaleControls> createState() =>
      _MobileRemoteScaleControlsState();
}

class _MobileRemoteScaleControlsState extends State<MobileRemoteScaleControls> {
  void _set(int? percent) {
    widget.ffi.dynamicResolutionModel.setScale(percent);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.ffi.dynamicResolutionModel;
    final min = DynamicResolutionModel.kScaleMin * model.pixelSize;
    const max = DynamicResolutionModel.kScaleMax;
    final value = model.scalePercent.clamp(min, max).toDouble();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${translate('Remote scale')}: ${value.round()}%'),
      Row(children: [
        Expanded(
          child: Slider(
            value: value,
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: (max - min) ~/
                (DynamicResolutionModel.kScaleStep * model.pixelSize),
            onChanged: (v) => _set(v.round()),
          ),
        ),
        IconButton(
          tooltip: translate('Auto'),
          icon: const Icon(Icons.restart_alt),
          onPressed: model.isAutoScale ? null : () => _set(null),
        ),
      ]),
    ]);
  }
}
