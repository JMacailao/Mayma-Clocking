// Club screens' rules, kept apart from the screens so they can be tested:
// the race day ranking and finding a pigeon by NFC tag, sticker or ring
// (the same matching as the website's club Clocking page).
import 'format.dart';

/// One clocked pigeon on Race day.
class Arrival {
  Arrival({required this.entry, required this.clock, this.member, this.flightSeconds, this.speed, this.rank});
  final Map<String, dynamic> entry, clock;
  final Map<String, dynamic>? member;
  final double? flightSeconds, speed;
  int? rank;
}

/// The arrivals of a race, fastest first. Rejected clocks are not ranked.
List<Arrival> rankArrivals({
  required Map<String, dynamic> race,
  required List<Map<String, dynamic>> entries,
  required List<Map<String, dynamic>> clocks,
  required List<Map<String, dynamic>> members,
}) {
  final release = parseUtc(race['release_at_utc']);
  final list = <Arrival>[];
  for (final clock in clocks) {
    final entry = entries.where((e) => e['id'] == clock['race_entry_id'] && e['race_id'] == race['id']).firstOrNull;
    if (entry == null) continue;
    final at = parseUtc(clock['received_at_utc']);
    final seconds = release != null && at != null ? at.difference(release).inMilliseconds / 1000 : null;
    final distance = (entry['distance_m'] as num?)?.toDouble();
    final speed = seconds != null && seconds > 0 && distance != null ? distance * 60 / seconds : null;
    list.add(Arrival(entry: entry, clock: clock, member: members.where((m) => m['id'] == entry['member_id']).firstOrNull, flightSeconds: seconds, speed: speed));
  }
  list.sort((a, b) {
    final ra = a.clock['verification'] == 'rejected', rb = b.clock['verification'] == 'rejected';
    if (ra != rb) return ra ? 1 : -1;
    if (a.speed == null || b.speed == null) return a.speed == null ? (b.speed == null ? 0 : 1) : -1;
    return b.speed!.compareTo(a.speed!);
  });
  var n = 0;
  for (final a in list) {
    if (a.clock['verification'] != 'rejected' && a.speed != null) a.rank = ++n;
  }
  return list;
}

/// The entry for an NFC tag in the open races (optionally one race), or why not.
({Map<String, dynamic>? entry, String? problem}) findByTag(List<Map<String, dynamic>> openEntries, String uid, {int? raceId}) {
  final tag = normalizeNfcUid(uid);
  if (tag == null || tag.isEmpty) return (entry: null, problem: 'That is not a valid NFC tag ID.');
  final matches = openEntries.where((e) => e['nfc_tag'] == tag && (raceId == null || e['race_id'] == raceId)).toList();
  if (matches.isEmpty) return (entry: null, problem: 'Tag ${formatNfcUid(tag)} is not registered to a pigeon in ${raceId == null ? 'an open race' : 'this race'}.');
  if (matches.length > 1) return (entry: null, problem: 'Tag ${formatNfcUid(tag)} is entered in more than one open race. Choose the race first.');
  return (entry: matches.first, problem: null);
}

/// The entry for a sticker reference number or a ring number (optionally one race), or why not.
({Map<String, dynamic>? entry, String? problem}) findByCode(List<Map<String, dynamic>> openEntries, String code, {int? raceId}) {
  final key = code.trim().toUpperCase();
  if (key.isEmpty) return (entry: null, problem: 'Type or scan the sticker number or the ring number.');
  final inRace = openEntries.where((e) => raceId == null || e['race_id'] == raceId);
  final matches = inRace.where((e) => '${e['barcode'] ?? ''}'.toUpperCase() == key || '${e['pigeon_ring'] ?? ''}'.toUpperCase() == key).toList();
  if (matches.isEmpty) return (entry: null, problem: 'No pigeon with sticker or ring $key in ${raceId == null ? 'an open race' : 'this race'}.');
  if (matches.length > 1) return (entry: null, problem: '$key is entered in more than one open race. Choose the race first.');
  return (entry: matches.first, problem: null);
}
