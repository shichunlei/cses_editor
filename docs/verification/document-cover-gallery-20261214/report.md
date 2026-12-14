# 文档封面新增领航意象和东方禅意（2026-12-14）

按 `doc-cover-gallery-mapping.md` 新增「领航意象」和「东方禅意」各 8 张。展示顺序为领航意象、东方禅意、自然风光、艺术名画、太空探索。公共图库现有 5 组 40 张，日导向另有默认雪山图，共 41 张候选。原 24 张保持不变，包括「毕尔施塔特 · 幽谷天光」的原名。

- 用 `python3 tool/sync_document_cover_catalog.py` 生成并格式化 Dart 清单。对照原提交和文档，确认原有三组相对顺序不变，新增两组置顶，组内图片顺序、ID、名称、缩略图及原图地址均保持不变。生成清单与仓库 JSON 逐字段一致。
- 新增的 32 个地址均通过 HTTPS HEAD 检查，返回 HTTP 200 和 `image/jpeg`。未做真机解码或截图验收。
- 手写 Dart 文件已格式化。根包图库、随机选图及对应测试和 example 日导向页面及对应测试的 `flutter analyze --no-pub` 均通过。
- 根包 `flutter test --no-pub test/document_cover_picker_test.dart` 通过 3 项，覆盖分组、原图去重及随机选取边界。
- example 内 `flutter test --no-pub test/daily_guidance/local_journal_page_test.dart` 通过 5 项，覆盖随机封面防重复及直接预览时的本地雪山回退。
- `git diff --check` 通过。
