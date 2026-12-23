import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:video_player/video_player.dart';
import 'package:yuanbo/models/vod.dart';
import 'package:yuanbo/pages/detail_page.dart';
import 'package:yuanbo/pages/home_page.dart';
import 'package:yuanbo/pages/short_drama_follow_page.dart';
import 'package:yuanbo/services/api_service.dart';
import 'package:yuanbo/services/settings_service.dart';
import 'package:yuanbo/services/short_drama_service.dart';
import 'package:yuanbo/theme/glass_theme.dart';
import 'package:yuanbo/utils/constants.dart';
import 'package:yuanbo/widgets/glass_card.dart';

/// 短剧竖屏播放：上下滑动切换短剧，自动播放，支持追剧与自动连播
class ShortDramaPage extends StatefulWidget {
  /// 从追剧列表进入时优先定位到该短剧
  final int? initialVodId;

  /// 追剧记录对应的资源站（为空时使用首页当前资源站）
  final String? sourceApi;

  const ShortDramaPage({super.key, this.initialVodId, this.sourceApi});

  @override
  State<ShortDramaPage> createState() => _ShortDramaPageState();
}

class _ShortDramaPageState extends State<ShortDramaPage> {
  final _api = ApiService();
  final _pageCtrl = PageController();
  final List<VodInfo> _list = [];
  final Map<int, List<PlayEpisode>> _epsCache = {};

  int _current = 0;
  int _ep = 0;
  int _page = 1;
  int _typeId = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String _error = '';
  String _sourceApi = '';
  String _sourceName = '';

  VideoPlayerController? _video;
  int _gen = 0;
  int _lastPos = -1;
  int _lastSave = 0;
  bool _followed = false;
  bool _controls = true;
  bool _episodeFinished = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    if (!SettingsService.shortDramaEnabled) {
      Get.back();
      return;
    }
    await ShortDramaService.ensureLoaded();
    final home = Get.isRegistered<HomeController>()
        ? Get.find<HomeController>()
        : null;
    final source = home?.currentSource.value ??
        AppConstants.defaultSources.first;
    _sourceApi = widget.sourceApi?.isNotEmpty == true
        ? widget.sourceApi!
        : source.api;
    _sourceName = _sourceApi == source.api ? source.name : '短剧';
    _api.setSource(VideoSource(name: _sourceName, api: _sourceApi));

