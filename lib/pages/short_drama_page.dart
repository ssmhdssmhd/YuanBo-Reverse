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

  /// 年份筛选（0 = 全部年份）与排序方式
  int _year = 0;
  bool _sortByTime = false;
  int _speedIndex = 0;
  final List<VdClass> _classes = [];
  static const List<double> _speeds = [1.0, 1.25, 1.5, 2.0];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _searchMode = false;
  bool _starting = false;
  bool _fastForward = false;
  String _error = '';
  String _sourceApi = '';
  String _sourceName = '';

  VideoPlayerController? _video;
  int _gen = 0;

  /// 列表代次：切换分类 / 重新加载后自增，用于丢弃迟到的旧分类响应
  int _listGen = 0;
  int _lastPos = -1;
  int _lastSave = 0;
  bool _followed = false;
  bool _episodeFinished = false;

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
    final listGen = ++_listGen;
    _classes.clear();
    await ShortDramaService.ensureLoaded();
    // 恢复上次的倍速与分类，避免每次进入都要重新选择
    _speedIndex = _speedIndexOf(await SettingsService.getShortDramaSpeed());
    final savedType = await SettingsService.getShortDramaType();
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
    // 用户已切换分类或重新加载时，丢弃这次分类结果
    if (listGen != _listGen || !mounted) return;
    for (final c in classes) {
      final name = c.typeName;
      if (name.contains('短剧') ||
          name.contains('爽剧') ||
          name.contains('漫剧') ||
          name.contains('真人剧')) {
        _classes.add(c);
      }
    }
    // 分类先渲染，内容加载期间也能看到分类 Tab 并高亮当前分类
    if (_classes.isEmpty) {
      // 没有独立短剧分类时，退回关键词搜索，尽量让用户仍能看短剧
      _searchMode = true;
      await _loadPage(listGen);
      return;
    }
    final target = _classes.firstWhere(
      (c) => c.typeId == savedType,
      orElse: () => _classes.first,
    );
    _typeId = target.typeId;
    if (mounted) setState(() {});
    await _loadPage(listGen);
  }

  /// 把持久化的倍速换算成倍速下标
  int _speedIndexOf(double speed) {
    final index = _speeds.indexWhere((s) => (s - speed).abs() < 0.01);
    return index < 0 ? 0 : index;
  }

  /// 切换短剧分类，重新加载并自动播放
  Future<void> _selectType(VdClass c) async {
    if (c.typeId == _typeId) return;
    await SettingsService.setShortDramaType(c.typeId);
    await _reload(typeId: c.typeId);
  }

  /// 按当前的分类 / 年份 / 排序重新加载列表并自动播放
  Future<void> _reload({int? typeId}) async {
    if (!mounted) return;
    final listGen = ++_listGen;
    final old = _video;
    _video = null;
    _gen++;
    // 列表换新前先归位，避免新条件沿用上一次的页码
    if (_pageCtrl.hasClients) _pageCtrl.jumpToPage(0);
    try {
      await old?.dispose();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      if (typeId != null && typeId > 0) {
        _typeId = typeId;
        _searchMode = false;
      }
      _list.clear();
      _epsCache.clear();
      _page = 1;
      _hasMore = true;
      _loading = true;
      _loadingMore = false;
      _error = '';
      _current = 0;
      _ep = 0;
      _starting = false;
      _fastForward = false;
      _lastPos = -1;
      _lastSave = 0;
      _episodeFinished = false;
    });
    await _loadPage(listGen);
  }

  Future<void> _loadPage(int listGen) async {
    final res = await _api.getVodList(
      typeId: _searchMode ? null : _typeId,
      page: _page,
      wd: _searchMode ? '短剧' : null,
      year: _year > 0 ? _year : null,
      sortByTime: _sortByTime,
    );
    // 请求期间用户已切换分类 / 重新加载：丢弃旧分类的数据，避免串分类
    if (listGen != _listGen || !mounted) return;
    if (!res.success || res.data == null) {
      setState(() {
        _loading = false;
        _error = res.msg.isEmpty ? '短剧加载失败，请稍后重试' : res.msg;
        _hasMore = false;
      });
      return;
    }
    final items = res.data!;
    setState(() {
      _list.addAll(items);
      _loading = false;
      _page++;
      _hasMore = (res.pageCount ?? 1) > _page;
    });
    if (_list.isEmpty) {
      setState(() => _error = '当前资源站暂未找到短剧，可切换资源站后重试');
      return;
    }
    var start = 0;
    if (widget.initialVodId != null) {
      final index = _list.indexWhere((e) => e.vodId == widget.initialVodId);
      if (index >= 0) start = index;
    }
    _current = start;
    // 列表重建后把 PageView 对齐到正在播放的短剧，避免画面与播放内容不一致
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageCtrl.hasClients) return;
      if (_pageCtrl.page?.round() != start) {
        _pageCtrl.jumpToPage(start);
      }
    });
    _playDrama(start);
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final listGen = _listGen;
    _loadingMore = true;
    final res = await _api.getVodList(
      typeId: _searchMode ? null : _typeId,
      page: _page,
      wd: _searchMode ? '短剧' : null,
      year: _year > 0 ? _year : null,
      sortByTime: _sortByTime,
    );
    // 分类已切换，丢弃上一个分类的下一页数据
    if (listGen != _listGen || !mounted) return;
    if (res.success && res.data != null) {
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
      final old = _video;
      _video = null;
      _gen++;
      try {
        await old?.dispose();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _current = index;
        _starting = false;
        _fastForward = false;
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
    // 分类切换 / 列表刷新后旧索引可能已失效，直接丢弃，避免播错剧
    if (dramaIndex < 0 || dramaIndex >= _list.length) return;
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
        _starting = true;
        _fastForward = false;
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
      await next.setPlaybackSpeed(_speeds[_speedIndex]);
      next.addListener(_onTick);
      await next.play();
    } catch (e) {
      if (gen != _gen) return;
      if (mounted) {
        setState(() => _starting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('第${epIndex + 1}集播放失败，可尝试切换选集')),
        );
      }
      return;
    }
    final player = next;
    if (player == null) {
      if (mounted) setState(() => _starting = false);
      return;
    }
    if (gen != _gen || !mounted) {
      await player.dispose();
      return;
    }
    setState(() {
      _video = player;
      _starting = false;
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
    if (_current < 0 || _current >= _list.length) return;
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
    setState(() {});
  }

  /// 长按画面临时 2 倍速，松手恢复用户选择的倍速
  void _startFastForward() {
    final v = _video;
    if (v == null || !v.value.isPlaying) return;
    _fastForward = true;
    v.setPlaybackSpeed(2.0);
    setState(() {});
  }

  void _stopFastForward() {
    if (!_fastForward) return;
    _fastForward = false;
    _video?.setPlaybackSpeed(_speeds[_speedIndex]);
    if (mounted) setState(() {});
  }

  String _formatTime(Duration d) {
    final total = d.inSeconds;
    String two(int v) => v.toString().padLeft(2, '0');
    if (total >= 3600) {
      return '${two(total ~/ 3600)}:${two(total % 3600 ~/ 60)}:${two(total % 60)}';
    }
    return '${two(total ~/ 60)}:${two(total % 60)}';
  }

  Future<void> _toggleFollow() async {
    if (_current < 0 || _current >= _list.length) return;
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
    if (_current < 0 || _current >= _list.length) return;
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
    // 离开短剧页时补存一次进度，避免每次都丢失最后几秒
    final v = _video;
    if (v != null && v.value.isInitialized && _current < _list.length) {
      ShortDramaService.updateProgress(
        vodId: _list[_current].vodId,
        sourceApi: _sourceApi,
        episodeIndex: _ep,
        positionMs: v.value.position.inMilliseconds,
      );
    }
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
            ? Column(
                children: [
                  if (_classes.isNotEmpty) _buildTopBar(),
                  const Expanded(
                    child: Center(
                      child:
                          CircularProgressIndicator(color: GlassTheme.accent),
                    ),
                  ),
                ],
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
                  _loadingMore = false;
                  _error = '';
                  _list.clear();
                  _epsCache.clear();
                  _classes.clear();
                  _searchMode = false;
                  _page = 1;
                  _hasMore = true;
                  _current = 0;
                  _ep = 0;
                  _starting = false;
                  _fastForward = false;
                  _lastPos = -1;
                  _lastSave = 0;
                  _episodeFinished = false;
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
            // 首帧也会回调一次，当前正在播放 / 正在起播时无需重复初始化
            if (i == _current && (_video != null || _starting)) return;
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
        if (_fastForward)
          Positioned.fill(
            child: IgnorePointer(
              child: Align(
                alignment: const Alignment(0, -0.55),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.fast_forward_rounded,
                          color: GlassTheme.accent, size: 16),
                      SizedBox(width: 5),
                      Text('2x 快进中',
                          style: TextStyle(color: Colors.white, fontSize: 11)),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTopBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 10, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.62),
            Colors.transparent,
          ],
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => Get.back(),
                icon: const Icon(Icons.arrow_back_ios_new_rounded,
                    color: Colors.white, size: 20),
              ),
              Text('第${_ep + 1}集',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600)),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  _sourceName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: GlassTheme.textMuted, fontSize: 11),
                ),
              ),
              const SizedBox(width: 8),
              _topAction(
                icon: Icons.speed_rounded,
                label: '${_speeds[_speedIndex]}x',
                onTap: _cycleSpeed,
              ),
              const SizedBox(width: 6),
              _topAction(
                icon: Icons.bookmark_border_rounded,
                label: '${ShortDramaService.count}',
                onTap: () => Get.to(() => const ShortDramaFollowPage()),
              ),
              const SizedBox(width: 6),
              _topAction(
                icon: Icons.format_list_bulleted_rounded,
                label: '选集',
                onTap: _showEpisodes,
              ),
            ],
          ),
          SizedBox(
            height: 34,
            child: Row(
              children: [
                Expanded(
                  child: _classes.isEmpty
                      ? const SizedBox.shrink()
                      : ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: _classes.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final c = _classes[i];
                            final selected = c.typeId == _typeId;
                            return GestureDetector(
                              onTap: () => _selectType(c),
                              child: Container(
                                alignment: Alignment.center,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 12),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? GlassTheme.accent.withValues(alpha: 0.22)
                                      : Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: selected
                                        ? GlassTheme.accent
                                        : Colors.white24,
                                  ),
                                ),
                                child: Text(
                                  c.typeName,
                                  style: TextStyle(
                                    color: selected
                                        ? GlassTheme.accent
                                        : Colors.white70,
                                    fontSize: 12,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 4, right: 10),
                  child: _buildFilterButton(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterButton() {
    final active = _year > 0 || _sortByTime;
    final label = _year > 0 ? '$_year' : '筛选';
    return GestureDetector(
      onTap: _openFilter,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active
              ? GlassTheme.accent.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: active ? GlassTheme.accent : Colors.white24,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.tune_rounded,
              size: 14,
              color: active ? GlassTheme.accent : Colors.white70,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: active ? GlassTheme.accent : Colors.white70,
                fontSize: 11,
                fontWeight: active ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<int> get _yearOptions => [
        for (var y = DateTime.now().year; y >= DateTime.now().year - 6; y--) y,
      ];

  /// 专业筛选面板：分类 / 年份 / 排序
  Future<void> _openFilter() async {
    var typeId = _typeId;
    var year = _year;
    var sortByTime = _sortByTime;
    final result = await showModalBottomSheet<_ShortDramaFilter>(
      context: context,
      backgroundColor: const Color(0xFF15122B),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.72,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('筛选',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(width: 8),
                      const Text('短剧',
                          style: TextStyle(
                              color: GlassTheme.textMuted, fontSize: 12)),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close,
                            color: GlassTheme.textMuted, size: 20),
                      ),
                    ],
                  ),
                  if (_classes.isNotEmpty) ...[
                    _filterSectionTitle('分类'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in _classes)
                          _filterChip(
                            c.typeName,
                            c.typeId == typeId,
                            () => setSheetState(() => typeId = c.typeId),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                  ],
                  _filterSectionTitle('年份'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _filterChip('全部', year == 0,
                          () => setSheetState(() => year = 0)),
                      for (final y in _yearOptions)
                        _filterChip('$y', year == y,
                            () => setSheetState(() => year = y)),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _filterSectionTitle('排序'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _filterChip('默认排序', !sortByTime,
                          () => setSheetState(() => sortByTime = false)),
                      _filterChip('最近更新', sortByTime,
                          () => setSheetState(() => sortByTime = true)),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => setSheetState(() {
                            if (_classes.isNotEmpty) {
                              typeId = _classes.first.typeId;
                            }
                            year = 0;
                            sortByTime = false;
                          }),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white70,
                            side: const BorderSide(color: Colors.white24),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          child: const Text('重置'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.of(ctx).pop(
                            _ShortDramaFilter(
                              typeId: typeId,
                              year: year,
                              sortByTime: sortByTime,
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: GlassTheme.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          child: const Text('查看结果'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (result == null) return;
    if (!mounted) return;
    final changed = result.typeId != _typeId ||
        result.year != _year ||
        result.sortByTime != _sortByTime;
    if (!changed) return;
    _year = result.year;
    _sortByTime = result.sortByTime;
    if (result.typeId != _typeId) {
      await SettingsService.setShortDramaType(result.typeId);
    }
    await _reload(typeId: result.typeId);
  }

  Widget _filterSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(title,
          style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600)),
    );
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? GlassTheme.accent.withValues(alpha: 0.18)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? GlassTheme.accent : Colors.white24,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? GlassTheme.accent : Colors.white70,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _topAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 14),
            const SizedBox(width: 3),
            Text(label,
                style: const TextStyle(color: Colors.white, fontSize: 11)),
          ],
        ),
      ),
    );
  }

  Future<void> _cycleSpeed() async {
    _speedIndex = (_speedIndex + 1) % _speeds.length;
    _video?.setPlaybackSpeed(_speeds[_speedIndex]);
    setState(() {});
    await SettingsService.setShortDramaSpeed(_speeds[_speedIndex]);
  }

  Widget _buildPage(int index) {
    final vod = _list[index];
    final isCurrent = index == _current;
    final active = isCurrent && _video != null;
    final episodes = _episodesOf(vod);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (!active) {
          _playDrama(index);
          return;
        }
        _togglePlay();
      },
      onLongPressStart: (_) => _startFastForward(),
      onLongPressEnd: (_) => _stopFastForward(),
      onLongPressCancel: _stopFastForward,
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
          if (isCurrent && _starting)
            const Center(
              child: CircularProgressIndicator(color: GlassTheme.accent),
            )
          else if (active && _video!.value.isBuffering)
            const Center(
              child: CircularProgressIndicator(color: GlassTheme.accent),
            )
          else if (active && !_video!.value.isPlaying)
            const Center(
              child: Icon(Icons.play_arrow_rounded,
                  size: 78, color: Colors.white70),
            ),
          if (!active && !_loading && !_starting)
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
              right: 82,
              bottom: 30,
              child: _buildInfo(vod, episodes),
            ),
          Positioned(
            right: 10,
            bottom: 150,
            child: _buildActions(index, vod),
          ),
          if (active)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
                    child: Row(
                      children: [
                        Text(
                          _formatTime(_video!.value.position),
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 10),
                        ),
                        const Spacer(),
                        Text(
                          _formatTime(_video!.value.duration),
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  VideoProgressIndicator(
                    _video!,
                    allowScrubbing: true,
                    padding: const EdgeInsets.only(top: 2),
                    colors: const VideoProgressColors(
                      playedColor: GlassTheme.accent,
                      bufferedColor: Colors.white30,
                      backgroundColor: Colors.white12,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInfo(VodInfo vod, List<PlayEpisode> episodes) {
    final epText = episodes.isEmpty
        ? ''
        : '第${_ep + 1}集 / 共${episodes.length}集';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: () => _openDetail(vod),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  vod.vodName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded,
                  color: Colors.white70, size: 18),
            ],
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
            if (vod.vodRemarks.isNotEmpty && epText.isNotEmpty)
              const SizedBox(width: 8),
            if (epText.isNotEmpty)
              Text(epText,
                  style: const TextStyle(
                      color: Colors.white70, fontSize: 11)),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '上下滑动切换',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white38, fontSize: 10),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        GestureDetector(
          onTap: _showEpisodes,
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white24),
            ),
            child: Row(
              children: [
                const Icon(Icons.video_library_outlined,
                    color: Colors.white, size: 17),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '选集 · ${vod.vodRemarks.isEmpty ? (episodes.isEmpty ? '' : '共${episodes.length}集') : vod.vodRemarks}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 12),
                  ),
                ),
                const Icon(Icons.keyboard_arrow_up_rounded,
                    color: Colors.white70, size: 20),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _openDetail(VodInfo vod) {
    final source = Get.isRegistered<HomeController>()
        ? Get.find<HomeController>().currentSource.value
        : AppConstants.defaultSources.first;
    Get.to(() => DetailPage(vod: vod, source: source));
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
          label: '简介',
          onTap: () => _openDetail(vod),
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

/// 短剧筛选条件（分类 / 年份 / 排序）
class _ShortDramaFilter {
  final int typeId;
  final int year;
  final bool sortByTime;

  const _ShortDramaFilter({
    required this.typeId,
    required this.year,
    required this.sortByTime,
  });
}
