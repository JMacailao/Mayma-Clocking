// Every call the app makes to Supabase, the same functions and tables the
// website uses (so the database rules apply exactly as on the website).
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

SupabaseClient get db => Supabase.instance.client;

/// A message people can read, from any Supabase or network error.
String errorText(Object error) {
  if (error is AuthException) {
    return RegExp(r'invalid login|invalid_credentials', caseSensitive: false).hasMatch(error.message)
        ? 'Wrong username or password.'
        : error.message;
  }
  if (error is PostgrestException) return error.message;
  final text = error.toString();
  if (RegExp(r'SocketException|Failed host lookup|ClientException', caseSensitive: false).hasMatch(text)) {
    return 'No internet connection. Check your connection and try again.';
  }
  return text.replaceFirst(RegExp(r'^Exception: '), '');
}

class Profile {
  Profile({required this.id, required this.role, this.memberId, this.clubId, this.username = ''});
  final String id;
  final String role;
  final int? memberId;
  final int? clubId;
  final String username;
  bool get isMember => role == 'member';
  bool get isAdmin => role == 'admin';
  bool get isStaff => role == 'staff';
  /// Club administrator or staff: the club screens.
  bool get isClubTeam => isAdmin || isStaff;
  /// The Super Admin works only on the website.
  bool get isSuperAdmin => role == 'superadmin';

  static Profile fromRow(Map<String, dynamic> row) => Profile(
        id: row['id'] as String,
        role: (row['role'] ?? '') as String,
        memberId: (row['member_id'] as num?)?.toInt(),
        clubId: (row['club_id'] as num?)?.toInt(),
        username: (row['username'] ?? '') as String,
      );
}

class Api {
  // ---- Account --------------------------------------------------------------------
  static Future<void> signIn(String username, String password) async {
    await db.auth.signInWithPassword(email: loginEmail(username), password: password);
  }

  static Future<void> signOut() async {
    try {
      await db.rpc('release_account_device', params: {'p_device_id': await deviceId()});
    } catch (_) {/* not set up, or offline */}
    await db.auth.signOut();
  }

  static Future<Profile?> profile() async {
    final user = db.auth.currentUser;
    if (user == null) return null;
    final row = await db.from('app_profiles').select('id,role,member_id,club_id,username,is_active').eq('id', user.id).maybeSingle();
    if (row == null || row['is_active'] == false) return null;
    return Profile.fromRow(row);
  }

  static Future<String?> clubName(int? clubId) async {
    if (clubId == null) return null;
    final row = await db.from('clubs').select('name').eq('id', clubId).maybeSingle();
    return row?['name'] as String?;
  }

  static Future<void> changePassword(String password) async {
    await db.auth.updateUser(UserAttributes(password: password));
  }

