import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

/// 直播频道
class LiveChannel {
  final String name;
  final String url;
  final String logo;
  final String group;

  const LiveChannel({
    required this.name,
    required this.url,
    this.logo = '',
    this.group = '',
  });

  factory LiveChannel.fromJson(Map<String, dynamic> json) => LiveChannel(
        name: json['name']?.toString() ?? '',
        url: json['url']?.toString() ?? '',
        logo: json['logo']?.toString() ?? '',
        group: json['group']?.toString() ?? '',
      );

  Map<String, dynamic> toJson() =>
      {'name': name, 'url': url, 'logo': logo, 'group': group};
}

/// 直播源（GitHub 上的 m3u 项目）
class LiveSource {
  final String key;
  final String name;
  final String description;
  final String rawUrl;

  const LiveSource({
    required this.key,
    required this.name,
    required this.description,
    required this.rawUrl,
  });
}

/// 电视直播：从 GitHub 开源项目拉取 m3u 频道列表，优先国内可直连线路
class LiveService {
  /// 国内线路优先：央视 / 卫视使用国内运营商与地方台 CDN
  static const List<LiveSource> sources = [
    LiveSource(
      key: 'cn',
      name: '国内线路',
      description: '央视 / 卫视 / 地方台，国内网络优先，推荐使用',
      rawUrl:
          'https://raw.githubusercontent.com/hujingguang/ChinaIPTV/main/cnTV2_GuoNei.m3u8',
    ),
    LiveSource(
      key: 'fmm',
      name: '备用线路',
      description: 'fanmingming 综合直播源，含央视与卫视，作为备用',
      rawUrl:
          'https://raw.githubusercontent.com/fanmingming/live/main/tv/m3u/index.m3u',
    ),
    LiveSource(
      key: 'fmm6',
      name: 'IPv6 线路',
      description: '需手机网络支持 IPv6，画质更稳定',
      rawUrl:
          'https://raw.githubusercontent.com/fanmingming/live/main/tv/m3u/ipv6.m3u',
    ),
  ];

  static LiveSource currentSource = sources.first;
  static const Duration _timeout = Duration(seconds: 8);

  static void setSource(LiveSource source) {
    currentSource = source;
  }

  /// GitHub 加速镜像：国内优先，最后直连
  static List<String> _mirrors(LiveSource source) {
    final raw = source.rawUrl;
    final list = <String>[
      'https://gh-proxy.com/$raw',
      'https://ghproxy.net/$raw',
      'https://gh.api.99988866.xyz/$raw',
      'https://mirror.ghproxy.com/$raw',
    ];
    final m = RegExp(
      r'https://raw\.githubusercontent\.com/([^/]+)/([^/]+)/([^/]+)/(.+)',
    ).firstMatch(raw);
    if (m != null) {
      list.add(
        'https://fastly.jsdelivr.net/gh/'
        '${m.group(1)}/${m.group(2)}@${m.group(3)}/${m.group(4)}',
      );
    }
    list.add(raw);
    return list;
  }

  static Dio _dio() => Dio(BaseOptions(
        connectTimeout: _timeout,
        receiveTimeout: _timeout,
        responseType: ResponseType.plain,
        headers: const {
          HttpHeaders.userAgentHeader:
              'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 YuanBo/1.0',
          HttpHeaders.acceptHeader: '*/*',
        },
      ));

  /// 并发请求全部镜像，取第一个有效 m3u 内容
  static Future<String?> _fetchRaw(LiveSource source) async {
    final completer = Completer<String?>();
    final urls = _mirrors(source);
    var remaining = urls.length;
    for (final url in urls) {
      _dio().get<String>(url).then((res) {
        final text = res.data;
        if (text != null &&
            text.contains('#EXT') &&
            !completer.isCompleted) {
          completer.complete(text);
        }
      }).catchError((Object _) => null).whenComplete(() {
        remaining--;
        if (remaining == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      });
    }
    return completer.future
        .timeout(_timeout, onTimeout: () => null);
  }

  /// 拉取并解析频道；失败返回空列表
  static Future<List<LiveChannel>> fetch(LiveSource source) async {
    final raw = await _fetchRaw(source);
    if (raw == null) return [];
    final list = parse(raw);
    if (list.isNotEmpty) await _saveCache(source, list);
    return list;
  }

  /// 读取本地缓存（先展示再后台刷新）
  static Future<List<LiveChannel>> cached(LiveSource source) async {
    try {
      final file = await _cacheFile(source);
      if (!await file.exists()) return [];
      final data = jsonDecode(await file.readAsString());
      final list = data is Map ? data['channels'] : null;
      if (list is! List) return [];
      return list
          .whereType<Map>()
          .map((e) => LiveChannel.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.name.isNotEmpty && e.url.startsWith('http'))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveCache(
      LiveSource source, List<LiveChannel> channels) async {
    try {
      final file = await _cacheFile(source);
      await file.writeAsString(jsonEncode({
        'time': DateTime.now().millisecondsSinceEpoch,
        'channels': channels.map((e) => e.toJson()).toList(),
      }));
    } catch (_) {}
  }

  static Future<File> _cacheFile(LiveSource source) async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/live_${source.key}.json');
  }

  /// 解析 m3u / m3u8 文本
  static List<LiveChannel> parse(String raw) {
    var text = raw;
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    final lines = text.replaceAll('\r', '').split('\n');
    final list = <LiveChannel>[];
    final seen = <String>{};
    String? name;
    String logo = '';
    String group = '';
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF')) {
        String attr(String key) {
          final m =
              RegExp('$key="([^"]*)"', caseSensitive: false).firstMatch(line);
          return m?.group(1)?.trim() ?? '';
        }

        logo = attr('tvg-logo');
        group = attr('group-title');
        final comma = line.lastIndexOf(',');
        name = comma >= 0 && comma < line.length - 1
            ? line.substring(comma + 1).trim()
            : attr('tvg-name');
        continue;
      }
      if (line.startsWith('#')) continue;
      if (!line.startsWith('http')) continue;
      final channelName = (name ?? '').trim();
      name = null;
      if (channelName.isEmpty || seen.contains(line)) continue;
      seen.add(line);
      list.add(LiveChannel(
        name: channelName,
        url: line,
        logo: logo,
        group: group,
      ));
    }
    return list;
  }
}
