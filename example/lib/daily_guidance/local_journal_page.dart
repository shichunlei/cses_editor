import 'dart:async';
import 'dart:math' as math;

import 'package:applowy_editor_fork/applowy_editor_fork.dart';
import 'package:cses_editor/cses_editor.dart';
import 'package:cses_offline_example/daily_guidance/guidance_api.dart';
import 'package:cses_offline_example/daily_guidance/guidance_record_fields.dart';
import 'package:cses_offline_example/daily_guidance/journal_image_actions.dart';
import 'package:cses_offline_example/daily_guidance/journal_share_page.dart';
import 'package:cses_offline_example/daily_guidance/ui/company_journal_poster.dart';
import 'package:cses_offline_example/daily_guidance/ui/journal_modal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'guidance_host.dart';
import 'journal_draft.dart';
import 'journal_exchange_keys.dart';
import 'journal_store.dart';
import 'journal_surface.dart';
import 'local_journal_controller.dart';
import 'mention_picker.dart';

/// 首页传入的固定页面模式；只能通过打开新页面选择，不提供页内切换。
///
/// ```dart
/// LocalJournalPage(store: store, mode: JournalPageMode.preview);
/// ```
enum JournalPageMode {
  /// 创建可编辑会话，保留原有保存与键盘菜单。
  edit,

  /// 创建只读会话，不显示编辑操作，也不提交或自动保存。
  preview,
}

/// 成果导向/工作成果记事本页面，拥有加载、正文、显式/自动保存及预览的生命周期。
///
/// ```dart
/// import 'package:flutter/material.dart';
/// import 'package:cses_offline_example/daily_guidance/local_journal_page.dart';
/// import 'package:cses_offline_example/daily_guidance/journal_store.dart';
/// Future<void> openJournal(BuildContext context, JournalStore store) async {
///   await Navigator.of(context).push<void>(MaterialPageRoute(
///     builder: (_) => LocalJournalPage(store: store)));
/// }
/// ```
class LocalJournalPage extends StatefulWidget {
  /// [key]控制页面身份；[store]是当前账号和文档独占的存储端口，由宿主持有。
  /// 同一store只能打开一个日记页面，读取失败不会新建覆盖原记录。
  /// [mode] 固定初始编辑/预览模式，默认编辑；显式保存成功后当前页单向进入预览。
  /// [mentionDirectory]由宿主提供人员查询，null使用空目录；仅查询人员，不包含部门引用。
  /// [hostServices]默认空端口；其选人回调在本页权限保护下执行，null使用内置面板。
  /// [sessionIdentity]用于身份失效检查，null为固定本地身份；变化后须重新打开页面。
  /// [storageScope] 为宿主账号及文档分区，默认 local；借用端口替换会冻结旧会话。
  /// [currentUser] 是宿主提供的当前用户资料，仅预览封面下展示；null 不显示用户栏。
  /// [imageActions]借用宿主图片分享端口，默认使用当前平台实现，不持有账号。
  /// [poster] 选择公司海报，省略时使用日记纸。
  /// [coverRandom] 可选随机数生成器，用于编辑模式随机默认封面；缺省使用系统随机，测试可注入固定种子。
  /// 服务存储 ApiJournalStore 使用显式保存，其他本地存储保留原自动保存行为。
  const LocalJournalPage({
    super.key,
    required this.store,
    this.mode = JournalPageMode.edit,
    this.mentionDirectory,
    this.hostServices = const CollabHostServices(),
    this.sessionIdentity,
    this.storageScope = 'local',
    this.currentUser,
    this.imageActions = const JournalImageActions(),
    this.poster,
    this.coverRandom,
  });

  /// 仅测试调用，清空跨次打开编辑页的防连续重复记录，不影响已挂载页面。
  @visibleForTesting
  static void resetLastRandomCoverForTest() {
    _LocalJournalPageState._lastRandomCoverUrl = null;
  }

  /// 编辑模式随机选择默认封面时借用的随机数生成器，缺省由系统随机产生。
  final math.Random? coverRandom;

  /// 编辑、预览和分享共用的公司海报。
  final CompanyJournalPoster? poster;

  /// 图片分享/保存端口，由宿主创建并持有。
  final JournalImageActions imageActions;

  /// 宿主当前用户的不可变展示快照；不从正文或全局账号读取，不写入 JSON。
  final CollabMentionUser? currentUser;

  /// 页面借用的业务端口；默认空服务，不加载网络或账号；自定义选人仍受页面权限保护。
  final CollabHostServices hostServices;

  /// 当前宿主会话身份读取器；null表示固定本地身份，变化后旧页面拒绝异步写回。
  final Object? Function()? sessionIdentity;

  /// 宿主提供的草稿分区标识，默认local；不包含认证凭据。
  final String storageScope;

  /// 原生用户提及的可选宿主查询端口；由调用方持有，null时使用空目录。
  final CollabMentionDirectory? mentionDirectory;

  /// 页面借用的单写入者存储，路由关闭时不释放宿主资源。
  final JournalStore store;

  /// 宿主在路由创建时选择的初始模式；编辑保存成功后进入预览。
  final JournalPageMode mode;

  /// 创建管理异步加载、固定模式和退场资源的状态。
  @override
  createState() => _LocalJournalPageState();
}

