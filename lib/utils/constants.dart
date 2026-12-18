/// 全局常量
class AppConstants {
  static const String appName = '沫兮源播';
  static const String packageName = 'com.moxi.yuanbo';

  /// 仓库中的视频源配置文件（App 自动同步，用户无需手动维护）
  static const String sourceConfigPath = 'zyz.txt';

  /// 内置兜底视频源（MacCMS V10 协议）
  /// 均为实测可用的接口，资源站失效时 App 会自动切换到这里
  static const List<VideoSource> defaultSources = [
    VideoSource(
      name: '无尽资源',
      api: 'https://api.wujinapi.me/api.php/provide/vod/',
    ),
    VideoSource(
      name: '豪华资源',
      api: 'https://haohuazy.com/api.php/provide/vod/',
    ),
    VideoSource(
      name: '无水印资源',
      api: 'https://api.wsyzy.net/api.php/provide/vod/',
    ),
    VideoSource(
      name: '芒果TV',
      api: 'https://caiji.mgzyapi.com/api.php/provide/vod/',
    ),
  ];

  /// GitHub 仓库（用于更新检查与资源同步）
  static const String githubRepo = 'ssmhdssmhd/YuanBo-Reverse';
  static const String githubApi = 'https://api.github.com/repos/$githubRepo/releases/latest';
  static const String githubRaw =
      'https://raw.githubusercontent.com/$githubRepo/main/$sourceConfigPath';
  static const String releasePage = 'https://github.com/$githubRepo/releases/latest';

  /// 更新检查接口（国内镜像优先，最后直连）
  static const List<String> releaseApiUrls = [
    'https://gh-proxy.com/$githubApi',
    'https://gh.api.99988866.xyz/$githubApi',
    'https://mirror.ghproxy.com/$githubApi',
    githubApi,
  ];

  /// GitHub 国内镜像加速（用于下载 APK）
  static const List<String> githubMirrors = [
    'https://gh-proxy.com/',
    'https://mirror.ghproxy.com/',
    'https://gh.api.99988866.xyz/',
    'https://ghproxy.net/',
  ];

  /// 视频源配置地址（依次尝试）
  /// 优先可用性最好的代理与直连（内容最新），jsDelivr 放在最后兜底，
  /// 并带时间戳参数尽量避开 CDN 缓存
  static List<String> sourceConfigUrls() {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return [
      'https://gh-proxy.com/$githubRaw?t=$ts',
      'https://ghproxy.net/$githubRaw?t=$ts',
      'https://gh.api.99988866.xyz/$githubRaw?t=$ts',
      'https://mirror.ghproxy.com/$githubRaw?t=$ts',
      '$githubRaw?t=$ts',
      'https://fastly.jsdelivr.net/gh/$githubRepo@main/$sourceConfigPath?t=$ts',
      'https://cdn.jsdelivr.net/gh/$githubRepo@main/$sourceConfigPath?t=$ts',
    ];
  }

  /// 首页公告文件（sygg.txt）与默认公告
  static const String announcementPath = 'sygg.txt';
  static const String announcementRaw =
      'https://raw.githubusercontent.com/$githubRepo/main/$announcementPath';

  /// 公告加速地址（带时间戳避开 CDN 缓存）
  static List<String> announcementUrls() {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return [
      'https://fastly.jsdelivr.net/gh/$githubRepo@main/$announcementPath?t=$ts',
      'https://cdn.jsdelivr.net/gh/$githubRepo@main/$announcementPath?t=$ts',
      'https://gh-proxy.com/$announcementRaw?t=$ts',
      'https://ghproxy.net/$announcementRaw?t=$ts',
      '$announcementRaw?t=$ts',
    ];
  }
  static const String defaultAnnouncement = '📢公告\n'
      '本软件为内测版本，仅限内测使用，专人维护。\n'
      '开发者：射手沫蝴蝶\n'
      '致敬朋友：梁哥';

  /// JSON 解析接口配置文件（仓库 jiexi.json）
  static const String parseConfigPath = 'jiexi.json';
  static const String parseConfigRaw =
      'https://raw.githubusercontent.com/$githubRepo/main/$parseConfigPath';

  /// 解析配置加速地址（带时间戳避开 CDN 缓存）
  static List<String> parseConfigUrls() {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return [
      'https://gh-proxy.com/$parseConfigRaw?t=$ts',
      'https://ghproxy.net/$parseConfigRaw?t=$ts',
      'https://gh.api.99988866.xyz/$parseConfigRaw?t=$ts',
      'https://mirror.ghproxy.com/$parseConfigRaw?t=$ts',
      '$parseConfigRaw?t=$ts',
      'https://fastly.jsdelivr.net/gh/$githubRepo@main/$parseConfigPath?t=$ts',
    ];
  }

  /// 网页播放接口配置文件（仓库 webplay.json）
  static const String webPlayConfigPath = 'webplay.json';
  static const String webPlayConfigRaw =
      'https://raw.githubusercontent.com/$githubRepo/main/$webPlayConfigPath';

