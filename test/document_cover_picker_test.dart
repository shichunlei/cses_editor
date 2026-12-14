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
  test('公开入口按顺序导出全部封面分组，原图不重复且可随机抽取', () {
    final all = <DocumentCoverImage>[
      for (final group in documentCoverGroups) ...group.items,
    ];
    expect(documentCoverGroups.map((group) => group.id), [
      'guidance',
      'dao',
      'nature',
      'art',
      'space',
    ]);
    expect(all, hasLength(40));
    final allUrls = {for (final item in all) item.url};
    expect(allUrls, hasLength(all.length));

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

  test('extraImages 按 url 去重后追加到随机池尾部，并参与 excludeUrl 防重', () {
    const mountain = DocumentCoverImage(
      'daily-guidance-mountain',
      '默认雪山',
      'https://jqdl-image.oss-cn-zhangjiakou.aliyuncs.com/daily_guidance_mountain.png',
      'https://jqdl-image.oss-cn-zhangjiakou.aliyuncs.com/daily_guidance_mountain.png',
    );
    final duplicateFromCatalog = documentCoverGroups.first.items.first;

    // 重复的图库项被去重，公共图库之后的第一项应命中雪山。
    final mountainIndex = documentCoverGroups
        .expand((group) => group.items)
        .length;
    final pickedMountain = pickRandomDocumentCover(
      extraImages: [duplicateFromCatalog, mountain, mountain],
      random: _StubRandom([mountainIndex]),
    );
    expect(pickedMountain.url, mountain.url);

    // 排除雪山后，同一下标取模回到首图。
    final next = pickRandomDocumentCover(
      excludeUrl: mountain.url,
      extraImages: const [mountain],
      random: _StubRandom([mountainIndex]),
    );
    expect(next.url, isNot(mountain.url));
    expect(next.url, duplicateFromCatalog.url);
  });
}
