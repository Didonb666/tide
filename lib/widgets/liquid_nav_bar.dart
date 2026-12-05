import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../core/settings_controller.dart';
import '../design/tokens.dart';
import 'liquid_glass_container.dart';

@immutable
class LiquidNavItem {
  const LiquidNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// 液态玻璃底栏：
/// 按住某个 tab 会冒出一枚玻璃"透镜"——放大、折射、带彩边，并有过冲吸附。
class LiquidNavBar extends StatefulWidget {
  const LiquidNavBar({
    super.key,
    required this.index,
    required this.onTap,
    required this.items,
  });

  final int index;
  final ValueChanged<int> onTap;
  final List<LiquidNavItem> items;

  @override
  State<LiquidNavBar> createState() => _LiquidNavBarState();
}

class _LiquidNavBarState extends State<LiquidNavBar>
    with SingleTickerProviderStateMixin {
  double _dx = 0;
  bool _dragging = false;

  /// 透镜：按下哪个 tab 就在哪里升起
  int? _lensIndex;
  late final AnimationController _lens = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    reverseDuration: const Duration(milliseconds: 240),
  );

  @override
  void dispose() {
    _lens.dispose();
    super.dispose();
  }

  int _indexAt(double itemWidth) {
    final int n = widget.items.length;
    if (n == 0) return 0;
    final double baseWidth = itemWidth - 12;
    final double center = widget.index * itemWidth + 6 + baseWidth / 2 + _dx;
    return (center / itemWidth).round().clamp(0, n - 1);
  }

  void _move(double totalDx, double itemWidth) {
    final int n = widget.items.length;
    final double maxRight = (n - 1 - widget.index) * itemWidth;
    final double maxLeft = widget.index * itemWidth;
    final double clamped = totalDx.clamp(-maxLeft, maxRight);

    if (clamped == _dx) return;

    final int before = _indexAt(itemWidth);
    setState(() => _dx = clamped);
    if (_indexAt(itemWidth) != before) HapticFeedback.selectionClick();
  }

  void _endDrag(double itemWidth) {
    final int target = _indexAt(itemWidth);
    setState(() {
      _dragging = false;
      _dx = 0;
    });

    if (target != widget.index) {
      HapticFeedback.selectionClick();
      widget.onTap(target);
    }
  }

  void _pressTab(int i) {
    HapticFeedback.mediumImpact();
    setState(() => _lensIndex = i);
    _lens.forward(from: 0);
  }

