import 'package:applowy_editor_fork/applowy_editor_fork.dart';
import 'package:cses_editor/src/editor/collab_inline_entity_mention.dart';
import 'package:cses_editor/src/editor/editor_inline_line_box.dart';
import 'package:cses_editor/src/model/collab_inline_formula.dart';
import 'package:cses_editor/src/model/collab_mention_tap.dart';
import 'package:cses_editor/src/model/collab_user_mention.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// 检查借用 [node] 是否含需展开为可换行文字的会议/任务原子。
/// [entityTypes] 默认包含两类；旧任务预览策略传入 task 单独筛选，不改变权限。
/// 无 Delta、名称属性缺失或非对象文字返回 false，不读取业务数据。
bool hasFlowingEntityMention(
  Node node, {
  Set<String> entityTypes = const {'meeting', 'task'},
}) =>
    node.delta?.whereType<TextInsert>().any(
      (run) =>
          entityTypes.contains(run.attributes?[collabMentionTypeAttribute]) &&
          run.attributes?[collabInlineMentionAttribute] is String &&
          run.text.contains(collabInlineFormulaCharacter),
    ) ??
    false;

/// 将会议/任务原子投影为可换行标题，并为可选展示前缀与原子维护显示到正文的 UTF-16 映射。
/// 投影只参与渲染，不写回 Delta、身份或原属性；前后普通文字和其他内嵌对象保留原样。
/// 块 State 创建并释放本对象及其点击识别器；重新投影复用仍存在的识别器，移除的立即释放。
///
/// ```dart
/// import 'package:cses_editor/src/editor/collab_entity_text_flow.dart';
/// import 'package:flutter/material.dart';
/// final flow = CollabEntityTextFlow(onTap: (offset) => debugPrint('$offset'));
/// final displayed = flow.project(const TextSpan(text: '普通正文'));
/// final logicalOffset = flow.toDocument(0);
/// // When the block unmounts:
/// flow.dispose();
/// ```
final class CollabEntityTextFlow {
  /// [onTap] 借用块的同步派发入口，传入原子在正文中的 UTF-16 偏移；不拥有其导航资源。
  CollabEntityTextFlow({required this.onTap});

  /// 原子点击入口，由块复核当前节点并选择编辑菜单或只读详情，不修改标题文字。
  final ValueChanged<int> onTap;

  final _recognizers = <int, TapGestureRecognizer>{};
  var _ranges = <({int document, int start, int end})>[];
  var _prefixLength = 0;

  /// 当前段落是否含展示前缀或展开引用，需要使用显示偏移映射。
  bool get isExpanded => _prefixLength != 0 || _ranges.isNotEmpty;

