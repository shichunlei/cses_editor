# 日导向正文图片完整展示验证

日期：2026-12-02

## 当前规则与范围

- `EditorConfiguration.displayFullImages` 默认 false；`withHost` 继承并允许覆盖。
- SaaS `journal_draft.dart` 的普通和导入配置启用该项，编辑、只读预览、分享共用图片组件。
- 正文图片以解码后的自然比例适配正文宽度；竖图和长图没有同宽高度上限。任意旋转角度按旋转包围盒计算高度，题注排列在完整图片下方。
- 复用现有图片加载、缓存、占位和资源就绪机制，不添加解码管线，不修改文档 JSON、旧尺寸元数据或雪山封面。
- 标准 Transform 不参与旋转后的布局，RotatedBox 只支持直角，因此完整模式通过私有 RenderTransform 子类计算包围盒；绘制与命中变换仍复用 Flutter。

## 回归验证

1. 修复前开启配置但保留旧渲染，竖图回归失败：实际高度 328，期望 583.11，确认可复现正方形截断。
2. 编辑器 `collab_image_layout_test.dart` 与 `editor_configuration_test.dart`：59 项通过。覆盖横图、方图、竖图、1:8 长图，0°/90°/45°/-90°，编辑/只读，题注位置、实际绘制边界、文档不变、默认配置与复制覆盖。
3. SaaS `saas_guidance_editor_flow_test.dart` 按“普通和导入日导向”筛选：1 项通过，验证两条配置分支启用完整展示。
4. SaaS `zqyl_embedded_preview_test.dart` 按 `image-custom` 筛选：2 项通过。正式 p2 测量链路使用 18×32 竖图，同时保留旧的 320×180 元数据，证明布局依据解码尺寸。截图 414×1443，图片、后续栏目及页脚均完整；独立会话 revision 为 0。
5. p0-p1 是缺少资源就绪门禁的归档基准，明确保留默认裁切配置及原横图。完整展示的生产链路由 p2 的资源门禁、离屏测量、可见画布和 PNG 验证，未删除页脚位置断言。
6. 已格式化修改的 Dart 文件；编辑器及 example 配置消费者、SaaS 目标文件分别执行 `flutter analyze --no-pub`；两个仓库执行 `git diff --check`。

## 截图与限制

正式测量链路截图为本地 `preview.png`（图片按仓库忽略规则不入库，可运行下方 SaaS 测试重新生成）。

截图来自 Flutter Widget 测试，使用离线色块图片和测试字体，仅作为布局与截图完整性证据；不等同真实账号、网络资源或真机视觉验收。

建议真机补测：超长高分辨率照片滚动、网络失败与重试、EXIF 方向、保存后重开、微信/相册分享，以及超过现有单图容量限制时的提示。无关工作区改动保持未动。

## 命令

编辑器仓库：

```sh
flutter test --no-pub test/collab_image_layout_test.dart test/editor_configuration_test.dart --reporter expanded
flutter analyze --no-pub lib/src/editor/collab_image_block.dart lib/src/editor/core/editor_configuration.dart test/collab_image_layout_test.dart test/editor_configuration_test.dart example/lib/daily_guidance/journal_draft.dart
git diff --check
```

SaaS 仓库：

```sh
flutter test --no-pub test/modules/mutualism/presentation/orient_result/editor/saas_guidance_editor_flow_test.dart --plain-name '普通和导入日导向' --reporter expanded
flutter test --no-pub test/modules/mutualism/presentation/orient_result/editor/zqyl_embedded_preview_test.dart --plain-name image-custom --reporter expanded
flutter analyze --no-pub lib/modules/mutualism/presentation/orient_result/editor/journal_draft.dart test/modules/mutualism/presentation/orient_result/editor/saas_guidance_editor_flow_test.dart test/modules/mutualism/presentation/orient_result/editor/zqyl_embedded_preview_test.dart
git diff --check
```
