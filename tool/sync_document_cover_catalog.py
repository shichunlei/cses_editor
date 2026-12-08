#!/usr/bin/env python3
"""从仓库内的公共图库 JSON 映射重新生成 Dart 清单。

在仓库根目录运行 python3 tool/sync_document_cover_catalog.py。
映射来源为用户提供的 doc-cover-gallery-mapping.md，保持其分组及图片顺序。
"""

import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "tool/document_cover_catalog.json"
TARGET = ROOT / "lib/src/model/document_cover_catalog.dart"

TEMPLATE = """// Generated from tool/document_cover_catalog.json. Do not edit by hand.
// Regenerate with: python3 tool/sync_document_cover_catalog.py

/// 默认公共图库物料，不拥有网络资源；previewUrl用于缩略图，url用于业务保存。
///
/// ```dart
/// import 'package:cses_editor/src/model/document_cover_catalog.dart';
/// final image = documentCoverGroups.first.items.first;
/// final selectedUrl = image.url;
/// ```
class DocumentCoverImage {
  /// [id] 是稳定清单ID，[label] 是展示名称，[previewUrl] 为缩略图，[url] 为CSES原图。
  /// 参数来自本地静态清单，本记录不校验网络可达性。
  const DocumentCoverImage(this.id, this.label, this.previewUrl, this.url);

  /// 稳定物料ID，用于点击键与清单核对。
  final String id;

  /// 展示名称，在缩略图加载失败时仍显示。
  final String label;

  /// 图库缩略图URL，仅用于预览，不写入banner。
  final String previewUrl;

  /// CSES原图URL，选择后交给业务保存。
  final String url;
}

/// 静态物料组，保留映射清单顺序与名称；不拥有滚动或选择状态。
///
/// ```dart
/// import 'package:cses_editor/src/model/document_cover_catalog.dart';
/// final groups = documentCoverGroups;
/// final images = groups.first.items;
/// ```
class DocumentCoverGroup {
  /// [id] 是分组ID，[title] 为分组名称，[items] 为按清单顺序排列的常量物料。
  const DocumentCoverGroup(this.id, this.title, this.items);

  /// 稳定分组ID。
  final String id;

  /// 展示用分组名称。
  final String title;

  /// 分组内静态物料；生成清单为常量列表。
  final List<DocumentCoverImage> items;
}

/// 从 tool/document_cover_catalog.json 生成的公共图库；运行时不查询图库接口。
"""


def dart_string(value):
    """将 JSON 文本转成 Dart 字符串字面量，同时禁用字符串插值。"""
    return json.dumps(value, ensure_ascii=False).replace("$", r"\$")


def main():
    """读取本地映射，生成并格式化 Dart 文件；命令失败直接报错。"""
    groups = json.loads(SOURCE.read_text(encoding="utf-8"))
    lines = [TEMPLATE.rstrip(), "const documentCoverGroups = <DocumentCoverGroup>["]
    for group in groups:
        lines.append(
            f"  DocumentCoverGroup({dart_string(group['id'])}, "
            f"{dart_string(group['title'])}, ["
        )
        for item in group["items"]:
            lines.append("    DocumentCoverImage(")
            for key in ("id", "label", "previewUrl", "url"):
                lines.append(f"      {dart_string(item[key])},")
            lines.append("    ),")
        lines.append("  ]),")
    lines.append("];\n")
    TARGET.write_text("\n".join(lines), encoding="utf-8")
    subprocess.run(["dart", "format", str(TARGET)], check=True)


if __name__ == "__main__":
    main()
