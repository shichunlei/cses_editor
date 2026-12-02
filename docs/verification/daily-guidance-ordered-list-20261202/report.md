# 日导向有序列表编号验证

## 范围

- 根包公开入口导出既有 `CollabOrdered`，供宿主复用层级默认样式与 `ms` 格式化，不增加网络或协同依赖。
- SaaS 日导向按当前栏目兄弟结构派生序号，纸面、公司预览和保存快照共用计算；原有编号值对象不负责本地树遍历。
- 不修改待办、无序列表、任务计数、媒体或封面。

## 复现与结果

- 修复前，12 月 2 日真实样例中的 `1、2、a、b、3` 被日导向显示为 `1、2、3、4、5`。
- 修复后，六项专项测试通过：完整正文无损往返；纸面和公司预览分别保持层级与缩进；插入、删除、改层级、撤销重做和保存重开；三级列表与显式起点；显式续号、圈号及跨栏目隔离。
- 前项层级改变时，通过借用的事务流刷新后续编号，订阅由视图自动释放；读取/预览不写正文，保存只更新独立快照中的派生 `order`。

## 执行验证

- 根包：`dart format lib/cses_editor.dart lib/src/model/collab_ordered.dart`。
- 根包：`flutter analyze --no-pub lib/cses_editor.dart lib/src/model/collab_ordered.dart`，无问题。
- 根包：`flutter test --no-pub test/blockcraft_json_codec_test.dart`，6 项通过。
- SaaS：格式化并分析 `journal_ordered_list.dart`、`journal_list_markers.dart`、`body_content_codec.dart` 和 `journal_ordered_list_test.dart`，无问题。
- SaaS：`journal_ordered_list_test.dart`、`daily_body_content_test.dart`、`body_content_backend_test.dart` 和 `journal_embedded_color_test.dart`，共 81 项通过。
- 两个仓库 `git diff --check` 通过。本次文件保持未暂存；SaaS 用户原先暂存的 JSON 样例保持原状态。

## 验证边界

以上为离线 Widget/Codec 回归，未进行真实设备键盘操作、后台保存或桌面客户端重开验收。建议同一份列表在手机增删和缩进后保存，再由桌面核对父级续号及子级重置。
