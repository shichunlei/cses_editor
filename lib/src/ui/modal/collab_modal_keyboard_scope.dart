import 'package:flutter/material.dart';

/// 隔离底部路由入场时上一层的键盘，随后将真实系统 inset 交给内容布局。
///
/// 本组件不包含编辑器依赖、不绘制面板，也不重复消费键盘高度。入场阶段的
/// builder 子树获得零 bottom inset 和稳定安全区；路由入场完成且旧键盘隐藏后，
/// 开放输入并透传系统 inset。仅使用当前路由和 MediaQuery 通知，不轮询、不定时等待。
/// 监听由组件释放，外部 FocusNode 始终由调用方持有；关闭路由后不恢复上一层焦点。
///
/// ```dart
/// import 'package:cses_editor/cses_editor.dart';
/// import 'package:flutter/material.dart';
/// // 放在底部路由的 builder 内；输入框由用户点击聚焦。
/// Widget buildSheet(BuildContext context) => CollabModalKeyboardScope(
///   builder: (_) => const CollabBottomSheet(
///     title: Text('链接'), icon: Icons.link, child: TextField()),
/// );
/// ```
class CollabModalKeyboardScope extends StatefulWidget {
  /// [builder] 在已处理过渡的 context 中创建内容，仍由内容负责一次键盘避让。
  /// [autofocusNode] 为借用的初始输入焦点，null 不主动聚焦；非 null 时仅在入场及
  /// 旧键盘退场都完成后的布局帧请求一次焦点，输入框应关闭自身 autofocus。
  /// [key] 标识过渡实例；调用方不得复用同一实例跨越不同的模态会话。
  const CollabModalKeyboardScope({
    super.key,
    required this.builder,
    this.autofocusNode,
  });

  /// 内容构建器；其 context 包含有效的键盘 inset，内部预览应读取此 context。
  final WidgetBuilder builder;

  /// 可选的初始输入焦点，由调用方创建、连接到输入框并在表单销毁时释放。
  final FocusNode? autofocusNode;

  /// 创建只持有路由监听和过渡状态的 State。
  @override
  State<CollabModalKeyboardScope> createState() =>
      _CollabModalKeyboardScopeState();
}

/// 管理单次入场门禁；键盘后续打开/关闭不重新进入入场状态。
class _CollabModalKeyboardScopeState extends State<CollabModalKeyboardScope> {
  /// 借用所属路由，仅用于取消退场期间的聚焦任务。
  ModalRoute<dynamic>? _route;

  /// 借用的入场动画，依赖切换和销毁时注销状态监听。
  Animation<double>? _animation;

  /// 是否已经绑定路由，允许无 Navigator 的独立 Widget 使用。
  bool _bound = false;

  /// 至少经过一帧，排除 Cupertino 路由初始化时暂报 completed 的窗口。
  bool _observedFrame = false;

  /// 入场与旧键盘退场均完成后单向变为 true。
  bool _ready = false;

  /// 防止同帧的路由和 inset 通知重复排队。
  bool _activationScheduled = false;

  /// 订阅所属路由和真实 MediaQuery；初次进入释放上一层焦点，避免旧输入继续持有键盘。
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextRoute = ModalRoute.of(context);
    if (!_bound || !identical(nextRoute, _route)) {
      _animation?.removeStatusListener(_onAnimationStatus);
      _bound = true;
      _route = nextRoute;
      _animation = nextRoute?.animation;
      _observedFrame = false;
      _ready = false;
      _activationScheduled = false;
      _animation?.addStatusListener(_onAnimationStatus);
      FocusManager.instance.primaryFocus?.unfocus();
      final route = _route;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !identical(route, _route)) return;
        _observedFrame = true;
        _scheduleActivation();
      });
    }
    // 注册 inset 依赖；旧键盘较慢时由系统下一次布局通知继续开放门禁。
    MediaQuery.viewInsetsOf(context);
    _scheduleActivation();
  }

  /// [status] 是借用路由的动画状态；仅入场完成允许检查门禁，退场不请求焦点。
  void _onAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _scheduleActivation();
  }

  /// 当前路由已入场且系统键盘隐藏时可开放输入；不把焦点变化当作键盘退场完成。
  bool get _canActivate =>
      _observedFrame &&
      (_route?.isCurrent ?? true) &&
      (_animation == null || _animation!.status == AnimationStatus.completed) &&
      MediaQuery.viewInsetsOf(context).bottom == 0;

  /// 在布局帧边界开放输入；所有排队工作复核路由身份和 mounted，快速关闭时自然失效。
  void _scheduleActivation() {
    if (_ready || _activationScheduled || !_canActivate) return;
    _activationScheduled = true;
    final route = _route;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(route, _route)) return;
      _activationScheduled = false;
      if (!_canActivate) return;
      setState(() => _ready = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !identical(route, _route) ||
            !(_route?.isCurrent ?? true)) {
          return;
        }
        if (_animation != null &&
            _animation!.status != AnimationStatus.completed) {
          return;
        }
        widget.autofocusNode?.requestFocus();
      });
    });
    // 动画状态监听也可能在帧末触发，确保无后续系统事件时仍能执行开放任务。
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// 在 [context] 下只替换本弹窗子树的数据；后续键盘动画由系统 inset 当帧驱动。
  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: _ready
          ? media
          : media.copyWith(
              viewInsets: media.viewInsets.copyWith(bottom: 0),
              padding: media.padding.copyWith(bottom: media.viewPadding.bottom),
            ),
      child: ExcludeFocus(
        excluding: !_ready,
        child: Builder(builder: widget.builder),
      ),
    );
  }

  /// 释放路由监听；不关闭或释放调用方的输入节点。
  @override
  void dispose() {
    _animation?.removeStatusListener(_onAnimationStatus);
    super.dispose();
  }
}
