import 'package:applowy_editor_fork/applowy_editor_fork.dart';
import 'package:cses_editor/cses_editor.dart';
import 'package:cses_editor/src/editor/collab_block_locks.dart';
import 'package:cses_editor/src/editor/collab_inline_entity_mention.dart';
import 'package:cses_editor/src/model/collab_entity_mention.dart';
import 'package:cses_editor/src/ui/modal/collab_editor_display_scope.dart';
import 'package:cses_editor/src/ui/modal/collab_menu_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 构造 [kind] 引用及其前后文字；[title] 保留换行/表情，返回节点归测试所有。
Node _node(String kind, {String title = '项目复盘🙂\n第二行'}) =>
    BlockCraftJsonCodec.decodeBlock({
      'id': 'reference',
      'flavour': 'paragraph',
      'nodeType': 'editable',
      'props': <String, dynamic>{},
      'meta': <String, dynamic>{},
      'children': [
        {
          'insert': '前',
          'attributes': {'a:italic': true},
        },
        {
          'insert': {'mention': title},
          'attributes': {
            'd:mentionType': kind,
            'd:mentionId': '$kind-id',
            'meetingNumber': '123456',
            'a:bold': true,
            'a:strike': true,
            's:color': '#123456',
          },
        },
        {
          'insert': '后',
          'attributes': {'a:underline': true},
        },
      ],
    });

