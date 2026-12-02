import 'dart:math' as math;

import 'package:applowy_editor_fork/applowy_editor_fork.dart';
import 'package:cses_editor/cses_editor.dart';
import 'package:cses_editor/src/model/collab_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 无外部资源的横图、正方形、竖图及 1:8 长图。
const _images = {
  'long':
      'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAgAAABACAIAAACoZqHdAAAAHUlEQVR4nGNwaDiAFTGMSoxKjEqMSoxKjErglgAAktEALj5Oq24AAAAASUVORK5CYII=',
  'landscape':
      'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAACAAAAASCAIAAAC1qksFAAAAHklEQVR4nGNgaGCgLRq1YNSCUQtGLRi1YNQCelgAAGBcIBAjUUCjAAAAAElFTkSuQmCC',
  'square':
      'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABQAAAAUCAIAAAAC64paAAAAGUlEQVR4nGNgaGAgH41qHtU8qnlU88BqBgCwqMgBRRgyswAAAABJRU5ErkJggg==',
  'portrait':
      'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABIAAAAgCAIAAACQHr+mAAAAHUlEQVR4nGNgaGAgB41qG9U2qm1U26i2UW2DWRsAQOIgELKPr3kAAAAASUVORK5CYII=',
};

/// 验证默认裁切、完整展示与旋转边界，编辑和只读保持一致且不写正文。
void main() {
  for (final edit in [true, false]) {
    for (final caption in [true, false]) {
      for (final hasCaption in [false, true]) {
        testWidgets('图片菜单 edit=$edit caption=$caption existing=$hasCaption', (
          tester,
        ) async {
          final node = Node(
            type: ImageBlockKeys.type,
            attributes: {
              ImageBlockKeys.url: _images['square'],
              collabImageAttribute: CollabImage(
                captions: hasCaption
                    ? const [CollabImageCaption(id: 'caption', text: '已有题注')]
                    : const [],
              ).toJson(),
            },
          );
          final controller = DocumentEditorController(
            document: Document(root: pageNode(children: [node])),
            commandContext: EditorCommandContext(
              configuration: EditorConfiguration(
                showImageEditAction: edit,
                showImageCaptionAction: caption,
              ),
              services: CollabHostServices(mediaUpload: _MenuUploadService()),
            ),
          );
          final before = controller.editorState.document.toJson();
          final scroll = EditorScrollController(
            editorState: controller.editorState,
            shrinkWrap: true,
          );
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 360,
                  child: DocumentEditorView(
                    editorState: controller.editorState,
                    scrollController: scroll,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('已有题注'), hasCaption ? findsOneWidget : findsNothing);
          await tester.tap(find.byKey(ValueKey('block-more-${node.id}')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('collab-image-edit')),
            edit ? findsOneWidget : findsNothing,
          );
          expect(
            find.byKey(const ValueKey('collab-image-caption')),
            caption ? findsOneWidget : findsNothing,
          );
          expect(
            find.text(hasCaption ? '编辑题注' : '添加题注'),
            caption ? findsOneWidget : findsNothing,
          );
          expect(find.text('在下方插入'), findsOneWidget);
          expect(find.text('替换图片'), findsOneWidget);
          expect(find.text('复制链接'), findsOneWidget);
          expect(find.text('删除图片'), findsOneWidget);
          expect(controller.editorState.document.toJson(), before);
          await tester.pumpWidget(const SizedBox());
          scroll.dispose();
          await tester.runAsync(controller.close);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
  for (final full in [false, true]) {
    for (final rotation in (full ? [0, 90, 45, -90] : [0])) {
      for (final entry in _images.entries) {
        for (final preview in [false, true]) {
          testWidgets(
            '${entry.key} preview=$preview full=$full rotation=$rotation 图片布局',
            (tester) async {
              final node = Node(
                type: ImageBlockKeys.type,
                attributes: {
                  ImageBlockKeys.url: entry.value,
                  collabImageAttribute: CollabImage(
                    rotation: rotation.toDouble(),
                    captions: const [
                      CollabImageCaption(id: 'layout', text: '图片题注'),
                    ],
                  ).toJson(),
                },
              );
              final controller = DocumentEditorController(
                document: Document(root: pageNode(children: [node])),
                commandContext: EditorCommandContext(
                  configuration: EditorConfiguration(displayFullImages: full),
                ),
              );
              final before = controller.editorState.document.toJson();
              final scroll = EditorScrollController(
                editorState: controller.editorState,
                shrinkWrap: true,
              );
              await tester.pumpWidget(
                MaterialApp(
                  home: Scaffold(
                    body: SizedBox(
                      width: 360,
                      child: DocumentEditorView(
                        editorState: controller.editorState,
                        preview: preview,
                        scrollController: scroll,
                      ),
                    ),
                  ),
                ),
              );
              for (var frame = 0; frame < 3; frame++) {
                await tester.runAsync(
                  () => Future<void>.delayed(const Duration(milliseconds: 200)),
                );
                await tester.pump();
              }
              await tester.pumpAndSettle();
              final box = find.byKey(const ValueKey('collab-image-box'));
              final image = tester.widget<Image>(
                find.descendant(of: box, matching: find.byType(Image)),
              );
              final size = tester.getSize(box);
              final ratio = switch (entry.key) {
                'landscape' => 18 / 32,
                'portrait' => 32 / 18,
                'long' => 8.0,
                _ => 1.0,
              };
              final angle = rotation * math.pi / 180;
              final c = math.cos(angle).abs();
              final s = math.sin(angle).abs();
              final expectedHeight =
                  size.width *
                  (full
                      ? (s + ratio * c) / (c + ratio * s)
                      : math.min(1.0, ratio));
              expect(size.height, closeTo(expectedHeight, .1));
              expect(image.width, size.width);
              expect(image.fit, full ? BoxFit.contain : BoxFit.cover);
              if (full) {
                final pixels = tester.renderObject<RenderBox>(
                  find.descendant(of: box, matching: find.byType(RawImage)),
                );
                final bounds = MatrixUtils.transformRect(
                  pixels.getTransformTo(tester.renderObject(box)),
                  Offset.zero & pixels.size,
                );
                expect(bounds.left, closeTo(0, .1));
                expect(bounds.top, closeTo(0, .1));
                expect(bounds.width, closeTo(size.width, .1));
                expect(bounds.height, closeTo(size.height, .1));
              }
              expect(
                tester.getRect(find.text('图片题注')).top,
                greaterThanOrEqualTo(tester.getRect(box).bottom),
              );
              expect(controller.editorState.document.toJson(), before);
              await tester.pumpWidget(const SizedBox());
              scroll.dispose();
              await tester.runAsync(controller.close);
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    }
  }
}

/// 只标记宿主具备替换入口；本测试不调用文件选择或上传，不创建外部资源。
class _MenuUploadService extends Fake implements EditorMediaUploadService {}
