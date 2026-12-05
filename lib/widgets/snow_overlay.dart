import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data' show ByteData;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel, rootBundle;

import '../core/settings_controller.dart';
import '../design/tokens.dart';

class SnowOverlay extends StatefulWidget {
  const SnowOverlay({super.key});

  @override
  State<SnowOverlay> createState() => _SnowOverlayState();
}

class _SnowOverlayState extends State<SnowOverlay> {
  final ValueNotifier<double> _phase = ValueNotifier<double>(0);

  // 陀螺仪/重力感应：雪花随设备倾斜做 3D 视差
  static const MethodChannel _motion = MethodChannel('fstool/motion');
  final ValueNotifier<Offset> _tilt = ValueNotifier<Offset>(Offset.zero);
  /// 陀螺仪视差开关：加速度计噪声会让雪花抖动，默认关闭。
  /// 想要倾斜跟随效果时改成 true。
  static const bool _enableTilt = false;
  Timer? _tiltTimer;
  Timer? _timer;
  Stopwatch? _stopwatch;

  ui.Image? _image;
  String? _imageKey;
  int _count = -1;
  List<_Snow> _snow = <_Snow>[];

  static const String _assetSnow = 'assets/images/snowflake.png';

  @override
  void initState() {
    super.initState();
    // 注意：不要用 accessibilityFeatures.disableAnimations 做开关。
    // 很多国产 ROM（MIUI/HyperOS/OriginOS 等）在"省电模式"或"移除动画"下会把这个
    // 标志置为 true，导致雪花完全静止。这里始终启动动画，是否显示由设置页控制。
    if (_enableTilt && Platform.isAndroid) {
      _tiltTimer = Timer.periodic(const Duration(milliseconds: 200), (Timer t) async {
        try {
          final List<dynamic>? v =
              await _motion.invokeMethod<List<dynamic>>('tilt');
          if (v != null && v.length >= 2) {
            double x = ((v[0] as num).toDouble()).clamp(-1.0, 1.0);
            double y = ((v[1] as num).toDouble()).clamp(-1.0, 1.0);
            // 死区：手抖动级别的小倾斜直接归零，避免雪花乱颤
            if (x.abs() < 0.05) x = 0;
            if (y.abs() < 0.05) y = 0;
            // 强低通（0.92 / 0.08）：只响应“明显把平板歪过去”的动作
            _tilt.value = Offset(
              _tilt.value.dx * 0.94 + x * 0.06,
              _tilt.value.dy * 0.94 + y * 0.06,
            );
          }
        } catch (_) {}
      });
    }

    _stopwatch = Stopwatch()..start();
    _timer = Timer.periodic(const Duration(milliseconds: 50), (Timer timer) {
      if (!mounted) return;
      _phase.value = (_stopwatch!.elapsedMicroseconds / 22000000.0) % 1.0;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tiltTimer?.cancel();
    _phase.dispose();
    _tilt.dispose();
    super.dispose();
  }

  void _maybeLoadImage(String? path) {
    final String key = (path == null || path.isEmpty) ? '@asset' : 'file:$path';
    if (key == _imageKey) return;
    _imageKey = key;
    _image = null;

    void apply(ui.Image img) {
      if (mounted && _imageKey == key) {
        setState(() => _image = img);
      }
    }

    if (key == '@asset') {
      rootBundle.load(_assetSnow).then((ByteData data) {
        ui.decodeImageFromList(data.buffer.asUint8List(), apply);
      }).catchError((Object _) {});
      return;
    }

    final File file = File(path!);
    if (!file.existsSync()) return;
    file.readAsBytes().then((bytes) {
      ui.decodeImageFromList(bytes, apply);
    }).catchError((Object _) {});
  }

  List<_Snow> _build(int count) {
    final math.Random random = math.Random(20261024);
    return List<_Snow>.generate(count, (int index) {
      return _Snow(
        x: random.nextDouble(),
        offset: random.nextDouble(),
        speed: 0.35 + random.nextDouble() * 0.55,
        size: 1.2 + random.nextDouble() * 2.2,
        drift: 0.02 + random.nextDouble() * 0.05,
        phase: random.nextDouble() * math.pi * 2,
        spin: (random.nextDouble() - 0.5) * 3,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final TideColors colors = context.colors;
    final SettingsController? settings = SettingsScope.maybeOf(context);

    final String? imagePath = settings?.snowImagePath;
    // 省电模式：完全不画雪花
    if (settings?.powerSaver ?? false) {
      return const SizedBox.shrink();
    }
    final int count = (settings?.snowCount ?? 14).clamp(5, 100);
    final double size = (settings?.snowSize ?? 10).clamp(4.0, 60.0);
    final double speed = (settings?.snowSpeed ?? 1.0).clamp(0.2, 3.0);

    _maybeLoadImage(imagePath);
    if (count != _count) {
      _count = count;
      _snow = _build(count);
    }

    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _phase,
          builder: (BuildContext context, Widget? child) {
            return CustomPaint(
              size: Size.infinite,
              painter: _SnowPainter(
                t: _phase.value * speed,
                snow: _snow,
                image: _image,
                sizeScale: size / 10,
                windX: 0,
                windY: 0,
                color: colors.accent,
                dim: colors.ink,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Snow {
  const _Snow({
    required this.x,
    required this.offset,
    required this.speed,
    required this.size,
    required this.drift,
    required this.phase,
    required this.spin,
  });

  final double x;
  final double offset;
  final double speed;
  final double size;
  final double drift;
  final double phase;
  final double spin;
}

class _SnowPainter extends CustomPainter {
  _SnowPainter({
    required this.t,
    required this.windX,
    required this.windY,
    required this.snow,
    required this.image,
    required this.sizeScale,
    required this.color,
    required this.dim,
  });

  final double t;
  final double windX;
  final double windY;
  final List<_Snow> snow;
  final ui.Image? image;
  final double sizeScale;
  final Color color;
  final Color dim;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..style = PaintingStyle.fill
      ..filterQuality = FilterQuality.low;

    for (final _Snow p in snow) {
      final double progress = (p.offset + t * p.speed) % 1.0;
      final double y = progress * (size.height + 60) - 30;
      final double x = p.x * size.width +
          math.sin(t * math.pi * 2 + p.phase) * p.drift * size.width;
      final double fade = math.sin(progress * math.pi).clamp(0.0, 1.0);
      final double r = p.size * sizeScale;

      if (image != null) {
        // 整场统一“风”：所有雪花朝同一方向偏移，倾斜平板时整片雪一起飘
        canvas.save();
        canvas.translate(x + windX, y + windY);
        canvas.rotate(p.phase + t * p.spin);
        final Rect dst =
            Rect.fromCenter(center: Offset.zero, width: r * 3, height: r * 3);
        final Rect src = Rect.fromLTWH(
          0,
          0,
          image!.width.toDouble(),
          image!.height.toDouble(),
        );
        paint.color = Colors.white.withValues(alpha: 0.15 + 0.45 * fade);
        canvas.drawImageRect(image!, src, dst, paint);
        canvas.restore();
      } else {
        paint.color =
            Color.lerp(dim, color, 0.45)!.withValues(alpha: 0.10 + 0.16 * fade);
        canvas.drawCircle(Offset(x, y), r, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) {
    return oldDelegate.t != t ||
        oldDelegate.image != image ||
        oldDelegate.sizeScale != sizeScale ||
        oldDelegate.windX != windX ||
        oldDelegate.windY != windY ||
        oldDelegate.color != color ||
        oldDelegate.dim != dim ||
        oldDelegate.snow.length != snow.length;
  }
}
