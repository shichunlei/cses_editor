import 'dart:math' as math;

import 'package:cses_editor/src/model/document_cover_catalog.dart';

/// 从公共封面图库 [groups] 及可选追加项 [extraImages] 随机选取一张封面物料；纯函数，不持有进程级状态或网络资源。
///
/// [excludeUrl] 为可选的原图 URL；非空且排除后仍有候选时将其排除，用于避免连续打开重复。
/// [random] 为可选随机数生成器，缺省创建临时 [math.Random]；测试可注入固定种子复现结果。
/// [groups] 为候选分组清单，缺省使用内置 [documentCoverGroups] 全部 3 组共 24 张图。
/// [extraImages] 为可选额外候选物料，默认空列表；按原图 `url` 去重后追加到候选尾部，不修改公共图库清单。
/// 返回选中的 [DocumentCoverImage]（调用方应使用其 `url` 作为原图地址，不写入 `previewUrl`）。
/// 若 [groups] 与 [extraImages] 合并后无任何候选物料则抛出 [StateError]。
///
/// ```dart
/// import 'package:cses_editor/cses_editor.dart';
///
/// final first = pickRandomDocumentCover();
/// final second = pickRandomDocumentCover(excludeUrl: first.url);
/// assert(second.url != first.url);
/// ```
DocumentCoverImage pickRandomDocumentCover({
  String? excludeUrl,
  math.Random? random,
  List<DocumentCoverGroup> groups = documentCoverGroups,
  List<DocumentCoverImage> extraImages = const [],
}) {
  final candidates = <DocumentCoverImage>[];
  final seenUrls = <String>{};
  for (final group in groups) {
    for (final item in group.items) {
      if (seenUrls.add(item.url)) {
        candidates.add(item);
      }
    }
  }
  for (final item in extraImages) {
    if (seenUrls.add(item.url)) {
      candidates.add(item);
    }
  }
  if (candidates.isEmpty) {
    throw StateError('默认封面图库为空');
  }
  final pool = excludeUrl != null && excludeUrl.isNotEmpty
      ? <DocumentCoverImage>[
          for (final item in candidates)
            if (item.url != excludeUrl) item,
        ]
      : candidates;
  final effectivePool = pool.isNotEmpty ? pool : candidates;
  final generator = random ?? math.Random();
  return effectivePool[generator.nextInt(effectivePool.length)];
}
