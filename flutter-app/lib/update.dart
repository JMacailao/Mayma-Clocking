// "Update available": the newest APK is the latest GitHub release (tag
// android-1.0.<versionCode>, asset AvilonX.apk), same as the website's check
// (assets/js/android-app.js). It installs over this app (same signing key).
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

const _releases = 'https://api.github.com/repos/JMacailao/Mayma-Clocking/releases/latest';

class AppRelease {
  const AppRelease(this.versionCode, this.versionName, this.apk);
  final int versionCode;
  final String versionName;
  final String apk;
}

/// The release from GitHub's answer, or null when it is not an Android APK release.
AppRelease? parseRelease(Object? json) {
  if (json is! Map) return null;
  final match = RegExp(r'^android-1\.0\.(\d+)$').firstMatch('${json['tag_name'] ?? ''}');
  final assets = json['assets'] is List ? json['assets'] as List : const [];
  final asset = assets.whereType<Map>().where((a) => a['name'] == 'AvilonX.apk').firstOrNull;
  final url = '${asset?['browser_download_url'] ?? ''}';
  if (match == null || !url.startsWith('https://')) return null;
  return AppRelease(int.parse(match[1]!), '1.0.${match[1]}', url);
}

/// A newer release than this app, or null (also when offline).
Future<AppRelease?> newerRelease() async {
  try {
    final info = await PackageInfo.fromPlatform();
    final installed = int.tryParse(info.buildNumber) ?? 0;
    final response = await http.get(Uri.parse(_releases), headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) return null;
    final latest = parseRelease(jsonDecode(response.body));
    return latest != null && latest.versionCode > installed ? latest : null;
  } catch (_) {
    return null;
  }
}
