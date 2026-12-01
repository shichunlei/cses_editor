# 任务与会议行内引用解绑

日期：2026-12-01。

## 行为与边界

- 任务和会议的链接视图操作弹窗在移除项前增加“解绑任务/解绑会议”，使用断链图标，附“保留标题文字”说明；移除项标为“移除任务/移除会议”，附“仅从文档移除”说明。卡片菜单使用同样的移除命名，保留警示色和图标；原有打开详情、卡片切换配置及正文移除行为保留。
- 解绑将单字符引用原位替换为保存的完整标题，保留文字格式和前后正文，移除引用身份、类型与原始业务属性快照。空标题保留界面显示的“未命名任务/会议”。
- 复用 `CollabEntityMentionTarget` 的身份/完整原子快照校验和 `applyCollabInlineCommand` 的独立事务历史，不新增业务接口、不删除任务或会议。一次撤销恢复完整原子，重做恢复普通文字。
- 编辑权限、块锁和目标快照在面板退场后重新核对，事务守卫拒绝写入也不会报告成功。预览不提供解绑，文档引用不增加解绑入口。
- 保存仍使用既有普通文字 Delta 协议，无新增协议字段或 Codec 变更；SaaS 根据实际正文重新统计任务/会议引用。解绑全部引用时对应计数为 0，仍有其他同 ID 引用时沿用既有去重规则。
- 解绑范围是截图中的任务/会议行内引用弹窗，卡片菜单仅统一移除文案；Todo 行末入口、任务状态订阅和卡片数据结构保持原有行为。

## 实现位置

- `lib/src/editor/collab_inline_entity_mention.dart`：菜单、锁状态监听和退场后命令分派。
- `lib/src/model/collab_entity_mention.dart`：保留标题与格式的解绑事务，复用现有历史命令。
- `test/entity_mention_unlink_test.dart`：事务、面板和失效边界回归。
- SaaS `test/modules/mutualism/presentation/orient_result/editor/saas_guidance_editor_flow_test.dart`：真实日导向界面解绑、保存及重开验证。

## 验证

编辑器根包执行以下测试，共 50 条通过：

```sh
flutter test --no-pub test/entity_mention_unlink_test.dart test/entity_mention_sheet_title_test.dart test/collab_inline_entity_mention_test.dart test/preview_inline_mentions_test.dart --timeout 45s --reporter expanded
```

SaaS 执行以下两个任务/会议流程测试，均通过：

```sh
flutter test --no-pub test/modules/mutualism/presentation/orient_result/editor/saas_guidance_editor_flow_test.dart --plain-name '引用弹窗解绑后保存重开保留标题且移除计数' --timeout 60s --reporter expanded
```

共 52 条测试。覆盖标题换行/表情、粗体/删除线/颜色、前后文字、独立撤销/重做、空标题、迟到按钮回调、权限撤销、块锁、引用变更、事务拒绝、取消、编辑器释放、文档引用和只读预览，以及实际保存后的精确正文与计数。

本次 Dart 文件已格式化；编辑器相关源码及测试、SaaS 修改的流程测试分别执行目标 `flutter analyze --no-pub`，均无问题。两个仓库 `git diff --check` 通过。已有 Todo 首期、会议及其他无关工作区改动独立保留。

SaaS 测试依赖仍输出既有 `uses-material-design` 配置警告，本次未改依赖配置。测试不访问真实任务/会议服务，也未进行 Android/iOS 真机验收；建议真机补验输入光标恢复、长标题及窄屏大字下的弹窗滚动和点击。已同步 UI skill 规则、场景参考及 SaaS Mutualism 模块约束。

## 移除文案验证

“移除任务/移除会议”统一用于行内弹窗和卡片菜单；行内弹窗明确显示“仅从文档移除”。命令仍只移除正文引用，解绑仍保留标题。移除使用原有垃圾桶图标和危险色，不调用业务删除接口。

文案调整后重跑 `entity_mention_unlink_test`、`entity_mention_sheet_title_test`、`collab_inline_entity_mention_test` 共 33 条通过；SaaS 的两个解绑保存重开流程与划词会议保存重开流程共 3 条通过，确认长标题、原移除/撤销和解绑操作未受影响。

文档行内引用同样使用“移除文档”，并显示“仅从文档移除”。`entity_mention_sheet_title_test` 的 9 条用例通过，覆盖三类引用、空/长标题、完整详情参数、文档引用移除及撤销恢复；不删除被引用的业务文档。
