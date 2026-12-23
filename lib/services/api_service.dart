import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:yuanbo/models/vod.dart';
import 'package:yuanbo/utils/constants.dart';
import 'package:yuanbo/utils/harmony_filter.dart';

/// MacCMS V10 API 服务
///
/// 兼容性处理：
/// - 部分资源站返回 `Content-Type: text/html`，统一以纯文本接收后自行解析 JSON；
/// - 兼容 BOM、JSONP 包裹、`ac=detail` / `ac=videolist` 两种列表接口；
/// - 网络失败自动重试一次，并返回可读的错误原因，避免只显示「暂无数据」。
class ApiService {
  ApiService({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
              responseType: ResponseType.plain,
              headers: const {
                HttpHeaders.userAgentHeader: _userAgent,
                HttpHeaders.acceptHeader: 'application/json, text/plain, */*',
              },
            ));

  /// 使用标准移动浏览器 UA：部分资源站会拒绝非浏览器 UA
  static const String _userAgent =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  final Dio _dio;
  String currentApi = _cleanApi(AppConstants.defaultSources.first.api);

  void setSource(VideoSource source) {
    currentApi = _cleanApi(source.api);
  }

  /// 去掉接口地址里预置的 `ac` 参数（如 `...?ac=list`），
  /// 避免与请求时追加的 `ac=detail` 冲突导致返回分类而不是影片列表
  static String _cleanApi(String api) {
    final uri = Uri.tryParse(api);
    if (uri == null || !uri.hasQuery) return api;
    final kept = uri.query.split('&').where((part) {
      if (part.isEmpty) return false;
      final key = Uri.decodeQueryComponent(part.split('=').first);
      return key != 'ac';
    }).toList(growable: false);
    final base = '${uri.scheme}://${uri.host}'
        '${uri.hasPort ? ':${uri.port}' : ''}${uri.path}';
    return kept.isEmpty ? base : '$base?${kept.join('&')}';
  }

  String get _referer {
    final uri = Uri.tryParse(currentApi);
    if (uri == null || uri.host.isEmpty) return '';
    return '${uri.scheme}://${uri.host}/';
  }

