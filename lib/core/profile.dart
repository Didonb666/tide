import 'package:flutter/foundation.dart';
import 'app_text.dart';

enum ProfileSource { paste, file, url }

enum LogVerdict { proxied, direct, rejected }

@immutable
class GroupInfo {
  const GroupInfo({
    required this.name,
    required this.kind,
    required this.now,
    required this.nodes,
  });

  final String name;
  final String kind;
  final String now;
  final List<String> nodes;
}

@immutable
class ProviderInfo {
  const ProviderInfo({
    required this.name,
    required this.behavior,
    required this.count,
    required this.updatedAt,
  });

  final String name;
  final String behavior;
  final int count;
  final DateTime updatedAt;
}

@immutable
class Profile {
  Profile({
    required this.id,
    required this.name,
    required this.source,
    this.rawYaml = '',
    this.avatarPath,
    required this.ruleCount,
    required this.updatedAt,
    required this.groupSummary,
    required this.groups,
    required this.rules,
    required this.providers,
    this.valid = true,
  });

  final String id;
  final String name;
  final ProfileSource source;
  final String rawYaml;

  /// 用户自定义的节点头像（本地文件绝对路径），为空时回落到默认头像图。
  final String? avatarPath;

  final int ruleCount;
  final DateTime updatedAt;
  final String groupSummary;
  final List<GroupInfo> groups;
  final List<String> rules;
  final List<ProviderInfo> providers;
  final bool valid;

  String get sourceLabel {
    switch (source) {
      case ProfileSource.paste:
        return tr('粘贴');
      case ProfileSource.file:
        return tr('文件');
      case ProfileSource.url:
        return tr('订阅');
    }
  }

  Profile copyWith({
    String? name,
    String? rawYaml,
    String? avatarPath,
    int? ruleCount,
    DateTime? updatedAt,
    String? groupSummary,
    List<GroupInfo>? groups,
    List<String>? rules,
    List<ProviderInfo>? providers,
    bool? valid,
  }) {
    return Profile(
      id: id,
      name: name ?? this.name,
      source: source,
      rawYaml: rawYaml ?? this.rawYaml,
      avatarPath: avatarPath ?? this.avatarPath,
      ruleCount: ruleCount ?? this.ruleCount,
      updatedAt: updatedAt ?? this.updatedAt,
      groupSummary: groupSummary ?? this.groupSummary,
      groups: groups ?? this.groups,
      rules: rules ?? this.rules,
      providers: providers ?? this.providers,
      valid: valid ?? this.valid,
    );
  }
}

@immutable
class LogEntry {
  const LogEntry({
    required this.id,
    required this.host,
    required this.outbound,
    required this.rule,
    required this.bytes,
    required this.time,
    required this.verdict,
  });

  final int id;
  final String host;
  final String outbound;
  final String rule;
  final int bytes;
  final DateTime time;
  final LogVerdict verdict;
}

int estimateRuleCount(String yaml) {
  var count = 0;
  var inRules = false;

  for (final String raw in yaml.split('\n')) {
    final String line = raw.replaceAll('\r', '');
    final String trimmed = line.trimLeft();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;

    final bool topLevel = !line.startsWith(' ') && !line.startsWith('\t');
    if (topLevel) {
      inRules = trimmed.startsWith('rules:');
      if (inRules && trimmed.contains('[')) {
        count += ','.allMatches(trimmed).length + 1;
      }
      continue;
    }

    if (inRules && trimmed.startsWith('- ')) count += 1;
  }

  return count;
}

const String kBuiltinVlessConfig = '''
mixed-port: 7890
allow-lan: false
mode: rule
log-level: info
ipv6: true
find-process-mode: off
# 关键：禁止内核启动时去 GitHub 下载 geo 数据库（平板上会一直卡在“连接中”）
geo-auto-update: false
geodata-mode: false

dns:
  enable: true
  ipv6: false
  # XHTTP/REALITY 只走 TCP，UDP 53 转发不通 -> 用 DoH（TCP 443）解析
  enhanced-mode: fake-ip
  fake-ip-range: 198.18.0.1/16
  fake-ip-filter:
    - "*.lan"
    - "*.local"
    - "+.msftconnecttest.com"
    - "+.msftncsi.com"
  nameserver:
    - https://dns.alidns.com/dns-query
    - https://doh.pub/dns-query
  fallback:
    - https://dns.google/dns-query
    - https://cloudflare-dns.com/dns-query

proxies:
  - name: "Geto-XHTTP-443"
    type: vless
    server: 64.83.18.132
    port: 443
    uuid: 9d3ca8bd-b2a6-4d9e-a1e4-9d32b4bf94e8
    network: xhttp
    udp: true
    tls: true
    servername: aws.amazon.com
    client-fingerprint: chrome
    reality-opts:
      public-key: EnT3cF7L9zk2Bldu2dMuDBmRV1JOp_QCeFgEEkDJGUs
      short-id: "1f81"
    xhttp-opts:
      path: /heiyukeji
      mode: auto
      extra:
        xPaddingBytes: "100-1000"
        scMaxEachPostBytes: "1000000"

proxy-groups:
  - name: "PROXY"
    type: select
    proxies:
      - "Geto-XHTTP-443"

rules:
  - MATCH,PROXY
''';

List<Profile> buildMockProfiles() {
  final DateTime now = DateTime.now();

  return <Profile>[
    Profile(
      id: 'p-builtin',
      name: tr('内置专线'),
      source: ProfileSource.paste,
      rawYaml: kBuiltinVlessConfig,
      ruleCount: 1,
      updatedAt: now,
      groupSummary: 'PROXY · Geto-Reality-61494',
      groups: const <GroupInfo>[
        GroupInfo(
          name: 'PROXY',
          kind: 'select',
          now: 'Geto-Reality-61494',
          nodes: <String>['Geto-Reality-61494'],
        ),
      ],
      rules: const <String>['MATCH,PROXY'],
      providers: const <ProviderInfo>[],
    ),
  ];
}
