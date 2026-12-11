import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:applowy_editor_fork/applowy_editor_fork.dart';
import 'package:cses_editor/src/model/collab_block_colors.dart';
import 'package:cses_editor/src/editor/appflowy_block_editor_adapter.dart';
import 'package:cses_editor/src/editor/collab_ordered_marker.dart';
import 'package:cses_editor/src/editor/collab_inline_entity_mention.dart';
import 'package:cses_editor/src/editor/collab_entity_text_flow.dart';
import 'package:cses_editor/src/editor/core/editor_command_context.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// 两端对齐由 Flutter 原生排版；分散对齐使用相同文本和 UTF-16 偏移展开字距。
TextAlign collabTextAlign(Node node) =>
    switch (node.attributes[blockComponentAlign]) {
      'center' => TextAlign.center,
      'right' => TextAlign.right,
      'justify' || 'distributed' => TextAlign.justify,
      _ => TextAlign.left,
    };

/// 复用标准块的样式与操作，分散对齐、展示前缀和会议/任务换行引用使用共用文字外壳。
/// 宿主通过公开排版入口取得包装器，不接管正文资源。
///
/// ```dart
/// import 'package:applowy_editor_fork/applowy_editor_fork.dart';
/// import 'package:cses_editor/cses_editor.dart';
/// final builder = configureEditorTextBlock(
///   ParagraphBlockComponentBuilder(), ParagraphBlockKeys.type);
/// // 注册到借用 EditorState 的 AppFlowyEditor.blockComponentBuilders。
/// ```
class CollabTextAlignmentBuilder extends BlockComponentBuilder {
  /// [standard]提供原生排版和可选列表标记，仅借用，不拥有编辑会话。
  /// [inlinePrefixBuilder] 可选，借用上下文和节点生成只占首行的展示前缀，null 保留原布局。
  CollabTextAlignmentBuilder(this.standard, {this.inlinePrefixBuilder})
    : super(configuration: standard.configuration) {
    standard.configuration = standard.configuration.copyWith(
      textAlign: collabTextAlign,
    );
    validate = standard.validate;
  }

  /// 借用的原生构建器，复用其自定义列表标记。
  final BlockComponentBuilder standard;

  /// 宿主的纯展示回调；前缀不写入模型，其生命周期由块视图管理。
  final Widget? Function(BuildContext context, Node node)? inlinePrefixBuilder;

  /// 在借用的[context]中构建共用文字块，保留宿主列表/引用标记、段落占位策略及光标垂直校正。
  @override
  BlockComponentWidget build(BlockComponentContext context) {
    final prefix = inlinePrefixBuilder?.call(
      context.buildContext,
      context.node,
    );
    final original = standard.build(context);
    return _CollabTextBlock(
      key: context.node.key,
      standard: standard,
      inlinePrefix: prefix,
      node: context.node,
      configuration: original.configuration,
      showActions: original.showActions,
      actionBuilder: original.actionBuilder,
      actionTrailingBuilder: original.actionTrailingBuilder,
    );
  }
}

class _CollabTextBlock extends BlockComponentStatefulWidget {
  /// [key]维持组件身份，[node]和[configuration]为借用的正文及排版配置。
  /// [standard]提供自定义标记，[showActions]/[actionBuilder]/[actionTrailingBuilder]沿用原生块动作。
  /// [inlinePrefix] 是只占首行的展示 Widget，null 时正文不增加显示占位。
  const _CollabTextBlock({
    super.key,
    required super.node,
    required super.configuration,
    required this.standard,
    this.inlinePrefix,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
  });

  /// 借用的原生构建器，不承担资源释放。
  final BlockComponentBuilder standard;

  /// 由宿主提供的可选前缀，框架管理其挂载，不参与正文序列化。
  final Widget? inlinePrefix;

  /// 创建本块的原生选区与输入委托。
  @override
  createState() => _CollabTextBlockState();
}

