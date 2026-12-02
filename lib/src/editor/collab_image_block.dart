import 'package:cses_editor/src/ui/modal/editor_resource_scope.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:applowy_editor_fork/applowy_editor_fork.dart';
import 'package:cses_editor/src/editor/appflowy_block_editor_adapter.dart'
    show csesEmbedUrlAttribute;
import 'package:cses_editor/src/editor/collab_block_actions.dart';
import 'package:cses_editor/src/editor/editor_media_actions.dart';
import 'package:cses_editor/src/editor/collab_image_editor.dart';
import 'package:cses_editor/src/editor/collab_media_block_base.dart';
import 'package:cses_editor/src/editor/core/editor_command_context.dart';
import 'package:cses_editor/src/editor/editor_shortcut_toolbar.dart';
import 'package:cses_editor/src/model/collab_image.dart';
import 'package:cses_editor/src/ui/modal/collab_cached_image.dart';
import 'package:cses_editor/src/ui/modal/collab_card_lock_overlay.dart';
import 'package:cses_editor/src/ui/modal/collab_editor_display_scope.dart';
import 'package:cses_editor/src/ui/modal/collab_modal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

/// 图片块的独立构建器；正式图片的选区和内容由同一块状态管理，无专属投影的离线图片沿用AppFlowy组件。
/// 不增加菜单、改变加载策略或持有编辑器。
/// ```dart
/// import 'package:cses_editor/src/editor/collab_image_block.dart';
/// final builder = CollabImageBlockComponentBuilder();
/// // 注册到 AppFlowyEditor.blockComponentBuilders['image']。
/// ```
class CollabImageBlockComponentBuilder extends BlockComponentBuilder {
  /// [configuration]沿用原媒体的默认布局和选区配置，构建器不创建网络或原生资源。
  CollabImageBlockComponentBuilder({
    super.configuration = const BlockComponentConfiguration(),
  });

  /// 保持原图片外壳校验；题注仍由专属属性携带，不把共享子树展平到正文。
  @override
  BlockComponentValidate get validate =>
      (node) =>
          node.children.isEmpty &&
          node.delta == null &&
          node.attributes[csesEmbedUrlAttribute] is String;

  /// 用借用[context]创建图片；旧图沿用 AppFlowy 排版，媒体预览为其增加图片点击。
  @override
  BlockComponentWidget build(BlockComponentContext context) {
    final node = context.node;
    if (node.attributes[collabImageAttribute] == null) {
      final image = ImageBlockComponentBuilder(
        configuration: configuration,
      ).build(context);
      if (CollabEditorDisplayScope.maybeOf(
            context.buildContext,
          )?.previewMediaInteractions ==
          true) {
        return CollabImageBlock._legacyPreview(
          node: node,
          configuration: configuration,
          legacyBody: image,
        );
      }
      return image;
    }
    return CollabImageBlock(
      key: node.key,
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (anchor, state) => actionBuilder(context, state),
      actionTrailingBuilder: (anchor, state) =>
          actionTrailingBuilder(context, state),
    );
  }
}

/// 完整图片块，借用编辑器并持有原图片解码状态、布局和菜单。
/// 图片必须带有正式图片投影；借用的编辑器须完成样式初始化，编辑器和节点仍由页面持有。
/// ```dart
/// import 'package:applowy_editor_fork/applowy_editor_fork.dart';
/// import 'package:cses_editor/src/editor/collab_image_block.dart';
/// import 'package:flutter/widgets.dart';
/// import 'package:provider/provider.dart';
/// Widget imageView(Node node, EditorState editor) =>
///     Provider<EditorState>.value(value: editor, child: CollabImageBlock(key: node.key, node: node));
/// ```
class CollabImageBlock extends CollabMediaBlock {
  /// [key]控制身份复用，[node]为必填的正式图片节点。
  /// [configuration]省略时使用原媒体默认边距；编辑器从祖先Provider借用，不由块释放。
  /// [showActions]默认false，控制块级工具栏包装；[actionBuilder]与
  /// [actionTrailingBuilder]为可空的借用工具栏回调，不转移其资源所有权。
  const CollabImageBlock({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
  }) : _legacyBody = null;

  /// [node] 与 [configuration] 借自编辑器；[legacyBody] 负责旧图片布局和选区的注册。
  const CollabImageBlock._legacyPreview({
    required super.node,
    required super.configuration,
    required this._legacyBody,
  });

  /// 旧图片的原有正文组件，仅在媒体预览时提供。
  final Widget? _legacyBody;

