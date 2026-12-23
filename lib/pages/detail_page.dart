import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:yuanbo/models/vod.dart';
import 'package:yuanbo/pages/home_page.dart';
import 'package:yuanbo/pages/player_page.dart';
import 'package:yuanbo/pages/settings_page.dart';
import 'package:yuanbo/services/api_service.dart';
import 'package:yuanbo/services/parse_service.dart';
import 'package:yuanbo/services/settings_service.dart';
import 'package:yuanbo/services/web_play_service.dart';
import 'package:yuanbo/theme/glass_theme.dart';
import 'package:yuanbo/utils/constants.dart';
import 'package:yuanbo/utils/harmony_filter.dart';
import 'package:yuanbo/utils/text_utils.dart';
import 'package:yuanbo/widgets/glass_card.dart';

class DetailPage extends StatefulWidget {
  final VodInfo vod;

  /// 结果所属资源站；为空时使用首页当前资源站。
  /// 必须显式绑定，避免不同资源站同 ID 指向不同影片导致详情错乱。
  final VideoSource? source;

  const DetailPage({super.key, required this.vod, this.source});

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  final api = ApiService();
  VodInfo? _detail;
  bool _loading = true;
  VideoSource _source = AppConstants.defaultSources.first;

  @override
  void initState() {
    super.initState();
    final fallback = Get.isRegistered<HomeController>()
        ? Get.find<HomeController>().currentSource.value
        : AppConstants.defaultSources.first;
    _source = widget.source ?? fallback;
    api.setSource(_source);
    _loadDetail();
  }

  /// 归一化片名，用于校验详情接口返回的是不是同一部影片
  static String _normalize(String name) {
    return name
        .toLowerCase()
        .replaceAll(RegExp(r'[\s《》〈〉:：·,，.。!！?？、\-_（）()]'), '');
  }