    List<VdClass> classes = [];
    try {
      classes = await _api.getClasses();
    } catch (_) {}
    VdClass? target;
    for (final c in classes) {
      if (c.typeName.contains('短剧') || c.typeName.contains('爽剧')) {
        target = c;
        break;
      }
    }
    if (target == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '当前资源站没有短剧分类，请切换资源站后重试';
        });
      }
      return;
    }
    _typeId = target.typeId;
    await _loadPage();
  }

  Future<void> _loadPage() async {
    final res = await _api.getVodList(typeId: _typeId, page: _page);
    if (!res.success || res.data == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = res.msg.isEmpty ? '短剧加载失败，请稍后重试' : res.msg;
          _hasMore = false;
        });
      }
      return;
    }
    final items = res.data!;
    if (mounted) {
      setState(() {
        _list.addAll(items);
        _loading = false;
        _page++;
        _hasMore = (res.pageCount ?? 1) > _page;
      });
    }
    if (_list.isEmpty) {
      if (mounted) {
        setState(() => _error = '短剧分类暂无内容');
      }
      return;
    }
    var start = 0;
    if (widget.initialVodId != null) {
      final index = _list.indexWhere((e) => e.vodId == widget.initialVodId);
      if (index >= 0) start = index;
    }
    _current = start;
    if (start > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_pageCtrl.hasClients) _pageCtrl.jumpToPage(start);
      });
    }
    _playDrama(start);
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    _loadingMore = true;
    final res = await _api.getVodList(typeId: _typeId, page: _page);
    if (res.success && res.data != null && mounted) {
      setState(() {
        _list.addAll(res.data!);
        _page++;
        _hasMore = (res.pageCount ?? 1) > _page;
      });
    }
    _loadingMore = false;
  }

  List<PlayEpisode> _episodesOf(VodInfo vod) {
    return _epsCache.putIfAbsent(vod.vodId, () {
      final lines = vod.playLines;
      for (final line in lines) {
        if (line.episodes.any((e) => e.url.contains('.m3u8'))) {
          return line.episodes;
        }
      }
      if (lines.isNotEmpty) return lines.first.episodes;
      return <PlayEpisode>[];
    });
  }

  Future<void> _playDrama(int index) async {
    if (index < 0 || index >= _list.length) return;
    final vod = _list[index];
    final episodes = _episodesOf(vod);
    _followed = ShortDramaService.isFollowed(vod.vodId, _sourceApi);
    if (episodes.isEmpty) {
      setState(() {
        _current = index;
        _video = null;
      });
      return;
    }
    final follow = ShortDramaService.find(vod.vodId, _sourceApi);
    var ep = follow?.episodeIndex ?? 0;
    if (ep < 0 || ep >= episodes.length) ep = 0;
    await _playEpisode(index, ep, startMs: follow?.positionMs ?? 0);
  }

  Future<void> _playEpisode(int dramaIndex, int epIndex,
      {int startMs = 0}) async {
    final vod = _list[dramaIndex];
    final episodes = _episodesOf(vod);
    if (epIndex < 0 || epIndex >= episodes.length) return;
    final gen = ++_gen;
    final old = _video;
    _video = null;
    _episodeFinished = false;
    if (mounted) {
      setState(() {
        _current = dramaIndex;
        _ep = epIndex;
      });
    }
    try {
      await old?.dispose();
    } catch (_) {}
    VideoPlayerController? next;
    try {
      next = VideoPlayerController.networkUrl(
        Uri.parse(episodes[epIndex].url),
      );
      await next.initialize();
      if (startMs > 0) {
        await next.seekTo(Duration(milliseconds: startMs));
      }
      await next.setLooping(false);
      next.addListener(_onTick);
      await next.play();
    } catch (e) {
      if (gen != _gen) return;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('第${epIndex + 1}集播放失败，可尝试切换选集')),
        );
      }
      return;
    }
    final player = next;
    if (player == null) return;
    if (gen != _gen || !mounted) {
      await player.dispose();
      return;
    }
    setState(() {
      _video = player;
      _followed = ShortDramaService.isFollowed(vod.vodId, _sourceApi);
    });
  }

  void _onTick() {
    final v = _video;
    if (v == null || !v.value.isInitialized) return;
    final pos = v.value.position.inMilliseconds;
    if ((pos - _lastPos).abs() >= 300) {
      _lastPos = pos;
      if (mounted) setState(() {});
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastSave > 5000 && _current < _list.length) {
      _lastSave = now;
      final vod = _list[_current];
      ShortDramaService.updateProgress(
        vodId: vod.vodId,
        sourceApi: _sourceApi,
        episodeIndex: _ep,
        positionMs: pos,
      );
    }
    final duration = v.value.duration.inMilliseconds;
    if (!_episodeFinished &&
        duration > 0 &&
        pos >= duration - 250 &&
        !v.value.isPlaying) {
      _episodeFinished = true;
      _nextEpisode();
    }
  }

  void _nextEpisode() {
    final vod = _list[_current];
    final episodes = _episodesOf(vod);
    if (_ep + 1 < episodes.length) {
      _playEpisode(_current, _ep + 1);
      return;
    }
    // 当前短剧播完，自动滑到下一部
    if (_current + 1 < _list.length && _pageCtrl.hasClients) {
      _pageCtrl.nextPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _togglePlay() {
    final v = _video;
    if (v == null) return;
    if (v.value.isPlaying) {
      v.pause();
    } else {
      v.play();
    }
    setState(() => _controls = true);
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _controls = false);
    });
  }

  Future<void> _toggleFollow() async {
    final vod = _list[_current];
    if (_followed) {
      await ShortDramaService.unfollow(vod.vodId, _sourceApi);
      if (mounted) {
        setState(() => _followed = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已取消追剧')),
        );
      }
    } else {
      await ShortDramaService.follow(
        vodId: vod.vodId,
        sourceApi: _sourceApi,
        vodName: vod.vodName,
        vodPic: vod.vodPic,
        remarks: vod.vodRemarks,
        episodeIndex: _ep,
        positionMs: _video?.value.position.inMilliseconds ?? 0,
      );
      if (mounted) {
        setState(() => _followed = true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已加入追剧，下次继续看')),
        );
      }
    }
  }

  Future<void> _showEpisodes() async {
    final vod = _list[_current];
    final episodes = _episodesOf(vod);
    if (episodes.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF15122B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  const Text('选集',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(width: 8),
                  Text('共${episodes.length}集',
                      style: const TextStyle(
                          color: GlassTheme.textMuted, fontSize: 12)),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close,
                        color: GlassTheme.textMuted, size: 20),
                  ),
                ],
              ),
            ),
            Flexible(
              child: GridView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 5,
                  childAspectRatio: 2.1,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemCount: episodes.length,
                itemBuilder: (_, i) {
                  final selected = i == _ep;
                  return GestureDetector(
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _playEpisode(_current, i);
                    },
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected
                            ? GlassTheme.accent.withValues(alpha: 0.28)
                            : GlassTheme.glassFill,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: selected
                              ? GlassTheme.accent
                              : GlassTheme.glassBorder,
                        ),
                      ),
                      child: Text(
                        episodes[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color:
                              selected ? Colors.white : GlassTheme.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _video?.dispose();
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: _loading
            ? const Center(
                child:
                    CircularProgressIndicator(color: GlassTheme.accent),
              )
            : _error.isNotEmpty
                ? _buildError()
                : _buildFeed(),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.movie_filter_outlined,
                size: 56, color: GlassTheme.textMuted),
            const SizedBox(height: 14),
            Text(_error,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white, fontSize: 14, height: 1.6)),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () {
                setState(() {
                  _loading = true;
                  _error = '';
                  _list.clear();
                  _epsCache.clear();
                  _page = 1;
                  _hasMore = true;
                });
                _bootstrap();
              },
              child: const Text('重试'),
            ),
            TextButton(
              onPressed: () => Get.back(),
              child: const Text('返回',
                  style: TextStyle(color: GlassTheme.accent)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeed() {
    return Stack(
      children: [
        PageView.builder(
          controller: _pageCtrl,
          scrollDirection: Axis.vertical,
          itemCount: _list.length,
          onPageChanged: (i) {
            setState(() {
              _current = i;
              _followed =
                  ShortDramaService.isFollowed(_list[i].vodId, _sourceApi);
            });
            _playDrama(i);
            if (i >= _list.length - 3) _loadMore();
          },
          itemBuilder: (_, i) => _buildPage(i),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: _buildTopBar(),
        ),
      ],
    );
  }

  Widget _buildTopBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.55),
            Colors.transparent,
          ],
        ),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Get.back(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded,
                color: Colors.white, size: 20),
          ),
          const Text('短剧',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1)),
          const SizedBox(width: 8),
          Text(_sourceName,
              style: const TextStyle(
                  color: GlassTheme.textMuted, fontSize: 11)),
          const Spacer(),
          GestureDetector(
            onTap: () => Get.to(() => const ShortDramaFollowPage()),
            child: GlassContainer(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              borderRadius: 18,
              child: Row(
                children: [
                  const Icon(Icons.bookmark_border_rounded,
                      color: GlassTheme.accent, size: 15),
                  const SizedBox(width: 4),
                  Text('追剧 ${ShortDramaService.count}',
                      style: const TextStyle(
                          color: GlassTheme.accent, fontSize: 11)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPage(int index) {
    final vod = _list[index];
    final active = index == _current && _video != null;
    final episodes = _episodesOf(vod);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (!active) return;
        if (_controls) {
          setState(() => _controls = false);
          _hideTimer?.cancel();
        } else {
          setState(() => _controls = true);
          _scheduleHide();
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(color: Colors.black),
          if (vod.vodPic.isNotEmpty)
            CachedNetworkImage(
              imageUrl: vod.vodPic,
              fit: BoxFit.cover,
              errorWidget: (_, _, _) => const SizedBox.shrink(),
            ),
          Container(color: Colors.black.withValues(alpha: active ? 0.15 : 0.45)),
          if (active)
            Center(
              child: AspectRatio(
                aspectRatio: _video!.value.aspectRatio,
                child: VideoPlayer(_video!),
              ),
            ),
          if (active && _video!.value.isBuffering)
            const Center(
              child: CircularProgressIndicator(color: GlassTheme.accent),
            )
          else if (active && !_video!.value.isPlaying && _controls)
            const Center(
              child: Icon(Icons.play_arrow_rounded,
                  size: 78, color: Colors.white70),
            ),
          if (!active && !_loading)
            const Center(
              child: Icon(Icons.play_circle_outline_rounded,
                  size: 64, color: Colors.white38),
            ),
          // 底部渐变
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 240,
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.82),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (active)
            Positioned(
              left: 16,
              right: 88,
              bottom: 36,
              child: _buildInfo(vod, episodes),
            ),
          Positioned(
            right: 10,
            bottom: 110,
            child: _buildActions(index, vod),
          ),
          if (active)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: VideoProgressIndicator(
                _video!,
                allowScrubbing: true,
                padding: const EdgeInsets.only(top: 2),
                colors: const VideoProgressColors(
                  playedColor: GlassTheme.accent,
                  bufferedColor: Colors.white30,
                  backgroundColor: Colors.white12,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInfo(VodInfo vod, List<PlayEpisode> episodes) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          vod.vodName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            if (vod.vodRemarks.isNotEmpty)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: GlassTheme.accent.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(vod.vodRemarks,
                    style: const TextStyle(
                        color: GlassTheme.accent, fontSize: 10)),
              ),
            const SizedBox(width: 8),
            if (episodes.isNotEmpty)
              Text(
                '第${_ep + 1}集 / 共${episodes.length}集',
                style: const TextStyle(
                    color: Colors.white70, fontSize: 11),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          vod.vodContent.isEmpty ? '上下滑动切换短剧' : '上下滑动切换短剧 · 点击画面暂停',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white54, fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildActions(int index, VodInfo vod) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _actionButton(
          icon: _followed ? Icons.star_rounded : Icons.star_border_rounded,
          color: _followed ? const Color(0xFFFFC94D) : Colors.white,
          label: _followed ? '已追' : '追剧',
          onTap: _toggleFollow,
        ),
        const SizedBox(height: 18),
        _actionButton(
          icon: Icons.video_library_outlined,
          color: Colors.white,
          label: '选集',
          onTap: _showEpisodes,
        ),
        const SizedBox(height: 18),
        _actionButton(
          icon: Icons.info_outline_rounded,
          color: Colors.white,
          label: '详情',
          onTap: () {
            final source = Get.isRegistered<HomeController>()
                ? Get.find<HomeController>().currentSource.value
                : AppConstants.defaultSources.first;
            Get.to(() => DetailPage(vod: vod, source: source));
          },
        ),
      ],
    );
  }

  Widget _actionButton({
    required IconData icon,
    required Color color,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white24),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(height: 4),
          Text(label,
              style: const TextStyle(color: Colors.white, fontSize: 10)),
        ],
      ),
    );
  }
}