class _CollabTextBlockState extends State<_CollabTextBlock>
    with
        SelectableMixin,
        DefaultSelectableMixin,
        BlockComponentConfigurable,
        BlockComponentBackgroundColorMixin,
        NestedBlockComponentStatefulWidgetMixin,
        BlockComponentTextDirectionMixin,
        BlockComponentAlignMixin {
  @override
  final forwardKey = GlobalKey(debugLabel: 'collab-rich-text');
  @override
  GlobalKey get containerKey => node.key;
  @override
  final blockComponentKey = GlobalKey(debugLabel: 'collab-text-block');
  @override
  Node get node => widget.node;
  @override
  BlockComponentConfiguration get configuration => widget.configuration;
  late final _flow = CollabEntityTextFlow(
    onTap: (offset) =>
        showCollabEntityMentionActions(context, editorState, node, offset),
  );

  /// 段落块占位显示标记；仅在包装 ParagraphBlockComponentBuilder 时按选区或宿主回调更新。
  bool _showPlaceholder = false;

  /// 初始化段落占位监听，与原生 ParagraphBlockComponent 保持一致。
  @override
  void initState() {
    super.initState();
    if (widget.standard is ParagraphBlockComponentBuilder) {
      editorState.selectionNotifier.addListener(_onSelectionChange);
      _syncShowPlaceholder(notify: false);
    }
  }

  /// 在 [oldWidget] 变更构建器或节点路径时同步占位监听与显示状态。
  @override
  void didUpdateWidget(covariant _CollabTextBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    final had = oldWidget.standard is ParagraphBlockComponentBuilder;
    final has = widget.standard is ParagraphBlockComponentBuilder;
    if (!had && has) {
      editorState.selectionNotifier.addListener(_onSelectionChange);
      _syncShowPlaceholder(notify: false);
    } else if (had && !has) {
      editorState.selectionNotifier.removeListener(_onSelectionChange);
      _showPlaceholder = false;
    } else if (has &&
        (oldWidget.standard != widget.standard ||
            !oldWidget.node.path.equals(widget.node.path))) {
      _syncShowPlaceholder(notify: false);
    }
  }

  /// 响应选区变化，按段落占位规则刷新 [_showPlaceholder]。
  void _onSelectionChange() => _syncShowPlaceholder(notify: true);

  /// 按当前选区或段落构建器的 showPlaceholder 回调计算占位显示状态；[notify] 控制是否触发重建。
  void _syncShowPlaceholder({required bool notify}) {
    final standard = widget.standard;
    if (standard is! ParagraphBlockComponentBuilder) return;
    final selection = editorState.selection;
    final next = standard.showPlaceholder != null
        ? standard.showPlaceholder!(editorState, node)
        : (selection != null &&
              selection.isSingle &&
              selection.start.path.equals(node.path));
    if (next != _showPlaceholder) {
      if (notify && mounted) {
        setState(() => _showPlaceholder = next);
      } else {
        _showPlaceholder = next;
      }
    }
  }

  /// 释放本块持有的点击识别器并注销段落占位选区监听。
  @override
  void dispose() {
    if (widget.standard is ParagraphBlockComponentBuilder) {
      editorState.selectionNotifier.removeListener(_onSelectionChange);
    }
    _flow.dispose();
    super.dispose();
  }

  /// 将显示 [position] 映射到正文；[trailing] 控制引用内部命中起点或终点，null 取最近边界。
  /// 空正文展示占位文字时始终返回零偏移，不将占位或前缀长度写入选区。
  Position _documentPosition(Position position, {bool? trailing}) =>
      position.copyWith(
        offset: _flow
            .toDocument(position.offset, trailing: trailing)
            .clamp(0, node.delta!.length),
      );

  /// Maps both display endpoints in [selection] back to document coordinates.
  /// A nonempty drag snaps an interior endpoint outwards to include the atom.
  Selection _documentSelection(Selection selection) {
    if (selection.isCollapsed) {
      return Selection.collapsed(_documentPosition(selection.start));
    }
    final range = selection.normalized;
    final mapped = Selection(
      start: _documentPosition(range.start, trailing: false),
      end: _documentPosition(range.end, trailing: true),
    );
    return selection.start == range.start ? mapped : mapped.reversed;
  }

  /// Hit-tests [start] in global coordinates and returns a model offset.
  @override
  Position getPositionInOffset(Offset start) =>
      _documentPosition(forward.getPositionInOffset(start));

  /// Hit-tests the global [start] and [end] of a drag as an atomic selection.
  @override
  Selection getSelectionInRange(Offset start, Offset end) =>
      _documentSelection(forward.getSelectionInRange(start, end));

  /// Finds the caret near global [offset] using the same word rules as the editor.
  @override
  Selection? getWordEdgeInOffset(Offset offset) {
    final hit = forward.getPositionInOffset(offset);
    if (_flow.entityAt(hit.offset) != null) {
      return Selection.collapsed(_documentPosition(hit));
    }
    final wordEdge = forward.getWordEdgeInOffset(offset);
    return wordEdge == null ? null : _documentSelection(wordEdge);
  }

  /// Returns the entire atom for a global [offset] within its rendered title.
  @override
  Selection? getWordBoundaryInOffset(Offset offset) {
    final atom = _flow.entityAt(forward.getPositionInOffset(offset).offset);
    if (atom != null) return _atomSelection(atom);
    final word = forward.getWordBoundaryInOffset(offset);
    return word == null ? null : _documentSelection(word);
  }

  /// Resolves the word containing document [position], selecting meeting/task atoms whole.
  @override
  Selection? getWordBoundaryInPosition(Position position) {
    final displayOffset = _flow.toDisplay(position.offset);
    final atom = _flow.entityAt(displayOffset);
    if (atom != null) return _atomSelection(atom);
    final word = forward.getWordBoundaryInPosition(
      position.copyWith(offset: displayOffset),
    );
    return word == null ? null : _documentSelection(word);
  }

  /// Returns the single document character at meeting/task [offset].
  Selection _atomSelection(int offset) => Selection.single(
    path: node.path,
    startOffset: offset,
    endOffset: offset + 1,
  );

  /// Maps model [selection] to display rectangles, including every line of a
  /// selected meeting/task. [shiftWithBaseOffset] selects block-local coordinates.
  @override
  List<Rect> getRectsInSelection(
    Selection selection, {
    bool shiftWithBaseOffset = false,
  }) {
    if (!_flow.isExpanded) {
      return super.getRectsInSelection(
        selection,
        shiftWithBaseOffset: shiftWithBaseOffset,
      );
    }
    final range = selection.normalized;
    final path = node.path;
    if (path < range.start.path || path > range.end.path) return [];
    final start = path.equals(range.start.path) ? range.start.offset : 0;
    final end = path.equals(range.end.path)
        ? range.end.offset
        : node.delta!.length;
    return super.getRectsInSelection(
      Selection.single(
        path: path,
        startOffset: _flow.toDisplay(start),
        endOffset: _flow.toDisplay(end),
      ),
      shiftWithBaseOffset: shiftWithBaseOffset,
    );
  }

  /// 定位正文 [position] 对应的光标矩形；[shiftWithBaseOffset] 控制是否叠加块内偏移。
  /// 非空段落统一通过正文 RenderParagraph 计算并校正尾随空格与行内对象(U+FFFC)边界的纵坐标与高度，
  /// 避免大行高下光标在刚插入 @ 空格后偏上、删除空格后下坠或高度跳变。
  @override
  Rect? getCursorRectInPosition(
    Position position, {
    bool shiftWithBaseOffset = false,
  }) {
    if (position.offset < 0 || position.offset > node.delta!.length) {
      return null;
    }
    if (!_flow.isExpanded && node.delta!.isEmpty) {
      final raw = super.getCursorRectInPosition(
        position,
        shiftWithBaseOffset: shiftWithBaseOffset,
      );
      if (raw == null || raw.height <= 0) return raw;
      final baseStyle = textStyleWithTextSpan();
      final glyphHeight = _measureTightGlyphHeight(
        baseStyle.fontSize != null
            ? baseStyle
            : editorState.editorStyle.textStyleConfiguration.text,
        textDirection(),
        TextScaler.linear(editorState.editorStyle.textScaleFactor),
        raw.height,
      );
      final height = math.min(glyphHeight, raw.height);
      final top = raw.top + (raw.height - height) / 2;
      return Rect.fromLTWH(raw.left, top, raw.width, height);
    }
    final paragraph = _bodyParagraph();
    if (paragraph == null ||
        !paragraph.hasSize ||
        (kDebugMode && paragraph.debugNeedsLayout)) {
      return null;
    }
    final displayOffset = _flow.isExpanded
        ? _flow.toDisplay(position.offset)
        : position.offset;
    final caret = TextPosition(offset: displayOffset);
    final origin = paragraph.getOffsetForCaret(caret, Rect.zero);
    final width = editorState.editorStyle.cursorWidth;
    final (:top, :height) = _alignedCursorVerticalBounds(
      paragraph,
      displayOffset,
      origin.dy,
      paragraph.getFullHeightForCaret(caret),
    );
    return Rect.fromLTWH(
      math.max(0, origin.dx - width / 2),
      top,
      width,
      height,
    ).shift(baseOffset(shiftWithBaseOffset: shiftWithBaseOffset));
  }

  /// 在 [forwardKey] 子树中定位正文 RenderParagraph，跳过占位文本及内嵌 WidgetSpan 内部文字。
  RenderParagraph? _bodyParagraph() {
    final root = forwardKey.currentContext?.findRenderObject();
    if (_flow.isExpanded) {
      return _flow.paragraphIn(root);
    }

    /// 递归查找 [object] 下由主正文构造的 RenderParagraph（根 TextSpan 必含非空 children），
    /// 命中任意 RenderParagraph 后不再深入其 WidgetSpan 子树。
    RenderParagraph? findBody(RenderObject? object) {
      if (object is RenderParagraph) {
        final span = object.text;
        if (span is TextSpan && span.children != null) {
          return object;
        }
        return null;
      }
      RenderParagraph? result;
      object?.visitChildren((child) => result ??= findBody(child));
      return result;
    }

    return findBody(root);
  }

  /// 校正 [paragraph] 在显示偏移 [displayOffset] 处的光标纵坐标 [rawTop] 与高度 [rawHeight]。
  /// 普通字符与尾随空格统一按 tight 字形框对齐，消除大行高下 EOT 尾随空格偏上及行内/行末高度跳变；
  /// 行内对象(U+FFFC)前后按所在行框居中至标准字形高度，避免删除尾随空格后光标下坠或跳变。
  /// 手动换行(\n)形成的空行与无可用行框场景保留引擎原始坐标。
  ({double top, double height}) _alignedCursorVerticalBounds(
    RenderParagraph paragraph,
    int displayOffset,
    double rawTop,
    double rawHeight,
  ) {
    final plain = paragraph.text.toPlainText();
    if (plain.isEmpty || displayOffset < 0 || displayOffset > plain.length) {
      return (top: rawTop, height: rawHeight);
    }
    if (displayOffset < plain.length) {
      final codeUnit = plain.codeUnitAt(displayOffset);
      if (codeUnit == 0x0A) {
        if (displayOffset > 0 && plain.codeUnitAt(displayOffset - 1) != 0x0A) {
          return _boundsForCharacter(
            paragraph,
            displayOffset - 1,
            plain.codeUnitAt(displayOffset - 1),
            rawTop,
            rawHeight,
          );
        }
        return _centeredGlyphBoundsInRect(paragraph, rawTop, rawHeight);
      }
      return _boundsForCharacter(
        paragraph,
        displayOffset,
        codeUnit,
        rawTop,
        rawHeight,
      );
    }
    if (displayOffset <= 0 || plain.codeUnitAt(displayOffset - 1) == 0x0A) {
      return _centeredGlyphBoundsInRect(paragraph, rawTop, rawHeight);
    }
    final lastIndex = displayOffset - 1;
    final lastRange = TextSelection(
      baseOffset: lastIndex,
      extentOffset: displayOffset,
    );
    final lineBoxes = paragraph.getBoxesForSelection(
      lastRange,
      boxHeightStyle: ui.BoxHeightStyle.max,
    );
    if (lineBoxes.isEmpty) {
      return (top: rawTop, height: rawHeight);
    }
    final lineBox = lineBoxes.last;
    if (rawTop >= lineBox.bottom - 0.5) {
      return _centeredGlyphBoundsInRect(paragraph, rawTop, rawHeight);
    }
    return _boundsForCharacter(
      paragraph,
      lastIndex,
      plain.codeUnitAt(lastIndex),
      rawTop,
      rawHeight,
      useLastBox: true,
    );
  }

  /// 按 [paragraph] 中索引 [charIndex]（码元为 [codeUnit]）的字符盒计算光标纵坐标与高度。
  /// [useLastBox] 为 true 时取该范围末尾盒；无有效盒时回退 [rawTop] 与 [rawHeight]。
  ({double top, double height}) _boundsForCharacter(
    RenderParagraph paragraph,
    int charIndex,
    int codeUnit,
    double rawTop,
    double rawHeight, {
    bool useLastBox = false,
  }) {
    final range = TextSelection(
      baseOffset: charIndex,
      extentOffset: charIndex + 1,
    );
    final lineBoxes = paragraph.getBoxesForSelection(
      range,
      boxHeightStyle: ui.BoxHeightStyle.max,
    );
    if (lineBoxes.isEmpty) {
      return (top: rawTop, height: rawHeight);
    }
    final lineBox = useLastBox ? lineBoxes.last : lineBoxes.first;
    if (codeUnit != 0xFFFC) {
      final tightBoxes = paragraph.getBoxesForSelection(
        range,
        boxHeightStyle: ui.BoxHeightStyle.tight,
      );
      if (tightBoxes.isNotEmpty) {
        final tight = useLastBox ? tightBoxes.last : tightBoxes.first;
        final tightHeight = tight.bottom - tight.top;
        final lineHeight = lineBox.bottom - lineBox.top;
        if (tightHeight > 0 && lineHeight > 0) {
          final height = math.min(tightHeight, lineHeight);
          final top = tight.top.clamp(lineBox.top, lineBox.bottom - height);
          return (top: top, height: height);
        }
      }
    }
    return _centeredGlyphBoundsInLine(paragraph, lineBox, rawHeight);
  }

  /// 将基于 [paragraph] 测得的标准字形高度垂直居中于从 [rawTop] 开始、高为 [rawHeight] 的行框内。
  ({double top, double height}) _centeredGlyphBoundsInRect(
    RenderParagraph paragraph,
    double rawTop,
    double rawHeight,
  ) {
    if (rawHeight <= 0) {
      return (top: rawTop, height: rawHeight);
    }
    final baseStyle =
        paragraph.text.style ??
        editorState.editorStyle.textStyleConfiguration.text;
    final glyphHeight = _measureTightGlyphHeight(
      baseStyle,
      paragraph.textDirection,
      paragraph.textScaler,
      rawHeight,
    );
    final height = math.min(glyphHeight, rawHeight);
    final top = rawTop + (rawHeight - height) / 2;
    return (top: top, height: height);
  }

  /// 使用 [paragraph] 当前字号与缩放测得标准字形高度，并在 [lineBox] 内垂直居中。
  /// 无法测得有效高度时回退 [fallbackHeight] 且不超过行框高度。
  ({double top, double height}) _centeredGlyphBoundsInLine(
    RenderParagraph paragraph,
    TextBox lineBox,
    double fallbackHeight,
  ) {
    final lineHeight = lineBox.bottom - lineBox.top;
    if (lineHeight <= 0) {
      return (top: lineBox.top, height: fallbackHeight);
    }
    final baseStyle =
        paragraph.text.style ??
        editorState.editorStyle.textStyleConfiguration.text;
    final glyphHeight = _measureTightGlyphHeight(
      baseStyle,
      paragraph.textDirection,
      paragraph.textScaler,
      fallbackHeight,
    );
    final height = math.min(glyphHeight, lineHeight);
    final top = lineBox.top + (lineHeight - height) / 2;
    return (top: top, height: height);
  }

  /// 按 [style]、[direction] 与 [scaler] 测量单字符紧贴字形高度；测量失败时返回 [fallbackHeight]。
  double _measureTightGlyphHeight(
    TextStyle style,
    TextDirection direction,
    TextScaler scaler,
    double fallbackHeight,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: ' ', style: style),
      textDirection: direction,
      textScaler: scaler,
    )..layout();
    try {
      final boxes = painter.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 1),
        boxHeightStyle: ui.BoxHeightStyle.tight,
      );
      if (boxes.isNotEmpty) {
        final measured = boxes.first.bottom - boxes.first.top;
        if (measured > 0) {
          return measured;
        }
      }
      return fallbackHeight;
    } finally {
      painter.dispose();
    }
  }

  /// 按[direction]复用宿主的列表标记；未自定义时保留原有默认标记。
  Widget? _marker(TextDirection direction) {
    final standard = widget.standard;
    if (standard is NumberedListBlockComponentBuilder &&
        standard.iconBuilder != null) {
      return standard.iconBuilder!(context, node, direction);
    }
    if (standard is BulletedListBlockComponentBuilder &&
        standard.iconBuilder != null) {
      return standard.iconBuilder!(context, node);
    }
    if (standard is TodoListBlockComponentBuilder &&
        standard.iconBuilder != null) {
      return standard.iconBuilder!(context, node, () async {
        if (!editorState.editable || editorState.isDisposed) return;
        await editorState.apply(
          editorState.transaction..updateNode(node, {
            TodoListBlockKeys.checked:
                node.attributes[TodoListBlockKeys.checked] != true,
          }),
        );
      });
    }
    final scale = editorState.editorStyle.textScaleFactor;
    switch (node.type) {
      case NumberedListBlockKeys.type:
        return buildCollabOrderedMarker(context, node, direction);
      case BulletedListBlockKeys.type:
        return SizedBox(
          width: 26 * scale,
          height: 22 * scale,
          child: Center(child: Text('•', textScaler: TextScaler.linear(scale))),
        );
      case TodoListBlockKeys.type:
        return SizedBox(
          width: 26 * scale,
          height: 22 * scale,
          child: Checkbox(
            value: node.attributes[TodoListBlockKeys.checked] == true,
            onChanged: !editorState.editable
                ? null
                : (value) async {
                    await editorState.apply(
                      editorState.transaction
                        ..updateNode(node, {TodoListBlockKeys.checked: value}),
                    );
                  },
          ),
        );
      default:
        return null;
    }
  }

  /// 在借用 [context] 中复用块样式，将展示前缀及会议/任务标题交给正文排版。
  /// 空正文的前缀与占位文字共用一棵显示树，输入仍从模型零偏移开始。
  /// [withBackgroundColor] 由嵌套布局决定是否由本块绘制背景。
  @override
  Widget buildComponent(
    BuildContext context, {
    bool withBackgroundColor = true,
  }) {
    final direction = calculateTextDirection(
      layoutDirection: Directionality.maybeOf(context),
    );
    final marker = _marker(direction);
    final distributed = node.attributes[blockComponentAlign] == 'distributed';
    final effectivePlaceholder = widget.inlinePrefix != null
        ? ''
        : widget.standard is ParagraphBlockComponentBuilder
        ? (_showPlaceholder ? placeholderText : ' ')
        : placeholderText;

    /// 构建包含当前正文装饰与可选分散排版（依赖 [maxWidth]）的 AppFlowyRichText。
    Widget buildRichText(double? maxWidth) => AppFlowyRichText(
      key: forwardKey,
      delegate: this,
      node: node,
      editorState: editorState,
      textAlign: alignment?.toTextAlign ?? textAlign,
      textDirection: direction,
      placeholderText: effectivePlaceholder,
      placeholderTextSpanDecorator: (span) => span.updateTextStyle(
        placeholderTextStyleWithTextSpan(textSpan: span),
      ),
      textSpanDecorator: (span) {
        var styled = span.updateTextStyle(
          textStyleWithTextSpan(textSpan: span),
        );
        if (node.type == TodoListBlockKeys.type &&
            node.attributes[TodoListBlockKeys.checked] == true) {
          styled = styled.updateTextStyle(
            TextStyle(
              decoration: TextDecoration.lineThrough,
              color: Colors.grey.shade400,
            ),
          );
        }
        // AppFlowy 同时用此回调修饰单个格式分段；只有完整树参与行布局。
        if (span.children == null) return styled;
        if (widget.inlinePrefix != null && node.delta!.isEmpty) {
          styled = styled.copyWith(
            children: [
              TextSpan(
                text: placeholderText,
                style: placeholderTextStyleWithTextSpan(textSpan: span),
              ),
            ],
          );
        }
        // 当前宿主只提供图标，投影继续负责字号、颜色、换行及原子偏移，不缓存初始服务。
        styled = _flow.project(
          styled,
          prefix: widget.inlinePrefix,
          mentionIconResolver: EditorCommandContext.of(
            editorState,
          ).services.mentionIconResolver,
        );
        return !distributed || maxWidth == null
            ? styled
            : distributeTextSpan(
                styled,
                width: maxWidth,
                direction: direction,
                scaler: TextScaler.linear(
                  editorState.editorStyle.textScaleFactor,
                ),
              );
      },
      cursorColor: editorState.editorStyle.cursorColor,
      selectionColor: editorState.editorStyle.selectionColor,
      cursorWidth: editorState.editorStyle.cursorWidth,
    );

    Widget text = distributed
        ? LayoutBuilder(
            builder: (context, constraints) =>
                buildRichText(constraints.maxWidth),
          )
        : buildRichText(null);
    if (marker != null) {
      text = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        textDirection: direction,
        children: [
          marker,
          Expanded(child: text),
        ],
      );
    }
    if (node.type == QuoteBlockKeys.type) {
      final standard = widget.standard;
      if (!distributed &&
          standard is QuoteBlockComponentBuilder &&
          standard.iconBuilder != null) {
        text = IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            textDirection: direction,
            children: [
              standard.iconBuilder!(context, node),
              Expanded(child: text),
            ],
          ),
        );
      } else {
        text = Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color:
                    parseCollabBlockColor(
                      node.attributes[csesBlockBorderColorAttribute] as String?,
                    ) ??
                    const Color(0xff00bcf0),
                width: 3,
              ),
            ),
          ),
          padding: const EdgeInsets.only(left: 8),
          child: text,
        );
      }
    }
    Widget child = Container(
      key: blockComponentKey,
      decoration: withBackgroundColor ? decoration : null,
      padding: padding,
      alignment: marker == null && node.type != QuoteBlockKeys.type
          ? alignment
          : null,
      width: double.infinity,
      child: text,
    );
    child = BlockSelectionContainer(
      node: node,
      delegate: this,
      listenable: editorState.selectionNotifier,
      remoteSelection: editorState.remoteSelections,
      blockColor: editorState.editorStyle.selectionColor,
      supportTypes: const [BlockSelectionType.block],
      child: child,
    );
    if (widget.showActions && widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: node,
        actionBuilder: widget.actionBuilder!,
        actionTrailingBuilder: widget.actionTrailingBuilder,
        child: child,
      );
    }
    return child;
  }
}