/// 拥有日记控制器；保存后单向进入预览，不分配第二份可变会话或重新加载数据。
class _LocalJournalPageState extends State<LocalJournalPage>
    with WidgetsBindingObserver {
  LocalJournalController? _journal;
  String? _loadError;
  bool _loading = false;
  bool _leaving = false;
  bool _canPop = false;
  bool _chooseDate = false;

  /// 本次预览的演示点赞状态，不写入正文 JSON 或冒用后台计数。
  bool _previewLiked = false;

  /// 分享预览打开期间阻止重复打开；截图与平台操作异步结果只作用于原会话。
  bool _sharing = false;

  /// 显式保存期间串行化编辑和退场，异步返回后复核文档、页面及会话。
  bool _submitting = false;

  /// 在初始化时捕获的模式，不跟随后续组件参数改变。
  late final JournalPageMode _mode;

  /// 记录上一次打开编辑页随机选中的原图地址，用于避免连续两次打开重复。
  static String? _lastRandomCoverUrl;

  /// 本次页面会话固定的随机封面原图地址；直接预览打开时为 null，沿用本地雪山兜底。
  late final String? _coverUrl;

  /// 默认雪山图网络地址，作为示例编辑页随机池的第 25 张候选，不修改公共图库清单。
  static const _defaultMountainCover = DocumentCoverImage(
    'daily-guidance-mountain',
    '默认雪山',
    'https://jqdl-image.oss-cn-zhangjiakou.aliyuncs.com/daily_guidance_mountain.png',
    'https://jqdl-image.oss-cn-zhangjiakou.aliyuncs.com/daily_guidance_mountain.png',
  );

  /// 为新打开的编辑页从公共图库（24 张）及默认雪山图（共 25 张）随机抽取一张原图，排除上一次打开选中的封面。
  /// [random] 可选随机数生成器，缺省使用系统随机；返回值立即记录为下次排除目标。
  static String _pickSessionCoverUrl({math.Random? random}) {
    final selected = pickRandomDocumentCover(
      excludeUrl: _lastRandomCoverUrl,
      random: random,
      extraImages: const [_defaultMountainCover],
    );
    _lastRandomCoverUrl = selected.url;
    return selected.url;
  }

  /// 当前海报会话的本地时间，编辑、预览和分享使用同一问候时段。
  late final DateTime _posterOpenedAt = DateTime.now();

  /// 当前会话权限；未加载时使用初始模式，保存成功后沿用控制器的永久只读状态。
  bool get _readOnly =>
      _journal?.isReadOnly ?? _mode == JournalPageMode.preview;

  /// 当前页面是否通过固定身份的服务适配器加载和保存。
  bool get _remote => widget.store is ApiJournalStore;

  /// 头部标题只取 orientType 映射；本地存储延续成果导向标题。
  String get _title =>
      _remote ? (widget.store as ApiJournalStore).title : '成果导向';

  /// 本页原生提及专用目录；不与其他文档或账号共享缓存，不拥有HTTP连接。
  late final CollabMentionDirectory _mentionDirectory;

  /// 借给正文和预览的实例服务；页面销毁后不接受选人写回，头像资源由Flutter管理。
  late final CollabHostServices _services;

  /// 缓存可选栏目的存在状态，只在结构变化时重建快捷项，普通输入不重建整个正文视图。
  String _sectionActionsSignature = '';

  /// 人员选择期间阻止重复选择、预览和页面退场。
  bool _picking = false;

  /// 当前原生选择会话的失效回调；页面销毁时停表并禁用面板，信号在完整退场后释放。
  VoidCallback? _revokeMentionSelection;

  /// 初始化时捕获的宿主身份，不写入草稿或持有认证资源。
  late final Object? _sessionIdentity;

  /// 会话或借用端口变化后不可恢复旧页面，避免身份切回后接受旧异步结果。
  bool _sessionRevoked = false;

  /// 页面拥有的身份采样定时器，仅配置宿主身份读取器时创建，销毁时取消。
  Timer? _sessionWatch;

  /// 宿主身份变化后，旧页面不接收异步操作结果。
  bool get _sameAccount =>
      !_sessionRevoked && widget.sessionIdentity?.call() == _sessionIdentity;

  /// 校验当前宿主身份；首次失败冻结旧正文并撤销所有在途选人结果。
  bool _checkSession() {
    if (!mounted) return false;
    if (_sameAccount) return true;
    _revokeSession();
    return false;
  }

  /// 永久冻结当前页面；存储仍归原会话，退场时仅保存其已有正文。
  void _revokeSession() {
    if (_sessionRevoked || !mounted) return;
    _sessionWatch?.cancel();
    _revokeMentionSelection?.call();
    final state = _journal?.editor.editorState;
    if (state != null && !state.isDisposed) {
      state.editable = false;
      state.service.keyboardService?.closeKeyboard();
    }
    setState(() => _sessionRevoked = true);
  }

  /// [oldWidget]的存储、分区或借用端口变化后拒绝复用旧状态；身份回调可更新但值须稳定。
  @override
  void didUpdateWidget(covariant LocalJournalPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentUser?.id != widget.currentUser?.id ||
        oldWidget.mode != widget.mode ||
        !identical(oldWidget.store, widget.store) ||
        oldWidget.storageScope != widget.storageScope ||
        !identical(oldWidget.hostServices, widget.hostServices) ||
        !identical(oldWidget.imageActions, widget.imageActions) ||
        !identical(oldWidget.mentionDirectory, widget.mentionDirectory)) {
      _revokeSession();
    } else {
      _checkSession();
    }
  }

  /// 注册生命周期监听并开始读取；加载期间不创建空文档替代未知草稿。
  @override
  void initState() {
    super.initState();
    _mode = widget.mode;
    _coverUrl = _mode == JournalPageMode.edit
        ? _pickSessionCoverUrl(random: widget.coverRandom)
        : null;
    _sessionIdentity = widget.sessionIdentity?.call();
    _mentionDirectory =
        widget.mentionDirectory ?? const EmptyMentionDirectory();
    _services = widget.hostServices.withMentionUserPicker(_pickMentionUser);
    if (widget.sessionIdentity != null) {
      _sessionWatch = Timer.periodic(
        const Duration(milliseconds: 200),
        (_) => _checkSession(),
      );
    }
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  /// 异步读取本页store；页面已移除时关闭迟到会话，不向另一个页面回写。
  /// 不支持的引用类型在编辑会话创建前拒绝，展示专用说明并保留重试入口。
  Future<void> _load() async {
    if (_loading || !_checkSession()) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final journal = await LocalJournalController.open(
        store: widget.store,
        services: _services,
        autoSave: !_remote && !_readOnly,
        readOnly: _readOnly,
      );
      if (!mounted || !_checkSession()) {
        await journal.close();
        return;
      }
      _sectionActionsSignature = _sectionSignature(journal);
      journal.addListener(_refreshSectionActions);
      setState(() => _journal = journal);
    } on UnsupportedGuidanceMentionType catch (error) {
      if (mounted && _checkSession()) {
        setState(() => _loadError = error.message);
      }
    } catch (_) {
      if (mounted) setState(() => _loadError = '日记读取失败，请重试。原记录不会被覆盖。');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 在[state]进入非前台状态时保存；flush自行转存储异常为可重试状态。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_readOnly &&
        !_remote &&
        _sameAccount &&
        state != AppLifecycleState.resumed &&
        _journal != null) {
      unawaited(_journal!.flush());
    }
  }

  /// 先注销观察者，视图卸载后关闭本页独占的正文会话。
  @override
  void dispose() {
    _sessionWatch?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _journal?.removeListener(_refreshSectionActions);
    _revokeMentionSelection?.call();
    _revokeMentionSelection = null;
    unawaited(
      _release().catchError((Object error, StackTrace stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'daily guidance',
            context: ErrorDescription('关闭成果导向页面资源'),
          ),
        );
      }),
    );
    super.dispose();
  }

  /// 完整卸载视图后释放本页正文，编辑会话按所属模式等待保存。
  Future<void> _release() async => _journal?.close();

  /// 读取[journal]可见的可选栏目身份，不读取正文内容或序列化文档。
  String _sectionSignature(LocalJournalController journal) =>
      '${journal.hasSection('reflection')}:${journal.hasSection('self-check')}';

  /// 响应新增、关闭及撤销重做造成的栏目变化，普通文字和保存状态变化只刷新原有局部视图。
  void _refreshSectionActions() {
    final journal = _journal;
    if (!mounted || journal == null) return;
    final next = _sectionSignature(journal);
    if (next == _sectionActionsSignature) return;
    setState(() => _sectionActionsSignature = next);
  }

  /// 正常退出前冻结输入并等待最新修订落盘；失败留在当前页供重试，不丢失内存正文。
  Future<void> _leave() async {
    if (_leaving || _picking || _submitting) return;
    setState(() => _leaving = true);
    final journal = _journal;
    var closeEmptySections = false;
    if (!_readOnly &&
        _remote &&
        journal != null &&
        journal.dirty &&
        _sameAccount) {
      final save = await showJournalDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          scrollable: true,
          icon: const Icon(LucideIcons.save),
          title: const Text('有尚未保存的修改'),
          content: const Text('是否保存后离开？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('继续编辑'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('放弃修改'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('保存后离开'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (save == null || !_checkSession()) {
        setState(() => _leaving = false);
        return;
      }
      if (!save) {
        setState(() => _canPop = true);
        await WidgetsBinding.instance.endOfFrame;
        if (mounted) Navigator.of(context).pop();
        return;
      }
      closeEmptySections = true;
    }
    journal?.editor.editorState.service.keyboardService?.closeKeyboard();
    FocusManager.instance.primaryFocus?.unfocus();
    if (closeEmptySections && journal != null && _sameAccount) {
      final state = journal.editor.editorState;
      try {
        // 离开期间视图已切为预览；仅为已确认的内部栏目事务暂时开放写入。
        state.editable = true;
        await journal.closeEmptySections();
      } catch (_) {
        if (mounted) {
          setState(() => _leaving = false);
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('栏目操作失败，内容已保留，请重试')));
        }
        return;
      } finally {
        if (!state.isDisposed) state.editable = false;
      }
      if (!mounted) return;
      if (!_checkSession()) {
        setState(() => _leaving = false);
        return;
      }
    }
    if (journal != null) journal.editor.editorState.editable = false;
    final saved =
        _readOnly || journal == null || !_sameAccount || await journal.flush();
    if (!mounted) return;
    if (!saved) {
      journal.editor.editorState.editable = !_readOnly && _checkSession();
      setState(() => _leaving = false);
      return;
    }
    setState(() => _canPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop();
  }

  /// 结束输入后提交当前正文，异步返回仅更新原页面、文档和宿主会话。
  /// 成功后原会话永久进入只读预览；失败保留正文与编辑重试状态，不替换路由或重读存储。
  Future<void> _saveContent() async {
    final journal = _journal;
    if (journal == null ||
        _readOnly ||
        _submitting ||
        _picking ||
        _leaving ||
        !_checkSession()) {
      return;
    }
    setState(() => _submitting = true);
    final state = journal.editor.editorState;
    final paused = state.localTransactionsPaused;

    /// 检查此次提交是否仍属于原文档和会话。
    bool current() =>
        mounted &&
        _checkSession() &&
        identical(_journal, journal) &&
        !journal.closed;
    try {
      state.service.keyboardService?.closeKeyboard();
      FocusManager.instance.primaryFocus?.unfocus();
      await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      await WidgetsBinding.instance.endOfFrame;
      if (!current()) return;
      await journal.closeEmptySections();
      if (!current()) return;
      state.localTransactionsPaused = true;
      final saved = await journal.flush();
      if (mounted && current() && saved) {
        journal.enterPreview();
        _chooseDate = false;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_remote ? '已保存到后台' : '已保存到本机')));
      }
    } catch (_) {
      if (mounted && current()) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('保存失败，内容已保留，请重试')));
      }
    } finally {
      if (!state.isDisposed) state.localTransactionsPaused = paused;
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 用 [journal] 的日期与宿主资料渲染当前公司模板，不取得头像资源所有权。
  Widget _companyHeader(LocalJournalController journal) {
    final poster = widget.poster!;
    final user = widget.currentUser;
    final avatarSize = switch (poster) {
      CompanyJournalPoster.hfysV2 => 44.0,
      CompanyJournalPoster.ctfsV2 => 54.0,
      CompanyJournalPoster.zqyl => 52.0,
    };
    return poster.header(
      date: journal.date,
      author: user?.name,
      now: _posterOpenedAt,
      avatar: user != null
          ? _services.mentionAvatarBuilder?.call(
                  context,
                  userId: user.id,
                  name: user.name,
                  size: avatarSize,
                  avatarUrl: user.avatarUrl,
                ) ??
                DemoMentionAvatar(
                  userId: user.id,
                  name: user.name,
                  size: avatarSize,
                  avatarUrl: user.avatarUrl,
                )
          : null,
    );
  }

  /// 为当前只读文档打开完整截图和品牌分享页；路由独占快照，不保存或滚动原文档。
  /// 异步完成及平台操作前校验原页面、账号及文档；关闭后恢复分享入口。
  Future<void> _sharePreview() async {
    final journal = _journal;
    if (!_readOnly ||
        journal == null ||
        _sharing ||
        _leaving ||
        !_checkSession()) {
      return;
    }
    setState(() => _sharing = true);

    /// 判断截图和分享是否仍属于同一页面、文档及宿主会话。
    bool current() =>
        mounted &&
        _checkSession() &&
        identical(_journal, journal) &&
        !journal.closed &&
        !_leaving;
    final snapshot = journal.editor.editorState.document.toJson();
    final route = MaterialPageRoute<void>(
      builder: (_) => JournalSharePage(
        recordTitle: _title,
        document: snapshot,
        commandContext: journal.editor.commandContext,
        isCurrent: current,
        width: MediaQuery.sizeOf(context).width.clamp(0, 680).toDouble(),
        actions: widget.imageActions,
        poster: widget.poster,
        header: widget.poster != null
            ? _companyHeader(journal)
            : journal
                      .editor
                      .editorState
                      .document
                      .root
                      .attributes[journalPlainDesktopAttribute] ==
                  true
            ? const SizedBox.shrink()
            : _JournalHeader(
                title: _title,
                coverUrl: _coverUrl,
                currentUser: widget.currentUser,
                services: _services,
                date: journal.date,
                chooseDate: false,
                onChoose: null,
                onDate: (_) {},
              ),
      ),
    );
    try {
      await Navigator.of(context).push(route);
      await route.completed;
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  /// 异步添加或关闭 [kind] 栏目；[close] 默认 false，失败显示提示且保留正文。
  /// 关闭时释放正文输入焦点并收起键盘，添加时沿用新栏目的输入定位；不取得会话资源所有权。
  Future<void> _section(String kind, {bool close = false}) async {
    final journal = _journal;
    if (journal == null ||
        _submitting ||
        _picking ||
        _readOnly ||
        _leaving ||
        !_sameAccount) {
      return;
    }
    try {
      if (close) {
        journal.editor.editorState.service.keyboardService?.closeKeyboard();
        FocusManager.instance.primaryFocus?.unfocus();
        await journal.closeSection(kind);
      } else {
        await journal.addSection(kind);
      }
    } catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'daily_guidance',
          context: ErrorDescription('更新成果导向栏目'),
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('栏目操作失败，内容已保留')));
      }
    }
  }

  /// 等待名称面板退场后向原会话追加栏目并聚焦首段，取消时不写入。
  /// 名称 Controller 和 FocusNode 由本方法持有，完整退场或展示失败后成对释放；
  /// 初始聚焦由公共路由过渡边界调度，快速取消不写入、不重新打开键盘。
  Future<void> _addCustomSection() async {
    final journal = _journal;
    if (journal == null || _readOnly || _leaving || !_checkSession()) return;
    final controller = TextEditingController();
    final focus = FocusNode();
    String? name;
    try {
      name = await showJournalSheet<String>(
        context: context,
        autofocusNode: focus,
        builder: (context) => Material(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 24,
                bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '添加自定义栏目',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    key: const ValueKey('journal-custom-section-name'),
                    controller: controller,
                    focusNode: focus,
                    maxLength: 40,
                    decoration: const InputDecoration(labelText: '字段名称'),
                    onSubmitted: (value) =>
                        Navigator.pop(context, value.trim()),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () =>
                            Navigator.pop(context, controller.text.trim()),
                        child: const Text('确认'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } finally {
      controller.dispose();
      focus.dispose();
    }
    if (name == null || name.trim().isEmpty || !mounted) return;
    if (!identical(_journal, journal) ||
        journal.closed ||
        _readOnly ||
        _leaving ||
        _submitting ||
        !_checkSession()) {
      return;
    }
    try {
      await journal.addCustomSection(name.trim());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('添加栏目失败')));
      }
    }
  }

  /// 使用借用的[context]为原生提及单选用户；[keyword]为初始搜索词。
  /// [canEdit]由编辑器持有，本页额外复核账号、正文、预览和退场状态。
  /// 等待选择界面完全退出后返回；取消或页面会话失效返回null，不写正文。
  /// 宿主身份读取器在面板期间每200毫秒采样，并在返回前同步复核。
  /// 一旦观测到账号或权限失效便永久禁用该选择会话；账号变化同时冻结旧正文。
  /// 本方法拥有权限信号和定时器，页面销毁时先停表，面板完整退场后解除监听并释放信号。
  Future<CollabMentionUser?> _pickMentionUser(
    BuildContext context, {
    required String keyword,
    required ValueListenable<bool> canEdit,
  }) async {
    final journal = _journal;
    if (!_sameAccount && journal != null && !journal.closed) {
      journal.editor.editorState.editable = false;
    }
    if (!mounted ||
        journal == null ||
        journal.closed ||
        _submitting ||
        _picking ||
        _leaving ||
        _readOnly ||
        !_sameAccount ||
        !canEdit.value) {
      return null;
    }
    setState(() => _picking = true);
    final allowed = ValueNotifier<bool>(true);
    Timer? permissionTimer;
    var revoked = false;
    var accountRevoked = false;

    /// 永久撤销当前选择权限并停止采样；页面销毁可调用，不提前释放面板借用的信号。
    void revoke() {
      if (revoked) return;
      revoked = true;
      permissionTimer?.cancel();
      allowed.value = false;
    }

    /// 同步复核本页身份及借用权限；失效后恢复原身份也不重新启用旧选择结果。
    void checkPermission() {
      if (!_sameAccount) accountRevoked = true;
      if (!mounted ||
          accountRevoked ||
          !identical(_journal, journal) ||
          journal.closed ||
          _leaving ||
          _readOnly ||
          !canEdit.value) {
        revoke();
      }
      if (accountRevoked && !journal.closed) {
        journal.editor.editorState.editable = false;
      }
    }

    _revokeMentionSelection = revoke;
    canEdit.addListener(checkPermission);
    checkPermission();
    if (!revoked) {
      permissionTimer = Timer.periodic(
        const Duration(milliseconds: 200),
        (_) => checkPermission(),
      );
    }
    try {
      final customPicker = widget.hostServices.pickMentionUser;
      final user = customPicker == null
          ? await showDemoMentionPicker(
              context,
              canEdit: allowed,
              directory: _mentionDirectory,
              keyword: keyword,
            )
          : await customPicker(context, keyword: keyword, canEdit: allowed);
      checkPermission();
      return revoked ? null : user;
    } finally {
      permissionTimer?.cancel();
      canEdit.removeListener(checkPermission);
      checkPermission();
      if (identical(_revokeMentionSelection, revoke)) {
        _revokeMentionSelection = null;
      }
      allowed.dispose();
      if (mounted) setState(() => _picking = false);
    }
  }

  /// 点击时立即为 [kind] 创建空业务行，再复用原生@选人填入；取消保留空行和来源正文。
  /// 临时暂停本地事务而不撤销编辑权限；完整退场后复核会话、目标修订并恢复输入。
  Future<void> _pickPeople({required String kind}) async {
    final journal = _journal;
    if (journal == null ||
        _submitting ||
        _picking ||
        _readOnly ||
        _leaving ||
        !_sameAccount) {
      return;
    }
    final state = journal.editor.editorState;
    if (!state.canAcceptLocalTransactions) return;
    final target = journal.captureInsertionTarget();
    if (target == null) return;
    final wasPaused = state.localTransactionsPaused;

    /// 仅允许仍属本页且可写的同一日记会话接收结果或恢复输入。
    bool current() =>
        mounted &&
        _checkSession() &&
        identical(_journal, journal) &&
        !journal.closed &&
        !state.isDisposed &&
        state.editable &&
        !_leaving &&
        !_readOnly;

    state.service.keyboardService?.closeKeyboard();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _picking = true);
    try {
      final entryTarget = await journal.createEmptyUserEntry(
        target,
        kind: kind,
      );
      if (!mounted || !current()) return;
      setState(() => _picking = false);
      state.localTransactionsPaused = true;
      final user = await pickEditorMentionUser(context, state);
      if (!current()) return;
      state.localTransactionsPaused = wasPaused;
      if (user != null) {
        await journal.fillUserEntry(entryTarget, user);
      } else if (state.getNodeAtPath(entryTarget.selection.start.path)?.id ==
          entryTarget.nodeId) {
        state.selection = entryTarget.selection;
      }
    } catch (_) {
      if (mounted && current()) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('人员插入失败，原文已保留，请重试')));
      }
    } finally {
      if (mounted) setState(() => _picking = false);
      if (!state.isDisposed) state.localTransactionsPaused = wasPaused;
      await WidgetsBinding.instance.endOfFrame;
      if (current()) {
        final selection = state.selection;
        if (selection != null && state.canInputAt(selection)) {
          await state.updateSelectionWithReason(
            selection,
            reason: SelectionUpdateReason.uiEvent,
          );
        }
      }
    }
  }

  /// 为[journal]构建键盘上方的四个宿主动作，已存在的可选栏目不重复提供添加入口。
  /// 各动作的Future包含选人、写入及输入恢复，外壳据此串行化其他工具栏操作。
  List<EditorKeyboardAction> _keyboardActions(LocalJournalController journal) {
    final enabled = !_submitting && !_picking && !_leaving && _sameAccount;
    return [
      if (!journal.hasSection('reflection'))
        EditorKeyboardAction(
          id: 'guidance-add-reflection',
          label: '感悟',
          icon: LucideIcons.lightbulb,
          enabled: enabled,
          onPressed: () => _section('reflection'),
        ),
      EditorKeyboardAction(
        id: 'guidance-action-pilot',
        label: '领航员',
        icon: LucideIcons.compass,
        enabled: enabled,
        onPressed: () => _pickPeople(kind: 'pilot'),
      ),
      EditorKeyboardAction(
        id: 'guidance-action-help',
        label: '都来帮',
        icon: LucideIcons.users,
        enabled: enabled,
        onPressed: () => _pickPeople(kind: 'help'),
      ),
      if (!journal.hasSection('self-check'))
        EditorKeyboardAction(
          id: 'guidance-add-self-check',
          label: '自检',
          icon: LucideIcons.listChecks,
          enabled: enabled,
          onPressed: () => _section('self-check'),
        ),
      EditorKeyboardAction(
        id: 'guidance-add-custom-section',
        label: '自定义',
        icon: LucideIcons.squarePlus,
        enabled: enabled,
        onPressed: _addCustomSection,
      ),
    ];
  }

  /// 在 [context] 构建独立路由。试点让封面与正文滚入状态栏下，悬浮操作留在系统安全区。
  /// 常规日记保留顶部操作栏，封面继续延伸到状态栏下。
  @override
  Widget build(BuildContext context) {
    final journal = _journal;
    final showCover =
        widget.poster == null &&
        journal
                ?.editor
                .editorState
                .document
                .root
                .attributes[journalPlainDesktopAttribute] !=
            true;
    final backButton = Padding(
      padding: const EdgeInsets.all(4),
      child: IconButton(
        key: const ValueKey('journal-back'),
        tooltip: _remote || _readOnly ? '返回' : '返回并保存',
        style: IconButton.styleFrom(
          backgroundColor: const Color(0x66000000),
          foregroundColor: Colors.white,
          shape: const CircleBorder(),
        ),
        onPressed: _leaving ? null : () => unawaited(_leave()),
        icon: const Icon(LucideIcons.chevronLeft),
      ),
    );
    final editActions = <Widget>[
      if (journal != null && !_readOnly) ...[
        TextButton(
          key: const ValueKey('journal-save'),
          style: TextButton.styleFrom(
            backgroundColor: const Color(0x66000000),
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white54,
          ),
          onPressed: _submitting || _leaving || _picking || !_sameAccount
              ? null
              : () => unawaited(_saveContent()),
          child: Text(_submitting ? '保存中…' : '保存'),
        ),
        IconButton(
          tooltip: '撤销',
          style: IconButton.styleFrom(
            backgroundColor: const Color(0x66000000),
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white54,
            padding: EdgeInsets.all(5),
          ),
          onPressed: _readOnly || _leaving || _submitting
              ? null
              : journal.editor.editorState.undoManager.undo,
          icon: const Icon(LucideIcons.undo2),
        ),
        IconButton(
          tooltip: '重做',
          style: IconButton.styleFrom(
            backgroundColor: const Color(0x66000000),
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white54,
          ),
          onPressed: _readOnly || _leaving || _submitting
              ? null
              : journal.editor.editorState.undoManager.redo,
          icon: const Icon(LucideIcons.redo2),
        ),
      ],
    ];
    final page = Localizations.override(
      context: context,
      delegates: const [AppFlowyEditorLocalizations.delegate],
      child: PopScope(
        canPop: _canPop,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_leave());
        },
        child: Scaffold(
          backgroundColor: widget.poster != null
              ? widget.poster!.canvas
              : const Color(0xfffaf8f0),
          extendBodyBehindAppBar: showCover,
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerFloat,
          floatingActionButton: _readOnly && journal != null && !_sessionRevoked
              ? _JournalPreviewActions(
                  liked: _previewLiked,
                  onShare: _leaving || _sharing
                      ? null
                      : () => unawaited(_sharePreview()),
                  onLike: _leaving
                      ? null
                      : () {
                          if (_checkSession()) {
                            setState(() => _previewLiked = !_previewLiked);
                          }
                        },
                )
              : null,
          appBar: widget.poster != null
              ? null
              : AppBar(
                  leadingWidth: 56,
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  forceMaterialTransparency: true,
                  actionsIconTheme: const IconThemeData(color: Colors.white),
                  systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
                    statusBarColor: Colors.transparent,
                    systemStatusBarContrastEnforced: false,
                  ),
                  leading: backButton,
                  actions: editActions,
                ),
          body: _sessionRevoked
              ? const Center(child: Text('宿主会话已变化，请关闭后重新打开'))
              : journal == null
              ? Center(
                  child: _loadError == null
                      ? const CircularProgressIndicator()
                      : Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_loadError!),
                              TextButton(
                                onPressed: _loading
                                    ? null
                                    : () => unawaited(_load()),
                                child: const Text('重试读取'),
                              ),
                            ],
                          ),
                        ),
                )
              : SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      if (showCover)
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: _JournalCover(
                              title: _title,
                              coverUrl: _coverUrl,
                            ),
                          ),
                        ),
                      ListenableBuilder(
                        listenable: journal,
                        builder: (context, _) => journal.error == null
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: EdgeInsets.only(
                                  top:
                                      MediaQuery.paddingOf(context).top +
                                      kToolbarHeight,
                                ),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          journal.error!,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.red.shade700,
                                          ),
                                        ),
                                      ),
                                      TextButton(
                                        key: const ValueKey(
                                          'journal-retry-save',
                                        ),
                                        onPressed:
                                            journal.saving ||
                                                _submitting ||
                                                !_sameAccount
                                            ? null
                                            : () => unawaited(_saveContent()),
                                        child: const Text('重试保存'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: JournalSurface(
                              recordTitle: _title,
                              poster: widget.poster,
                              footer: widget.poster != null
                                  ? Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        widget.poster!.footer(
                                          showLogo: _readOnly,
                                        ),
                                        if (_readOnly)
                                          const SizedBox(height: 72),
                                      ],
                                    )
                                  : null,
                              key: ObjectKey(journal.editor),
                              editorState: journal.editor.editorState,
                              preview: _readOnly || _leaving,
                              previewMediaInteractions: _readOnly && !_leaving,
                              onCloseSection:
                                  _readOnly || _leaving || _submitting
                                  ? null
                                  : (kind) =>
                                        unawaited(_section(kind, close: true)),
                              keyboardActions:
                                  _readOnly ||
                                      journal
                                              .editor
                                              .editorState
                                              .document
                                              .root
                                              .attributes[journalPlainDesktopAttribute] ==
                                          true
                                  ? const []
                                  : _keyboardActions(journal),
                              header: widget.poster != null
                                  ? _companyHeader(journal)
                                  : journal
                                            .editor
                                            .editorState
                                            .document
                                            .root
                                            .attributes[journalPlainDesktopAttribute] ==
                                        true
                                  ? const SizedBox.shrink()
                                  : ListenableBuilder(
                                      listenable: journal,
                                      builder: (context, _) => _JournalHeader(
                                        title: _title,
                                        showCover: false,
                                        currentUser: _readOnly
                                            ? widget.currentUser
                                            : null,
                                        services: _services,
                                        date: journal.date,
                                        chooseDate: _chooseDate,
                                        onChoose:
                                            _readOnly || _leaving || _submitting
                                            ? null
                                            : () => setState(
                                                () =>
                                                    _chooseDate = !_chooseDate,
                                              ),
                                        onDate: (date) {
                                          journal.setDate(journalDate(date));
                                          setState(() => _chooseDate = false);
                                        },
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
    return widget.poster != null
        ? AnnotatedRegion<SystemUiOverlayStyle>(
            value:
                (widget.poster == CompanyJournalPoster.hfysV2
                        ? SystemUiOverlayStyle.light
                        : SystemUiOverlayStyle.dark)
                    .copyWith(
                      statusBarColor: Colors.transparent,
                      systemStatusBarContrastEnforced: false,
                    ),
            child: Stack(
              children: [
                page,
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 14,
                  left: 12,
                  right: 12,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Row(
                      key: const ValueKey('journal-poster-floating-actions'),
                      children: [backButton, const Spacer(), ...editActions],
                    ),
                  ),
                ),
              ],
            ),
          )
        : page;
  }
}