  /// 统一的请求入口：超时 / 连接失败自动重试一次
  Future<_ApiResult> _get(Map<String, dynamic> params) async {
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final res = await _dio.get(
          currentApi,
          queryParameters: params,
          options: Options(
            headers: {
              if (_referer.isNotEmpty) HttpHeaders.refererHeader: _referer,
            },
          ),
        );
        final data = _decode(res.data);
        if (data is Map) {
          return _ApiResult(Map<String, dynamic>.from(data), null);
        }
        return _ApiResult(null, '接口返回内容不是有效 JSON');
      } on DioException catch (e) {
        lastError = e;
        if (!_retryable(e) || attempt == 1) break;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      } catch (e) {
        lastError = e;
        break;
      }
    }
    return _ApiResult(null, _describeError(lastError));
  }

  static bool _retryable(DioException e) {
    final type = e.type;
    if (type == DioExceptionType.connectionTimeout ||
        type == DioExceptionType.sendTimeout ||
        type == DioExceptionType.receiveTimeout ||
        type == DioExceptionType.connectionError) {
      return true;
    }
    final code = e.response?.statusCode ?? 0;
    return type == DioExceptionType.badResponse && code >= 500;
  }

  static String _describeError(Object? e) {
    if (e is DioException) {
      final type = e.type;
      if (type == DioExceptionType.connectionTimeout ||
          type == DioExceptionType.sendTimeout ||
          type == DioExceptionType.receiveTimeout) {
        return '接口请求超时';
      }
      if (type == DioExceptionType.connectionError) {
        return '无法连接接口，域名可能已失效';
      }
      if (type == DioExceptionType.badResponse) {
        return '接口返回 HTTP ${e.response?.statusCode ?? '错误'}';
      }
      if (type == DioExceptionType.cancel) return '请求已取消';
      return '网络异常，请检查网络或切换资源站';
    }
    return '接口请求失败';
  }

  /// 兼容 BOM 与 JSONP 包裹（如 `callback({...})`）
  static dynamic _decode(dynamic raw) {
    if (raw is Map) return raw;
    if (raw is! String) return raw;
    var text = raw.trim();
    if (text.isEmpty) return null;
    if (text.codeUnitAt(0) == 0xFEFF) {
      text = text.substring(1).trimLeft();
    }
    if (!text.startsWith('{') && !text.startsWith('[')) {
      final start = text.indexOf('{');
      final end = text.lastIndexOf('}');
      if (start >= 0 && end > start) {
        text = text.substring(start, end + 1);
      }
    }
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  static int _asInt(dynamic v, int fallback) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '') ?? fallback;
  }

  /// 获取分类
  Future<List<VdClass>> getClasses() async {
    final result = await _get({'ac': 'list'});
    final data = result.data;
    if (data != null && data['class'] is List) {
      return (data['class'] as List)
          .whereType<Map>()
          .map((e) => VdClass.fromJson(Map<String, dynamic>.from(e)))
          .where((c) => !HarmonyFilter.blockedCategory(c.typeName))
          .toList();
    }
    return [];
  }

  /// 首页数据（分类 + 推荐列表）
  Future<Map<String, dynamic>> getHome() async {
    final result = await _get({'ac': 'home'});
    return result.data ?? {};
  }

  /// 视频列表
  Future<ApiResponse<List<VodInfo>>> getVodList({
    int? typeId,
    int page = 1,
    String? wd,
    int? year,
    bool sortByTime = false,
  }) async {
    final params = <String, dynamic>{
      'ac': 'detail',
      'page': page,
      // 部分站点只识别 pg，两个参数一起带上可兼容更多接口
      'pg': page,
    };
    if (typeId != null && typeId > 0) params['t'] = typeId;
    if (wd != null && wd.isNotEmpty) params['wd'] = wd;
    if (year != null && year > 0) params['year'] = year;
    if (sortByTime) {
      params['by'] = 'vod_time';
      params['order'] = 'desc';
    }

    var result = await _get(params);
    if (!_hasList(result.data)) {
      // 部分老站点只支持 ac=videolist
      final alt = Map<String, dynamic>.from(params)..['ac'] = 'videolist';
      final altResult = await _get(alt);
      if (_hasList(altResult.data)) {
        result = altResult;
      } else if (result.data == null && altResult.data != null) {
        result = altResult;
      }
    }

    final data = result.data;
    if (data == null) {
      return ApiResponse(
        code: 0,
        msg: result.error ?? '请求失败',
        data: <VodInfo>[],
      );
    }

    final rawList = data['list'];
    final list = rawList is List
        ? rawList
            .whereType<Map>()
            .map((e) => VodInfo.fromJson(Map<String, dynamic>.from(e)))
            .where((v) => !HarmonyFilter.blockedVod(v))
            .toList()
        : <VodInfo>[];
    final apiCode = _asInt(data['code'], list.isNotEmpty ? 1 : 0);
    final msg = data['msg']?.toString() ?? '';
    return ApiResponse(
      code: apiCode == 1 || list.isNotEmpty ? 1 : apiCode,
      msg: msg.isEmpty && list.isEmpty ? '接口没有返回数据' : msg,
      page: _asInt(data['page'], page),
      pageCount: _asInt(data['pagecount'], 1),
      total: _asInt(data['total'], 0),
      limit: _asInt(data['limit'], 20),
      data: list,
    );
  }

  static bool _hasList(Map<String, dynamic>? data) {
    final list = data?['list'];
    return list is List && list.isNotEmpty;
  }

  /// 视频详情
  Future<VodInfo?> getVodDetail(int vodId) async {
    var result = await _get({'ac': 'detail', 'ids': vodId});
    if (!_hasList(result.data)) {
      final alt = await _get({'ac': 'videolist', 'ids': vodId});
      if (_hasList(alt.data)) result = alt;
    }
    final data = result.data;
    if (data != null && data['list'] is List) {
      final list = data['list'] as List;
      if (list.isNotEmpty && list.first is Map) {
        final vod = VodInfo.fromJson(
          Map<String, dynamic>.from(list.first as Map),
        );
        return HarmonyFilter.blockedVod(vod) ? null : vod;
      }
    }
    return null;
  }
}

class _ApiResult {
  final Map<String, dynamic>? data;
  final String? error;

  const _ApiResult(this.data, this.error);
}
