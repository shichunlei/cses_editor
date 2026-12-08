// Generated from tool/document_cover_catalog.json. Do not edit by hand.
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
const documentCoverGroups = <DocumentCoverGroup>[
  DocumentCoverGroup("nature", "自然风光", [
    DocumentCoverImage(
      "nature-pink-mountain",
      "粉霞叠嶂",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176d4ffca3d67a313142f4.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176cf1fca3d67a313142c2.jpg",
    ),
    DocumentCoverImage(
      "nature-forest-light",
      "林间晨光",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176da9fca3d67a31314343.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176d97266cbd61e0929516.jpg",
    ),
    DocumentCoverImage(
      "nature-pink-mist",
      "秋林薄雾",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176de2fca3d67a31314365.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176dd1d522868b9c7f8b80.jpg",
    ),
    DocumentCoverImage(
      "nature-alpine-lake",
      "日照金山",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176e03266cbd61e092954d.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176df9fca3d67a3131436e.jpg",
    ),
    DocumentCoverImage(
      "nature-bariloche-lake",
      "雪山湖湾",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176e19fca3d67a3131439b.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176e0dfca3d67a31314393.jpg",
    ),
    DocumentCoverImage(
      "nature-golden-peaks",
      "金光群峰",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176e46fca3d67a313143e1.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176e2b266cbd61e092959e.jpg",
    ),
    DocumentCoverImage(
      "nature-tide-sunset",
      "潮汐日落",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176e62266cbd61e09295f2.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176e51fca3d67a313143fc.jpg",
    ),
    DocumentCoverImage(
      "nature-mirror-sea",
      "云海镜湖",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176e79fca3d67a31314436.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176e6d266cbd61e092961a.jpg",
    ),
  ]),
  DocumentCoverGroup("art", "艺术名画", [
    DocumentCoverImage(
      "art-monet-waterlilies",
      "莫奈 · 睡莲",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176e9bfca3d67a31314455.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176e8ffca3d67a3131444e.jpg",
    ),
    DocumentCoverImage(
      "art-monet-pourville",
      "莫奈 · 海岸潮汐",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176eb6d522868b9c7f8c83.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176ea9fca3d67a31314460.jpg",
    ),
    DocumentCoverImage(
      "art-vangogh-cypresses",
      "梵高 · 麦田柏树",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176ede266cbd61e0929670.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176ec2d522868b9c7f8c87.jpg",
    ),
    DocumentCoverImage(
      "art-turner-lucerne",
      "透纳 · 卢塞恩湖",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176eff266cbd61e0929684.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176eecd522868b9c7f8ca0.jpg",
    ),
    DocumentCoverImage(
      "art-hokusai-redfuji",
      "北斋 · 凯风快晴",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176f16d522868b9c7f8cb0.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176f0ad522868b9c7f8ca8.jpg",
    ),
    DocumentCoverImage(
      "art-church-twilight",
      "丘奇 · 荒野暮色",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176f3fd522868b9c7f8cc6.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176f2e266cbd61e09296a2.jpg",
    ),
    DocumentCoverImage(
      "art-bierstadt-yosemite",
      "毕尔施塔特 · 幽谷天光",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176f56d522868b9c7f8cee.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176f4bd522868b9c7f8cdb.jpg",
    ),
    DocumentCoverImage(
      "art-pissarro-pontoise",
      "毕沙罗 · 河畔风光",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176f78d522868b9c7f8d19.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176f62d522868b9c7f8cf8.jpg",
    ),
  ]),
  DocumentCoverGroup("space", "太空探索", [
    DocumentCoverImage(
      "space-saturn-eclipse",
      "土星日食",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176f91266cbd61e0929705.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176f86266cbd61e09296fe.jpg",
    ),
    DocumentCoverImage(
      "space-saturn-rings",
      "土星光环",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176faa266cbd61e0929727.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176f9dd522868b9c7f8d33.jpg",
    ),
    DocumentCoverImage(
      "space-iss-aurora",
      "轨道极光",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176fe7266cbd61e0929762.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b176fcf266cbd61e0929751.jpg",
    ),
    DocumentCoverImage(
      "space-earth-limb",
      "大气晨昏",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b17702b266cbd61e092981a.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b177014fca3d67a31314694.jpg",
    ),
    DocumentCoverImage(
      "space-crescent-moon",
      "蓝空残月",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b177075266cbd61e0929883.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b177039266cbd61e0929841.jpg",
    ),
    DocumentCoverImage(
      "space-cloud-horizon",
      "云海地平线",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b177094d522868b9c7f8e8d.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b177084266cbd61e0929895.jpg",
    ),
    DocumentCoverImage(
      "space-apollo-earthrise",
      "月面地出",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b1770b3d522868b9c7f8e9d.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b1770a1fca3d67a3131474c.jpg",
    ),
    DocumentCoverImage(
      "space-carina-nebula",
      "船底座星云",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b177103d522868b9c7f8ec9.jpg",
      "https://picture.jinqidongli.com/6552dcfe82f0120e04563fc6/6b1770e2266cbd61e09298fd.jpg",
    ),
  ]),
];