/// 预览路由独有的悬浮操作组，不持有正文、网络客户端或可编辑状态。
class _JournalPreviewActions extends StatelessWidget {
  /// [liked] 为本次预览的演示状态；[onShare]/[onLike] 由页面持有，null 禁用对应动作。
  const _JournalPreviewActions({
    required this.liked,
    this.onShare,
    this.onLike,
  });

  /// 当前预览是否已点赞，不代表后台持久化状态。
  final bool liked;

  /// 页面拥有的分享动作，null 表示正在分享或退出。
  final VoidCallback? onShare;

  /// 页面拥有的本地点赞/取消动作，null 表示正在退出。
  final VoidCallback? onLike;

  /// 在 [context] 中构建带阴影的圆角按钮，不占据正文布局或接管滚动手势。
  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('journal-preview-actions'),
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          key: const ValueKey('journal-share'),
          onPressed: onShare,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xff6254ed),
            foregroundColor: Colors.white,
            minimumSize: const Size(132, 48),
            elevation: 4,
            shadowColor: const Color(0x406254ed),
            shape: const StadiumBorder(),
          ),
          icon: const Icon(LucideIcons.forward, size: 18),
          label: const Text('分享'),
        ),
        Semantics(
          toggled: liked,
          label: liked ? '取消点赞' : '点赞',
          child: FilledButton.icon(
            key: const ValueKey('journal-like'),
            onPressed: onLike,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xfffffdf5),
              foregroundColor: const Color(0xff32302a),
              minimumSize: const Size(132, 48),
              elevation: 3,
              shadowColor: const Color(0x26000000),
              shape: const StadiumBorder(),
            ),
            icon: Icon(
              LucideIcons.thumbsUp,
              size: 18,
              color: liked ? const Color(0xff6254ed) : const Color(0xffe7a597),
            ),
            label: Text(liked ? '1' : '0'),
          ),
        ),
      ],
    ),
  );
}

