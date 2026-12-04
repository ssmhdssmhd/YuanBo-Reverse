import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_v2ray/flutter_v2ray.dart';
import 'package:yuanbo/services/settings_service.dart';
import 'package:yuanbo/utils/constants.dart';

/// 免费代理节点
class ProxyNode {
  ProxyNode({required this.link, required this.name, required this.type});

  final String link;
  final String name;
  final String type;

  int? delayMs;
  bool tested = false;

  String get delayLabel {
    if (!tested) return '未测速';
    if (delayMs == null) return '超时';
    return '$delayMs ms';
  }
}

/// 代理服务：节点抓取、测速排序、Xray 本地代理与分场景应用
class ProxyService extends ChangeNotifier {
  ProxyService._();

  static final ProxyService instance = ProxyService._();

  static const String _sourceUrl = 'https://asfn.awafuns.cn/api/subscriptions.json';
  static const String _delayTestUrl = 'https://www.gstatic.com/generate_204';
  static const int socksPort = 10808;
  static const int httpPort = 10809;

  static const MethodChannel _webChannel =
      MethodChannel('com.moxi.yuanbo/web_proxy');

  final FlutterV2ray _core = FlutterV2ray(onStatusChanged: (status) {});

  final List<ProxyNode> _nodes = [];
  List<ProxyNode> get nodes => List.unmodifiable(_nodes);

  bool loading = false;
  bool testing = false;
  bool running = false;
  String? error;
  String? selectedLink;

  /// 分场景开关：接口请求 / 视频播放 / 内置网页
  bool apiScope = true;
  bool videoScope = true;
  bool webScope = true;

  /// 代理总开关（持久化，用于下次启动自动恢复）
  bool proxyEnabled = false;

  int testedCount = 0;
  bool _coreReady = false;

  /// 播放器使用的本地代理地址（m3u8 / mp4 播放走这里）
  String? get mediaProxy =>
      running && videoScope ? 'http://127.0.0.1:$httpPort' : null;

  ProxyNode? get selectedNode {
    final link = selectedLink;
    if (link == null) return null;
    for (final node in _nodes) {
      if (node.link == link) return node;
    }
    return null;
  }

  /// 启动时恢复代理配置
  Future<void> bootstrap() async {
    proxyEnabled = await SettingsService.getProxyEnabled();
    apiScope = await SettingsService.getProxyApiScope();
    videoScope = await SettingsService.getProxyVideoScope();
    webScope = await SettingsService.getProxyWebScope();
    selectedLink = await SettingsService.getProxyNodeLink();
    if (proxyEnabled && (selectedLink ?? '').isNotEmpty) {
      await startProxy(silent: true);
    }
  }