/// 用 [tester] 挂载借用的 [controller]/[node] 并打开实际引用弹窗。
/// [preview] 默认 false，为 true 时走旧任务只读面板；调用方负责卸载和关闭会话。
Future<void> _open(
  WidgetTester tester,
  DocumentEditorController controller,
  Node node, {
  bool preview = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CollabEditorDisplayScope(
          services: controller.commandContext.services,
          preview: preview,
          previewTaskMentionInteractions: preview,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCollabEntityMentionActions(
                context,
                controller.editorState,
                node,
                1,
              ),
              child: const Text('打开引用'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开引用'));
  await tester.pumpAndSettle();
}

/// 覆盖保留普通文字的解绑事务、完整撤销，以及真实面板的权限和生命周期边界。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final kind in ['task', 'meeting']) {
    for (final localOnly in [true, false]) {
      test('$kind 解绑保留格式/前后文，撤销重做精确恢复 local=$localOnly', () async {
        final node = _node(kind);
        final controller = DocumentEditorController(
          document: Document(root: pageNode(children: [node])),
          commandContext: EditorCommandContext(localOnly: localOnly),
        );
        final state = controller.editorState;
        final original = BlockCraftJsonCodec.encodeInline(node.delta!);
        final target = CollabEntityMentionTarget.capture(node, 1)!;
        expect(await unlinkCollabEntityMention(state, target), isTrue);
        final expected = [
          original.first,
          {
            'insert': '项目复盘🙂\n第二行',
            'attributes': {
              'a:bold': true,
              'a:strike': true,
              's:color': '#123456',
            },
          },
          original.last,
        ];
        expect(BlockCraftJsonCodec.encodeInline(node.delta!), expected);
        expect(state.undoManager.undoStack.isNonEmpty, isTrue);
        expect(CollabEntityMentionTarget.capture(node, 1), isNull);
        state.undoManager.undo();
        expect(BlockCraftJsonCodec.encodeInline(node.delta!), original);
        expect(state.undoManager.undoStack.isEmpty, isTrue);
        state.undoManager.redo();
        expect(BlockCraftJsonCodec.encodeInline(node.delta!), expected);
        expect(await unlinkCollabEntityMention(state, target), isFalse);
        await controller.close();
      });
    }

    testWidgets('$kind 实际弹窗解绑保留标题，未调用宿主详情且可撤销', (tester) async {
      final node = _node(kind);
      final events = <CollabMentionTap>[];
      final controller = DocumentEditorController(
        document: Document(root: pageNode(children: [node])),
        commandContext: EditorCommandContext(
          localOnly: true,
          services: CollabHostServices(onMentionTap: events.add),
        ),
      );
      final original = node.delta!.toJson();
      await _open(tester, controller, node);
      final name = kind == 'task' ? '任务' : '会议';
      expect(find.text('解绑$name'), findsOneWidget);
      expect(find.text('移除$name'), findsOneWidget);
      expect(find.text('仅从文档移除'), findsOneWidget);
      expect(find.text('保留标题文字'), findsOneWidget);
      await tester.tap(find.text('解绑$name'));
      await tester.pumpAndSettle();
      expect(node.delta!.toPlainText(), '前项目复盘🙂\n第二行后');
      expect(events, isEmpty);
      controller.editorState.undoManager.undo();
      await tester.pumpAndSettle();
      expect(node.delta!.toJson(), original);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.close);
      expect(tester.takeException(), isNull);
    });

    test('$kind 空标题解绑保留展示占位标题', () async {
      final node = _node(kind, title: '');
      final controller = DocumentEditorController(
        document: Document(root: pageNode(children: [node])),
      );
      expect(
        await unlinkCollabEntityMention(
          controller.editorState,
          CollabEntityMentionTarget.capture(node, 1)!,
        ),
        isTrue,
      );
      expect(node.delta!.toPlainText(), '前未命名${kind == 'task' ? '任务' : '会议'}后');
      await controller.close();
    });
  }

  for (final outcome in [
    'readonly',
    'locked',
    'changed',
    'rejected',
    'cancelled',
    'disposed',
  ]) {
    testWidgets('弹窗打开后 $outcome 不解绑、不新增历史', (tester) async {
      final node = _node('task');
      final controller = DocumentEditorController(
        document: Document(root: pageNode(children: [node])),
      );
      final state = controller.editorState;
      final locks = CollabBlockLocks(
        editor: state,
        userId: 'user',
        canUnlock: (_) => false,
        commit: (_, _, _) async {},
      );
      final id = CollabBlockLocks.idOf(node);
      locks.update([CollabBlockLockState(blockId: id)]);
      await _open(tester, controller, node);
      final rowFinder = find.byKey(const ValueKey('entity-mention-unlink'));
      // 捕获旧点击回调以验证按钮禁用之后迟到事件仍不能写入。
      final tap = tester.widget<CollabMenuRow>(rowFinder).onTap!;
      switch (outcome) {
        case 'readonly':
          state.editable = false;
        case 'locked':
          locks.update([CollabBlockLockState(blockId: id, sourceId: id)]);
        case 'changed':
          node.updateAttributes({
            'delta': _node('task', title: '更新后的标题').delta!.toJson(),
          });
        case 'rejected':
          state.transactionGuard = (_) => false;
        case 'cancelled':
          break;
        case 'disposed':
          locks.dispose();
          await tester.runAsync(controller.close);
      }
      final expected = node.delta!.toJson();
      await tester.pump();
      if (outcome == 'readonly' || outcome == 'locked') {
        expect(tester.widget<CollabMenuRow>(rowFinder).enabled, isFalse);
      }
      if (outcome == 'cancelled') {
        await tester.tap(find.byTooltip('关闭'));
      } else {
        tap();
      }
      await tester.pumpAndSettle();
      expect(node.delta!.toJson(), expected);
      if (!state.isDisposed) expect(state.undoManager.undoStack, isEmpty);
      await tester.pumpWidget(const SizedBox());
      if (outcome != 'disposed') {
        locks.dispose();
        await tester.runAsync(controller.close);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final (kind, preview) in [('doc', false), ('task', true)]) {
    testWidgets('$kind preview=$preview 不提供解绑操作', (tester) async {
      final node = _node(kind);
      final controller = DocumentEditorController(
        document: Document(root: pageNode(children: [node])),
      );
      final original = node.delta!.toJson();
      await _open(tester, controller, node, preview: preview);
      expect(find.byKey(const ValueKey('entity-mention-unlink')), findsNothing);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(node.delta!.toJson(), original);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.close);
    });
  }
}
