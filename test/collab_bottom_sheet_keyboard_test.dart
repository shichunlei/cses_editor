import 'dart:async';

import 'package:cses_editor/cses_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 验证真实路由上的旧键盘退场、输入避让和嵌套面板，不以动画结束截图代替过渡断言。
void main() {
  for (final initialInset in [0.0, 300.0]) {
    testWidgets('自动聚焦只在入场和旧键盘退场完成后执行 inset=$initialInset', (tester) async {
      final navigator = await _mountHost(tester, inset: initialInset);
      final focus = FocusNode();
      unawaited(
        showCollabBottomSheet<void>(
          context: navigator.currentContext!,
          autofocusNode: focus,
          requestFocus: false,
          builder: (_) => CollabBottomSheet(
            title: const Text('输入'),
            icon: Icons.edit,
            child: TextField(focusNode: focus),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(focus.hasFocus, isFalse);
      await tester.pumpAndSettle();
      expect(focus.hasFocus, initialInset == 0);
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      focus.dispose();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('入场中关闭不会迟到聚焦，重新打开有独立过渡状态', (tester) async {
    final navigator = await _mountHost(tester, inset: 300);
    final focus = FocusNode();
    unawaited(
      showCollabBottomSheet<void>(
        context: navigator.currentContext!,
        autofocusNode: focus,
        builder: (_) => CollabBottomSheet(
          title: const Text('输入'),
          icon: Icons.edit,
          child: TextField(focusNode: focus),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    navigator.currentState!.pop();
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
    focus.dispose();
    unawaited(
      showCollabBottomSheet<void>(
        context: navigator.currentContext!,
        builder: (_) => const CollabBottomSheet(
          title: Text('重开'),
          icon: Icons.menu,
          child: Text('菜单'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(_surface()).bottom, closeTo(844, .01));
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧键盘退场期间面板尺寸稳定且单向入场', (tester) async {
    final navigator = await _mountHost(tester, inset: 300);
    var childInset = -1.0;
    unawaited(
      showCollabBottomSheet<void>(
        context: navigator.currentContext!,
        builder: (context) {
          childInset = MediaQuery.viewInsetsOf(context).bottom;
          return const CollabBottomSheet(
            title: Text('添加'),
            icon: Icons.add,
            expand: true,
            child: Text('目录'),
          );
        },
      ),
    );
    await tester.pump();
    var previousTop = double.infinity;
    for (final inset in [300.0, 240.0, 160.0, 80.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump(const Duration(milliseconds: 50));
      final rect = tester.getRect(_surface());
      expect(rect.height, closeTo(637, .01));
      expect(rect.top, lessThanOrEqualTo(previousTop + .01));
      expect(childInset, 0, reason: '预览和正文不能再次读取上一层键盘高度');
      previousTop = rect.top;
    }
    await tester.pumpAndSettle();
    expect(tester.getRect(_surface()).bottom, closeTo(844, .01));
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('入场完成但旧键盘尚未隐藏时不回落，之后的新键盘当帧避让', (tester) async {
    final navigator = await _mountHost(tester, inset: 300);
    unawaited(
      showCollabBottomSheet<void>(
        context: navigator.currentContext!,
        builder: (_) => const CollabBottomSheet(
          title: Text('链接'),
          icon: Icons.link,
          expand: true,
          child: TextField(key: ValueKey('input')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(_surface()).bottom, closeTo(844, .01));
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('input')));
    for (final inset in [100.0, 200.0, 300.0, 150.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump();
      expect(
        tester.getRect(_surface()).bottom,
        closeTo(844 - inset, .01),
        reason: '不能再叠加120ms padding动画',
      );
    }
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('带输入的父弹窗打开子菜单时重新隔离键盘，关闭子菜单不提前完成Future', (tester) async {
    final navigator = await _mountHost(tester);
    unawaited(
      showCollabBottomSheet<void>(
        context: navigator.currentContext!,
        builder: (_) => const CollabBottomSheet(
          title: Text('父弹窗'),
          icon: Icons.link,
          child: TextField(key: ValueKey('parent-input')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('parent-input')));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    var completed = false;
    unawaited(
      showCollabBottomSheet<void>(
        context: tester.element(find.byKey(const ValueKey('parent-input'))),
        builder: (_) => const CollabBottomSheet(
          title: Text('子菜单'),
          icon: Icons.menu,
          child: Text('操作'),
        ),
      ).then((_) {
        completed = true;
      }),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(_surface().last).bottom, closeTo(844, .01));
    navigator.currentState!.pop();
    await tester.pump();
    expect(completed, isFalse);
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

/// 挂载测试自有 Navigator；[tester] 提供实际 View，[inset] 为初始键盘逻辑高度。
/// 返回导航 Key，测试负责关闭路由；View 配置和 Widget 在 tearDown 中恢复。
Future<GlobalKey<NavigatorState>> _mountHost(
  WidgetTester tester, {
  double inset = 0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  tester.view.viewInsets = FakeViewPadding(bottom: inset);
  tester.view.viewPadding = const FakeViewPadding(bottom: 34);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    tester.view.reset();
  });
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      home: const Scaffold(body: Text('正文')),
    ),
  );
  return navigator;
}

/// 定位弹窗实际表面，不将用于避让键盘的外部留白计入面板尺寸。
Finder _surface() => find.descendant(
  of: find.byType(CollabBottomSheet),
  matching: find.byWidgetPredicate(
    (widget) => widget is Material && widget.borderRadius != null,
  ),
);