  static List<String> webPlayConfigUrls() {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return [
      'https://gh-proxy.com/$webPlayConfigRaw?t=$ts',
      'https://ghproxy.net/$webPlayConfigRaw?t=$ts',
      'https://gh.api.99988866.xyz/$webPlayConfigRaw?t=$ts',
      'https://mirror.ghproxy.com/$webPlayConfigRaw?t=$ts',
      '$webPlayConfigRaw?t=$ts',
      'https://fastly.jsdelivr.net/gh/$githubRepo@main/$webPlayConfigPath?t=$ts',
    ];
  }

  /// 版本更新公告文件（gxgg.txt，每次版本发布时更新）
  static const String updateNoticePath = 'gxgg.txt';
  static const String updateNoticeRaw =
      'https://raw.githubusercontent.com/$githubRepo/main/$updateNoticePath';

  static List<String> updateNoticeUrls() {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return [
      'https://gh-proxy.com/$updateNoticeRaw?t=$ts',
      'https://ghproxy.net/$updateNoticeRaw?t=$ts',
      'https://gh.api.99988866.xyz/$updateNoticeRaw?t=$ts',
      'https://mirror.ghproxy.com/$updateNoticeRaw?t=$ts',
      '$updateNoticeRaw?t=$ts',
      'https://fastly.jsdelivr.net/gh/$githubRepo@main/$updateNoticePath?t=$ts',
    ];
  }

  /// 直链媒体地址（含常见流媒体 / 视频文件后缀）
  static final RegExp mediaUrlPattern = RegExp(
    r'\.(m3u8|m3u|mp4|m4s|m4v|flv|mkv|avi|ts|mov|webm|wmv|mpg|mpeg|3gp|f4v|m4a|mp3|aac)(\?|#|$)',
    caseSensitive: false,
  );

  /// 需要解析的官方视频站播放页（QQ / 爱奇艺 / 优酷 / 芒果TV / 哔哩哔哩）
  ///
  /// 只匹配网页播放路径；CDN、API 等直链/接口地址不算平台页。
  static final RegExp platformPagePattern = RegExp(
    r'^(?:https?:)?//(?:'
    r'(?:m\.)?v\.qq\.com/(?:x|cover|detail|page)/'
    r'|(?:www\.|m\.)?iqiyi\.com/(?:v_|a_|w_|v/|album|dianying)'
    r'|(?:v\.|www\.|m\.)?youku\.com/(?:v_show|video|albums?)/'
    r'|(?:www\.|m\.|w\.)?mgtv\.com/(?:b|h|v)/'
    r'|(?:www\.|m\.)?bilibili\.com/(?:video|bangumi|anime|list)/'
    r'|b23\.tv/[A-Za-z0-9]+'
    r')',
    caseSensitive: false,
  );

  /// 是否为需要 JSON 解析的平台视频页
  static bool isPlatformPage(String url) =>
      !mediaUrlPattern.hasMatch(url) && platformPagePattern.hasMatch(url);

  /// 是否为可直接播放的媒体直链（m3u8 / mp4 等）
  static bool isDirectMedia(String url) =>
      url.startsWith('http') && mediaUrlPattern.hasMatch(url);

  /// 是否为需要交给网页播放接口的普通网页地址
  ///
  /// 既不是媒体直链，也不是 QQ / 爱奇艺等平台播放页。
  static bool isWebPage(String url) =>
      url.startsWith('http') &&
      !isDirectMedia(url) &&
      !platformPagePattern.hasMatch(url);
}

/// 视频源
class VideoSource {
  final String name;
  final String api;

  const VideoSource({required this.name, required this.api});

  factory VideoSource.fromJson(Map<String, dynamic> json) => VideoSource(
        name: json['name']?.toString() ?? '',
        api: json['api']?.toString() ?? '',
      );

  /// 解析 zyz.txt 中的一行
  ///
  /// 兼容以下写法（名称与地址之间可用 `|`、`,`、`;` 或中文全角分隔符）：
  /// - `名称|https://...`
  /// - `名称,https://...`
  /// - `名称;https://...`
  /// - `名称|https://...;名称|https://...`（一行多个资源站）
  static List<VideoSource> parseLine(String raw) {
    var line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) return const [];
    line = line.replaceAll('，', ',').replaceAll('；', ';');

    final result = <VideoSource>[];
    String? pendingName;
    for (final token in line.split(RegExp(r'[|,;]'))) {
      final value = token.trim();
      if (value.isEmpty) continue;
      if (value.startsWith('http')) {
        final api = value.replaceAll(RegExp(r'[|,;]+$'), '');
        final name = pendingName;
        if (name != null &&
            name.isNotEmpty &&
            api.startsWith('http') &&
            !result.contains(VideoSource(name: name, api: api))) {
          result.add(VideoSource(name: name, api: api));
        }
        pendingName = null;
      } else {
        pendingName = value;
      }
    }
    return result;
  }

  Map<String, dynamic> toJson() => {'name': name, 'api': api};

  @override
  bool operator ==(Object other) =>
      other is VideoSource && other.name == name && other.api == api;

  @override
  int get hashCode => Object.hash(name, api);
}
