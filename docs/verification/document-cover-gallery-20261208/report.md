# 文档封面公共图库替换（2026-12-08）

## 变更

- 按用户提供的 `doc-cover-gallery-mapping.md` 替换 `documentCoverGroups`：自然风光、艺术名画、太空探索，每组 8 张，共 24 张，顺序与文档一致。
- 图片 ID、名称、`previewUrl` 和 `url` 完整沿用映射；缩略图用于图库展示，原图交由既有选择流程保存。
- 原生成文件引用的同步脚本在仓库中缺失，补充 `tool/document_cover_catalog.json` 与 `tool/sync_document_cover_catalog.py`，从仓库内数据源生成 Dart 清单，无外部工作区路径依赖。
- 更新图库注释中的来源及旧图片数量；无公开 API、布局或块协议变更。

## 验证

- 将本地 JSON 与原文档 JSON 逐项比较，并解析生成 Dart 核对 3 个分组、24 张图片的 ID、名称、缩略图及原图地址：通过。
- 再次执行生成脚本，前后 SHA-256 一致：通过。
- `dart format lib/src/ui/modal/document_cover_gallery.dart`：通过；生成脚本同时格式化生成文件。
- `flutter analyze --no-pub lib/src/model/document_cover_catalog.dart lib/src/ui/modal/document_cover_gallery.dart lib/src/ui/modal/editor_media_source_panel.dart`：通过，无问题。
- `flutter test --no-pub test/editor_media_upload_progress_test.dart --reporter expanded`：5 项通过，覆盖同一媒体来源面板的上传及失败重试回归，不代表图库网络加载验收。
- `git diff --check`：通过。

## 未验证范围

未执行图片地址在线可达性检查或真机图片加载、截图验收。
