// Club → Race day: one open race at a time. Release and flying time, birds
// clocked of entered, and the live arrivals (fastest first). Refreshes every
// 20 seconds while the screen is open.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../../club_logic.dart';
import '../../format.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

class RaceDayScreen extends StatefulWidget {
  const RaceDayScreen({super.key, this.club});
  final String? club;

  @override
  State<RaceDayScreen> createState() => _RaceDayScreenState();
}

class _RaceDayScreenState extends State<RaceDayScreen> {
  List<Map<String, dynamic>> _races = [], _entries = [], _clocks = [], _members = [];
  int? _raceId;
  String? _error;
  bool _loading = true;
  DateTime? _updated;
  Timer? _refresh, _tick;

  @override
  void initState() {
    super.initState();
    _load();
    _refresh = Timer.periodic(const Duration(seconds: 20), (_) => _load(quiet: true));
    _tick = Timer.periodic(const Duration(seconds: 1), (_) { if (mounted) setState(() {}); });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) setState(() => _loading = true);
    try {
      final races = await Api.openRaces();
      final ids = races.map((r) => (r['id'] as num).toInt()).toList();
      final results = await Future.wait([Api.raceEntries(ids), Api.clubMembers()]);
      final entries = results[0];
      final clocks = await Api.clocks(entries.map((e) => (e['id'] as num).toInt()).toList());
      if (!mounted) return;
      setState(() {
        _races = races;
        _entries = entries;
        _members = results[1];
        _clocks = clocks;
        if (_raceId == null || !ids.contains(_raceId)) _raceId = ids.isEmpty ? null : ids.first;
        _error = null;
        _updated = DateTime.now();
      });
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _since(DateTime from) {
    final d = DateTime.now().toUtc().difference(from);
    if (d.isNegative) return 'Release in ${_span(-d)}';
    return 'Flying ${_span(d)}';
  }

  String _span(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final race = _races.where((r) => r['id'] == _raceId).firstOrNull;
    final entered = race == null ? 0 : _entries.where((e) => e['race_id'] == race['id']).length;
    final arrivals = race == null ? <Arrival>[] : rankArrivals(race: race, entries: _entries, clocks: _clocks, members: _members);
    final release = parseUtc(race?['release_at_utc']);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: EdgeInsets.zero, children: [
        AvHeader(title: 'Race day', club: widget.club, pigeon: 'pigeon-curious'),
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_error != null) ...[Note(_error!, kind: NoteKind.bad), const SizedBox(height: 12)],
            if (_loading && _races.isEmpty)
              const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
            else if (_races.isEmpty)
              const Note('No race is open right now. Open a race on Race schedules (website).')
            else ...[
              DropdownButtonFormField<int>(
                key: const Key('race-day-race'),
                initialValue: _raceId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Race', prefixIcon: Icon(Icons.emoji_events_outlined)),
                items: [for (final r in _races) DropdownMenuItem(value: (r['id'] as num).toInt(), child: Text('${r['name']} · ${r['release_location'] ?? ''}', overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setState(() => _raceId = v),
              ),
              const SizedBox(height: 12),
              Row(children: [
                _stat('Status', release == null ? 'Release not set' : _since(release), icon: Icons.timer_outlined),
                const SizedBox(width: 10),
                _stat('Clocked', '${arrivals.where((a) => a.clock['verification'] != 'rejected').length} / $entered', icon: Icons.flag_outlined),
              ]),
              const SizedBox(height: 8),
              Text(
                'Released ${release == null ? '—' : phDateTime(race!['release_at_utc'], seconds: false)}${_updated == null ? '' : ' · updated ${phTime(_updated!.toUtc().toIso8601String())}'}',
                style: const TextStyle(color: AvColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              SectionCard(
                title: 'Live arrivals',
                icon: Icons.leaderboard_outlined,
                child: arrivals.isEmpty
                    ? const Text('No pigeon clocked yet in this race.', style: TextStyle(color: AvColors.muted))
                    : Column(children: [for (final a in arrivals) _arrival(a)]),
              ),
            ],
          ]),
        ),
      ]),
    );
  }

  Widget _stat(String label, String value, {required IconData icon}) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFE3ECF8))),
          child: Row(children: [
            Icon(icon, color: AvColors.blue),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: const TextStyle(color: AvColors.muted, fontSize: 12)),
                Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ]),
            ),
          ]),
        ),
      );

  Widget _arrival(Arrival a) {
    final rejected = a.clock['verification'] == 'rejected';
    final verified = a.clock['verification'] == 'verified';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF2F6)))),
      child: Row(children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: rejected ? AvColors.badBg : AvColors.blueLight, shape: BoxShape.circle),
          child: Text(a.rank?.toString() ?? '–', style: TextStyle(fontWeight: FontWeight.w800, color: rejected ? AvColors.bad : AvColors.blue)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${a.entry['pigeon_ring'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w800)),
            Text('${a.member?['full_name'] ?? 'Member'} · ${phTime(a.clock['received_at_utc'])}', style: const TextStyle(color: AvColors.muted, fontSize: 13)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(a.speed == null ? '—' : '${speed(a.speed)} m/min', style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          rejected ? const Pill('Rejected', kind: NoteKind.bad) : verified ? const Pill('Verified', kind: NoteKind.ok) : const Pill('Provisional'),
        ]),
      ]),
    );
  }
}