/// 编辑和预览共用的封面；传入 [coverUrl] 时顶部对齐加载图库原图，缺省兜底本地雪山素材。
class _JournalCover extends StatelessWidget {
  /// [title] 为与 orientType 一致的封面标题；[coverUrl] 为可选原图地址，null 兜底本地雪山。
  /// 不持有编辑会话或外部图片资源，加载中和失败均展示同尺寸渐变背景。
  const _JournalCover({this.title = '成果导向', this.coverUrl});

  /// 与接口 orientType 一致的封面文字，不改变模板正文。
  final String title;

  /// 本次编辑会话随机选定的封面原图地址；null 时使用本地雪山资源。
  final String? coverUrl;

  /// 加载与失败共用的底色渐变，保证网络加载期间标题仍具对比度。
  static const _fallback = DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xffc6a9ad), Color(0xff26394c)],
      ),
    ),
  );

  /// 使用[context]的可用宽度和字号安排图片与标题，底部渐变保证文字对比度。
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaledTitle = MediaQuery.textScalerOf(context).scale(22);
        final extraHeight = (scaledTitle - 22).clamp(0.0, 44.0) * 1.4;
        final height = (constraints.maxWidth / 2.1).clamp(184.0, 260.0);
        return SizedBox(
          key: const ValueKey('journal-cover'),
          height: height + extraHeight,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _fallback,
              if (coverUrl != null)
                Image.network(
                  coverUrl!,
                  key: const ValueKey('journal-cover-image'),
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  excludeFromSemantics: true,
                  errorBuilder: (_, error, stackTrace) =>
                      const SizedBox.shrink(),
                )
              else
                Image.asset(
                  'assets/images/daily_guidance_mountain.png',
                  key: const ValueKey('journal-cover-image'),
                  fit: BoxFit.cover,
                  alignment: const Alignment(0, -.3),
                  excludeFromSemantics: true,
                  errorBuilder: (_, error, stackTrace) =>
                      const SizedBox.shrink(),
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x000b1726), Color(0xb30b1726)],
                    stops: [.3, 1],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 22,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      '聚焦每日核心，做深做细各项成果',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: Color(0xfff0edef),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 预览封面下的当前用户资料行，借用宿主头像组件且不读取账号或修改正文。
