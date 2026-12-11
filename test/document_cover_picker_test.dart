import 'dart:math' as math;

import 'package:cses_editor/cses_editor.dart';
import 'package:flutter_test/flutter_test.dart';

/// 固定输出指定下标序列的随机数替身，用于验证边界与防连抽行为。
final class _StubRandom implements math.Random {
  /// [values] 为按顺序返回的整数下标。
  _StubRandom(this.values);

  /// 预设下标序列。
  final List<int> values;

  int _index = 0;

  @override
  int nextInt(int max) {
    final value = values[_index % values.length];
    _index++;
    return value % max;
  }

  @override
  double nextDouble() => 0;

  @override
  bool nextBool() => false;
}

/// 验证公共封面图库公开导出与随机选图纯函数的防重、边界及异常处理。
void main() {
  test('公开入口导出全部 3 组共 24 张原图并可随机抽取', () {
    final all = <DocumentCoverImage>[
      for (final group in documentCoverGroups) ...group.items,
    ];
    expect(documentCoverGroups, hasLength(3));
    expect(all, hasLength(24));
    final allUrls = {for (final item in all) item.url};
    expect(allUrls, hasLength(24));

    final picked = pickRandomDocumentCover(random: math.Random(42));
    expect(allUrls, contains(picked.url));
    expect(picked.url, isNot(picked.previewUrl));
  });

  test('传入 excludeUrl 时排除指定原图，单元素图库安全回退，空图库抛错', () {
    final first = documentCoverGroups.first.items.first;
    final second = documentCoverGroups.first.items[1];

    // 下标 0 在排除首图后应命中原清单第二张，避免连抽同一张。
    final next = pickRandomDocumentCover(
      excludeUrl: first.url,
      random: _StubRandom([0]),
    );
    expect(next.url, second.url);
    expect(next.url, isNot(first.url));

    // 候选仅剩一张且等于 excludeUrl 时安全回退自身，不抛越界异常。
    final singleGroup = [
      DocumentCoverGroup('single', '单图', [first]),
    ];
    expect(
      pickRandomDocumentCover(
        excludeUrl: first.url,
        groups: singleGroup,
        random: _StubRandom([0]),
      ).url,
      first.url,
    );

    // 图库为空时明确抛 StateError。
    expect(() => pickRandomDocumentCover(groups: const []), throwsStateError);
  });
}
