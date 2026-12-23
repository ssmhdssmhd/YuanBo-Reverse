import 'package:yuanbo/models/vod.dart';
import 'package:yuanbo/services/settings_service.dart';

/// 净网模式：按「分类」过滤成人内容
///
/// 只匹配资源站返回的分类名称（如 伦理片 / 港台三级 / 写真热舞），
/// 不对片名做关键词审查，避免误伤正常影片。
class HarmonyFilter {
  /// 可选的过滤分类关键词与展示名称
  static const Map<String, String> labels = {
    '伦理': '伦理片',
    '三级': '三级片',
    '写真': '写真热舞',
    '两性': '两性课堂',
    '擦边': '擦边短剧',
    '情色': '情色',
    '成人': '成人',
  };

  static bool get enabled => SettingsService.harmonyEnabled;

  static List<String> get keys => SettingsService.harmonyKeys;

  static String labelOf(String key) => labels[key] ?? key;

  /// 分类名是否命中过滤规则
  static bool blockedCategory(String name) {
    if (!enabled) return false;
    final target = name.trim().toLowerCase();
    if (target.isEmpty) return false;
    for (final key in keys) {
      final k = key.trim().toLowerCase();
      if (k.isNotEmpty && target.contains(k)) return true;
    }
    return false;
  }

  /// 影片是否属于被过滤的分类
  static bool blockedVod(VodInfo vod) => blockedCategory(vod.typeName);
}
