// "Update available": the newest APK is the latest GitHub release (tag
// android-<versionName>, e.g. android-1.1.0, asset AvilonX.apk), the tag the
// android workflow publishes. It installs over this app (same signing key).
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

const _releases = 'https://api.github.com/repos/JMacailao/Mayma-Clocking/releases/latest';

class AppRelease {
  const AppRelease(this.version, this.versionName, this.apk);
  /// The version as one number (1.1.0 → 10100), for comparing.
  final int version;
  final String versionName;
  final String apk;
}

/// 1.1.0 → 10100 (null when it is not a version like 1.2.3).
int? versionNumber(String name) {
  final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(name.trim());
  if (m == null) return null;
  return int.parse(m[1]!) * 10000 + int.parse(m[2]!) * 100 + int.parse(m[3]!);
}

/// The release from GitHub's answer, or null when it is not an Android APK release.
AppRelease? parseRelease(Object? json) {
  if (json is! Map) return null;
  final match = RegExp(r'^android-(\d+\.\d+\.\d+)$').firstMatch('${json['tag_name'] ?? ''}');
  final assets = json['assets'] is List ? json['assets'] as List : const [];
  final asset = assets.whereType<Map>().where((a) => a['name'] == 'AvilonX.apk').firstOrNull;
  final url = '${asset?['browser_download_url'] ?? ''}';
  if (match == null || !url.startsWith('https://')) return null;
  return AppRelease(versionNumber(match[1]!)!, match[1]!, url);
}

/// A newer release than this app, or null (also when offline).
Future<AppRelease?> newerRelease() async {
  try {
    final info = await PackageInfo.fromPlatform();
    final installed = versionNumber(info.version) ?? 0;
    final response = await http.get(Uri.parse(_releases), headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) return null;
    final latest = parseRelease(jsonDecode(response.body));
    return latest != null && latest.version > installed ? latest : null;
  } catch (_) {
    return null;
  }
}
