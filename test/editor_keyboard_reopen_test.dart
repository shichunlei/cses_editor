import 'dart:async';

import 'package:applowy_editor_fork/applowy_editor_fork.dart';
import 'package:cses_editor/cses_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 通过移动点击的选区事件、真实输入服务与菜单验证键盘重开。
/// 桌面测试引擎的手势按宿主系统分流，不能用 Android 主题替代真机触摸验收。
void main() {
  for (final (text, action) in [
    ('已有导向内容', '粘贴'),
    ('已有导向内容', '全选'),
    ('', '粘贴'),
  ]) {
    testWidgets(
      '隐藏键盘后点击原位置恢复输入并执行$action text=$text',
      (tester) async {
        final controller = await _mount(tester, text);
        final state = controller.editorState;
        final node = state.document.first!;
        await _select(
          tester,
          state,
          Selection.single(path: node.path, startOffset: text.length),
        );
        final caret = state.selection;
        expect(caret, isNotNull);
        expect(tester.testTextInput.isVisible, isTrue);

        // 只隐藏 IME，保留已附着客户端，复现系统收起后输入连接仍然有效的路径。
        tester.testTextInput.hide();
        expect(tester.testTextInput.hasAnyClients, isTrue);
        await _select(tester, state, caret!);
        expect(state.selection, caret);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(find.text('粘贴'), findsOneWidget);
        expect(find.text('全选'), findsOneWidget);

        if (action == '粘贴') {
          AppFlowyClipboard.mockSetData(
            const AppFlowyClipboardData(text: '追加'),
          );
          addTearDown(() => AppFlowyClipboard.mockSetData(null));
          await tester.tap(find.text('粘贴'));
          await tester.pumpAndSettle();
          expect(node.delta!.toPlainText(), '$text追加');
        } else {
          await tester.tap(find.text('全选'));
          await tester.pumpAndSettle();
          expect(state.selection!.isCollapsed, isFalse);
          expect(state.selection!.start.offset, 0);
          expect(state.selection!.end.offset, text.length);
          expect(node.delta!.toPlainText(), text);
        }
      },
      variant: TargetPlatformVariant({TargetPlatform.android}),
    );
  }
  for (final close in ['platform', 'toolbar']) {
    testWidgets(
      '连接关闭后原输入区可重新附着 $close',
      (tester) async {
        final controller = await _mount(tester, '原正文');
        final state = controller.editorState;
        final caret = Selection.single(path: [0], startOffset: 3);
        await _select(tester, state, caret);
        if (close == 'platform') {
          tester.testTextInput.closeConnection();
        } else {
          state.service.keyboardService!.closeKeyboard();
          state.selection = null;
        }
        await tester.pump();
        tester.testTextInput.hide();
        await _select(tester, state, caret);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(state.selection, caret);
        expect(state.document.first!.delta!.toPlainText(), '原正文');
      },
      variant: TargetPlatformVariant({TargetPlatform.android}),
    );
  }

  testWidgets(
    '键盘显示期间点击后立即收起不会被迟到补偿重开',
    (tester) async {
      final controller = await _mount(tester, '原正文');
      final state = controller.editorState;
      final caret = Selection.single(path: [0], startOffset: 3);
      await _select(tester, state, caret);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      final update = state.updateSelectionWithReason(
        caret,
        reason: SelectionUpdateReason.uiEvent,
      );
      await tester.pump();
      await update;
      tester.testTextInput.hide();
      tester.view.resetViewInsets();
      tester.testTextInput.log.clear();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.testTextInput.log.where(
          (call) => call.method == 'TextInput.show',
        ),
        isEmpty,
      );
      expect(tester.testTextInput.isVisible, isFalse);
    },
    variant: TargetPlatformVariant({TargetPlatform.android}),
  );

  for (final change in [
    'readonly',
    'pause',
    'guard',
    'drag',
    'unmount',
    'covered',
    'transaction',
    'pause-resume',
    'replace',
  ]) {
    testWidgets(
      '等待键盘补偿时 $change 不抢回输入',
      (tester) async {
        final controller = await _mount(tester, '已有正文');
        final state = controller.editorState;
        final caret = Selection.single(path: [0], startOffset: 4);
        await _select(tester, state, caret);
        tester.testTextInput.hide();
        final update = state.updateSelectionWithReason(
          caret,
          reason: SelectionUpdateReason.uiEvent,
        );
        await tester.pump();
        await update;
        switch (change) {
          case 'readonly':
            state.editable = false;
          case 'pause':
            state.localTransactionsPaused = true;
          case 'pause-resume':
            state.localTransactionsPaused = true;
            state.localTransactionsPaused = false;
          case 'replace':
            await _mount(tester, '新会话');
          case 'guard':
            state.selectionInputGuard = (_) => false;
          case 'drag':
            state.selectionExtraInfo = {
              selectionExtraInfoDoNotAttachTextService: true,
            };
          case 'unmount':
            await tester.pumpWidget(const SizedBox.shrink());
          case 'covered':
            unawaited(
              Navigator.of(
                tester.element(find.byType(DocumentEditorView)),
              ).push<void>(
                MaterialPageRoute(
                  builder: (_) => const Scaffold(body: Text('遮挡页')),
                ),
              ),
            );
            await tester.pump();
          case 'transaction':
            await state.apply(
              state.transaction
                ..insertText(state.document.first!, 0, '新')
                ..afterSelection = caret,
            );
            tester.testTextInput.hide();
        }
        tester.testTextInput.log.clear();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          tester.testTextInput.log.where(
            (call) => call.method == 'TextInput.show',
          ),
          isEmpty,
        );
        expect(tester.testTextInput.isVisible, isFalse);
      },
      variant: TargetPlatformVariant({TargetPlatform.android}),
    );
  }
}

/// 在 [tester] 挂载仅含 [text] 的独占会话，测试结束先卸载再关闭资源。
/// 返回借用控制器供测试驱动正文；输入法高度事件固定为隐藏状态。
Future<DocumentEditorController> _mount(
  WidgetTester tester,
  String text,
) async {
  tester.binding.defaultBinaryMessenger.setMockStreamHandler(
    const EventChannel('keyboardHeightEventChannel'),
    MockStreamHandler.inline(onListen: (_, events) => events.success(0.0)),
  );
  final controller = DocumentEditorController(
    document: Document(
      root: pageNode(children: [paragraphNode(text: text)]),
    ),
    commandContext: const EditorCommandContext(localOnly: true),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(controller.close);
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('keyboardHeightEventChannel'),
      null,
    );
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: DocumentEditorView(editorState: controller.editorState),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

/// 在 [tester] 中发布 [state] 的移动点击选区 [selection] 并等待键盘补偿窗口。
/// 与移动选择服务一样使用 uiEvent；不直接请求平台键盘，也不替换真实输入客户端。
Future<void> _select(
  WidgetTester tester,
  EditorState state,
  Selection selection,
) async {
  final update = state.updateSelectionWithReason(
    selection,
    reason: SelectionUpdateReason.uiEvent,
  );
  await tester.pump();
  await update;
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump();
}
