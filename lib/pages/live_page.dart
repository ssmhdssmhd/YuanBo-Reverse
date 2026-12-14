import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:yuanbo/models/vod.dart';
import 'package:yuanbo/pages/player_page.dart';
import 'package:yuanbo/services/live_service.dart';
import 'package:yuanbo/theme/glass_theme.dart';
import 'package:yuanbo/widgets/glass_card.dart';

/// 电视直播：频道来自 GitHub 开源直播源，支持切换线路与分组筛选
class LivePage extends StatefulWidget {
  const LivePage({super.key});

  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  LiveSource _source = LiveService.currentSource;
  List<LiveChannel> _channels = [];
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  String _group = '全部';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final cached = await LiveService.cached(_source);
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
    final list = await LiveService.fetch(_source);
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

  Future<void> _pickSource() async {
    final selected = await showModalBottomSheet<LiveSource>(
      context: context,
      backgroundColor: const Color(0xFF1E1B3A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Text('切换直播源',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            ...LiveService.sources.map((s) {
              final current = s.key == _source.key;
              return ListTile(
                leading: Icon(
                  current ? Icons.radio_button_checked : Icons.live_tv,
                  color: current ? GlassTheme.accent : GlassTheme.textMuted,
                ),
                title: Text(s.name,
                    style: const TextStyle(color: Colors.white, fontSize: 14)),
                subtitle: Text(s.description,
                    style: const TextStyle(
                        color: GlassTheme.textMuted, fontSize: 11)),
                trailing: current
                    ? const Text('使用中',
                        style:
                            TextStyle(color: GlassTheme.accent, fontSize: 11))
                    : null,
                onTap: () => Navigator.of(ctx).pop(s),
              );
            }),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (selected == null || selected.key == _source.key) return;
    LiveService.setSource(selected);
    setState(() {
      _source = selected;
      _channels = [];
      _group = '全部';
      _loading = true;
      _error = null;
    });
    await _load();
  }

  void _play(LiveChannel channel) {
    final list = _visible;
    final index = list.indexWhere((e) => e.url == channel.url);
    Get.to(() => PlayerPage(
          episode: PlayEpisode(name: channel.name, url: channel.url),
          episodes:
              list.map((e) => PlayEpisode(name: e.name, url: e.url)).toList(),
          lineName: _source.name,
          vodName: channel.name,
          vodPic: channel.logo,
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
          IconButton(
            tooltip: '切换直播源',
            onPressed: _pickSource,
            icon: const Icon(Icons.swap_horiz),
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
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.live_tv,
                    size: 14, color: GlassTheme.accent),
                const SizedBox(width: 6),
                Text(_source.name,
                    style: const TextStyle(
                        color: GlassTheme.accent, fontSize: 12)),
              ],
            ),
          ),
          const Spacer(),
          Text(
            _channels.isEmpty ? '' : '${_channels.length} 个频道',
            style:
                const TextStyle(color: GlassTheme.textMuted, fontSize: 11),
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
            TextButton(
              onPressed: _pickSource,
              child: const Text('切换直播源'),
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
          childAspectRatio: 0.92,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
        ),
        itemCount: list.length,
        itemBuilder: (_, i) => _buildChannelCard(list[i]),
      ),
    );
  }

  Widget _buildChannelCard(LiveChannel channel) {
    return GlassCard(
      onTap: () => _play(channel),
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: double.infinity,
                color: Colors.white.withValues(alpha: 0.04),
                child: channel.logo.isEmpty
                    ? const Icon(Icons.live_tv,
                        color: GlassTheme.textMuted, size: 28)
                    : CachedNetworkImage(
                        imageUrl: channel.logo,
                        fit: BoxFit.contain,
                        errorWidget: (_, _, _) => const Icon(Icons.live_tv,
                            color: GlassTheme.textMuted, size: 28),
                      ),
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
}
