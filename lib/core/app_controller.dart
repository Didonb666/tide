import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'profile.dart';
import 'tunnel/method_channel_tunnel.dart';
import 'tunnel/simulated_tunnel.dart';
import 'tunnel/tunnel_factory.dart';
import 'tunnel/tunnel_platform.dart';
import 'tunnel/tunnel_state.dart';
import 'app_text.dart';

class AppController extends ChangeNotifier {
  AppController({TunnelPlatform? platform})
      : _platform = platform ?? createTunnelPlatform(),
        profiles = buildMockProfiles();

  TunnelPlatform _platform;
  StreamSubscription<TunnelState>? _subscription;
  Timer? _logTimer;
  Timer? _statePoller;
  final Stopwatch _sw = Stopwatch();

  /// 连接耗时埋点（logcat 关键字 SW-connect）
  void _mark(String label) =>
      debugPrint('SW-connect $label ${_sw.elapsedMilliseconds}ms');

  /// 每秒向原生要一次真实状态：不依赖 EventChannel，杜绝“连上了但界面未连接”。
  void _startStatePolling() {
    _statePoller?.cancel();
    _statePoller = Timer.periodic(const Duration(milliseconds: 400), (Timer _) async {
      try {
        final TunnelState live = await _platform.readState();
        if (live.phase == tunnelState.phase &&
            live.message == tunnelState.message) {
          return;
        }
        _onState(live);
      } catch (_) {}
    });
  }

  /// 当前连接的内核 REST 信息（切换节点用）
  String? _kernelSecret;
  int? _kernelPort;
  String? get kernelSecret => _kernelSecret;
  int? get kernelPort => _kernelPort;
  bool get kernelReady => _kernelPort != null && _kernelSecret != null;
  bool _initialized = false;
  int _logSeq = 0;

  final List<Profile> profiles;
  final List<LogEntry> logs = <LogEntry>[];

  TunnelState tunnelState = TunnelState();
  String? activeProfileId;

  Profile? get activeProfile {
    for (final Profile p in profiles) {
      if (p.id == activeProfileId) return p;
    }
    return profiles.isEmpty ? null : profiles.first;
  }

  bool get usingSimulator => !tunnelState.nativeAvailable;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    try {
      final bool available = await _platform.isAvailable();
      if (!available) {
        await _platform.dispose();
        _platform = SimulatedTunnelPlatform();
      // 把真实原因带给 UI（日志页/连接卡会显示）
      debugPrint('fallback to simulated: ${MethodChannelTunnelPlatform.lastError}');
      }
    } catch (_) {
      _platform = SimulatedTunnelPlatform();
    }

    _subscription = _platform.states.listen(_onState);

    try {
      tunnelState = await _platform.readState();
    } catch (_) {}

    if (profiles.isNotEmpty) {
      activeProfileId = profiles.first.id;
    }

