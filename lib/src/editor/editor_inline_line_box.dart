import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// 按正文基准样式测量单行高度与字母基线，并将行内组件垂直居中对齐到同一文字基线。
///
/// 用于纯行内对象行（如角色前缀胶囊与人员提及）在缺少普通文字 run 时，避免 SkParagraph
/// `PlaceholderAlignment.middle` 退化到基线中点导致行高膨胀或同行胶囊上下错位。
/// 本组件只执行同步排版与静态测量缓存，不持有编辑会话或外部资源。
///
/// ```dart
/// import 'package:cses_editor/cses_editor.dart';
/// import 'package:flutter/widgets.dart';
/// const style = TextStyle(fontSize: 16, height: 2);
/// final span = WidgetSpan(
///   alignment: PlaceholderAlignment.baseline,
///   baseline: TextBaseline.alphabetic,
///   child: EditorInlineLineBox(
///     style: style,
///     child: const Text('标签'),
///   ),
/// );
/// ```
class EditorInlineLineBox extends StatelessWidget {
  /// [key] 保持组件身份，[style] 提供未缩放的正文基准字号/字体/行高，
  /// [textHeightBehavior] 提供行距分配策略（默认上下均分且首尾应用行高），
  /// [child] 为需要垂直居中于整行内的行内组件，不转移其外部资源所有权。
  const EditorInlineLineBox({
    super.key,
    required this.style,
    required this.child,
    this.textHeightBehavior = const TextHeightBehavior(
      applyHeightToFirstAscent: true,
      applyHeightToLastDescent: true,
      leadingDistribution: TextLeadingDistribution.even,
    ),
  });

  /// 未缩放的正文基准样式，由所属 RichText 的 textScaler 统一缩放。
  final TextStyle style;

  /// 与所属 RichText 一致的行高与行距分配行为。
  final TextHeightBehavior textHeightBehavior;

  /// 居中放置于单行占位框内的行内组件。
  final Widget child;

  /// 按样式键缓存未缩放的单行高度与字母基线，避免重复构建 TextPainter。
  static final Map<_LineMetricsKey, ({double height, double baseline})> _cache =
      {};

  /// 测量 [style] 在 [behavior] 下单行文字的自然高度与字母基线；结果按样式键缓存。
  static ({double height, double baseline}) _measure(
    TextStyle style,
    TextHeightBehavior behavior,
  ) {
    final normalized = TextStyle(
      fontFamily: style.fontFamily,
      fontSize: style.fontSize ?? 16,
      height: style.height ?? 1.5,
      fontWeight: style.fontWeight,
      fontStyle: style.fontStyle,
    );
    final key = _LineMetricsKey(
      fontFamily: normalized.fontFamily,
      fontSize: normalized.fontSize!,
      height: normalized.height!,
      fontWeight: normalized.fontWeight,
      fontStyle: normalized.fontStyle,
      applyFirst: behavior.applyHeightToFirstAscent,
      applyLast: behavior.applyHeightToLastDescent,
      leadingDistribution: behavior.leadingDistribution,
    );
    return _cache.putIfAbsent(key, () {
      final painter = TextPainter(
        text: TextSpan(text: ' ', style: normalized),
        textDirection: TextDirection.ltr,
        textHeightBehavior: behavior,
      )..layout();
      try {
        final height = painter.height > 0
            ? painter.height
            : normalized.fontSize! * normalized.height!;
        final baseline = painter.computeDistanceToActualBaseline(
          TextBaseline.alphabetic,
        );
        return (height: height, baseline: baseline.clamp(0.0, height));
      } finally {
        painter.dispose();
      }
    });
  }

  /// 在 [context] 中构建带固定文字基线的整行居中占位，无副作用。
  @override
  Widget build(BuildContext context) {
    final metrics = _measure(style, textHeightBehavior);
    return _FixedBaselineBox(
      lineHeight: metrics.height,
      baseline: metrics.baseline,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: metrics.height),
        child: Center(widthFactor: 1, heightFactor: 1, child: child),
      ),
    );
  }
}

/// 缓存单行基线测量结果的不可变值键。
final class _LineMetricsKey {
  /// 记录影响单行高度与字母基线的全部字体和行高参数。
  const _LineMetricsKey({
    required this.fontFamily,
    required this.fontSize,
    required this.height,
    required this.fontWeight,
    required this.fontStyle,
    required this.applyFirst,
    required this.applyLast,
    required this.leadingDistribution,
  });

  final String? fontFamily;
  final double fontSize;
  final double height;
  final FontWeight? fontWeight;
  final FontStyle? fontStyle;
  final bool applyFirst;
  final bool applyLast;
  final TextLeadingDistribution leadingDistribution;

  /// 按全部排版参数比较缓存键是否等价。
  @override
  bool operator ==(Object other) =>
      other is _LineMetricsKey &&
      other.fontFamily == fontFamily &&
      other.fontSize == fontSize &&
      other.height == height &&
      other.fontWeight == fontWeight &&
      other.fontStyle == fontStyle &&
      other.applyFirst == applyFirst &&
      other.applyLast == applyLast &&
      other.leadingDistribution == leadingDistribution;

  /// 组合全部排版参数生成哈希值。
  @override
  int get hashCode => Object.hash(
    fontFamily,
    fontSize,
    height,
    fontWeight,
    fontStyle,
    applyFirst,
    applyLast,
    leadingDistribution,
  );
}

/// 在不偏移子组件几何的前提下，向父级 RenderParagraph 暴露固定字母基线。
class _FixedBaselineBox extends SingleChildRenderObjectWidget {
  /// [lineHeight] 为基准行高，[baseline] 为对应的字母基线纵坐标，[child] 为已居中子组件。
  const _FixedBaselineBox({
    required this.lineHeight,
    required this.baseline,
    required super.child,
  });

  final double lineHeight;
  final double baseline;

  /// 创建暴露固定基线的代理渲染对象。
  @override
  _RenderFixedBaselineBox createRenderObject(BuildContext context) =>
      _RenderFixedBaselineBox(lineHeight, baseline);

  /// 同步更新借用的 [renderObject] 基准行高与基线位置。
  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFixedBaselineBox renderObject,
  ) {
    renderObject.configure(lineHeight: lineHeight, baseline: baseline);
  }
}

/// 保持子组件原有布局尺寸与偏移，仅覆写基线查询以对齐同行文字与占位。
class _RenderFixedBaselineBox extends RenderProxyBox {
  /// 以初始 [_lineHeight] 和 [_baseline] 构造代理渲染对象。
  _RenderFixedBaselineBox(this._lineHeight, this._baseline);

  double _lineHeight;
  double _baseline;

  /// 更新 [lineHeight] 与 [baseline]，发生变化时触发重新布局。
  void configure({required double lineHeight, required double baseline}) {
    if (_lineHeight == lineHeight && _baseline == baseline) return;
    _lineHeight = lineHeight;
    _baseline = baseline;
    markNeedsLayout();
  }

  /// 按当前实际高度 [actualHeight] 调整基线：子组件超过基准行高时上下均分增量以保持居中。
  double _effectiveBaseline(double actualHeight) =>
      _baseline + math.max(0.0, actualHeight - _lineHeight) / 2;

  /// 返回供 WidgetSpan 基线对齐使用的实际字母基线，不读取内部子文字基线。
  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      _effectiveBaseline(hasSize ? size.height : _lineHeight);

  /// 返回干布局阶段与实际布局一致的字母基线。
  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) => _effectiveBaseline(computeDryLayout(constraints).height);
}
