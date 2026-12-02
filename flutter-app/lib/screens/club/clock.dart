// Club → Clocking: clock an arriving pigeon for a member (admin_record_clock,
// server time, provisional), by its NFC tag (the "Ready to Scan" sheet), its
// sticker number or its ring number (typed or scanned with the camera).
import 'package:material_ui/material_ui.dart';

import '../../api.dart';
import '../../club_logic.dart';
import '../../format.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../clock.dart';

class ClubClockScreen extends StatefulWidget {
  const ClubClockScreen({super.key, this.club});
  final String? club;

  @override
  State<ClubClockScreen> createState() => _ClubClockScreenState();
}

class _ClubClockScreenState extends State<ClubClockScreen> {
  List<Map<String, dynamic>> _races = [], _entries = [], _members = [];
  int? _raceId;
  bool _sending = false, _loading = true;
  String? _error;
  final _code = TextEditingController();
  final List<String> _recent = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final races = await Api.openRaces();
      final results = await Future.wait([Api.raceEntries(races.map((r) => (r['id'] as num).toInt()).toList()), Api.clubMembers()]);
      if (!mounted) return;
      setState(() {
        _races = races;
        _entries = results[0];
        _members = results[1];
        if (_raceId != null && !races.any((r) => r['id'] == _raceId)) _raceId = null;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _memberName(Map<String, dynamic> entry) => '${_members.where((m) => m['id'] == entry['member_id']).firstOrNull?['full_name'] ?? 'Member'}';
  String _raceName(Map<String, dynamic> entry) => '${_races.where((r) => r['id'] == entry['race_id']).firstOrNull?['name'] ?? ''}';

  /// Clock one entry and answer like the member clocking does (for the scan sheet and the receipt).
  Future<Map<String, dynamic>> _clock(Map<String, dynamic> entry) async {
    final data = await Api.adminRecordClock((entry['id'] as num).toInt());
    final result = {
      ...data,
      'pigeon_ring': entry['pigeon_ring'],
      'race': _raceName(entry),
      'member': _memberName(entry),
    };
    if (mounted) setState(() => _recent.insert(0, '${phTime(DateTime.now().toUtc().toIso8601String())} · ${entry['pigeon_ring']} · ${_memberName(entry)} · ${data['status'] == 'accepted' ? 'Clocked' : 'Already clocked'}'));
    return result;
  }

  Future<Map<String, dynamic>> _clockTag(String uid, int? raceId) async {
    final found = findByTag(_entries, uid, raceId: raceId);
    if (found.entry == null) return {'status': 'rejected', 'message': found.problem};
    try {
      return await _clock(found.entry!);
    } catch (error) {
      return {'status': 'rejected', 'message': errorText(error)};
    }
  }

  Future<void> _clockCode() async {
    final found = findByCode(_entries, _code.text, raceId: _raceId);
    if (found.entry == null) return showMessage(context, found.problem!, error: true);
    setState(() => _sending = true);
    try {
      final data = await _clock(found.entry!);
      if (!mounted) return;
      _code.clear();
      showMessage(context, data['status'] == 'accepted' ? '${data['pigeon_ring']} clocked for ${data['member']}.' : '${data['pigeon_ring']} already has a receipt.');
    } catch (error) {
      if (mounted) showMessage(context, errorText(error), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _scanCode() async {
    final value = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScannerPage()));
    if (value != null && value.isNotEmpty) {
      _code.text = value;
      await _clockCode();
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: EdgeInsets.zero, children: [
          AvHeader(title: 'Clock a pigeon', club: widget.club, subtitle: 'For a member, at the club', pigeon: 'pigeon-front'),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_error != null) ...[Note(_error!, kind: NoteKind.bad), const SizedBox(height: 12)],
              if (_loading && _races.isEmpty)
                const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
              else if (_races.isEmpty)
                const Note('No race is open right now. Clocking works only in an open, released race.')
              else ...[
                DropdownButtonFormField<int?>(
                  key: const Key('club-clock-race'),
                  initialValue: _raceId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Race', prefixIcon: Icon(Icons.emoji_events_outlined)),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('Any open race')),
                    for (final r in _races) DropdownMenuItem<int?>(value: (r['id'] as num).toInt(), child: Text('${r['name']} · ${r['release_location'] ?? ''}', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => _raceId = v),
                ),
                const SizedBox(height: 14),
                SectionCard(
                  title: 'NFC tag',
                  subtitle: "Hold each arriving pigeon's tag against the back of this phone.",
                  icon: Icons.contactless_outlined,
                  child: MainButton(label: 'Start scanning', icon: Icons.contactless, onPressed: () => showScanSheet(context, raceId: _raceId, clock: _clockTag)),
                ),
                const SizedBox(height: 12),
                SectionCard(
                  title: 'Sticker or ring number',
                  icon: Icons.qr_code_2,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(
                        child: TextField(
                          key: const Key('club-clock-code'),
                          controller: _code,
                          autocorrect: false,
                          textCapitalization: TextCapitalization.characters,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _clockCode(),
                          decoration: const InputDecoration(hintText: 'Sticker number or ring'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(tooltip: 'Scan with the camera', iconSize: 28, onPressed: _scanCode, icon: const Icon(Icons.qr_code_scanner)),
                    ]),
                    const SizedBox(height: 14),
                    MainButton(label: 'Clock this pigeon', busy: _sending, onPressed: _clockCode),
                  ]),
                ),
                if (_recent.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SectionCard(
                    title: 'Clocked on this phone',
                    icon: Icons.history,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (final line in _recent.take(10)) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(line, style: const TextStyle(color: AvColors.ink))),
                    ]),
                  ),
                ],
              ],
            ]),
          ),
        ]),
      );
}