class _JournalPreviewUserInfo extends StatelessWidget {
  /// [user] 为宿主当前用户；[services] 提供可选头像构建器。
  /// 所有资料只读，图片及组件资源由 Flutter 生命周期管理。
  const _JournalPreviewUserInfo({required this.user, required this.services});

  /// 当前用户资料快照，仅展示明确提供的字段。
  final CollabMentionUser user;

  /// 页面借用的宿主服务，不取得其资源所有权。
  final CollabHostServices services;

  /// 在 [context] 中按封面宽度排布头像、姓名和部门职位，长文案省略。
  @override
  Widget build(BuildContext context) {
    final subtitle = [user.department, user.position]
        .whereType<String>()
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .join(' · ');
    final avatar =
        services.mentionAvatarBuilder?.call(
          context,
          userId: user.id,
          name: user.name,
          size: 36,
          avatarUrl: user.avatarUrl,
        ) ??
        DemoMentionAvatar(
          userId: user.id,
          name: user.name,
          size: 36,
          avatarUrl: user.avatarUrl,
        );
    return DecoratedBox(
      key: const ValueKey('journal-preview-user'),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xffe9e4d8), width: .5)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            ExcludeSemantics(
              child: SizedBox.square(dimension: 36, child: avatar),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    user.name,
                    key: const ValueKey('journal-preview-user-name'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xff32302a),
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xff938d80),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 编辑与预览共用纸张标题和日期；预览可在封面下展示宿主当前用户。
class _JournalHeader extends StatelessWidget {
  /// [date]为YYYY-MM-DD，[title]与 orientType 对应；[chooseDate]控制日历，
  /// [onChoose]为空时只读，[onDate]提交所选日期。
  /// [showCover] 默认包含封面，页面固定封面后关闭；[coverUrl] 为编辑会话随机原图，null 兜底雪山。
  /// [currentUser] 是预览专属资料，默认隐藏。
  /// [services] 借用宿主头像端口，默认空服务，不创建账号或客户端。
  const _JournalHeader({
    required this.date,
    this.title = '成果导向',
    this.showCover = true,
    this.coverUrl,
    this.currentUser,
    this.services = const CollabHostServices(),
    required this.chooseDate,
    required this.onChoose,
    required this.onDate,
  });

