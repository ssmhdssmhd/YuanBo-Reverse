import 'package:yuanbo/utils/constants.dart';

/// 视频信息（MacCMS V10 vod 字段子集）
class VodInfo {
  final int vodId;
  final int typeId;
  final String typeName;
  final String vodName;
  final String vodPic;
  final String vodRemarks;
  final String vodYear;
  final String vodArea;
  final String vodLang;
  final String vodActor;
  final String vodDirector;
  final String vodScore;
  final String vodContent;
  final String vodTime;
  final String vodPlayFrom;
  final String vodPlayUrl;
  final String vodDownFrom;
  final String vodDownUrl;

  VodInfo({
    this.vodId = 0,
    this.typeId = 0,
    this.typeName = '',
    this.vodName = '',
    this.vodPic = '',
    this.vodRemarks = '',
    this.vodYear = '',
    this.vodArea = '',
    this.vodLang = '',
    this.vodActor = '',
    this.vodDirector = '',
    this.vodScore = '',
    this.vodContent = '',
    this.vodTime = '',
    this.vodPlayFrom = '',
    this.vodPlayUrl = '',
    this.vodDownFrom = '',
    this.vodDownUrl = '',
  });

  factory VodInfo.fromJson(Map<String, dynamic> json) => VodInfo(
        vodId: _toInt(json['vod_id']),
        typeId: _toInt(json['type_id']),
        typeName: json['type_name']?.toString() ?? '',
        vodName: json['vod_name']?.toString() ?? '',
        vodPic: json['vod_pic']?.toString() ?? '',
        vodRemarks: json['vod_remarks']?.toString() ?? '',
        vodYear: json['vod_year']?.toString() ?? '',
        vodArea: json['vod_area']?.toString() ?? '',
        vodLang: json['vod_lang']?.toString() ?? '',
        vodActor: json['vod_actor']?.toString() ?? '',
        vodDirector: json['vod_director']?.toString() ?? '',
        vodScore: json['vod_score']?.toString() ?? '',
        vodContent: json['vod_content']?.toString() ?? '',
        vodTime: json['vod_time']?.toString() ?? '',
        vodPlayFrom: json['vod_play_from']?.toString() ?? '',
        vodPlayUrl: json['vod_play_url']?.toString() ?? '',
        vodDownFrom: json['vod_down_from']?.toString() ?? '',
        vodDownUrl: json['vod_down_url']?.toString() ?? '',
      );

