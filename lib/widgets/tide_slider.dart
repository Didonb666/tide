import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../design/tokens.dart';

/// iOS 27 液态玻璃拉条（内部使用 liquid_glass_widgets 的 GlassSlider）。
/// 对外 API 保持不变，所有调用点无需修改。
class TideSlider extends StatefulWidget {
  const TideSlider({
    super.key,
    required this.label,
    required this.value,
    required this.max,
    this.min = 0,
    required this.divisions,
    required this.format,
    required this.onCommit,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double) format;
  final ValueChanged<double> onCommit;

  @override
  State<TideSlider> createState() => _TideSliderState();
}

class _TideSliderState extends State<TideSlider> {
  late double _local = widget.value;

  @override
  void didUpdateWidget(covariant TideSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && widget.value != _local) {
      _local = widget.value;
    }
  }

  @override
  Widget build(BuildContext context) {
    final TideColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(widget.label, style: TideType.caption),
              Text(
                widget.format(_local),
                style: TideType.caption?.copyWith(color: colors.accent),
              ),
            ],
          ),
          const SizedBox(height: 2),
          GlassSlider(
            value: _local.clamp(widget.min, widget.max),
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            activeColor: colors.accent,
            onChanged: (double v) => setState(() => _local = v),
            onChangeEnd: widget.onCommit,
          ),
        ],
      ),
    );
  }
}