  /// true 时包含分享图封面；页面已固定封面时传 false。
  final bool showCover;

  /// 与原编辑会话一致的封面原图地址；null 兜底本地雪山。
  final String? coverUrl;

  /// 已保存的记录日期。
  final String date;

  /// 与页面头部一致的业务标题。
  final String title;

  /// 仅预览传入的当前用户资料；null 保留原封面布局。
  final CollabMentionUser? currentUser;

  /// 借用的头像展示服务，不获取资源所有权。
  final CollabHostServices services;

  /// 编辑态是否展开日历。
  final bool chooseDate;

  /// 点击日期的回调，null表示只读。
  final VoidCallback? onChoose;

  /// 提交选中日期，不改变原建档时间。
  final ValueChanged<DateTime> onDate;

  /// 使用[context]渲染已保存日期；日期块沿用正文20像素水平留白，右上月份为大写英文。
  @override
  Widget build(BuildContext context) {
    final value = DateTime.parse(date);
    const weekdays = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
    const months = [
      'JANUARY',
      'FEBRUARY',
      'MARCH',
      'APRIL',
      'MAY',
      'JUNE',
      'JULY',
      'AUGUST',
      'SEPTEMBER',
      'OCTOBER',
      'NOVEMBER',
      'DECEMBER',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showCover) _JournalCover(title: title, coverUrl: coverUrl),
        if (currentUser case final user?)
          _JournalPreviewUserInfo(user: user, services: services),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              button: onChoose != null,
              label: '记录日期 $date',
              child: InkWell(
                key: const ValueKey('journal-date'),
                onTap: onChoose,
                child: SizedBox(
                  width: 210,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${value.year}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xff777d83),
                            ),
                          ),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                months[value.month - 1],
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xff777d83),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Divider(color: Color(0xff9ca0a0), height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Flexible(
                            flex: 3,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                value.day.toString().padLeft(2, '0'),
                                style: const TextStyle(
                                  fontSize: 56,
                                  height: 1.1,
                                  color: Color(0xff3e4650),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${value.month}月',
                                  style: const TextStyle(fontSize: 16),
                                ),
                                Text(
                                  weekdays[value.weekday - 1],
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xff777d83),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Divider(color: Color(0xff9ca0a0), height: 14),
                      const Text(
                        'D A I L Y   R E C O R D',
                        style: TextStyle(fontSize: 9, color: Color(0xff979c9c)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (chooseDate)
          CalendarDatePicker(
            key: const ValueKey('journal-calendar'),
            initialDate: value,
            firstDate: DateTime(1900),
            lastDate: DateTime(2100, 12, 31),
            onDateChanged: onDate,
          ),
        const SizedBox(height: 20),
      ],
    );
  }
}
