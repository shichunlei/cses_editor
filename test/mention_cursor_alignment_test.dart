import 'package:applowy_editor_fork/applowy_editor_fork.dart';
import 'package:cses_editor/cses_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 校验共用文档编辑器中行内 @ 人员在尾随空格存在与删除后的光标垂直对齐及样式保留。
void main() {
  testWidgets('普通段落 @ 用户插入及删除尾随空格后光标垂直居中且高度一致', (tester) async {
    final mention = EditorUserMention.createDelta(
      const CollabMentionUser(id: 'u1', name: '测试员1'),
    );
    final pureMention = paragraphNode(delta: Delta.fromJson(mention.toJson()));
    final mixedMention = paragraphNode(
      delta: Delta()
        ..insert('前缀')
        ..addAll(Delta.fromJson(mention.toJson())),
    );
    final document = Document(
      root: pageNode(children: [pureMention, mixedMention]),
    );
    final controller = DocumentEditorController(document: document);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [AppFlowyEditorLocalizations.delegate],
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: DocumentEditorView(
              editorState: controller.editorState,
              configuration: EditorViewConfiguration(
                style: (_, style) => style.copyWith(
                  textStyleConfiguration: const TextStyleConfiguration(
                    text: TextStyle(fontSize: 16, height: 2),
                    lineHeight: 2,
                    applyHeightToFirstAscent: true,
                    applyHeightToLastDescent: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final state = controller.editorState;

    // 纯人员行：刚 @ 完（带空格）行高 32px，光标居中于 32px 行框；
    // 删除空格后行高收缩为人员胶囊自然高度，光标保持同字形高度并垂直居中于胶囊内，不下坠超界。
    final pureAfterSpace = pureMention.selectable!.getCursorRectInPosition(
      Position(path: pureMention.path, offset: 2),
    )!;
    expect(pureAfterSpace.top, greaterThan(1));
    expect(pureAfterSpace.bottom, lessThan(31));
    expect(pureAfterSpace.center.dy, closeTo(16, 2));

    await state.apply(
      state.transaction..deleteText(pureMention, 1, 1),
      skipHistoryDebounce: true,
    );
    await tester.pumpAndSettle();

    final pureAfterDelete = pureMention.selectable!.getCursorRectInPosition(
      Position(path: pureMention.path, offset: 1),
    )!;
    final pureBlockHeight = pureMention.selectable!.getBlockRect().height;
    expect(pureAfterDelete.top, greaterThan(0));
    expect(pureAfterDelete.bottom, lessThan(pureBlockHeight));
    expect(pureAfterDelete.height, closeTo(pureAfterSpace.height, 1.5));

    // 混排文字 + @ 人员行：删除尾随空格前后行高均为 32px，光标位置与高度完全一致。
    final mixedLen = mixedMention.delta!.length;
    final mixedAfterSpace = mixedMention.selectable!.getCursorRectInPosition(
      Position(path: mixedMention.path, offset: mixedLen),
    )!;
    expect(mixedAfterSpace.center.dy, closeTo(16, 2));

    await state.apply(
      state.transaction..deleteText(mixedMention, mixedLen - 1, 1),
      skipHistoryDebounce: true,
    );
    await tester.pumpAndSettle();

    final mixedAfterDelete = mixedMention.selectable!.getCursorRectInPosition(
      Position(path: mixedMention.path, offset: mixedLen - 1),
    )!;
    expect(mixedAfterDelete.top, closeTo(mixedAfterSpace.top, 1.5));
    expect(mixedAfterDelete.height, closeTo(mixedAfterSpace.height, 1.5));
    expect(mixedAfterDelete.center.dy, closeTo(16, 2));

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(controller.close);
    expect(tester.takeException(), isNull);
  });
}