  void _releaseTab() {
    _lens.reverse();
    // 动画结束后再移除透镜，避免闪烁
    Future<void>.delayed(_lens.reverseDuration ?? const Duration(milliseconds: 240), () {
      if (mounted && _lens.status == AnimationStatus.dismissed) {
        setState(() => _lensIndex = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final TideColors colors = context.colors;
    final SettingsController? settings = SettingsScope.maybeOf(context);
    final double bottom = (settings?.navBottomOffset ?? 16).clamp(0.0, 48.0);
    final double inset = (settings?.navSideInset ?? 20).clamp(8.0, 40.0);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(inset, 0, inset, bottom),
        child: LiquidGlassContainer(
          radius: 36,
          padding: EdgeInsets.zero,
          child: SizedBox(
            height: 72,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double itemWidth =
                    constraints.maxWidth / widget.items.length;
                final double baseWidth = itemWidth - 12;
                final double stretch = (_dx.abs() / itemWidth).clamp(0.0, 1.0);
                final double pillWidth = baseWidth * (1 + 0.55 * stretch);
                final double center =
                    widget.index * itemWidth + 6 + baseWidth / 2 + _dx;
                final double pillLeft = center - pillWidth / 2;

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onLongPressStart: (LongPressStartDetails details) {
                    HapticFeedback.mediumImpact();
                    setState(() => _dragging = true);
                  },
                  onLongPressMoveUpdate: (LongPressMoveUpdateDetails details) {
                    _move(details.offsetFromOrigin.dx, itemWidth);
                  },
                  onLongPressEnd: (LongPressEndDetails details) =>
                      _endDrag(itemWidth),
                  onLongPressCancel: () {
                    if (!_dragging) return;
                    setState(() {
                      _dragging = false;
                      _dx = 0;
                    });
                  },
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      AnimatedPositioned(
                        duration: _dragging
                            ? Duration.zero
                            : const Duration(milliseconds: 520),
                        curve: Curves.elasticOut,
                        left: pillLeft,
                        top: 8 - 2 * stretch,
                        width: pillWidth,
                        height: 56 + 4 * stretch,
                        child: RepaintBoundary(
                          child: Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.identity()
                              ..setEntry(3, 2, 0.001)
                              ..scale(1.0, 1 - 0.10 * stretch)
                              ..setEntry(0, 1, _dx / itemWidth * 0.06),
                            child: _GlassPill(dragging: _dragging),
                          ),
                        ),
                      ),
                      Row(
                        children: <Widget>[
                          for (int i = 0; i < widget.items.length; i++)
                            Expanded(
                              child: Listener(
                                onPointerDown: (_) => _pressTab(i),
                                onPointerUp: (_) => _releaseTab(),
                                onPointerCancel: (_) => _releaseTab(),
                                child: _NavTab(
                                  item: widget.items[i],
                                  selected: i == widget.index,
                                  accent: colors.accent,
                                  pressed: _lensIndex == i,
                                  onTap: () => widget.onTap(i),
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (_lensIndex != null)
                        Positioned(
                          left: _lensIndex! * itemWidth +
                              itemWidth / 2 -
                              _GlassLens.diameter / 2,
                          top: 8 + 28 - _GlassLens.diameter / 2,
                          child: IgnorePointer(
                            child: AnimatedBuilder(
                              animation: _lens,
                              builder: (BuildContext context, Widget? _) {
                                final double p = Curves.easeOutBack
                                    .transform(_lens.value.clamp(0.0, 1.0));
                                return _GlassLens(
                                  icon: widget.items[_lensIndex!].activeIcon,
                                  progress: p,
                                  raw: _lens.value,
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 玻璃透镜：放大 + 折射（模糊背景）+ 色散（红/青错位）+ 彩边
class _GlassLens extends StatelessWidget {
  const _GlassLens({
    required this.icon,
    required this.progress,
    required this.raw,
  });

  static const double diameter = 62;

  final IconData icon;
  final double progress;
  final double raw;

  @override
  Widget build(BuildContext context) {
    final double scale = 0.55 + 0.45 * progress;
    final double opacity = raw.clamp(0.0, 1.0);
    final double chromatic = 1.4 * raw; // 色散错位量

    final Widget glyph = SizedBox(
      width: diameter,
      height: diameter,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          // 红/青错位：模拟透镜色散
          Transform.translate(
            offset: Offset(-chromatic, 0),
            child: Icon(icon, size: 26, color: const Color(0x66FF5A5A)),
          ),
          Transform.translate(
            offset: Offset(chromatic, 0),
            child: Icon(icon, size: 26, color: const Color(0x6600E5FF)),
          ),
          Icon(icon, size: 26, color: Colors.white),
        ],
      ),
    );

    return Opacity(
      opacity: opacity,
      child: Transform.scale(
        scale: scale,
        child: SizedBox(
          width: diameter,
          height: diameter,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              // 透镜本体：模糊背景 + 高光 + 彩边
              ClipOval(
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(
                    sigmaX: 3 + 7 * raw,
                    sigmaY: 3 + 7 * raw,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        center: const Alignment(-0.35, -0.4),
                        radius: 0.85,
                        colors: <Color>[
                          Colors.white.withValues(alpha: 0.42),
                          Colors.white.withValues(alpha: 0.10),
                          Colors.white.withValues(alpha: 0.02),
                        ],
                        stops: const <double>[0.0, 0.55, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
              // 彩边（一圈色散光晕）
              Container(
                width: diameter,
                height: diameter,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: SweepGradient(
                    colors: <Color>[
                      const Color(0x88FF7AC6),
                      const Color(0x8800E5FF),
                      const Color(0x88FFE27A),
                      const Color(0x88FF7AC6),
                    ],
                    transform: const GradientRotation(0.4),
                  ),
                ),
                padding: const EdgeInsets.all(1.2),
                child: const DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle),
                ),
              ),
              // 内部图形
              glyph,
              // 顶部高光
              Positioned(
                top: 8,
                child: Container(
                  width: 26,
                  height: 10,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    gradient: LinearGradient(
                      colors: <Color>[
                        Colors.white.withValues(alpha: 0.55),
                        Colors.white.withValues(alpha: 0.0),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassPill extends StatelessWidget {
  const _GlassPill({required this.dragging});

  final bool dragging;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            const Color(0x8CFFFFFF),
            dragging ? const Color(0x33FFFFFF) : const Color(0x1AFFFFFF),
            const Color(0x33000000),
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ),
      ),
      padding: const EdgeInsets.all(1),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(27),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              dragging ? const Color(0x40FFFFFF) : const Color(0x2EFFFFFF),
              const Color(0x0DFFFFFF),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavTab extends StatelessWidget {
  const _NavTab({
    required this.item,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.pressed = false,
  });

  final LiquidNavItem item;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final bool pressed;

  @override
  Widget build(BuildContext context) {
    final bool dark = context.isDark;
    final Color fg = selected
        ? accent
        : (dark ? Colors.white60 : const Color(0xFF5A6B7B));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          AnimatedScale(
            scale: selected ? 1.08 : 1.0,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            child: AnimatedOpacity(
              // 透镜升起时原图标淡出，视觉上被"吸"进透镜
              opacity: pressed ? 0.15 : 1.0,
              duration: const Duration(milliseconds: 140),
              child: Icon(
                selected ? item.activeIcon : item.icon,
                size: 22,
                color: fg,
                shadows: glassTextShadow,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            item.label,
            style: TideType.caption.copyWith(
              color: fg,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              shadows: glassTextShadow,
            ),
          ),
        ],
      ),
    );
  }
}
