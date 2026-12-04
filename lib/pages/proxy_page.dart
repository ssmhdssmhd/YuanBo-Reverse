import 'package:flutter/material.dart';
import 'package:yuanbo/services/proxy_service.dart';
import 'package:yuanbo/theme/glass_theme.dart';
import 'package:yuanbo/widgets/glass_card.dart';

/// 网络代理：免费节点抓取、测速排序、分场景启用
class ProxyPage extends StatefulWidget {
  const ProxyPage({super.key});

  @override
  State<ProxyPage> createState() => _ProxyPageState();
}

class _ProxyPageState extends State<ProxyPage> {
  final ProxyService _svc = ProxyService.instance;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _svc.addListener(_refresh);
    if (_svc.nodes.isEmpty && !_svc.loading) {
      _svc.fetchNodes();
    }
  }

  @override
  void dispose() {
    _svc.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _toggleProxy(bool value) async {
    setState(() => _busy = true);
    if (value) {
      final ok = await _svc.startProxy();
      if (!ok && mounted) {
        _toast(_svc.error ?? '启动代理失败');
      }
    } else {
      await _svc.stopProxy();
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _selectNode(ProxyNode node) async {
    setState(() => _busy = true);
    await _svc.selectNode(node);
    if (mounted) setState(() => _busy = false);
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF2A2648),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F0C29),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('网络代理',
            style: TextStyle(color: Colors.white, fontSize: 17)),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Container(
        decoration:
            const BoxDecoration(gradient: GlassTheme.backgroundGradient),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(
                  children: [
                    _buildStatusCard(),
                    const SizedBox(height: 10),
                    _buildScopeCard(),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Text(
                          '节点列表（${_svc.nodes.length}）',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: _svc.loading
                              ? null
                              : () => _svc.fetchNodes(),
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('刷新', style: TextStyle(fontSize: 12)),
                        ),
                        TextButton.icon(
                          onPressed:
                              _svc.testing || _svc.nodes.isEmpty
                                  ? null
                                  : () => _svc.testAll(),
                          icon: const Icon(Icons.speed_rounded, size: 16),
                          label: Text(
                            _svc.testing
                                ? '测速 ${_svc.testedCount}/${_svc.nodes.length}'
                                : '一键测速',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_svc.loading)
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: GlassTheme.accent,
                  backgroundColor: Colors.white12,
                ),
              Expanded(child: _buildNodeList()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusCard() {
    final node = _svc.selectedNode;
    final name = node?.name ??
        (_svc.selectedLink?.isNotEmpty == true ? '已保存节点' : '未选择节点');
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: GlassTheme.primary.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              _svc.running ? Icons.shield_rounded : Icons.shield_outlined,
              color: GlassTheme.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _svc.running ? '代理已启用' : '代理未启用',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  _busy ? '处理中…' : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: GlassTheme.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
          if (_busy)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: GlassTheme.accent),
            )
          else
            Switch(
              value: _svc.running,
              activeColor: GlassTheme.primary,
              onChanged: _toggleProxy,
            ),
        ],
      ),
    );
  }

  Widget _buildScopeCard() {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('作用范围',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          const Text('可分别控制哪些流量走代理，修改立即生效',
              style: TextStyle(color: GlassTheme.textMuted, fontSize: 11)),
          _scopeTile('接口请求', '资源站、搜索、解析接口', _svc.apiScope,
              _svc.setApiScope),
          _scopeTile('视频播放', 'm3u8 / mp4 播放流量（仅 MPV 播放器）',
              _svc.videoScope, _svc.setVideoScope),
          _scopeTile('内置网页', '壁纸、放松一下、官网等 WebView', _svc.webScope,
              _svc.setWebScope),
        ],
      ),
    );
  }

  Widget _scopeTile(String title, String subtitle, bool value,
      Future<void> Function(bool) onChanged) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      value: value,
      activeColor: GlassTheme.primary,
      title: Text(title,
          style: const TextStyle(color: Colors.white, fontSize: 13)),
      subtitle: Text(subtitle,
          style:
              const TextStyle(color: GlassTheme.textMuted, fontSize: 10.5)),
      onChanged: (v) => onChanged(v),
    );
  }

  Widget _buildNodeList() {
    if (_svc.error != null && _svc.nodes.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _svc.error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: GlassTheme.textMuted, fontSize: 12),
          ),
        ),
      );
    }
    if (_svc.nodes.isEmpty) {
      return const Center(
        child: Text(
          '正在获取免费节点…',
          style: TextStyle(color: GlassTheme.textMuted, fontSize: 12),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      itemCount: _svc.nodes.length,
      itemBuilder: (context, index) {
        final node = _svc.nodes[index];
        final selected = node.link == _svc.selectedLink;
        final delay = node.delayMs;
        final delayColor = delay == null
            ? GlassTheme.textMuted
            : delay < 200
                ? const Color(0xFF5EF2A0)
                : delay < 500
                    ? const Color(0xFFFFD166)
                    : const Color(0xFFFF7A7A);
        return GlassCard(
          margin: const EdgeInsets.only(bottom: 8),
          padding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          onTap: _busy ? null : () => _selectNode(node),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.lan_outlined,
                size: 18,
                color: selected ? GlassTheme.primary : GlassTheme.textMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white, fontSize: 12.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${node.type} · ${node.delayLabel}',
                      style: TextStyle(color: delayColor, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              if (node.tested && delay != null)
                Text('$delay ms',
                    style: TextStyle(color: delayColor, fontSize: 11)),
            ],
          ),
        );
      },
    );
  }
}
