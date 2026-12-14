import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

/// 直播频道（同名频道会合并多个线路地址）
class LiveChannel {
  final String name;
  final String logo;
  final String group;
  final List<String> urls;

  const LiveChannel({
    required this.name,
    this.logo = '',
    this.group = '',
    this.urls = const [],
  });

  String get url => urls.isEmpty ? '' : urls.first;

  factory LiveChannel.fromJson(Map<String, dynamic> json) {
    final rawUrls = json['urls'];
    final urls = rawUrls is List
        ? rawUrls.map((e) => e.toString()).where((e) => e.startsWith('http'))
        : <String>[
            if ((json['url']?.toString() ?? '').startsWith('http'))
              json['url'].toString(),
          ];
    return LiveChannel(
      name: json['name']?.toString() ?? '',
      logo: json['logo']?.toString() ?? '',
      group: json['group']?.toString() ?? '',
      urls: urls.toList(),
    );
  }

  Map<String, dynamic> toJson() =>
      {'name': name, 'logo': logo, 'group': group, 'urls': urls};

  /// 合并另一个来源的同名频道，追加可用线路
  LiveChannel merge(LiveChannel other) {
    final merged = <String>[...urls];
    for (final u in other.urls) {
      if (!merged.contains(u)) merged.add(u);
    }
    return LiveChannel(
      name: name.isNotEmpty ? name : other.name,
      logo: logo.isNotEmpty ? logo : other.logo,
      group: group.isNotEmpty ? group : other.group,
      urls: merged.take(8).toList(),
    );
  }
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

/// 电视直播：合并多个 GitHub 开源直播源，自动挑选当前网络可用的线路
class LiveService {
  /// 按优先级合并：国内源优先，国际源仅作为备用线路
  static const List<LiveSource> sources = [
    LiveSource(
      key: 'cn',
      name: '国内线路',
      description: '央视 / 卫视 / 地方台，国内运营商与地方台 CDN',
      rawUrl:
          'https://raw.githubusercontent.com/hujingguang/ChinaIPTV/main/cnTV2_GuoNei.m3u8',
    ),
    LiveSource(
      key: 'fmm',
      name: '备用线路',
      description: 'fanmingming 综合直播源，补充央视与卫视',
      rawUrl:
          'https://raw.githubusercontent.com/fanmingming/live/main/tv/m3u/index.m3u',
    ),
    LiveSource(
      key: 'org',
      name: '国际备用',
      description: 'iptv-org 中国频道，仅保留可访问线路',
      rawUrl:
          'https://raw.githubusercontent.com/iptv-org/iptv/master/streams/cn.m3u',
    ),
    LiveSource(
      key: 'fmm6',
      name: 'IPv6 线路',
      description: 'fanmingming IPv6 源，支持 IPv6 的网络更稳定',
      rawUrl:
          'https://raw.githubusercontent.com/fanmingming/live/main/tv/m3u/ipv6.m3u',
    ),
  ];