  /// 创建同时管理原选区外壳与图片解码/展示的状态，不创建视频播放器。
  @override
  createState() => _CollabImageBlockState();
}

/// 图片块统一的选区和内容状态；data URI仍在后台解码，旧源及已关闭块拒绝迟到结果。
class _CollabImageBlockState extends CollabMediaBlockState<CollabImageBlock> {
  /// 当前解码请求的地址，用于拒绝换源后的迟到结果。
  String _source = '';

  /// 宿主图片回调尚未结束时阻止重复派发；不拥有宿主预览资源。
  bool _opening = false;

  /// 当前data URI的解码结果，只由本State持有。
  Uint8List? _data;

  /// 当前data URI是否解码失败，换源时重置。
  bool _dataFailed = false;

  /// 当前事务中的资源地址；空值显示占位，blob 地址不当作手机文件路径。
  String get _url =>
      widget.node.attributes[ImageBlockKeys.url] as String? ?? '';

  /// 在初次挂载时准备 data URI，HTTP(S) 图片由 Flutter ImageProvider 管理。
  @override
  void initState() {
    super.initState();
    unawaited(_prepareSource());
  }

  /// [oldWidget] 更新后根据保存的源字符串检测 URL 变化，兼容同一 Node 的原地属性更新。
  @override
  void didUpdateWidget(covariant CollabImageBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_source != _url) unawaited(_prepareSource());
  }

  /// 在 UI isolate 外解码当前 data URI；预期格式失败本地展示，不改写正文或反复重试。
  /// Future 包含自身异常边界；页面销毁和旧 URL 结果都不会产生迟到 setState。
  Future<void> _prepareSource() async {
    final source = _url;
    _source = source;
    _data = null;
    _dataFailed = false;
    if (!source.startsWith('data:')) return;
    try {
      final bytes = await compute(_decodeImageData, source);
      if (mounted && _source == source) setState(() => _data = bytes);
    } catch (error, stackTrace) {
      if (error is! FormatException) {
        EditorCommandContext.report(
          mounted ? context.read<EditorState>() : null,
          '图片数据解码失败',
          error: error,
          stackTrace: stackTrace,
          tag: 'DocCollab',
        );
      }
      if (mounted && _source == source) setState(() => _dataFailed = true);
    }
  }

  /// 隔离正文输入并等待宿主或内置大图关闭，期间忽略重复点击。
  /// 换源、删除、卸载或宿主会话变化后拒绝迟到提示，不写入文档或关闭宿主资源。
  Future<void> _openImage() async {
    if (_opening || !mounted) return;
    final editor = context.read<EditorState>();
    if (editor.isDisposed) return;
    final services = EditorCommandContext.of(editor).services;
    final source = _url;
    final node = widget.node;
    final id = node.attributes['cses_collab_block_id'] as String? ?? node.id;
    final fromPreview =
        context
            .getInheritedWidgetOfExactType<CollabEditorDisplayScope>()
            ?.previewMediaInteractions ==
        true;

    /// 检查本次点击是否仍属于同一宿主和稳定图片来源。
    bool isCurrent() {
      if (!mounted ||
          editor.isDisposed ||
          !identical(widget.node, node) ||
          !identical(services, EditorCommandContext.of(editor).services)) {
        return false;
      }
      final inPreview =
          context
              .getInheritedWidgetOfExactType<CollabEditorDisplayScope>()
              ?.previewMediaInteractions ==
          true;
      return inPreview == fromPreview &&
          identical(findCollabActionNode(editor, id), node) &&
          _url == source;
    }

    _opening = true;
    try {
      await runEditorHeaderAction<void>(context, editor, () async {
        if (!isCurrent() || source.trim().isEmpty) return;
        final open = services.onImageTap;
        if (open != null) {
          await open(source);
        } else if (fromPreview) {
          final picture = _buildPreviewImage();
          await showCollabDialog<void>(
            context: context,
            builder: (dialogContext) => Dialog.fullscreen(
              backgroundColor: Colors.black,
              child: SafeArea(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    InteractiveViewer(maxScale: 5, child: picture),
                    PositionedDirectional(
                      top: 8,
                      end: 8,
                      child: IconButton.filledTonal(
                        tooltip: '关闭大图',
                        icon: const Icon(LucideIcons.x),
                        onPressed: () => Navigator.of(dialogContext).pop(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
      }, canRestore: () => false);
    } catch (error, stack) {
      if (mounted && isCurrent()) {
        services.report('打开图片失败', error, stack, 'DocCollab');
        showEditorBlockFeedback(context, editor, '打开图片失败，请重试');
      }
    } finally {
      _opening = false;
    }
  }

  /// 在借用[context]为[child]绑定图片点击，保持题注和菜单独立。
  Widget _buildImageTap(BuildContext context, Widget child) {
    final services = EditorCommandContext.of(
      context.read<EditorState>(),
    ).services;
    final scope = CollabEditorDisplayScope.maybeOf(context);
    final uri = Uri.tryParse(_url);
    final canOpen =
        _url.trim().isNotEmpty &&
        (services.onImageTap != null ||
            (scope?.previewMediaInteractions == true &&
                (_legacyCanDisplay(uri) ||
                    _data != null ||
                    (uri != null && isCollabMediaNetworkUri(uri)))));
    final node = widget.node;
    final id = node.attributes['cses_collab_block_id'] ?? node.id;
    return ExcludeFocus(
      child: Semantics(
        label: '图片',
        button: canOpen,
        child: GestureDetector(
          key: ValueKey('collab-image-tap-$id'),
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: !canOpen,
          onTap: canOpen || scope?.preview != true
              ? () => unawaited(_openImage())
              : null,
          child: child,
        ),
      ),
    );
  }

  /// 旧 AppFlowy 图片沿用原始本地或 Base64 来源；[uri] 是当前图片地址的解析结果。
  bool _legacyCanDisplay(Uri? uri) =>
      widget._legacyBody != null && !{'data', 'blob'}.contains(uri?.scheme);

  /// 旧图保留原组件的尺寸和选区注册，其余图片使用原有媒体外壳。
  @override
  Widget build(BuildContext context) {
    final legacy = widget._legacyBody;
    return legacy == null
        ? super.build(context)
        : _buildImageTap(context, legacy);
  }

  /// 使用 [context] 的正文宽度排版图片；默认高度最多同宽并居中裁切。
  /// 宿主启用完整展示时按解码尺寸排版，旋转后的包围盒铺满宽度，高度不设正方形上限。
  /// 编辑和只读共用资源加载器与布局；加载或失败沿用占位，题注排在完整图片之后。
  /// 返回图片及菜单组件，不持有额外资源或改变文档属性。
  /// 图片本体点击打开大图并屏蔽正文焦点，题注与更多菜单独立命中。
  /// 图片编辑和添加/编辑题注入口分别遵循当前会话配置；隐藏入口不改变已有图片和题注。
  /// 布局计算不写入 wr/ar 或题注；编辑及复制链接前等待菜单退场并验证当前身份及权限。
  /// 锁标跟随解析尺寸和对齐后的图片本体右上角，不以题注或整行空白为定位边界。
  @override
  Widget buildMedia(BuildContext context) {
    final host = collabBlockActionContext(context);
    final editor = context.read<EditorState>();
    final configuration = EditorCommandContext.of(editor).configuration;
    final preview = CollabEditorDisplayScope.maybeOf(context)?.preview == true;
    final id =
        widget.node.attributes['cses_collab_block_id'] as String? ??
        widget.node.id;
    final image = CollabImage.fromJson(
      Map<String, dynamic>.from(
        widget.node.attributes[collabImageAttribute] as Map,
      ),
    );
    final align = widget.node.attributes[blockComponentAlign];
    final alignment = align == 'right'
        ? Alignment.centerRight
        : align == 'center'
        ? Alignment.center
        : Alignment.centerLeft;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: alignment,
                  child: CollabCardLockOverlay(
                    child: ConstrainedBox(
                      key: const ValueKey('collab-image-box'),
                      constraints: BoxConstraints(
                        minWidth: width,
                        maxWidth: width,
                        maxHeight: configuration.displayFullImages
                            ? double.infinity
                            : width,
                      ),
                      child: _buildImageTap(
                        context,
                        configuration.displayFullImages
                            ? _FullImageLayout(
                                rotation: image.rotation ?? 0,
                                child: _buildImage(width, fit: BoxFit.contain),
                              )
                            : ClipRect(
                                child: Transform.rotate(
                                  angle: (image.rotation ?? 0) * math.pi / 180,
                                  child: _buildImage(width, fit: BoxFit.cover),
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
                for (final caption in image.captions)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      caption.text,
                      key: ValueKey('collab-image-caption-${caption.id}'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 13,
                      ),
                    ),
                  ),
              ],
            ),
            if (!preview)
              Positioned(
                top: 4,
                right: 4,
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  child: CollabBlockMoreButton(
                    key: ValueKey(
                      'block-more-${widget.node.attributes['cses_collab_block_id'] ?? widget.node.id}',
                    ),
                    editor: editor,
                    node: widget.node,
                    actions: [
                      ...editorMediaReplacementActions(
                        host,
                        editor,
                        widget.node,
                        label: '替换图片',
                      ),
                      if (_url.trim().isNotEmpty)
                        (
                          label: '复制链接',
                          key: ValueKey('media-copy-link-$id'),
                          run: () =>
                              copyCollabMediaLink(host, editor, widget.node),
                        ),
                      if (configuration.showImageEditAction)
                        (
                          label: '编辑图片',
                          key: const ValueKey('collab-image-edit'),
                          run: () async {
                            final source = findCollabActionNode(editor, id);
                            if (source != null) {
                              await showCollabImageEditor(host, editor, source);
                            }
                          },
                        ),
                      if (configuration.showImageCaptionAction)
                        (
                          label:
                              (image.captions.isEmpty &&
                                  widget.node.children.isEmpty)
                              ? '添加题注'
                              : '编辑题注',
                          key: const ValueKey('collab-image-caption'),
                          run: () async {
                            final source = findCollabActionNode(editor, id);
                            if (source != null) {
                              await showCollabImageEditor(
                                host,
                                editor,
                                source,
                                captionOnly: true,
                              );
                            }
                          },
                        ),
                      (
                        label: '删除图片',
                        key: const ValueKey('collab-image-menu-delete'),
                        run: () async {
                          await deleteCollabImage(editor, id);
                        },
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// 构建大图内容，沿用正文的图片缓存和 data 数据；旧本地来源交给原 AppFlowy 图片渲染器。
  Widget _buildPreviewImage() {
    final source = _url;
    final uri = Uri.tryParse(source);
    if (_legacyCanDisplay(uri) &&
        (uri == null || !isCollabMediaNetworkUri(uri))) {
      return LayoutBuilder(
        builder: (context, constraints) => ResizableImage(
          key: ValueKey(source),
          src: source,
          width: constraints.maxWidth,
          alignment: Alignment.center,
          editable: false,
          onResize: (_) {},
        ),
      );
    }
    return _buildImage(null, fit: BoxFit.contain);
  }

  /// 资源观测作用域存在时，加载、失败和真实解码帧会在帧后更新，不写正文。
  /// 构建当前地址的图片加载器；[width] 为可选宽度，[fit] 控制正文裁切或完整大图显示。
  /// 位图和SVG共用App私有文件缓存，不使用数据库，重启后可离线读取已缓存图片。
  /// 无扩展名SVG在位图解码失败后仅检查已缓存文件，不额外重试网络。
  /// data URI在后台解码后按MIME区分SVG和位图；换源不沿用旧图。
  Widget _buildImage(double? width, {required BoxFit fit}) {
    final uri = Uri.tryParse(_url);
    if (_url.isEmpty) {
      return EditorResourceView(
        status: EditorResourceStatus.failed,
        child: _placeholder('未设置图片'),
      );
    }
    if (uri?.scheme == 'blob') {
      return EditorResourceView(
        status: EditorResourceStatus.failed,
        child: _placeholder('图片正在其他设备上传'),
      );
    }
    if (_url.startsWith('data:')) {
      if (_dataFailed) {
        return EditorResourceView(
          status: EditorResourceStatus.failed,
          child: _placeholder('图片数据无法读取'),
        );
      }
      if (_data == null) {
        return EditorResourceView(
          status: EditorResourceStatus.loading,
          child: _placeholder('图片加载中'),
        );
      }
      if (uri?.data?.mimeType.toLowerCase() == 'image/svg+xml') {
        return EditorResourceView(
          status: EditorResourceStatus.ready,
          child: SvgPicture.memory(
            _data!,
            width: width,
            fit: fit,
            placeholderBuilder: (_) => EditorResourceView(
              status: EditorResourceStatus.loading,
              child: _placeholder('图片加载中'),
            ),
            errorBuilder: (_, _, _) => EditorResourceView(
              status: EditorResourceStatus.failed,
              child: _placeholder('图片加载失败'),
            ),
          ),
        );
      }
      return Image.memory(
        _data!,
        frameBuilder: (_, child, frame, _) => EditorResourceView(
          status: frame == null
              ? EditorResourceStatus.loading
              : EditorResourceStatus.ready,
          child: child,
        ),
        width: width,
        fit: fit,
        errorBuilder: (_, _, _) => EditorResourceView(
          status: EditorResourceStatus.failed,
          child: _placeholder('图片加载失败'),
        ),
      );
    }
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      return EditorResourceView(
        status: EditorResourceStatus.failed,
        child: _placeholder('暂不支持的图片来源'),
      );
    }
    return CollabCachedImage(
      key: ValueKey('collab-image-network:$_url'),
      url: _url,
      width: width,
      fit: fit,
      loading: EditorResourceView(
        status: EditorResourceStatus.loading,
        child: _placeholder('图片加载中'),
      ),
      failure: EditorResourceView(
        status: EditorResourceStatus.failed,
        child: _placeholder('图片加载失败'),
      ),
    );
  }

  /// 显示 [message] 描述的资源状态；占位不触发写入或网络重试。
  Widget _placeholder(String message) => ColoredBox(
    color: const Color(0xFFF1F5F9),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Text(message, textAlign: TextAlign.center),
      ),
    ),
  );
}

/// 在后台解码 [source] 的 image/* data URI，最大接受 32 MiB 的编码文本。
/// 类型、大小或 Base64 不合法时抛出 FormatException，不尝试把它当本地路径。
Uint8List _decodeImageData(String source) {
  if (source.length > 32 * 1024 * 1024) throw const FormatException('图片数据过大');
  final data = Uri.tryParse(source)?.data;
  if (data == null || !data.mimeType.startsWith('image/')) {
    throw const FormatException('不是图片数据');
  }
  return data.contentAsBytes();
}

/// 为完整图片提供旋转后仍参与正文排版的包围盒，不解码图片或持有加载资源。
/// 普通 Transform 仅改变绘制，RotatedBox 仅支持直角；此布局复用 RenderTransform
/// 的绘制及命中变换，按任意角度的实际包围盒计算正文高度，避免图片覆盖题注。
class _FullImageLayout extends SingleChildRenderObjectWidget {
  /// [rotation] 为角度，非有限值按零处理；[child] 为现有图片或资源占位组件。
  /// 子组件仍拥有加载状态，布局不写文档、不创建需要宿主释放的资源。
  const _FullImageLayout({required this.rotation, required super.child});

  /// 原图旋转角度；布局只读使用，不归一化保存值。
  final double rotation;

  /// 使用借用的 [context] 创建渲染对象；框架负责挂载及释放，无额外副作用。
  @override
  _RenderFullImageLayout createRenderObject(BuildContext context) =>
      _RenderFullImageLayout(rotation);

  /// 通过 [context] 更新框架持有的 [renderObject]；角度变化请求重新布局。
  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFullImageLayout renderObject,
  ) {
    renderObject.rotation = rotation;
  }
}

/// 先借用原图片的自然高度，再按旋转包围盒等比缩放到正文宽度。
/// 图片解码完成会通过 child 的布局失效自动重算，复用现有资源就绪通知。
class _RenderFullImageLayout extends RenderTransform {
  /// [rotation] 为原始角度，由布局阶段处理非有限值；不拥有图片或解码资源。
  _RenderFullImageLayout(double rotation)
    : _rotation = rotation,
      super(transform: Matrix4.identity());

  /// 当前只读旋转输入，单位为度。
  double _rotation;

  /// 更新 [value]（角度）；相同值不重排，变化只影响布局及绘制，不触发解码。
  set rotation(double value) {
    if (_rotation == value) return;
    _rotation = value;
    markNeedsLayout();
  }

  /// 在正文提供有限宽度、自然高度的约束下排版；零宽或零高占位使用单位变换。
  /// 子图先按正文宽度取自然高度，再将旋转包围盒等比缩至同宽，返回的高度供题注和导出测量。
  /// 不读取持久化尺寸、不裁切、不执行异步任务；绘制和命中测试沿用父类矩阵。
  @override
  void performLayout() {
    final image = child;
    if (image == null) {
      size = constraints.smallest;
      transform = Matrix4.identity();
      return;
    }
    image.layout(
      BoxConstraints.tightFor(width: constraints.maxWidth),
      parentUsesSize: true,
    );
    final original = image.size;
    if (original.isEmpty) {
      size = constraints.constrain(original);
      transform = Matrix4.identity();
      return;
    }
    final radians = (_rotation.isFinite ? _rotation % 360 : 0) * math.pi / 180;
    final cosine = math.cos(radians).abs();
    final sine = math.sin(radians).abs();
    final rotatedWidth = original.width * cosine + original.height * sine;
    final rotatedHeight = original.width * sine + original.height * cosine;
    final scale = original.width / rotatedWidth;
    size = constraints.constrain(Size(original.width, rotatedHeight * scale));
    transform = Matrix4.translationValues(size.width / 2, size.height / 2, 0)
      ..scaleByDouble(scale, scale, 1, 1)
      ..rotateZ(radians)
      ..translateByDouble(-original.width / 2, -original.height / 2, 0, 1);
  }
}
