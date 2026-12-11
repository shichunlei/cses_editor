# 日导向编辑器默认随机头图（2026-12-11）

## 变更

- `cses_editor` 根包新增纯函数 [document_cover_picker.dart](../../../lib/src/model/document_cover_picker.dart)（`pickRandomDocumentCover`），从 `documentCoverGroups` 全部 3 组共 24 张物料及可选按 `url` 去重追加的 `extraImages` 中随机抽取原图（支持 `excludeUrl` 防连抽和可选 `Random` 注入，不持有进程级状态），并通过 [cses_editor.dart](../../../lib/cses_editor.dart) 公开导出 `DocumentCoverImage`、`DocumentCoverGroup`、`documentCoverGroups` 与 `pickRandomDocumentCover`。
- `cses_editor/example` 的 [local_journal_page.dart](../../../example/lib/daily_guidance/local_journal_page.dart) 在 `JournalPageMode.edit` 打开新编辑页时调用 `pickRandomDocumentCover`（通过 `extraImages` 追加默认雪山图，共 25 张候选，不改动公共图库面板清单）抽取原图（顶部对齐并避开上一次打开的封面），保存切预览及进入 [journal_share_page.dart](../../../example/lib/daily_guidance/journal_share_page.dart) 截图分享沿用同一封面；直接以 `JournalPageMode.preview` 打开仍兜底本地雪山资源。
- `cses.saas` 生产日导向编辑器通过 `journal_banner.dart` 与 `saas_journal_store.dart` 在新建或编辑 `banner == null` 的记录时，每次新打开会话从 `documentCoverGroups`（24 张）叠加默认雪山图（共 25 张，不改动公共图库面板清单）随机选图（取原图 `url`、`y = 0`，避免连续两次打开重复）；已有非空 `banner` 原样恢复；只读预览继续通过 `JournalBanner.fromJson(null)` 兜底雪山图（老记录 `banner == null` 未修改直接点保存仍走原详情预览）。
- 同步更新 `cses.saas` 的 `lib/modules/mutualism/CLAUDE.md` 与 `lib/modules/mutualism/DETAIL_API_UPGRADE.md`。

## 验证

- `dart format`（本次全部手写与测试 Dart 文件）：通过。
- `cses_editor` 根包：`flutter analyze --no-pub lib/cses_editor.dart lib/src/model/document_cover_picker.dart test/document_cover_picker_test.dart` 无问题；`flutter test --no-pub test/document_cover_picker_test.dart --reporter expanded` 3 项通过（覆盖 24 张图库、`extraImages` 去重追加、雪山命中及防连抽）。
- `cses_editor/example`：`flutter analyze --no-pub lib/daily_guidance/local_journal_page.dart test/daily_guidance/local_journal_page_test.dart` 无问题；`flutter test --no-pub test/daily_guidance/local_journal_page_test.dart --reporter expanded` 5 项通过（含 25 张随机池命中雪山及防连抽、直接预览兜底本地雪山）。
- `cses.saas`：`flutter analyze --no-pub` 目标文件无问题；`journal_banner_test.dart` 4 项通过；`saas_guidance_editor_flow_test.dart --name "封面"` 全部通过。
- 两个仓库 `git diff --check`：均通过。

## 未验证范围

未执行真机/模拟器在线网络加载全部 25 张随机候选图片或人工目视截图验收。
