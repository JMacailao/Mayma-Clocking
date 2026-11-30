// Results: the public race results of a club on a day (same as the website).
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

class ResultsScreen extends StatefulWidget {
  const ResultsScreen({super.key, this.club, this.clubId});
  final String? club;
  final int? clubId;

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  List<Map<String, dynamic>> _clubs = [];
  int? _clubId;
  String _date = phToday();
  Future<List<Map<String, dynamic>>>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _clubId = widget.clubId;
    _loadClubs();
  }

  Future<void> _loadClubs() async {
    try {
      final clubs = await Api.resultClubs();
      if (!mounted) return;
      setState(() {
        _clubs = clubs;
        if (!clubs.any((c) => c['club_id'] == _clubId)) _clubId = clubs.isEmpty ? null : (clubs.first['club_id'] as num).toInt();
      });
      _show();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    }
  }

  void _show() {
    if (_clubId == null) return;
    setState(() => _rows = Api.results(_clubId!, _date).then((rows) {
          rows.sort((a, b) {
            if ((a['disqualified'] == true) != (b['disqualified'] == true)) return a['disqualified'] == true ? 1 : -1;
            final sa = (a['speed_m_per_min'] as num?)?.toDouble() ?? -1, sb = (b['speed_m_per_min'] as num?)?.toDouble() ?? -1;
            return sb.compareTo(sa);
          });
          return rows;
        }));
  }

  Future<void> _pickDate() async {
    final now = toPh(DateTime.now().toUtc());
    final picked = await showDatePicker(context: context, initialDate: DateTime.parse(_date), firstDate: DateTime(2020), lastDate: DateTime(now.year + 1));
    if (picked == null) return;
    _date = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    _show();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: () async {
          _show();
          await _rows;
        },
        child: ListView(padding: EdgeInsets.zero, children: [
          AvHeader(title: 'Race results', club: widget.club, pigeon: 'pigeon-front'),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_error != null) ...[Note(_error!, kind: NoteKind.bad), const SizedBox(height: 12)],
              SectionCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  DropdownButtonFormField<int>(
                    initialValue: _clubId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Club', prefixIcon: Icon(Icons.groups_outlined)),
                    items: [
                      for (final c in _clubs) DropdownMenuItem(value: (c['club_id'] as num).toInt(), child: Text('${c['club_name']}', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) {
                      _clubId = v;
                      _show();
                    },
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(Icons.calendar_today_outlined), label: Text('Race date: $_date')),
                ]),
              ),
              const SizedBox(height: 12),
              if (_rows != null)
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: _rows,
                  builder: (context, snap) {
                    if (snap.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
                    if (snap.hasError) return Note(errorText(snap.error!), kind: NoteKind.bad);
                    final rows = snap.data!;
                    if (rows.isEmpty) return const Note('No results for this club on this date.');
                    return Column(children: [for (final r in rows) Padding(padding: const EdgeInsets.only(bottom: 10), child: _card(r))]);
                  },
                ),
            ]),
          ),
        ]),
      );

  Widget _card(Map<String, dynamic> r) {
    final dq = r['disqualified'] == true;
    final pill = dq
        ? const Pill('DQ', kind: NoteKind.bad)
        : r['verification'] == 'verified'
            ? const Pill('✓ Verified', kind: NoteKind.ok)
            : Pill(r['show_up_required'] == false ? 'No show up' : 'Provisional');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: dq ? AvColors.badBg : AvColors.blueLight, shape: BoxShape.circle),
              child: Text(r['rank'] == null ? '–' : '${r['rank']}', style: TextStyle(fontWeight: FontWeight.w800, color: dq ? AvColors.bad : AvColors.blue)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text('${r['loft_name'] ?? '—'}'.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
            pill,
          ]),
          const SizedBox(height: 8),
          Text('${r['pigeon_ring'] ?? '—'} · ${r['race_name'] ?? ''}', style: const TextStyle(color: AvColors.muted)),
          const SizedBox(height: 6),
          Wrap(spacing: 14, runSpacing: 4, children: [
            Text(phTime(r['arrival_at_utc'])),
            Text(km(r['distance_m'])),
            Text(flightTime(r['flight_seconds'])),
            Text(r['speed_m_per_min'] == null ? '—' : '${speed(r['speed_m_per_min'])} m/min', style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
        ]),
      ),
    );
  }
}
