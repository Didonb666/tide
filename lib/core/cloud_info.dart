import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:path_provider/path_provider.dart';

import 'license/license_api.dart';

/// 云公告 / 云更新：从授权服务器拉取，失败时静默回退到内置内容。
class CloudInfo {
  CloudInfo._();

  static Map<String, String>? announcement;
  static Map<String, String>? version;

  static Future<Map<String, dynamic>?> _get(String path) async {
    final Uri uri = Uri.parse('$kLicenseApiBase$path');
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4)
      ..badCertificateCallback = (X509Certificate _, String __, int ___) =>
          kLicenseRelaxedTls;
    try {
      final HttpClientRequest req = await client.getUrl(uri);
      final HttpClientResponse res = await req.close().timeout(
            const Duration(seconds: 6),
          );
      if (res.statusCode != 200) return null;
      final String body = await res.transform(utf8.decoder).join();
      final Object? json = jsonDecode(body);
      return json is Map<String, dynamic> ? json : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 拉取云公告（title / body），失败返回 null。
  static Future<Map<String, String>?> loadAnnouncement() async {
    final Map<String, dynamic>? json = await _get('/api/announcement');
    if (json == null) return announcement;
    final String body = (json['body'] ?? '').toString();
    final String title = (json['title'] ?? '公告').toString();
    if (body.trim().isEmpty) return null;
    announcement = <String, String>{'title': title, 'body': body};
    return announcement;
  }

  /// 下载新 APK 到缓存目录，返回本地路径（失败返回 null）。
  static Future<String?> downloadApk() async {
    final String url = version?['url'] ?? '';
    if (url.isEmpty) return null;
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..badCertificateCallback = (X509Certificate _, String __, int ___) =>
          kLicenseRelaxedTls;
    try {
      final HttpClientRequest req = await client.getUrl(Uri.parse(url));
      final HttpClientResponse res = await req.close();
      if (res.statusCode != 200) return null;
      final Directory dir = await getTemporaryDirectory();
      final File out = File('${dir.path}/fstool_update.apk');
      final IOSink sink = out.openWrite();
      await res.forEach(sink.add);
      await sink.flush();
      await sink.close();
      return out.path;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 调起系统安装界面。
  static Future<bool> installApk(String path) async {
    try {
      final bool? ok = await const MethodChannel('fstool/display')
          .invokeMethod<bool>('installApk', <String, String>{'path': path});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 拉取版本信息，返回「有更新时的 latest 版本号」，否则 null。
  static Future<String?> checkUpdate(String current) async {
    final Map<String, dynamic>? json = await _get('/api/version');
    if (json == null) return null;
    final String latest = (json['latest'] ?? '').toString();
    if (latest.isEmpty) return null;
    version = <String, String>{
      'latest': latest,
      'notes': (json['notes'] ?? '').toString(),
      'url': (json['url'] ?? '').toString(),
    };
    return latest != current ? latest : null;
  }
}
