import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 科技感启动动画：暗场 → 光环收束 → Fs Logo 弹入（色散 + 过冲）→ 扫描线 → 淡出。
class BootSplash extends StatefulWidget {
  const BootSplash({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<BootSplash> createState() => _BootSplashState();
}

class _BootSplashState extends State<BootSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2100),
  );

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext context, Widget? _) {
        final double t = _c.value;

        // 全局淡出：最后 25%
        final double fade = t < 0.75 ? 1.0 : (1 - (t - 0.75) / 0.25).clamp(0.0, 1.0);

        // Logo 弹入：0 → 0.42，带过冲
        final double popT = (t / 0.42).clamp(0.0, 1.0);
        final double pop = Curves.easeOutBack.transform(popT);
        final double scale = 0.42 + 0.60 * pop;
        final double glow = popT;

        // 光环半径收束
        final double ringT = ((t - 0.08) / 0.5).clamp(0.0, 1.0);
        final double ringRadius = 40 + 120 * (1 - Curves.easeOutCubic.transform(ringT));
        final double ringAlpha = ringT == 0 ? 0 : (1 - ringT) * 0.55;

        // 扫描线：0.4 → 1.0 反复
        final double scanT = ((t - 0.35) / 0.3).clamp(0.0, 1.0);
        final double scanY = -1.0 + 2.0 * scanT;
        final double scanAlpha = scanT == 0 ? 0 : (1 - (scanT - 0.5).abs() * 2) * 0.5;

        // 色散偏移
        final double ca = (1 - popT) * 4 + 0.6;

        return Opacity(
          opacity: fade,
          child: ColoredBox(
            color: const Color(0xFF000000),
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                // 背景：径向微光 + 网格
                Positioned.fill(
                  child: CustomPaint(
                    painter: _TechBackdropPainter(t: t),
                  ),
                ),
                // 能量环
                Container(
                  width: ringRadius * 2,
                  height: ringRadius * 2,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFFFFFFF).withValues(alpha: ringAlpha),
                      width: 1.4,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: const Color(0xFFFFFFFF).withValues(alpha: ringAlpha * 0.6),
                        blurRadius: 24,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                ),
                // Logo（三色错位做色散）
                Transform.scale(
                  scale: scale,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      Transform.translate(
                        offset: Offset(-ca, 0),
                        child: _tintedLogo(const Color(0xFFCFCFCF), glow),
                      ),
                      Transform.translate(
                        offset: Offset(ca, 0),
                        child: _tintedLogo(const Color(0xFFFFFFFF), glow),
                      ),
                      _tintedLogo(Colors.white, glow),
                    ],
                  ),
                ),
                // 扫描线
                Positioned.fill(
                  child: IgnorePointer(
                    child: Align(
                      alignment: Alignment(0, scanY),
                      child: Container(
                        height: 2,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: <Color>[
                              Colors.transparent,
                              const Color(0xFFFFFFFF).withValues(alpha: scanAlpha),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // 底部标识
                Positioned(
                  bottom: 64,
                  child: Opacity(
                    opacity: (t * 2).clamp(0.0, 1.0) * 0.75,
                    child: const Text(
                      'F S T O O L',
                      style: TextStyle(
                        color: Color(0xFFFFFFFF),
                        fontSize: 11,
                        letterSpacing: 6,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _tintedLogo(Color color, double glow) {
    // 直接显示原始图标（黑底白字），圆角 + 白色光晕，保持黑白质感
    return Container(
      width: 240,
      height: 240,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(56),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.white.withValues(alpha: 0.10 + 0.18 * glow),
            blurRadius: 48,
            spreadRadius: 4,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(56),
        child: Image.asset(
          'assets/icon/app_icon.png',
          width: 240,
          height: 240,
          fit: BoxFit.cover,
          filterQuality: ui.FilterQuality.high,
          errorBuilder: (BuildContext context, Object error, StackTrace? _) {
            return const ColoredBox(
              color: Color(0xFF101010),
              child: Center(
                child: Text(
                  'Fs',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 96,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -4,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

}

class _TechBackdropPainter extends CustomPainter {
  _TechBackdropPainter({required this.t});

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);

    // 径向微光
    final Paint glow = Paint()
      ..shader = RadialGradient(
        colors: <Color>[
          const Color(0xFFFFFFFF).withValues(alpha: 0.10 * t),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: size.shortestSide * 0.55));
    canvas.drawCircle(center, size.shortestSide * 0.55, glow);

    // 网格
    final Paint grid = Paint()
      ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.05)
      ..strokeWidth = 1;
    const double step = 44;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    // 中心十字微线
    final Paint axis = Paint()
      ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.12)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(center.dx - 180, center.dy), Offset(center.dx + 180, center.dy), axis);
    canvas.drawLine(Offset(center.dx, center.dy - 180), Offset(center.dx, center.dy + 180), axis);

    // 四角括号
    final Paint bracket = Paint()
      ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.22 + 0.06 * math.sin(t * 12))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    const double m = 28;
    const double len = 46;
    void corner(Offset o, double dx, double dy) {
      canvas.drawLine(o, o + Offset(len * dx, 0), bracket);
      canvas.drawLine(o, o + Offset(0, len * dy), bracket);
    }

    corner(const Offset(m, m), 1, 1);
    corner(Offset(size.width - m, m), -1, 1);
    corner(Offset(m, size.height - m), 1, -1);
    corner(Offset(size.width - m, size.height - m), -1, -1);
  }

  @override
  bool shouldRepaint(covariant _TechBackdropPainter old) => old.t != t;
}


/// 在应用最外层叠一次启动动画，播完自动移除，不阻塞首帧。
class SplashGate extends StatefulWidget {
  const SplashGate({super.key, required this.child});

  final Widget child;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        widget.child,
        if (!_done)
          Positioned.fill(
            child: BootSplash(
              onDone: () {
                if (mounted) setState(() => _done = true);
              },
            ),
          ),
      ],
    );
  }
}