  static int _toInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    return int.tryParse(v.toString()) ?? 0;
  }

  static final RegExp _lineSeparator = RegExp(r'\${2,}');

  /// 解析播放线路（多线路用 $$ / $$$ 分隔）
  List<PlayLine> get playLines {
    if (vodPlayFrom.isEmpty || vodPlayUrl.isEmpty) return [];
    final froms = vodPlayFrom.split(_lineSeparator);
    final urls = vodPlayUrl.split(_lineSeparator);
    final raw = <PlayLine>[];
    for (var i = 0; i < froms.length && i < urls.length; i++) {
      final name = froms[i].replaceAll(RegExp(r'^\$+'), '').trim();
      final episodes = _normalizeEpisodes(_parseEpisodes(urls[i]));
      if (episodes.isEmpty) continue;
      raw.add(PlayLine(
        name: name.isEmpty ? '线路${i + 1}' : name,
        episodes: episodes,
      ));
    }
    // 过滤掉网页播放页等无法直接播放的线路；平台视频页（QQ / 爱奇艺等）保留，交给解析接口
    final playable = raw
        .where((l) => l.episodes.any((e) =>
            AppConstants.mediaUrlPattern.hasMatch(e.url) ||
            AppConstants.isPlatformPage(e.url)))
        .toList();
    // 优先 m3u8 流媒体线路：起播快、支持边下边播，加载时间明显更短
    final ordered = [...playable];
    final origin = <PlayLine, int>{
      for (var i = 0; i < ordered.length; i++) ordered[i]: i
    };
    ordered.sort((a, b) {
      final am = a.episodes.any((e) => e.url.contains('.m3u8')) ? 1 : 0;
      final bm = b.episodes.any((e) => e.url.contains('.m3u8')) ? 1 : 0;
      if (am != bm) return bm.compareTo(am);
      return (origin[a] ?? 0).compareTo(origin[b] ?? 0);
    });
    return ordered.isNotEmpty ? ordered : raw;
  }

  /// 解析单线路剧集（# 分隔，每集 名称$url）
  static List<PlayEpisode> _parseEpisodes(String raw) {
    final list = <PlayEpisode>[];
    var index = 0;
    for (final chunk in raw.split('#')) {
      final e = chunk.trim();
      if (e.isEmpty) continue;
      final idx = e.indexOf(r'$');
      var name = idx < 0 ? e : e.substring(0, idx).trim();
      final link = idx < 0 ? '' : e.substring(idx + 1).trim();
      index++;
      if (name.isEmpty) name = '第$index集';
      if (!link.startsWith('http')) continue;
      list.add(PlayEpisode(name: name, url: link));
    }
    return list;
  }

  /// 集名匹配：第61集 / 61 / 第08话 / 第108集完结 等
  static final RegExp _episodeNumberPattern =
      RegExp(r'^第?\s*0*(\d{1,4})\s*[集话期]?\s*(完结|全)?$');

  /// 修正跨季连续编号：如某线路 48 集却从「第61集」开始，
  /// 统一显示为本季「第1集…第48集」，原始集名保留在播放参数中。
  /// 只有在集名全为数字且连续时才处理，避免误改预告 / 花絮 / 缺集线路。
  static List<PlayEpisode> _normalizeEpisodes(List<PlayEpisode> episodes) {
    if (episodes.length < 2) return episodes;
    final numbers = <int>[];
    final suffixes = <String?>[];
    for (final episode in episodes) {
      final match = _episodeNumberPattern.firstMatch(episode.name.trim());
      if (match == null) return episodes;
      numbers.add(int.parse(match.group(1)!));
      suffixes.add(match.group(2));
    }
    for (var i = 1; i < numbers.length; i++) {
      if (numbers[i] != numbers[i - 1] + 1) return episodes;
    }
    if (numbers.first <= 1) return episodes;
    return [
      for (var i = 0; i < episodes.length; i++)
        PlayEpisode(
          name: '第${i + 1}集${suffixes[i] ?? ''}',
          url: episodes[i].url,
          originalName: episodes[i].name,
        ),
    ];
  }
}

/// 单条播放线路
class PlayLine {
  final String name;
  final List<PlayEpisode> episodes;

  const PlayLine({required this.name, required this.episodes});
}

/// 单集
class PlayEpisode {
  final String name;
  final String url;

  /// 源站原始集名（仅在编号被修正时保留，便于排查）
  final String? originalName;

  const PlayEpisode({required this.name, required this.url, this.originalName});

  factory PlayEpisode.fromJson(Map<String, dynamic> json) => PlayEpisode(
        name: (json['name'] ?? '').toString(),
        url: (json['url'] ?? '').toString(),
        originalName: json['original_name']?.toString(),
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'url': url,
        if (originalName != null) 'original_name': originalName,
      };
}

/// 分类
class VdClass {
  final int typeId;
  final String typeName;

  const VdClass({this.typeId = 0, this.typeName = ''});

  factory VdClass.fromJson(Map<String, dynamic> json) => VdClass(
        typeId: json['type_id'] is int
            ? json['type_id']
            : int.tryParse(json['type_id']?.toString() ?? '0') ?? 0,
        typeName: json['type_name']?.toString() ?? '',
      );
}

/// 接口通用响应
class ApiResponse<T> {
  final int code;
  final String msg;
  final int? page;
  final int? pageCount;
  final int? total;
  final int? limit;
  final T? data;

  ApiResponse({
    this.code = 0,
    this.msg = '',
    this.page,
    this.pageCount,
    this.total,
    this.limit,
    this.data,
  });

  bool get success => code == 1;
}