  /// 从 asfn 抓取订阅，再解析其中的分享链接
  Future<void> fetchNodes() async {
    if (loading) return;
    loading = true;
    error = null;
    testedCount = 0;
    notifyListeners();

    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 18),
      headers: {HttpHeaders.userAgentHeader: AppConstants.mobileUserAgent},
    ));

    try {
      final res = await dio.get<String>(_sourceUrl,
          options: Options(responseType: ResponseType.plain));
      final data = jsonDecode(res.data ?? '{}');
      final subUrls = <String>{};
      if (data is Map) {
        for (final site in data.values) {
          if (site is! Map) continue;
          final subs = site['subscriptions'];
          if (subs is! List) continue;
          for (final sub in subs) {
            if (sub is! Map) continue;
            if (sub['online'] == false) continue;
            final type = (sub['type'] ?? '').toString().toLowerCase();
            if (!(type.contains('v2') ||
                type.contains('v2ray') ||
                type.contains('xray'))) {
              continue;
            }
            final url = (sub['url'] ?? '').toString();
            if (url.isNotEmpty) subUrls.add(url);
          }
        }
      }

      final bodies = await Future.wait(
        subUrls.take(14).map((url) => _fetchSubscription(dio, url)),
      );
      final links = <String>{};
      for (final body in bodies) {
        if (body == null || body.isEmpty) continue;
        for (final link in _extractLinks(body)) {
          links.add(link);
          if (links.length >= 400) break;
        }
      }

      _nodes
        ..clear()
        ..addAll(links.map((l) => ProxyNode(
              link: l,
              name: _nameOf(l),
              type: _typeOf(l),
            )));
      if (_nodes.isEmpty) error = '未获取到可用节点，请稍后重试';
    } catch (e) {
      error = '获取节点失败：$e';
    }

    loading = false;
    notifyListeners();
  }

  Future<String?> _fetchSubscription(Dio dio, String url) async {
    try {
      final res = await dio.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: true,
          validateStatus: (s) => s != null && s < 400,
        ),
      );
      return _decodeMaybeBase64(res.data ?? '');
    } catch (_) {
      return null;
    }
  }

  String _decodeMaybeBase64(String body) {
    final text = body.trim();
    if (text.isEmpty || text.contains('://')) return text;
    try {
      final cleaned = text.replaceAll(RegExp(r'\s'), '');
      final decoded = utf8.decode(base64.decode(base64.normalize(cleaned)));
      if (decoded.contains('://')) return decoded;
    } catch (_) {}
    return text;
  }

  List<String> _extractLinks(String body) {
    final re = RegExp(r'''(?:vmess|vless|trojan|ss|hysteria2|hy2)://[^\s"'<>]+''');
    return re.allMatches(body).map((m) => m.group(0)!).toList();
  }

  String _typeOf(String link) => link.split('://').first.toUpperCase();

  String _nameOf(String link) {
    try {
      if (link.startsWith('vmess://')) {
        final raw = link.substring(8).split('#').first;
        final map = jsonDecode(utf8.decode(base64.decode(base64.normalize(raw))));
        if (map is Map) {
          final name = map['ps'] ?? map['add'] ?? '节点';
          return name.toString();
        }
      }
      if (link.contains('#')) {
        return Uri.decodeComponent(link.split('#').last).trim();
      }
      final host = Uri.parse(link).host;
      if (host.isNotEmpty) return host;
    } catch (_) {}
    return '节点';
  }

  Future<void> _ensureCore() async {
    if (_coreReady) return;
    await _core.initializeV2Ray(
      notificationIconResourceType: 'mipmap',
      notificationIconResourceName: 'ic_launcher',
    );
    _coreReady = true;
  }

  /// 全部测速，按延迟从低到高排序（超时排在最后）
  Future<void> testAll() async {
    if (testing || _nodes.isEmpty) return;
    testing = true;
    testedCount = 0;
    error = null;
    notifyListeners();
    try {
      await _ensureCore();
      final list = List<ProxyNode>.of(_nodes);
      for (var i = 0; i < list.length; i += 4) {
        final batch = list.sublist(i, min(i + 4, list.length));
        await Future.wait(batch.map(_testOne));
        _sortNodes();
        notifyListeners();
      }
    } catch (e) {
      error = '测速失败：$e';
    }
    testing = false;
    notifyListeners();
  }

  Future<void> _testOne(ProxyNode node) async {
    try {
      final parser = FlutterV2ray.parseFromURL(node.link);
      final cfg = parser.getFullConfiguration();
      final ms = await _core
          .getServerDelay(config: jsonEncode(_jsonOf(cfg)), url: _delayTestUrl)
          .timeout(const Duration(seconds: 8));
      node.delayMs = ms > 0 ? ms : null;
    } catch (_) {
      node.delayMs = null;
    }
    node.tested = true;
    testedCount++;
    notifyListeners();
  }

  void _sortNodes() {
    _nodes.sort((a, b) {
      final da = a.delayMs ?? 1 << 30;
      final db = b.delayMs ?? 1 << 30;
      if (da != db) return da.compareTo(db);
      return a.name.compareTo(b.name);
    });
  }

  Map<String, dynamic> _jsonOf(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return jsonDecode(value.toString()) as Map<String, dynamic>;
  }

  Future<bool> startProxy({bool silent = false}) async {
    final link = selectedLink;
    if (link == null || link.isEmpty) {
      if (!silent) {
        error = '请先选择节点';
        notifyListeners();
      }
      return false;
    }
    try {
      await _ensureCore();
      final parser = FlutterV2ray.parseFromURL(link);
      final cfg = _jsonOf(parser.getFullConfiguration());
      // 同时开 SOCKS 与 HTTP 入站：HTTP 给接口 / 网页，SOCKS 给播放器备用
      cfg['inbounds'] = [
        {
          'tag': 'socks-in',
          'listen': '127.0.0.1',
          'port': socksPort,
          'protocol': 'socks',
          'settings': {'udp': true, 'auth': 'noauth'},
        },
        {
          'tag': 'http-in',
          'listen': '127.0.0.1',
          'port': httpPort,
          'protocol': 'http',
          'settings': {'timeout': 300},
        },
      ];
      await _core.startV2Ray(
        remark: selectedNode?.name ?? '代理节点',
        config: jsonEncode(cfg),
        proxyOnly: true,
        notificationDisconnectButtonName: '断开',
      );
      running = true;
      proxyEnabled = true;
      error = null;
      await SettingsService.setProxyEnabled(true);
      applyScopes();
      notifyListeners();
      return true;
    } catch (e) {
      running = false;
      error = '启动代理失败：$e';
      notifyListeners();
      return false;
    }
  }

  Future<void> stopProxy() async {
    try {
      await _core.stopV2Ray();
    } catch (_) {}
    running = false;
    proxyEnabled = false;
    await SettingsService.setProxyEnabled(false);
    _clearScopes();
    notifyListeners();
  }

  Future<void> selectNode(ProxyNode node) async {
    final restart = running;
    selectedLink = node.link;
    await SettingsService.setProxyNodeLink(node.link);
    if (restart) {
      try {
        await _core.stopV2Ray();
      } catch (_) {}
      running = false;
      await startProxy();
    }
    notifyListeners();
  }

  Future<void> setApiScope(bool value) async {
    apiScope = value;
    await SettingsService.setProxyApiScope(value);
    applyScopes();
    notifyListeners();
  }

  Future<void> setVideoScope(bool value) async {
    videoScope = value;
    await SettingsService.setProxyVideoScope(value);
    notifyListeners();
  }

  Future<void> setWebScope(bool value) async {
    webScope = value;
    await SettingsService.setProxyWebScope(value);
    applyScopes();
    notifyListeners();
  }

  /// 把代理应用到「接口请求」与「内置网页」
  void applyScopes() {
    if (running && apiScope) {
      HttpOverrides.global = _LocalHttpOverrides();
    } else {
      HttpOverrides.global = null;
    }
    _applyWebScope();
  }

  void _clearScopes() {
    HttpOverrides.global = null;
    _applyWebScope();
  }

  Future<void> _applyWebScope() async {
    try {
      if (running && webScope) {
        await _webChannel.invokeMethod('setProxy', {
          'host': '127.0.0.1',
          'port': httpPort,
        });
      } else {
        await _webChannel.invokeMethod('clearProxy');
      }
    } catch (_) {}
  }
}

/// 让 Dart 侧所有 HttpClient 走本地 HTTP 代理
class _LocalHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = (uri) => 'PROXY 127.0.0.1:${ProxyService.httpPort}';
    return client;
  }
}
