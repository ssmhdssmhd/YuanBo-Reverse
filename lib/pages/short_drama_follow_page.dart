import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanbo/models/short_drama.dart';
import 'package:yuanbo/pages/short_drama_page.dart';
import 'package:yuanbo/services/short_drama_service.dart';
import 'package:yuanbo/theme/glass_theme.dart';

/// 短剧追剧列表
class ShortDramaFollowPage extends StatefulWidget {
  const ShortDramaFollowPage({super.key});

  @override
  State<ShortDramaFollowPage> createState() => _ShortDramaFollowPageState();
}

class _ShortDramaFollowPageState extends State<ShortDramaFollowPage> {
  List<ShortDramaFollow> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await ShortDramaService.ensureLoaded();
    if (mounted) {
      setState(() => _items = ShortDramaService.items);
    }
  }

  Future<void> _remove(ShortDramaFollow item) async {
    await ShortDramaService.unfollow(item.vodId, item.sourceApi);
    await _load();
  }

  String _timeText(int ms) {
    if (ms <= 0) return '';
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('我的追剧')),
      body: Container(
        decoration: const BoxDecoration(gradient: GlassTheme.backgroundGradient),
        child: SafeArea(
          child: _items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      '还没有追剧\n在短剧播放页点击「追剧」，下次可从这里继续看',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: GlassTheme.textMuted,
                          fontSize: 13,
                          height: 1.8),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (_, i) {
                    final item = _items[i];
                    return GestureDetector(
                      onTap: () => Get.to(() => ShortDramaPage(
                            initialVodId: item.vodId,
                            sourceApi: item.sourceApi,
                          )),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: GlassTheme.glassFill,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: GlassTheme.glassBorder),
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: item.vodPic.isEmpty
                                  ? Container(
                                      width: 62,
                                      height: 84,
                                      color: GlassTheme.glassFill,
                                    )
                                  : CachedNetworkImage(
                                      imageUrl: item.vodPic,
                                      width: 62,
                                      height: 84,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, _, _) => Container(
                                        width: 62,
                                        height: 84,
                                        color: GlassTheme.glassFill,
                                      ),
                                    ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.vodName,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '看到第${item.episodeIndex + 1}集'
                                    '${item.remarks.isEmpty ? '' : ' · ${item.remarks}'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: GlassTheme.accent,
                                        fontSize: 11),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _timeText(item.updatedAt),
                                    style: const TextStyle(
                                        color: GlassTheme.textMuted,
                                        fontSize: 10),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () => _remove(item),
                              icon: const Icon(Icons.delete_outline,
                                  color: GlassTheme.textMuted, size: 20),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
