# 首行展示前缀与日导向角色换行

## 当前契约

`configureEditorTextBlock.inlinePrefixBuilder` 允许宿主注入只占首行的 Widget，返回 null 保留原布局。前缀不进入正文 Delta，由现有 `CollabEntityTextFlow` 与会议/任务标题共用显示偏移映射；光标、命中、选区、复制仍使用正文偏移。空段落的标签和占位文字共用显示树，点击占位始终得到正文零偏移。

SaaS 日导向以此显示都来帮、领航员胶囊，自动折行及手动换行使用完整正文宽度。角色属性、dailyTag 的读写投影、人员引用及本地待办保持原职责。编辑、纸面预览、公司模板和静态媒体模式共用入口。

## 验证结果

- 修改前，SaaS 新增的 3 个多行布局用例稳定失败：续行比普通正文多缩进 55.75 逻辑像素。
- `journal_role_flow_test.dart`：4 项通过，覆盖两种角色、320 逻辑像素宽度、自动/手动换行、预览/公司模板/静态媒体、空行占位、输入、删除、撤销、角色切换及取消、光标命中和复制。
- SaaS `saas_guidance_editor_flow_test.dart` 的“多个 @ 后换行的角色段落共用文字、选区和操作菜单坐标”通过。拖动测试按显示文字查找屏幕位置，模型选区与手柄锚点、复制、创建会议标题保持一致。
- SaaS `journal_embedded_color_test.dart`、`journal_ordered_list_test.dart`、`journal_bullet_list_test.dart` 与编辑流程组合运行，原始结果 101 通过、4 失败；角色拖动用例修正显示坐标后单独通过，其余 3 项见下述基线对照。
- SaaS `body_content_backend_test.dart` 与 `daily_body_content_test.dart`：63 项通过，覆盖无编辑保存、原生角色投影、编辑和重开等协议边界。
- 根包 `inline_entity_flow_preview_test.dart`：8 项通过，覆盖有/无前缀、明暗、嵌入/普通预览，前缀与会议/任务展开混排后的点击、原子选区、普通文字命中以及静态媒体模式。
- example 的 `journal_native_mentions_test.dart` 与 `journal_preview_actions_test.dart`：26 项通过，验证既有消费者兼容性。
- 修改 Dart 文件已格式化；根包与 SaaS 目标 `flutter analyze --no-pub` 无问题；两个仓库 `git diff --check` 通过。

## 已有失败与验收边界

在独立临时目录解包未修改的 SaaS `5413050f8` 和编辑器 `1a0a46a`，复用相同依赖运行对照，以下 3 项出现相同断言失败：

1. orient 媒体块流程：找不到 `editor-media-source-error`。
2. result 媒体块流程：找不到 `editor-media-source-error`。
3. 划词任务表单流程：找不到“请选择截止时间”。

这些用例不在本次排版修改范围，未修改其实现或断言。工作区现有 SaaS `pubspec.yaml` 本地依赖配置保持未动。

本轮使用 Flutter Widget 测试的真实渲染与几何断言，未进行手机真机截图验收。建议补充手机大字号、连续人员标签后的跨行拖选，以及系统中文输入法组合输入的手动验收。
