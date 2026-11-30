// Small formatting helpers, the same rules as the website (assets/js/shared.js,
// assets/js/nfc.js). Times are shown in Philippine time (UTC+8, no daylight saving).
import 'package:intl/intl.dart';

const _ph = Duration(hours: 8);

/// Database times come as UTC, often without a zone ("2026-11-30T05:30:55").
DateTime? parseUtc(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim().replaceFirst(' ', 'T');
  if (text.isEmpty) return null;
  final hasZone = RegExp(r'([zZ]|[+-]\d\d:?\d\d)$').hasMatch(text);
  return DateTime.tryParse(hasZone ? text : '${text}Z')?.toUtc();
}

DateTime toPh(DateTime utc) => utc.toUtc().add(_ph);

/// "Nov 30, 2026, 1:30:55 PM"
String phDateTime(Object? value, {bool seconds = true}) {
  final at = parseUtc(value);
  if (at == null) return '—';
  return DateFormat(seconds ? 'MMM d, y, h:mm:ss a' : 'MMM d, y, h:mm a', 'en_US').format(toPh(at));
}

/// "1:30:55 PM"
String phTime(Object? value) {
  final at = parseUtc(value);
  return at == null ? '—' : DateFormat('h:mm:ss a', 'en_US').format(toPh(at));
}

/// Today's date in the Philippines as YYYY-MM-DD.
String phToday([DateTime? now]) => DateFormat('yyyy-MM-dd').format(toPh(now ?? DateTime.now().toUtc()));

/// 5455 seconds → "01:30:55"
String flightTime(Object? seconds) {
  final s = seconds == null ? null : num.tryParse(seconds.toString());
  if (s == null || s < 0) return '—';
  final t = s.round();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t ~/ 3600)}:${two(t % 3600 ~/ 60)}:${two(t % 60)}';
}

/// 1000.9234 → "1,000.923"
String speed(Object? value) {
  final v = value == null ? null : num.tryParse(value.toString());
  return v == null ? '—' : NumberFormat('#,##0.###', 'en_US').format(v);
}

/// 91000 metres → "91.00 km"
String km(Object? metres) {
  final v = metres == null ? null : num.tryParse(metres.toString());
  return v == null ? '—' : '${(v / 1000).toStringAsFixed(2)} km';
}

/// Same rules as public.normalize_nfc_uid(): uppercase hex with no separators,
/// 8, 14 or 20 characters. '' when blank, null when it is not a tag ID.
String? normalizeNfcUid(String? value) {
  final uid = (value ?? '').replaceAll(RegExp(r'[\s:-]'), '').toUpperCase();
  if (uid.isEmpty) return '';
  return RegExp(r'^[0-9A-F]+$').hasMatch(uid) && const [8, 14, 20].contains(uid.length) ? uid : null;
}

/// Tag bytes from the phone's NFC → "04A2B3C4".
String uidFromBytes(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

/// "04A2B3C4" → "04:A2:B3:C4"
String formatNfcUid(String uid) =>
    RegExp(r'.{1,2}').allMatches(uid).map((m) => m.group(0)).join(':');