/// 对每个自然行增加字距；保持原字符串、富文本样式和 UTF-16 光标偏移。
/// 一个字和空行保留自然宽度；内嵌 WidgetSpan 仍交给原生排版，避免重建行内对象。
TextSpan distributeTextSpan(
  TextSpan source, {
  required double width,
  required TextDirection direction,
  TextScaler scaler = TextScaler.noScaling,
}) {
  final plain = source.toPlainText();
  var hasObject = false;
  source.visitChildren((span) {
    if (span is! TextSpan) hasObject = true;
    return true;
  });
  if (plain.isEmpty || !width.isFinite || width <= 0 || hasObject) {
    return source;
  }
  final natural = TextPainter(
    text: source,
    textDirection: direction,
    textScaler: scaler,
  )..layout(maxWidth: width);
  final result = <InlineSpan>[];
  var offset = 0;
  while (offset < plain.length) {
    final boundary = natural.getLineBoundary(TextPosition(offset: offset));
    var end = boundary.end;
    if (end <= offset) end = offset + 1;
    // 换行和行末空白不参与分散；原字符随后原样附回。
    var visibleEnd = end;
    while (visibleEnd > offset &&
        RegExp(r'\s').hasMatch(plain[visibleEnd - 1])) {
      visibleEnd--;
    }
    final line = _sliceSpan(source, offset, visibleEnd);
    final count = plain.substring(offset, visibleEnd).characters.length;
    if (count > 1) {
      final measure = TextPainter(textDirection: direction, textScaler: scaler);
      double lineWidth(double spacing) {
        measure.text = _spaceSpan(line, spacing);
        measure.layout();
        return measure.maxIntrinsicWidth;
      }

      var low = 0.0;
      var high = math.max(0.0, width / count);
      for (var i = 0; i < 12; i++) {
        final mid = (low + high) / 2;
        if (lineWidth(mid) <= width - 0.1) {
          low = mid;
        } else {
          high = mid;
        }
      }
      result.add(_spaceSpan(line, low));
      measure.dispose();
    } else {
      result.add(line);
    }
    if (visibleEnd < end) result.add(_sliceSpan(source, visibleEnd, end));
    offset = end;
    if (offset < plain.length && plain[offset] == '\n') {
      result.add(_sliceSpan(source, offset, offset + 1));
      offset++;
    }
  }
  natural.dispose();
  return TextSpan(style: source.style, children: result);
}

