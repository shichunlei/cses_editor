# Android 原输入区键盘恢复验证

日期：2026-12-07。

## 行为与范围

- 输入连接仍附着但 IME 已隐藏时，重复定位同一文字光标会触发平台显示补偿，空段落和非空正文一致。
- 复用现有 `EditorShortcutToolbar` 的选区监听与延迟补偿，不修改 pub.dev 缓存或新增输入客户端；粘贴、全选使用原移动选区菜单。
- 校验最新请求、原会话、权限代次、暂停/只读/块级输入权限、拖动保护、路由以及键盘可见性；失效请求不抢回输入，平台错误交给所属宿主端口。
- SaaS 栏目留白通过 `uiEvent` 定位末段，清除旧拖动附加信息；正文和撤销历史不变。

## 复现与测试

修复前，已有正文保持连接、隐藏键盘后重新发布相同光标的移动点击事件，键盘可见断言为 false。栏目留白在文字事务之后仍保留 transaction 原因，用户事件断言失败。两条回归在修复后均通过。

`test/editor_keyboard_reopen_test.dart`：15 项通过，涵盖同位置键盘恢复并实际执行粘贴／全选、空段落、平台关闭连接、工具栏关闭连接、键盘显示期间点击后快速收起、只读、暂停、暂停后恢复、输入守卫、拖动标记、卸载、遮挡、普通事务及会话替换。

现有 `editor_shortcut_toolbar_test.dart` 与 `editor_ios_selection_menu_test.dart` 回归通过；与当时 12 项新测试合跑共 63 项通过，补充的 3 项连接／可见性测试随后在 15 项目标回归中通过。

目标 Dart 文件 format、两包目标 flutter analyze 均通过。旧空段落专用方法名全局检索无残留，git diff --check 通过。

## SaaS 整页回归与基线对照

`saas_guidance_editor_flow_test.dart` 整页结果为 93 项通过、5 项失败，新增栏目留白回归通过。5 项分别为 orient/result 媒体来源错误提示、orient/result 恢复后栏目移除入口、划词创建任务的截止时间提示断言。

在临时隔离副本中保留当前其他业务改动，去掉本次 `journal_surface.dart` 的留白事件变更，并将 `cses_editor` 键盘工具栏恢复为修复前实现，定向执行上述 5 项：全部在相同断言失败。因此本次键盘修复未引入这些失败，不在本任务中修改媒体、栏目配置或任务表单。隔离副本使用独立 package_config 和构建目录，没有回滚工作区。工作区对应 5 项加新增留白测试再次运行，结果为 1 通过、5 失败。

日志：`editor-reopen-tests.log`、`editor-regression-tests.log`、`editor-analyze.log`、`saas-analyze.log`、`saas-flow-tests.log`、`saas-baseline-tests.log`、`saas-target-tests.log`。

## 验证边界

桌面 Widget 测试通过移动点击实际使用的 uiEvent 驱动真实输入服务，并检查平台请求和真实菜单操作。上游按宿主操作系统选择手势，Android 主题无法替代真实移动手势；未进行 Android 真机验收。建议补测系统返回、IME 自带收起按钮、工具栏收起后，在原字尾、同段其他位置、空段和栏目留白点击，确认键盘恢复且菜单、中文组词与撤销正常。