  /// 从借用 [source] 生成显示 Span，仅展开会议和任务占位符。
  /// 返回完整标题，空名称按类型显示“未命名会议/任务”；保留字号、字重与删除线。
  /// [mentionIconResolver] 借用当前宿主同步映射，null/返回 null 使用默认图标；异常交构建边界。
  /// 每次投影重新读取调用方传入的映射，不缓存业务图标或依赖初始服务快照。
  /// [prefix] 是可选的仅展示行内 Widget，占一个显示位置但不占正文字符；null 不增加前缀。
  /// 前缀与正文首行共同排版，续行可使用整段宽度，Widget 生命周期由正文视图管理。
  /// 重建显示偏移映射，复用现有识别器并释放已移除项；不修改源 Span 或正文。
  TextSpan project(
    TextSpan source, {
    IconData? Function(CollabMentionType type)? mentionIconResolver,
    Widget? prefix,
  }) {
    final lengths = <int, int>{};

    /// Walks borrowed [span], preserving text and other embedded objects.
    InlineSpan expand(InlineSpan span) {
      if (span case WidgetSpan(
        child: final CollabInlineEntityMention mention,
      ) when const {'meeting', 'task'}.contains(mention.entityType)) {
        final style = collabEntityMentionTextStyle(mention.style);
        final offset = mention.offset;
        final recognizer = _recognizers.putIfAbsent(
          offset,
          () => TapGestureRecognizer()..onTap = () => onTap(offset),
        );
        final title = mention.name.isEmpty
            ? (mention.entityType == 'meeting' ? '未命名会议' : '未命名任务')
            : mention.name;
        // The joiners keep the icon, thin space and start of the title together.
        final text = '\u2060\u2009\u2060$title';
        lengths[offset] = 1 + text.length;
        return TextSpan(
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: recognizer.onTap,
                child: Icon(
                  collabEntityMentionIcon(
                    mention.entityType,
                    resolver: mentionIconResolver,
                  ),
                  size: style.fontSize ?? 16,
                  color: style.color,
                ),
              ),
            ),
            _EntityTitleSpan(text: text, style: style, recognizer: recognizer),
          ],
        );
      }
      if (span case TextSpan(children: final children?)) {
        final expanded = children.map(expand).toList(growable: false);
        for (var i = 0; i < children.length; i++) {
          if (!identical(children[i], expanded[i])) {
            return span.copyWith(children: expanded);
          }
        }
      }
      return span;
    }

    final projected = expand(source) as TextSpan;
    for (final offset in _recognizers.keys.toList()) {
      if (!lengths.containsKey(offset)) _recognizers.remove(offset)!.dispose();
    }
    _prefixLength = prefix == null ? 0 : 1;
    var extra = _prefixLength;
    _ranges = [];
    for (final offset in lengths.keys.toList()..sort()) {
      final start = offset + extra;
      final length = lengths[offset]!;
      _ranges.add((document: offset, start: start, end: start + length));
      extra += length - 1;
    }
    return prefix == null
        ? projected
        : TextSpan(
            style: projected.style,
            children: [
              prefix is EditorInlineLineBox
                  ? _DisplayPrefixSpan(
                      child: prefix,
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      style: TextStyle(
                        fontSize: prefix.style.fontSize ?? 16,
                        height: 1,
                      ),
                    )
                  : _DisplayPrefixSpan(child: prefix),
              projected,
            ],
          );
  }

  /// 返回正文边界 [offset] 对应的显示位置，正文零偏移始终位于展示前缀之后。
  int toDisplay(int offset) {
    var extra = _prefixLength;
    for (final range in _ranges) {
      if (offset <= range.document) break;
      extra += range.end - range.start - 1;
    }
    return offset + extra;
  }

  /// 返回显示 UTF-16 [offset] 命中的会议/任务原子的正文位置，普通文字返回 null。
  int? entityAt(int offset) {
    for (final range in _ranges) {
      if (offset < range.start) break;
      if (offset < range.end) return range.document;
    }
    return null;
  }

  /// Maps display [offset] to a document boundary. Inside an atom [trailing]
  /// can choose its end or start, and null chooses the nearer logical edge.
  /// 展示前缀及其两侧均映射到正文零偏移，不产生负数位置。
  int toDocument(int offset, {bool? trailing}) {
    if (offset <= _prefixLength) return 0;
    var extra = _prefixLength;
    for (final range in _ranges) {
      if (offset <= range.start) break;
      if (offset < range.end) {
        final atEnd = trailing ?? (offset - range.start >= range.end - offset);
        return range.document + (atEnd ? 1 : 0);
      }
      extra += range.end - range.start - 1;
    }
    return offset - extra;
  }

  /// Finds the actual display paragraph below borrowed [object], skipping
  /// placeholders and any RichText inside the inline widgets.
  RenderParagraph? paragraphIn(RenderObject? object) {
    if (object is RenderParagraph &&
        !object.text.visitChildren(
          (span) => span is! _EntityTitleSpan && span is! _DisplayPrefixSpan,
        )) {
      return object;
    }
    RenderParagraph? result;
    object?.visitChildren((child) => result ??= paragraphIn(child));
    return result;
  }

  /// Releases the tap recognizers owned by this projection.
  void dispose() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    _recognizers.clear();
    _ranges = [];
    _prefixLength = 0;
  }
}

/// 标识仅展示的行内前缀，使光标测量能找到包含前缀的正文而非胶囊内部文字。
final class _DisplayPrefixSpan extends WidgetSpan {
  /// [child] 是借用的前缀 Widget；默认按首行中线排版，配合 [EditorInlineLineBox] 时使用 [alignment]、[baseline] 与 [style] 对齐文字基线。
  const _DisplayPrefixSpan({
    required super.child,
    super.alignment = PlaceholderAlignment.middle,
    super.baseline,
    super.style,
  });
}

/// Marks an expanded title so caret geometry can locate the display paragraph.
final class _EntityTitleSpan extends TextSpan {
  /// [text] is the display-only title with borrowed [style] and [recognizer].
  const _EntityTitleSpan({
    required super.text,
    required super.style,
    required super.recognizer,
  });
}