  static const Duration _timeout = Duration(seconds: 8);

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
              'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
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
        if (text != null && text.contains('#EXT') && !completer.isCompleted) {
          completer.complete(text);
        }
      }).catchError((Object _) => null).whenComplete(() {
        remaining--;
        if (remaining == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      });
    }
    return completer.future.timeout(_timeout, onTimeout: () => null);
  }

  static Future<List<LiveChannel>> _fetchSource(LiveSource source) async {
    final raw = await _fetchRaw(source);
    if (raw == null) return [];
    return parse(raw);
  }

  /// 合并全部来源，同名频道叠加线路；央视、卫视优先展示
  static Future<List<LiveChannel>> loadAll() async {
    final results = await Future.wait(sources.map(_fetchSource));
    final merged = <String, LiveChannel>{};
    for (var i = 0; i < results.length; i++) {
      final isOrg = sources[i].key == 'org';
      for (final channel in results[i]) {
        // 国际源只取 CCTV / 卫视 / 中文频道，避免混入无关外语台
        if (isOrg && !_keepOrgChannel(channel.name)) continue;
        final key = _mergeKey(channel.name);
        if (key.isEmpty) continue;
        final existing = merged[key];
        merged[key] = existing == null ? channel : existing.merge(channel);
      }
    }
    final list = merged.values.toList();
    final order = {for (var i = 0; i < list.length; i++) list[i]: i};
    list.sort((a, b) {
      final rank = _rank(a.group).compareTo(_rank(b.group));
      if (rank != 0) return rank;
      return (order[a] ?? 0).compareTo(order[b] ?? 0);
    });
    if (list.isNotEmpty) await _saveCache(list);
    return list;
  }

  static int _rank(String group) {
    if (group.contains('央视')) return 0;
    if (group.contains('卫视')) return 1;
    return 2;
  }

  static bool _keepOrgChannel(String name) =>
      RegExp(r'CCTV|卫视|[\u4e00-\u9fa5]', caseSensitive: false)
          .hasMatch(name);

  /// 统一 CCTV 名称，便于跨来源合并线路
  static String _mergeKey(String name) {
    final text = name.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    final cctv = RegExp(r'CCTV[-\s]?(\d+\+?)').firstMatch(text);
    if (cctv != null) return 'CCTV${cctv.group(1)}';
    return text.replaceAll(RegExp(r'[-_（）()]'), '');
  }

  /// 并发探测一个频道的所有线路，返回最先响应的可播放地址
  static Future<String?> pickPlayable(LiveChannel channel) async {
    final urls = channel.urls.take(8).toList();
    if (urls.isEmpty) return null;
    final completer = Completer<String?>();
    var remaining = urls.length;
    for (final url in urls) {
      _probe(url).then((ok) {
        if (ok && !completer.isCompleted) completer.complete(url);
      }).whenComplete(() {
        remaining--;
        if (remaining == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      });
    }
    return completer.future.timeout(
      const Duration(seconds: 7),
      onTimeout: () => null,
    );
  }

  static Future<bool> _probe(String url) async {
    try {
      final res = await _dio().get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: true,
          validateStatus: (s) => s != null && s >= 200 && s < 400,
          headers: const {
            HttpHeaders.rangeHeader: 'bytes=0-1024',
          },
        ),
      );
      final bytes = res.data ?? const <int>[];
      final head = String.fromCharCodes(bytes.take(512));
      if (head.contains('#EXTM3U') || head.contains('#EXT-X')) return true;
      final type = (res.headers.value(Headers.contentTypeHeader) ?? '')
          .toLowerCase();
      return type.contains('video') ||
          type.contains('mpegurl') ||
          type.contains('octet-stream');
    } catch (_) {
      return false;
    }
  }

  /// 读取合并后的本地缓存（先展示再后台刷新）
  static Future<List<LiveChannel>> cachedAll() async {
    try {
      final file = await _cacheFile();
      if (!await file.exists()) return [];
      final data = jsonDecode(await file.readAsString());
      final list = data is Map ? data['channels'] : null;
      if (list is! List) return [];
      return list
          .whereType<Map>()
          .map((e) => LiveChannel.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.name.isNotEmpty && e.urls.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveCache(List<LiveChannel> channels) async {
    try {
      final file = await _cacheFile();
      await file.writeAsString(jsonEncode({
        'time': DateTime.now().millisecondsSinceEpoch,
        'channels': channels.map((e) => e.toJson()).toList(),
      }));
    } catch (_) {}
  }

  static Future<File> _cacheFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/live_channels.json');
  }

  /// 解析 m3u / m3u8 文本
  static List<LiveChannel> parse(String raw) {
    var text = raw;
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    final lines = text.replaceAll('\r', '').split('\n');
    final list = <LiveChannel>[];
    final seen = <String>{};
    String? name;
    var logo = '';
    var group = '';
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF')) {
        String attr(String key) {
          final m =
              RegExp('$key="([^"]*)"', caseSensitive: false).firstMatch(line);
          return m?.group(1)?.trim() ?? '';
        }

        logo = _fixLogo(attr('tvg-logo'));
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
        logo: logo,
        group: group,
        urls: [line],
      ));
    }
    return list;
  }

  /// 台标托管在 fanmingming 域名，国内部分网络不可达；
  /// 改走 jsDelivr 上的同仓库图片，保证卡片有预览。
  static String _fixLogo(String logo) {
    final uri = Uri.tryParse(logo.trim());
    if (uri == null) return logo;
    if (uri.host != 'live.fanmingming.com' &&
        uri.host != 'live.fanmingming.cn') {
      return logo;
    }
    final segs = uri.pathSegments;
    if (segs.length < 2 || segs[0] != 'tv') return logo;
    final file = segs[1];
    return 'https://fastly.jsdelivr.net/gh/fanmingming/live@main/tv/'
        '${Uri.encodeComponent(file)}';
  }
}
