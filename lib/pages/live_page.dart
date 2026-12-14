import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanbo/models/vod.dart';
import 'package:yuanbo/pages/player_page.dart';
import 'package:yuanbo/services/live_service.dart';
import 'package:yuanbo/theme/glass_theme.dart';
import 'package:yuanbo/utils/constants.dart';
import 'package:yuanbo/widgets/glass_card.dart';

/// 电视直播：合并多个 GitHub 开源直播源，播放前自动挑选当前网络可用线路
class LivePage extends StatefulWidget {
  const LivePage({super.key});

  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  List<LiveChannel> _channels = [];
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  String _group = '全部';
  String? _openingName;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final cached = await LiveService.cachedAll();
    if (!mounted) return;
    if (cached.isNotEmpty) {
      setState(() {
        _channels = cached;
        _loading = false;
      });
    }
    setState(() {
      _refreshing = true;
      _error = null;
      if (_channels.isEmpty) _loading = true;
    });
    final list = await LiveService.loadAll();
    if (!mounted) return;
    setState(() {
      _refreshing = false;
      _loading = false;
      if (list.isNotEmpty) {
        _channels = list;
        _error = null;
      } else if (_channels.isEmpty) {
        _error = '直播源加载失败，请检查网络后重试';
      }
    });
    if (force && list.isEmpty && _channels.isNotEmpty) {
      _toast('刷新失败，继续使用上次的频道列表');
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF2A2648),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  static String _groupOf(String group) {
    if (group.contains('央视')) return '央视';
    if (group.contains('卫视')) return '卫视';
    return '其他';
  }

  List<LiveChannel> get _visible {
    if (_group == '全部') return _channels;
    return _channels.where((e) => _groupOf(e.group) == _group).toList();
  }

  Future<void> _play(LiveChannel channel) async {
    if (_openingName != null) return;
    setState(() => _openingName = channel.name);
    final url = await LiveService.pickPlayable(channel);
    if (!mounted) return;
    setState(() => _openingName = null);
    if (url == null) {
      _toast('「${channel.name}」当前线路暂不可用，请稍后刷新或换台');
      return;
    }
    final list = _visible;
    final index = list.indexWhere((e) => e.name == channel.name);
    Get.to(() => PlayerPage(
          episode: PlayEpisode(name: channel.name, url: url),
          episodes:
              list.map((e) => PlayEpisode(name: e.name, url: e.url)).toList(),
          lineName: '电视直播',
          vodName: channel.name,
          vodPic: channel.logo,
          source: const VideoSource(name: '电视直播', api: 'live://tv'),
          isLive: true,
          episodeIndex: index < 0 ? 0 : index,
        ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('电视直播'),
        actions: [
          if (_refreshing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: GlassTheme.accent),
                ),
              ),
            ),
          IconButton(
            tooltip: '刷新频道',
            onPressed: _refreshing ? null : () => _load(force: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: GlassTheme.backgroundGradient),
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              _buildGroups(),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: GlassTheme.glassFill,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: GlassTheme.glassBorder),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.bolt_rounded, size: 14, color: GlassTheme.accent),
                SizedBox(width: 6),
                Text('自动线路 · 国内优先',
                    style: TextStyle(
                        color: GlassTheme.accent, fontSize: 12)),
              ],
            ),
          ),
          const Spacer(),
          Text(
            _channels.isEmpty ? '' : '${_channels.length} 个频道',
            style: const TextStyle(color: GlassTheme.textMuted, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _buildGroups() {
    final groups = ['全部', '央视', '卫视', '其他'];
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: groups.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final g = groups[i];
          final selected = _group == g;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ChoiceChip(
              label: Text(g),
              selected: selected,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onSelected: (_) => setState(() => _group = g),
              backgroundColor: GlassTheme.glassFill,
              selectedColor: GlassTheme.primary,
              labelStyle: TextStyle(
                color: selected ? Colors.white : GlassTheme.textSecondary,
                fontSize: 12,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color:
                      selected ? GlassTheme.primary : GlassTheme.glassBorder,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _channels.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: GlassTheme.accent),
      );
    }
    if (_error != null && _channels.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded,
                color: GlassTheme.textMuted, size: 44),
            const SizedBox(height: 12),
            Text(_error!,
                style: const TextStyle(
                    color: GlassTheme.textSecondary, fontSize: 13)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _load(force: true),
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
          ],
        ),
      );
    }
    final list = _visible;
    if (list.isEmpty) {
      return const Center(
        child: Text('该分组暂无频道',
            style: TextStyle(color: GlassTheme.textMuted)),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(force: true),
      color: GlassTheme.accent,
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          childAspectRatio: 0.86,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
        ),
        itemCount: list.length,
        itemBuilder: (_, i) => _buildChannelCard(list[i]),
      ),
    );
  }

  Widget _buildChannelCard(LiveChannel channel) {
    final opening = _openingName == channel.name;
    final tint = _tint(channel.name);
    return GlassCard(
      onTap: opening ? null : () => _play(channel),
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          tint.withValues(alpha: 0.30),
                          tint.withValues(alpha: 0.08),
                        ],
                      ),
                    ),
                    padding: const EdgeInsets.all(10),
                    child: channel.logo.isEmpty
                        ? _logoFallback(channel.name, tint)
                        : CachedNetworkImage(
                            imageUrl: channel.logo,
                            fit: BoxFit.contain,
                            errorWidget: (_, _, _) =>
                                _logoFallback(channel.name, tint),
                          ),
                  ),
                  Positioned(
                    left: 6,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 4,
                            height: 4,
                            decoration: const BoxDecoration(
                              color: Color(0xFFFF5C5C),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 3),
                          const Text('LIVE',
                              style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 8,
                                  fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                  if (opening)
                    Container(
                      color: Colors.black.withValues(alpha: 0.55),
                      child: const Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: GlassTheme.accent),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            channel.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: GlassTheme.textSecondary, fontSize: 12, height: 1.3),
          ),
        ],
      ),
    );
  }

  Widget _logoFallback(String name, Color tint) {
    return Center(
      child: Text(
        _initial(name),
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: tint.withValues(alpha: 0.95),
          fontSize: 18,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  /// 无台标时显示简洁预览文字，如 CCTV1、湖南卫视
  static String _initial(String name) {
    final cctv = RegExp(r'CCTV[-\s]?(\d+\+?)', caseSensitive: false)
        .firstMatch(name);
    if (cctv != null) return 'CCTV${cctv.group(1)}';
    final clean =
        name.replaceAll(RegExp(r'[^\u4e00-\u9fa5A-Za-z0-9]'), '');
    if (clean.isEmpty) return 'TV';
    if (RegExp(r'^[A-Za-z0-9]').hasMatch(clean)) {
      return clean.length > 6 ? clean.substring(0, 6) : clean.toUpperCase();
    }
    return clean.length > 2 ? clean.substring(0, 2) : clean;
  }

  static Color _tint(String name) {
    const colors = [
      Color(0xFF7C5CFF),
      Color(0xFF5EF2FF),
      Color(0xFFFF8A65),
      Color(0xFF9BE7FF),
      Color(0xFFFFC46B),
      Color(0xFF7CE7B0),
    ];
    return colors[name.hashCode.abs() % colors.length];
  }
}