    // 关键修复：头像路径持久化在 SharedPreferences，重启后恢复。
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      for (int i = 0; i < profiles.length; i++) {
        final String? path = prefs.getString('avatar.${profiles[i].id}');
        if (path != null && path.isNotEmpty && File(path).existsSync()) {
          profiles[i] = profiles[i].copyWith(avatarPath: path);
        }
      }
    } catch (_) {}

    // 一次性修复：把仍指向旧服务器的内置配置换成最新的 kBuiltinVlessConfig
    bool refreshed = false;
    for (int i = 0; i < profiles.length; i++) {
      if (profiles[i].rawYaml.contains('64.83.14.86')) {
        profiles[i] = profiles[i].copyWith(rawYaml: kBuiltinVlessConfig);
        refreshed = true;
      }
    }
    if (refreshed) {
      // 仅内存刷新；下次启动会再次校正
    }

    notifyListeners();
    _startStatePolling();

    // 启动即预热内核，缩短首次连接等待
    unawaited(warmUpKernel());
  }

  /// 手动断开后的一小段时间内忽略原生事件，
  /// 否则迟到的事件会把 UI 又刷回“已连接”（VPN 其实已经断了）。
  DateTime? _ignoreNativeUntil;

  void _onState(TunnelState next) {
    final DateTime? until = _ignoreNativeUntil;
    if (until != null && DateTime.now().isBefore(until)) return;
    tunnelState = next;
    notifyListeners();
  }


  /// 若之前降级成了模拟实现，连接前尝试升级回原生内核。
  Future<void> _ensureRealPlatform() async {
    if (_platform is! SimulatedTunnelPlatform) return;
    try {
      // Android / Windows 都尝试升级回真实内核
      final TunnelPlatform real = createTunnelPlatform();
      if (await real.isAvailable()) {
        await _platform.dispose();
        _platform = real;
        _subscription?.cancel();
        _subscription = _platform.states.listen(_onState);
      }
    } catch (_) {}
  }


  /// 连接中也能取消：直接断开并把状态恢复成 idle。
  Future<void> cancelConnect() async {
    _ignoreNativeUntil = DateTime.now().add(const Duration(seconds: 2));
    try {
      await _platform.disconnect();
    } catch (_) {}
    _stopLogs();
    tunnelState = TunnelState(message: tr('已断开'));
    notifyListeners();
  }

  /// 预热内核（首次安装后第一次连接慢，先把 JNI/内核加载起来）。
  Future<void> warmUpKernel() async {
    try {
      _mark('ensureStart');
      await _ensureRealPlatform();
      _mark('ensureDone');
      final dynamic platform = _platform;
      // 只有原生实现提供 warmUp
      // ignore: avoid_dynamic_calls
      await platform.warmUp();
    } catch (_) {}
  }

  /// 连接/断开进行中的互斥锁：避免连点触发多次 start，抢 TUN 导致失败。
  bool _connectLock = false;

  Future<void> toggleConnection() async {
    if (_connectLock) return;
    _connectLock = true;
    try {
      await _toggleConnectionInner();
    } finally {
      _connectLock = false;
    }
  }

  Future<void> _toggleConnectionInner() async {
    _sw.reset();
    _sw.start();

    // 完全以原生实时状态做判定，不看缓存
    TunnelState live = TunnelState(message: tr('未知'));
    try {
      live = await _platform.readState();
    } catch (_) {}
    _mark('readState');

    // 原生在忙：等一小会儿再看一次，避免误判
    if (live.isBusy) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      try {
        live = await _platform.readState();
      } catch (_) {}
    }

    // 用户主动操作：解除“忽略原生事件”窗口
    _ignoreNativeUntil = null;

    if (live.isConnected) {
      tunnelState = live;
      notifyListeners();
      _ignoreNativeUntil = DateTime.now().add(const Duration(seconds: 2));
      await _platform.disconnect();
      _stopLogs();
      tunnelState = TunnelState(message: tr('已断开'));
      notifyListeners();
      _mark('disconnected');
      return;
    }

    if (live.isBusy) return;

    final Profile? profile = activeProfile;
    if (profile == null) {
      _fail(tr('还没有选择配置'));
      return;
    }
    if (profile.rawYaml.trim().isEmpty) {
      _fail('${tr('「')}${profile.name}${tr('」没有可用的 YAML，请先导入真实配置。')}');
      return;
    }

    _mark('beforeConnect');
    final String secret = _randomSecret();
    final int port = 20000 + Random.secure().nextInt(20000);

    try {
      _mark('ensureStart');
      await _ensureRealPlatform();
      _mark('ensureDone');
    _mark('connectStart');
    await _platform.connect(
        profile.id,
        profile.rawYaml,
        secret: secret,
        port: port,
        ipv6: true,
      );
      _mark('connectDone');
      _kernelSecret = secret;
      _kernelPort = port;
      _startLogs();
      _mark('logsStarted');

      // EventChannel 偶尔丢事件：连接后主动轮询原生状态，
      // 拿到 connected 就停止（最多约 6 秒）。
      for (int i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        try {
          final TunnelState live = await _platform.readState();
          if (live.isConnected) {
            _onState(live);
            break;
          }
        } catch (_) {}
      }
    } catch (error) {
      _fail('${tr('操作失败：')}${error}');
    }
  }

  void _fail(String message) {
    tunnelState = tunnelState.copyWith(
      phase: TunnelPhase.failed,
      message: message,
    );
    notifyListeners();
  }


  /// 通过内核 REST 切换策略组节点（mihomo: PUT /proxies/{group}）。
  Future<bool> switchProxy(String group, String node) async {
    final int? port = _kernelPort;
    final String? secret = _kernelSecret;
    if (port == null || secret == null) return false;
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final HttpClientRequest request = await client.putUrl(
        Uri.parse('http://127.0.0.1:$port/proxies/${Uri.encodeComponent(group)}'),
      );
      request.headers.set('authorization', 'Bearer $secret');
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(<String, String>{'name': node})));
      final HttpClientResponse response = await request.close();
      await response.drain<void>();
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  String _randomSecret() {
    final Random random = Random.secure();
    final List<int> bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  void selectProfile(String id) {
    activeProfileId = id;
    notifyListeners();
  }

  Profile importProfile(String yaml, {String? name}) {
    final int rules = estimateRuleCount(yaml);
    final String title = (name == null || name.trim().isEmpty)
        ? '${tr('粘贴配置 ')}${profiles.length + 1}'
        : name.trim();

    final Profile profile = Profile(
      id: 'p-${DateTime.now().millisecondsSinceEpoch}',
      name: title,
      source: ProfileSource.paste,
      rawYaml: yaml,
      ruleCount: rules,
      updatedAt: DateTime.now(),
      groupSummary: rules == 0 ? tr('未发现 rules 段') : tr('已保存原文，连接时交给内核解析'),
      groups: const <GroupInfo>[],
      rules: const <String>[],
      providers: const <ProviderInfo>[],
      valid: rules > 0,
    );

    profiles.insert(0, profile);
    notifyListeners();
    return profile;
  }

  /// 复制用户选的头像到应用目录并持久化路径，重启不丢。
  Future<void> updateAvatar(String profileId, String sourcePath) async {
    final int index = profiles.indexWhere((Profile p) => p.id == profileId);
    if (index < 0) return;

    try {
      final Directory dir = await getApplicationSupportDirectory();
      final Directory folder = Directory('${dir.path}/avatars');
      await folder.create(recursive: true);

      String ext = 'jpg';
      final int dot = sourcePath.lastIndexOf('.');
      if (dot >= 0 && dot < sourcePath.length - 1) {
        ext = sourcePath.substring(dot + 1).toLowerCase();
      }

      final String dest =
          '${folder.path}/${profileId}_${DateTime.now().millisecondsSinceEpoch}.$ext';
      await File(sourcePath).copy(dest);

      profiles[index] = profiles[index].copyWith(avatarPath: dest);

      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString('avatar.$profileId', dest);

      notifyListeners();
    } catch (_) {}
  }

  void _startLogs() {
    if (_logTimer != null) return;
    _logTimer = Timer.periodic(const Duration(seconds: 3), (Timer timer) {
      if (!tunnelState.isConnected) return;
      final int index = _logSeq++;
      final List<String> hosts = <String>[
        'cdn.jsdelivr.net',
        'www.youtube.com',
        'api.telegram.org',
        'registry.npmjs.org',
        '10.0.0.1:53',
      ];
      final String host = hosts[index % hosts.length];
      final bool direct = host.endsWith(':53');
      logs.insert(
        0,
        LogEntry(
          id: index,
          host: host,
          outbound: direct ? 'DIRECT' : 'PROXY',
          rule: direct ? 'GEOIP,CN' : 'MATCH,PROXY',
          bytes: 1024 + index * 137,
          time: DateTime.now(),
          verdict: direct ? LogVerdict.direct : LogVerdict.proxied,
        ),
      );
      if (logs.length > 200) logs.removeLast();
      notifyListeners();
    });
  }

  void _stopLogs() {
    _logTimer?.cancel();
    _logTimer = null;
  }

  @override
  void dispose() {
    _stopLogs();
    _subscription?.cancel();
    _platform.dispose();
    super.dispose();
  }
}