  // ---- One device per account (Club settings → One device per account) -----------
  static Future<String> deviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('avilonx.deviceId');
    if (id == null) {
      final r = Random.secure();
      id = 'app-${List.generate(16, (_) => r.nextInt(16).toRadixString(16)).join()}';
      await prefs.setString('avilonx.deviceId', id);
    }
    return id;
  }

  /// 'ok', or {'status':'other_device','device_label':...} when another device holds the account.
  static Future<Map<String, dynamic>> claimDevice({bool force = false}) async {
    try {
      final data = await db.rpc('claim_account_device',
          params: {'p_device_id': await deviceId(), 'p_device_label': 'AvilonX app on Android', 'p_force': force});
      return data is Map<String, dynamic> ? data : {'status': 'ok'};
    } catch (_) {
      return {'status': 'ok'}; // the setting is not set up: never block
    }
  }

  // ---- Member data ------------------------------------------------------------------
  /// The member's records in every club switched On (falls back to the first club).
  static Future<List<int>> myMemberIds(Profile p) async {
    try {
      final data = await db.rpc('current_member_ids');
      if (data is List) return data.map((e) => (e as num).toInt()).toList();
    } catch (_) {/* older database */}
    return p.memberId == null ? [] : [p.memberId!];
  }

  static Future<Map<String, dynamic>?> member(int id) =>
      db.from('members').select('id,member_no,full_name,loft_name,phone,address,club_id').eq('id', id).maybeSingle();

  static Future<List<Map<String, dynamic>>> openRaces() async =>
      List<Map<String, dynamic>>.from(await db.from('races').select('id,name,club_id,release_location,status,release_at_utc,end_date,requires_show_up').eq('status', 'open').order('id', ascending: false));

  static Future<List<Map<String, dynamic>>> racesByIds(List<int> ids) async => ids.isEmpty
      ? []
      : List<Map<String, dynamic>>.from(await db.from('races').select('id,name,club_id,release_location,status,release_at_utc,end_date,requires_show_up').inFilter('id', ids));

  static Future<List<Map<String, dynamic>>> entries(List<int> memberIds) async => memberIds.isEmpty
      ? []
      : List<Map<String, dynamic>>.from(await db.from('race_entries').select('id,race_id,member_id,pigeon_ring,distance_m,remarks').inFilter('member_id', memberIds));

  static Future<List<Map<String, dynamic>>> clocks(List<int> entryIds) async => entryIds.isEmpty
      ? []
      : List<Map<String, dynamic>>.from(await db.from('clock_events').select('id,race_entry_id,pigeon_ring,received_at_utc,source,verification').inFilter('race_entry_id', entryIds).order('received_at_utc', ascending: false));

  // ---- Clocking -----------------------------------------------------------------------
  /// Sticker: the server finds the race from the sticker (sticker-auto-race.sql).
  static Future<Map<String, dynamic>> clockSticker(String code) async =>
      Map<String, dynamic>.from(await db.rpc('submit_member_sticker_clock', params: {'p_code': code.trim()}) as Map);

  /// NFC tag (from the phone's NFC or a reader).
  static Future<Map<String, dynamic>> clockTag(String uid, {int? raceId}) async =>
      Map<String, dynamic>.from(await db.rpc('submit_member_nfc_clock', params: {'p_tag': uid, 'p_race_id': raceId}) as Map);

  /// Every sticker code this member sent and NFC tag they tapped, clocked or not
  /// (sticker-log.sql, nfc-log.sql).
  static Future<List<Map<String, dynamic>>> stickerLog() async => List<Map<String, dynamic>>.from(
      await db.from('member_sticker_log').select('*').order('created_at', ascending: false).limit(500));

  // ---- Club (administrator and staff) ---------------------------------------------
  /// Closed by the Super Admin: {is_closed, closed_reason, club_name}.
  static Future<Map<String, dynamic>> clubAccountStatus() async {
    try {
      final data = await db.rpc('club_account_status');
      return data is Map ? Map<String, dynamic>.from(data) : {'is_closed': false};
    } catch (_) {
      return {'is_closed': false};
    }
  }

  /// The club's entries in the given races (the database shows only this club's).
  static Future<List<Map<String, dynamic>>> raceEntries(List<int> raceIds) async => raceIds.isEmpty
      ? []
      : List<Map<String, dynamic>>.from(await db
          .from('race_entries')
          .select('id,race_id,member_id,pigeon_ring,barcode,nfc_tag,distance_m,remarks')
          .inFilter('race_id', raceIds));

  static Future<List<Map<String, dynamic>>> clubMembers() async =>
      List<Map<String, dynamic>>.from(await db.from('members').select('id,member_no,full_name,loft_name,phone').order('full_name'));

  /// Clock a pigeon for a member (admin_record_clock): server time, provisional.
  static Future<Map<String, dynamic>> adminRecordClock(int entryId) async =>
      Map<String, dynamic>.from(await db.rpc('admin_record_clock', params: {'p_entry_id': entryId}) as Map);

  // ---- Public results ----------------------------------------------------------------
  static Future<List<Map<String, dynamic>>> resultClubs() async =>
      List<Map<String, dynamic>>.from(await db.rpc('public_result_clubs') as List);

  static Future<List<Map<String, dynamic>>> results(int clubId, String date) async =>
      List<Map<String, dynamic>>.from(await db.rpc('public_race_results', params: {'p_club_id': clubId, 'p_race_date': date}) as List);

  // ---- My clubs (member-clubs.sql) ---------------------------------------------------
  static Future<Map<String, dynamic>> myClubs() async =>
      Map<String, dynamic>.from(await db.rpc('member_my_clubs') as Map);

  static Future<void> setClubOn(int clubId, bool on) =>
      db.rpc('member_set_club_on', params: {'p_club_id': clubId, 'p_on': on});
}
