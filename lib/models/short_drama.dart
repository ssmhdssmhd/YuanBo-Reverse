/// 短剧追剧记录（仅在短剧模式开启时保存）
class ShortDramaFollow {
  final int vodId;
  final String sourceApi;
  final String vodName;
  final String vodPic;
  final String remarks;
  final int episodeIndex;
  final int positionMs;
  final int updatedAt;

  const ShortDramaFollow({
    required this.vodId,
    required this.sourceApi,
    required this.vodName,
    required this.vodPic,
    required this.remarks,
    required this.episodeIndex,
    required this.positionMs,
    required this.updatedAt,
  });

  String get key => '$sourceApi#$vodId';

  ShortDramaFollow copyWith({
    int? episodeIndex,
    int? positionMs,
    int? updatedAt,
    String? remarks,
  }) =>
      ShortDramaFollow(
        vodId: vodId,
        sourceApi: sourceApi,
        vodName: vodName,
        vodPic: vodPic,
        remarks: remarks ?? this.remarks,
        episodeIndex: episodeIndex ?? this.episodeIndex,
        positionMs: positionMs ?? this.positionMs,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  factory ShortDramaFollow.fromJson(Map<String, dynamic> json) =>
      ShortDramaFollow(
        vodId: _toInt(json['vod_id']),
        sourceApi: json['source_api']?.toString() ?? '',
        vodName: json['vod_name']?.toString() ?? '',
        vodPic: json['vod_pic']?.toString() ?? '',
        remarks: json['remarks']?.toString() ?? '',
        episodeIndex: _toInt(json['episode_index']),
        positionMs: _toInt(json['position_ms']),
        updatedAt: _toInt(json['updated_at']),
      );

  Map<String, dynamic> toJson() => {
        'vod_id': vodId,
        'source_api': sourceApi,
        'vod_name': vodName,
        'vod_pic': vodPic,
        'remarks': remarks,
        'episode_index': episodeIndex,
        'position_ms': positionMs,
        'updated_at': updatedAt,
      };

  static int _toInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '') ?? 0;
  }
}