  Future<void> _loadDetail() async {
    final expected = _normalize(widget.vod.vodName);
    var detail = await api.getVodDetail(widget.vod.vodId);
    if (detail != null && _normalize(detail.vodName) != expected) {
      // 该资源站没有此 ID，或同 ID 指向了别的影片：按片名重新精确匹配
      final res = await api.getVodList(wd: widget.vod.vodName, page: 1);
      VodInfo? matched;
      for (final item in res.data ?? const <VodInfo>[]) {
        if (_normalize(item.vodName) == expected) {
          matched = item;
          break;
        }
      }
      detail = matched;
    }
    if (detail == null) {
      // 无法对齐时保留搜索结果的原始信息，绝不展示其它影片
      detail = widget.vod;
    }
    if (mounted) {
      setState(() {
        _detail = detail;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final vod = _detail ?? widget.vod;
    if (HarmonyFilter.blockedVod(vod)) {
      return _buildBlockedPage();
    }
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: GlassTheme.backgroundGradient),
        child: CustomScrollView(
          slivers: [
            _buildHeader(vod),
            SliverToBoxAdapter(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(
                        child: CircularProgressIndicator(color: GlassTheme.accent),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildInfo(vod),
                        if (TextUtils.cleanHtml(vod.vodContent).isNotEmpty)
                          _buildContent(vod),
                        ..._buildPlayLines(vod),
                        const SizedBox(height: 40),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// 净网模式命中分类时的提示页
  Widget _buildBlockedPage() {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: GlassTheme.backgroundGradient),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.shield_outlined,
                      size: 64, color: GlassTheme.accent),
                  const SizedBox(height: 18),
                  const Text('该内容已被净网模式屏蔽',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  const Text(
                    '净网模式按分类过滤成人内容，可在设置中调整需要过滤的分类',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: GlassTheme.textMuted,
                        fontSize: 13,
                        height: 1.6),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: () => Get.back(),
                    child: const Text('返回'),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => Get.to(() => const SettingsPage()),
                    child: const Text('去设置',
                        style: TextStyle(color: GlassTheme.accent)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(VodInfo vod) {
    return SliverAppBar(
      expandedHeight: 320,
      pinned: true,
      backgroundColor: Colors.transparent,
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            if (vod.vodPic.isNotEmpty)
              CachedNetworkImage(
                imageUrl: vod.vodPic,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) =>
                    Container(color: GlassTheme.glassFill),
              )
            else
              Container(color: GlassTheme.glassFill),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    const Color(0xFF0F0C29).withValues(alpha: 0.6),
                    const Color(0xFF0F0C29),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfo(VodInfo vod) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (vod.vodPic.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: CachedNetworkImage(
                imageUrl: vod.vodPic,
                width: 100,
                height: 140,
                fit: BoxFit.cover,
              ),
            ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  vod.vodName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                if (vod.vodRemarks.isNotEmpty)
                  Text(
                    vod.vodRemarks,
                    style: const TextStyle(color: GlassTheme.accent, fontSize: 13),
                  ),
                const SizedBox(height: 8),
                _metaRow('年份', vod.vodYear),
                _metaRow('地区', vod.vodArea),
                _metaRow('语言', vod.vodLang),
                if (vod.vodScore.isNotEmpty) _metaRow('评分', vod.vodScore),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaRow(String label, String value) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Text(label,
                style: const TextStyle(color: GlassTheme.textMuted, fontSize: 12)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(color: GlassTheme.textSecondary, fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(VodInfo vod) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('剧情简介',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(
              TextUtils.cleanHtml(vod.vodContent),
              style: const TextStyle(color: GlassTheme.textSecondary, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildPlayLines(VodInfo vod) {
    final lines = vod.playLines;
    if (lines.isEmpty) {
      return [
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('暂无播放源',
              style: TextStyle(color: GlassTheme.textMuted)),
        ),
      ];
    }
    return lines.asMap().entries.map((entry) {
      final line = entry.value;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: GlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '播放线路：${line.name}（${line.episodes.length}集）',
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _showPlayParams(vod, line),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.tune,
                        size: 14, color: GlassTheme.accent),
                    label: const Text(
                      '播放参数',
                      style: TextStyle(color: GlassTheme.accent, fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: line.episodes.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final ep = line.episodes[i];
                    return ActionChip(
                      label: Text(ep.name),
                      backgroundColor: GlassTheme.glassFill,
                      labelStyle: const TextStyle(
                          color: GlassTheme.textSecondary, fontSize: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: const BorderSide(color: GlassTheme.glassBorder),
                      ),
                      onPressed: () {
                        // 平台播放页提前解析，播放页打开时直接命中结果
                        if (ParseService.needsParse(ep.url)) {
                          unawaited(ParseService.resolve(ep.url));
                        }
                        Get.to(() => PlayerPage(
                              episode: ep,
                              episodes: line.episodes,
                              lineName: line.name,
                              vodName: vod.vodName,
                              vodId: vod.vodId,
                              vodPic: vod.vodPic,
                              source: widget.source,
                              episodeIndex: i,
                            ));
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    }).toList();
  }

  /// 播放参数（测试用）：展示当前线路每一集的来源类型与链接
  void _showPlayParams(VodInfo vod, PlayLine line) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1E1B3A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _PlayParamsSheet(
        vod: vod,
        line: line,
        sourceName: _source.name,
      ),
    );
  }
}

/// 播放参数面板：原始链接、来源类型、解析直链与网页播放地址均可复制
class _PlayParamsSheet extends StatefulWidget {
  const _PlayParamsSheet({
    required this.vod,
    required this.line,
    required this.sourceName,
  });

  final VodInfo vod;
  final PlayLine line;
  final String sourceName;

  @override
  State<_PlayParamsSheet> createState() => _PlayParamsSheetState();
}

class _PlayParamsSheetState extends State<_PlayParamsSheet> {
  final Map<int, String?> _parsed = {};
  final Set<int> _parsing = {};

  @override
  void initState() {
    super.initState();
    Future.wait([ParseService.load(), WebPlayService.load()]).then((_) {
      if (mounted) setState(() {});
    });
  }

  String get _playerLabel {
    switch (SettingsService.currentPlayerStyle) {
      case SettingsService.playerV4:
        return 'MPV（libmpv 内核）';
      case SettingsService.playerBili:
        return '哔哩哔哩版（ExoPlayer）';
      case SettingsService.playerV3:
        return '专业版（ExoPlayer）';
      default:
        return '简洁版（ExoPlayer）';
    }
  }

  String get _parseLabel {
    if (ParseService.count == 0) return '未配置';
    final selected = ParseService.selectedApi;
    return selected == null
        ? '自动（${ParseService.count} 个接口并发）'
        : selected.name;
  }

  String get _webLabel => WebPlayService.count == 0
      ? '未配置'
      : '${WebPlayService.count} 个（自动选最快）';

  ({String label, Color color}) _kind(String url) {
    if (AppConstants.isDirectMedia(url)) {
      return (label: '直链', color: GlassTheme.accent);
    }
    if (AppConstants.isPlatformPage(url)) {
      return (label: '平台解析', color: const Color(0xFFFFC46B));
    }
    return (label: '网页播放', color: const Color(0xFF9BE7FF));
  }

  String _webUrl(String pageUrl) {
    final api = WebPlayService.defaultApi;
    return api == null ? '' : WebPlayService.buildUrl(api, pageUrl);
  }

  Future<void> _copy(String text, String tip) async {
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _toast(tip);
  }

  Future<void> _parse(int index, String url) async {
    setState(() => _parsing.add(index));
    final result = await ParseService.resolve(url, noCache: true);
    if (!mounted) return;
    setState(() {
      _parsing.remove(index);
      _parsed[index] = result;
    });
    if (result == null) _toast('解析失败，请检查解析接口');
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF2A2648),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.78,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 6, 4),
              child: Row(
                children: [
                  const Text('播放参数',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold)),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Get.back(),
                    icon: const Icon(Icons.close,
                        color: GlassTheme.textMuted, size: 20),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                children: [
                  _paramRow(
                      '影片', '${widget.vod.vodName}（ID ${widget.vod.vodId}）'),
                  _paramRow('资源站', widget.sourceName),
                  _paramRow('线路', widget.line.name),
                  _paramRow('播放器', _playerLabel),
                  _paramRow('解析接口', _parseLabel),
                  _paramRow('网页接口', _webLabel),
                ],
              ),
            ),
            const Divider(color: Colors.white12, height: 1),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(top: 10, bottom: 16),
                itemCount: widget.line.episodes.length,
                itemBuilder: (_, i) =>
                    _episodeCard(i, widget.line.episodes[i]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _paramRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 62,
            child: Text(label,
                style: const TextStyle(
                    color: GlassTheme.textMuted, fontSize: 12)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(
                    color: GlassTheme.textSecondary, fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _episodeCard(int index, PlayEpisode episode) {
    final kind = _kind(episode.url);
    final parsed = _parsed[index];
    final webUrl = kind.label == '网页播放' ? _webUrl(episode.url) : '';
    final parsing = _parsing.contains(index);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: GlassTheme.glassFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: GlassTheme.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      episode.name,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600),
                    ),
                    if (episode.originalName != null &&
                        episode.originalName!.isNotEmpty &&
                        episode.originalName != episode.name)
                      Text(
                        '源站：${episode.originalName}',
                        style: const TextStyle(
                            color: GlassTheme.textMuted, fontSize: 10),
                      ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: kind.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  kind.label,
                  style: TextStyle(color: kind.color, fontSize: 10),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SelectableText(
            episode.url,
            maxLines: 3,
            style: const TextStyle(
                color: GlassTheme.textSecondary, fontSize: 11, height: 1.4),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 2,
            children: [
              _action('复制链接', () => _copy(episode.url, '原始链接已复制')),
              if (kind.label == '平台解析')
                _action(
                  parsing ? '解析中…' : '解析测试',
                  parsing ? null : () => _parse(index, episode.url),
                ),
              if (parsed != null && parsed.isNotEmpty)
                _action('复制直链', () => _copy(parsed, '解析直链已复制')),
              if (webUrl.isNotEmpty)
                _action('复制网页播放地址', () => _copy(webUrl, '网页播放地址已复制')),
            ],
          ),
          if (parsed != null) ...[
            const SizedBox(height: 6),
            SelectableText(
              parsed.isEmpty ? '解析失败：未获取到可播放直链' : parsed,
              style: TextStyle(
                color: parsed.isEmpty ? Colors.redAccent : GlassTheme.accent,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _action(String label, VoidCallback? onTap) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        minimumSize: const Size(0, 28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: GlassTheme.accent,
      ),
      child: Text(label, style: const TextStyle(fontSize: 11)),
    );
  }
}
