import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:yuanbo/models/short_drama.dart';
import 'package:yuanbo/services/settings_service.dart';

/// 短剧追剧与续播记录
///
/// 仅在「短剧模式」开启时写入；关闭短剧模式会清空全部记录，恢复原样。
class ShortDramaService {
  static const String _fileName = 'short_drama.json';
  static final List<ShortDramaFollow> _items = [];
  static bool _loaded = false;

  static bool get enabled => SettingsService.shortDramaEnabled;

  static List<ShortDramaFollow> get items {
    final list = [..._items];
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  static int get count => _items.length;

  static bool isFollowed(int vodId, String sourceApi) =>
      _items.any((e) => e.vodId == vodId && e.sourceApi == sourceApi);

  static ShortDramaFollow? find(int vodId, String sourceApi) {
    for (final e in _items) {
      if (e.vodId == vodId && e.sourceApi == sourceApi) return e;
    }
    return null;
  }

  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      final list = decoded is Map ? decoded['items'] : decoded;
      if (list is List) {
        for (final item in list) {
          if (item is Map) {
            _items.add(ShortDramaFollow.fromJson(
                Map<String, dynamic>.from(item)));
          }
        }
      }
    } catch (_) {}
  }

  /// 追剧 / 更新追剧信息
  static Future<void> follow({
    required int vodId,
    required String sourceApi,
    required String vodName,
    required String vodPic,
    required String remarks,
    required int episodeIndex,
    required int positionMs,
  }) async {
    if (!enabled) return;
    await ensureLoaded();
    final index = _items.indexWhere(
        (e) => e.vodId == vodId && e.sourceApi == sourceApi);
    final item = ShortDramaFollow(
      vodId: vodId,
      sourceApi: sourceApi,
      vodName: vodName,
      vodPic: vodPic,
      remarks: remarks,
      episodeIndex: episodeIndex,
      positionMs: positionMs,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    if (index >= 0) {
      _items[index] = item;
    } else {
      _items.add(item);
    }
    await _save();
  }

  static Future<void> updateProgress({
    required int vodId,
    required String sourceApi,
    required int episodeIndex,
    required int positionMs,
  }) async {
    if (!enabled) return;
    await ensureLoaded();
    final index = _items.indexWhere(
        (e) => e.vodId == vodId && e.sourceApi == sourceApi);
    if (index < 0) return;
    _items[index] = _items[index].copyWith(
      episodeIndex: episodeIndex,
      positionMs: positionMs,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _save();
  }

  static Future<void> unfollow(int vodId, String sourceApi) async {
    await ensureLoaded();
    _items.removeWhere(
        (e) => e.vodId == vodId && e.sourceApi == sourceApi);
    await _save();
  }

  /// 关闭短剧模式时调用：删除全部记录
  static Future<void> clear() async {
    _items.clear();
    _loaded = true;
    try {
      final file = await _file();
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  static Future<void> _save() async {
    try {
      final file = await _file();
      await file.writeAsString(jsonEncode({
        'items': _items.map((e) => e.toJson()).toList(),
      }));
    } catch (_) {}
  }

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }
}
