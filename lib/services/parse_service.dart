import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:yuanbo/models/parse_api.dart';
import 'package:yuanbo/services/parse_key_service.dart';
import 'package:yuanbo/utils/constants.dart';

/// JSON 解析接口：本地配置、仓库同步与平台视频解析
class ParseService {
  static const String _fileName = 'parse_apis.json';

  static final List<ParseApi> _apis = [];
  static final Map<String, String> _cache = {};
  static final Map<String, Future<String?>> _inflight = {};
  static bool _loaded = false;
  static int _timeout = 10;

  /// 接口来源：remote = 仓库同步，user = 手动添加
  static final Map<String, String> _origins = {};

  /// 用户主动删除的仓库接口 URL，同步时不再重复加回
  static final Set<String> _hidden = {};

  /// 用户指定的解析线路 URL（为空表示自动：按列表顺序依次尝试）
  static String _selected = '';

  static List<ParseApi> get apis => List.unmodifiable(_apis);
  static int get count => _apis.length;
  static int get timeout => _timeout;

  /// 当前指定的解析线路（未指定时返回 null）
  static ParseApi? get selectedApi {
    if (_selected.isEmpty) return null;
    for (final api in _apis) {
      if (api.url == _selected) return api;
    }
    return null;
  }

  static String get selectedUrl => _selected;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      dynamic data;
      try {
        data = jsonDecode(raw);
      } catch (_) {
        return;
      }
      _apis.clear();
      _origins.clear();
      _hidden.clear();
      List<dynamic>? list;
      if (data is List) {
        list = data;
      } else if (data is Map) {
        final t = data['timeout'];
        if (t is num && t > 0) _timeout = t.toInt().clamp(5, 30);
        final h = data['hidden'];
        if (h is List) _hidden.addAll(h.map((e) => e.toString()));
        final sel = data['selected'];
        if (sel is String) _selected = sel.trim();
        for (final key in ['apis', 'api', 'list', 'data']) {
          if (data[key] is List) {
            list = data[key] as List;
            break;
          }
        }
      }
      for (final item in list ?? const []) {
        final api = ParseApi.fromJson(item);
        if (!api.isValid || _apis.contains(api)) continue;
        _apis.add(api);
        _origins[api.url] =
            item is Map ? (item['origin']?.toString() ?? 'user') : 'user';
      }
    } catch (_) {}
  }

  static Future<void> _ensureLoaded() async {
    if (!_loaded) await load();
  }

  static Future<void> add(ParseApi api) async {
    await _ensureLoaded();
    if (!api.isValid) return;
    if (_apis.contains(api)) return;
    _apis.add(api);
    _origins[api.url] = 'user';
    _hidden.remove(api.url);
    await _save();
  }

  static Future<void> remove(ParseApi api) async {
    await _ensureLoaded();
    _apis.remove(api);
    if (_selected == api.url) _selected = '';
    if (_origins.remove(api.url) == 'remote') {
      // 删除的是仓库同步来的接口：记入隐藏列表，仓库同步不覆盖用户意图
      _hidden.add(api.url);
    }
    await _save();
  }

  /// 指定解析线路（传空字符串表示自动）
  static Future<void> setSelected(String url) async {
    await _ensureLoaded();
    final value = url.trim();
    _selected = _apis.any((e) => e.url == value) ? value : '';
    // 线路变化后，旧的解析结果不再适用
    _cache.clear();
    await _save();
  }

  /// 清理解析结果缓存（切换线路 / 重试时使用）
  static void clearCache([String? pageUrl]) {
    if (pageUrl == null) {
      _cache.clear();
    } else {
      _cache.remove(pageUrl);
    }
  }

  /// 并发请求所有镜像，取第一个成功结果；单个镜像 6 秒超时
  static Future<String?> _fetchConfig(String url) async {
    try {
      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 6),
      ));
      final res = await dio.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: true,
          headers: {
            HttpHeaders.cacheControlHeader: 'no-cache',
            HttpHeaders.userAgentHeader: 'YuanBo-ParseConfig',
          },
        ),
      );
      return res.data;
    } catch (_) {
      return null;
    }
  }

  /// 从仓库 jiexi.json 同步：仓库为权威配置，新增 / 更新 / 删除都会实时生效
  static Future<int> sync() async {
    await _ensureLoaded();
    final results = await Future.wait(
      AppConstants.parseConfigUrls().map(_fetchConfig),
    );
    String? raw;
    for (final r in results) {
      if (r != null && r.trim().isNotEmpty) {
        raw = r;
        break;
      }
    }
    if (raw == null) return 0;
    final changed = _applyRemote(raw);
    await _save();
    return changed;
  }

  /// 应用仓库配置（返回变更条数）
  static int _applyRemote(String raw) {
    var text = raw.trim();
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    dynamic data;
    try {
      data = jsonDecode(text);
    } catch (_) {
      return 0;
    }
    List<dynamic>? list;
    if (data is List) {
      list = data;
    } else if (data is Map) {
      final t = data['timeout'];
      if (t is num && t > 0) _timeout = t.toInt().clamp(5, 30);
      for (final key in ['apis', 'api', 'list', 'data']) {
        if (data[key] is List) {
          list = data[key] as List;
          break;
        }
      }
    }
    if (list == null) return 0;

    final parsed = <ParseApi>[];
    for (final item in list) {
      final api = ParseApi.fromJson(item);
      if (!api.isValid) continue;
      if (parsed.any((e) => e.url == api.url)) continue;
      parsed.add(api);
    }
    if (parsed.isEmpty) return 0;

    final remoteUrls = <String>{};
    var changed = 0;
    for (final api in parsed) {
      remoteUrls.add(api.url);
      if (_hidden.contains(api.url)) continue;
      final index = _apis.indexWhere((e) => e.url == api.url);
      if (index >= 0) {
        _origins[api.url] = 'remote';
        if (_apis[index].name != api.name) {
          _apis[index] = api;
          changed++;
        }
      } else {
        _apis.add(api);
        _origins[api.url] = 'remote';
        changed++;
      }
    }
    // 仓库中已删除的接口同步移除（仅限仓库来源，不影响手动添加）
    final stale = _apis
        .where((e) =>
            _origins[e.url] == 'remote' && !remoteUrls.contains(e.url))
        .toList();
    for (final api in stale) {
      _apis.remove(api);
      _origins.remove(api.url);
      changed++;
    }
    if (_selected.isNotEmpty && !_apis.any((e) => e.url == _selected)) {
      _selected = '';
      _cache.clear();
    }
    return changed;
  }

  /// 平台视频页是否需要解析
  static bool needsParse(String url) => AppConstants.isPlatformPage(url);

  /// 解析平台视频页，返回可直接播放的直链
  ///
  /// 自动模式下并发请求全部解析接口，取最快返回的有效地址；
  /// 用户指定线路时只走指定线路。同一地址的并发请求会复用同一个 Future，
  /// 避免详情页预解析与播放页重复请求。
  static Future<String?> resolve(
    String pageUrl, {
    void Function(String message)? onLog,
    bool noCache = false,
  }) async {
    await _ensureLoaded();
    if (!noCache) {
      final cached = _cache[pageUrl];
      if (cached != null) return cached;
      final running = _inflight[pageUrl];
      if (running != null) return running;
    }
    final future = _doResolve(pageUrl, onLog: onLog);
    _inflight[pageUrl] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflight[pageUrl], future)) _inflight.remove(pageUrl);
    }
  }

  static Future<String?> _doResolve(
    String pageUrl, {
    void Function(String message)? onLog,
  }) async {
    if (_apis.isEmpty) return null;

    var order = _apis.toList();
    if (_selected.isNotEmpty) {
      // 用户手动指定线路时尊重选择，只请求该线路
      final picked = order.where((e) => e.url == _selected).toList();
      if (picked.isNotEmpty) order = picked;
    }

    if (order.length == 1) {
      final api = order.first;
      onLog?.call('正在使用「${api.name}」解析…');
      final url = await _resolveOne(api, pageUrl);
      if (url != null) {
        _cache[pageUrl] = url;
        onLog?.call('解析成功（${api.name}）');
      } else {
        onLog?.call('「${api.name}」解析失败');
      }
      return url;
    }

    onLog?.call('并发请求 ${order.length} 个解析接口…');
    final completer = Completer<String?>();
    var remaining = order.length;
    for (final api in order) {
      _resolveOne(api, pageUrl).then((url) {
        if (url != null && !completer.isCompleted) {
          _cache[pageUrl] = url;
          onLog?.call('解析成功（${api.name}）');
          completer.complete(url);
        }
      }).catchError((Object _) => null).whenComplete(() {
        remaining--;
        if (remaining == 0 && !completer.isCompleted) {
          onLog?.call('所有解析接口均失败');
          completer.complete(null);
        }
      });
    }
    return completer.future;
  }

  /// 请求单个解析接口；Key 失效（403 / 未授权）时自动刷新并重试一次
  static Future<String?> _resolveOne(ParseApi api, String pageUrl) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final apiUrl =
            await ParseKeyService.apply(api.url, force: attempt > 0);
        final res = await _dio().get<String>(
          _buildRequestUrl(apiUrl, pageUrl),
          options: Options(
            responseType: ResponseType.plain,
            followRedirects: true,
            validateStatus: (s) => s != null && s >= 200 && s < 400,
            headers: {
              HttpHeaders.userAgentHeader:
                  'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
              HttpHeaders.acceptHeader: 'application/json, text/plain, */*',
            },
          ),
        );
        if (attempt == 0 && _isAuthError(res.data)) {
          await ParseKeyService.refresh();
          continue;
        }
        return _extractUrl(res.data);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  static bool _isAuthError(dynamic data) {
    final text = data is String ? data : data.toString();
    if (text.isEmpty) return false;
    return text.contains('未授权') ||
        text.contains('密钥') ||
        RegExp(r'"code"\s*:\s*403').hasMatch(text);
  }

  static Dio _dio() => Dio(BaseOptions(
        connectTimeout: Duration(seconds: _timeout),
        receiveTimeout: Duration(seconds: _timeout + 2),
      ));

  /// 拼接解析请求：`{url}` 占位符优先，否则直接追加编码后的地址
  static String _buildRequestUrl(String apiUrl, String pageUrl) {
    final encoded = Uri.encodeComponent(pageUrl);
    if (apiUrl.contains('{url}')) {
      return apiUrl.replaceAll('{url}', encoded);
    }
    return '$apiUrl$encoded';
  }

  static String? _extractUrl(dynamic data, [int depth = 0]) {
    if (depth > 4 || data == null) return null;
    if (data is String) {
      var s = data.trim();
      if (s.isEmpty) return null;
      s = s.replaceAll(r'\/', '/');
      if (s.startsWith('//')) s = 'https:$s';
      if (_looksLikeMedia(s)) return s;
      // 兼容返回的是另一个播放页 / 解析页，但参数里已经带了 m3u8 地址
      final nested = _nestedMediaUrl(s);
      if (nested != null) return nested;
      dynamic decoded;
      try {
        decoded = jsonDecode(s);
      } catch (_) {}
      if (decoded != null) {
        final byJson = _extractUrl(decoded, depth + 1);
        if (byJson != null) return byJson;
      }
      final match =
          RegExp(r'''https?://[^\s"'<>]+''').firstMatch(s);
      final candidate = match?.group(0);
      if (candidate != null && _looksLikeMedia(candidate)) return candidate;
      return null;
    }
    if (data is Map) {
      for (final key in const [
        'url',
        'playurl',
        'play_url',
        'm3u8',
        'video',
        'src',
        'data',
        'result',
        'content',
      ]) {
        if (data.containsKey(key)) {
          final r = _extractUrl(data[key], depth + 1);
          if (r != null) return r;
        }
      }
      for (final value in data.values) {
        final r = _extractUrl(value, depth + 1);
        if (r != null) return r;
      }
      return null;
    }
    if (data is List) {
      for (final value in data) {
        final r = _extractUrl(value, depth + 1);
        if (r != null) return r;
      }
    }
    return null;
  }

  static bool _looksLikeMedia(String url) =>
      url.startsWith('http') && AppConstants.mediaUrlPattern.hasMatch(url);

  /// 从链接的查询参数里找嵌套的媒体地址
  ///
  /// 有些接口返回形如 `https://x/parse?content=https%3A%2F%2F...m3u8`，
  /// 外层不是直链，但参数里已经包含可播放地址。
  static String? _nestedMediaUrl(String url, [int depth = 0]) {
    if (depth > 2) return null;
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    for (final value in uri.queryParameters.values) {
      var v = value.trim();
      if (v.isEmpty) continue;
      if (v.startsWith('//')) v = 'https:$v';
      if (v.startsWith('http') && AppConstants.mediaUrlPattern.hasMatch(v)) {
        return v;
      }
      if (v != url && (v.contains('http://') || v.contains('https://'))) {
        final inner = _nestedMediaUrl(v, depth + 1);
        if (inner != null) return inner;
      }
    }
    return null;
  }

  static Future<void> _save() async {
    try {
      final file = await _file();
      await file.writeAsString(jsonEncode({
        'timeout': _timeout,
        'selected': _selected,
        'apis': _apis
            .map((e) => {
                  ...e.toJson(),
                  'origin': _origins[e.url] ?? 'user',
                })
            .toList(),
        'hidden': _hidden.toList(),
      }));
    } catch (_) {}
  }

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }
}