TextSpan _spaceSpan(TextSpan span, double extra, [double inherited = 0]) {
  final original = span.style?.letterSpacing ?? inherited;
  return TextSpan(
    text: span.text,
    style: (span.style ?? const TextStyle()).copyWith(
      letterSpacing: original + extra,
    ),
    recognizer: span.recognizer,
    mouseCursor: span.mouseCursor,
    onEnter: span.onEnter,
    onExit: span.onExit,
    locale: span.locale,
    spellOut: span.spellOut,
    semanticsLabel: span.semanticsLabel,
    children: span.children
        ?.map((child) => _spaceSpan(child as TextSpan, extra, original))
        .toList(),
  );
}

TextSpan _sliceSpan(TextSpan root, int start, int end) {
  var offset = 0;
  TextSpan slice(TextSpan span) {
    final text = span.text ?? '';
    final from = (start - offset).clamp(0, text.length);
    final to = (end - offset).clamp(0, text.length);
    offset += text.length;
    return TextSpan(
      text: text.substring(from, math.max(from, to)),
      style: span.style,
      recognizer: span.recognizer,
      mouseCursor: span.mouseCursor,
      onEnter: span.onEnter,
      onExit: span.onExit,
      locale: span.locale,
      spellOut: span.spellOut,
      children: span.children
          ?.map((child) => slice(child as TextSpan))
          .toList(),
    );
  }

  return slice(root);
}
