import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_colors.dart';
import '../../core/free_rooms.dart';
import '../../data/routine_grid_repository.dart';

/// Free Rooms — which rooms are free on a day and time (Asia/Dhaka, live by
/// default), built from the shared routine. Mirrors the website's Free Rooms tab.
class FreeRoomsScreen extends StatefulWidget {
  const FreeRoomsScreen({super.key});

  @override
  State<FreeRoomsScreen> createState() => _FreeRoomsScreenState();
}

class _FreeRoomsScreenState extends State<FreeRoomsScreen> {
  late Future<FreeRoomsData> _future = RoutineGridRepository.instance.loadFreeRooms();
  late String _day;
  late int _min;
  bool _live = true;
  String _filter = 'ALL';
  Timer? _timer;

  static const _accent = Color(0xFF2DD4BF);
  static const _days = ['SATURDAY', 'SUNDAY', 'MONDAY', 'TUESDAY', 'WEDNESDAY', 'THURSDAY', 'FRIDAY'];
  static const _buildings = {
    'ALL': 'All',
    'RKB': 'Rabeya Khatun',
    'RAB': 'Ragib Ali',
    'LAB': 'Labs',
  };

  @override
  void initState() {
    super.initState();
    _goNow();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_live && mounted) setState(_goNow);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _goNow() {
    final n = dhakaNow();
    _day = n.day;
    _min = n.min;
    _live = true;
  }

  static String _dayLabel(String d) => d[0] + d.substring(1).toLowerCase();

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _min ~/ 60, minute: _min % 60),
    );
    if (picked != null) {
      setState(() {
        _live = false;
        _min = picked.hour * 60 + picked.minute;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: const Text('Free Rooms'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.canPop() ? context.pop() : context.go('/info'),
        ),
      ),
      body: FutureBuilder<FreeRoomsData>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return Center(child: CircularProgressIndicator(color: AppColors.accent));
          }
          final data = snap.data;
          if (data == null || data.rooms.isEmpty) return _empty();
          return RefreshIndicator(
            color: AppColors.accent,
            backgroundColor: AppColors.card,
            onRefresh: () async {
              RoutineGridRepository.instance.invalidate();
              setState(() => _future = RoutineGridRepository.instance.loadFreeRooms());
              await _future;
            },
            child: _body(data),
          );
        },
      ),
    );
  }

  Widget _body(FreeRoomsData data) {
    final st = roomStatus(data, _day, _min);
    bool keep(RoomState r) => _filter == 'ALL' || roomBuilding(r.room) == _filter;
    final free = st.free.where(keep).toList();
    final busy = st.busy.where(keep).toList();
    final slots = data.byDay[_day]?.slots ?? const [];
    final starts = {for (final s in slots) s.start}.toList()..sort();

    String? note;
    if (!st.hasClasses) {
      note = 'No classes on ${_dayLabel(_day)}, so every room is free.';
    } else if (_min < st.dayStart!) {
      note = 'Classes start at ${formatMinutes(st.dayStart!)}.';
    } else if (_min >= st.dayEnd!) {
      note = 'Classes are over for the day.';
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _day,
                key: ValueKey(_day),
                dropdownColor: AppColors.card,
                decoration: const InputDecoration(isDense: true),
                items: [
                  for (final d in _days) DropdownMenuItem(value: d, child: Text(_dayLabel(d))),
                ],
                onChanged: (v) => setState(() {
                  if (v == null) return;
                  _live = false;
                  _day = v;
                }),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _pickTime,
              icon: const Icon(Icons.schedule_rounded, size: 18),
              label: Text(formatMinutes(_min)),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: _live ? _accent : AppColors.card,
                foregroundColor: _live ? const Color(0xFF04211D) : _accent,
              ),
              onPressed: () => setState(_goNow),
              child: const Text('Now'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (starts.isNotEmpty)
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final s in starts)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(formatMinutes(s)),
                      selected: !_live &&
                          slots.any((x) => x.start == s && _min >= x.start && _min < x.end),
                      onSelected: (_) => setState(() {
                        _live = false;
                        _min = s;
                      }),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          children: [
            for (final e in _buildings.entries)
              if (e.key == 'ALL' || data.rooms.any((r) => roomBuilding(r) == e.key))
                ChoiceChip(
                  label: Text(e.value),
                  selected: _filter == e.key,
                  onSelected: (_) => setState(() => _filter = e.key),
                ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          '${_live ? 'Now' : _dayLabel(_day)}, ${formatMinutes(_min)} · Asia/Dhaka',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '${free.length}',
                style: const TextStyle(color: _accent, fontWeight: FontWeight.w800),
              ),
              TextSpan(text: ' of ${free.length + busy.length} rooms free.'),
              if (note != null)
                TextSpan(text: ' $note', style: TextStyle(color: AppColors.textSecondary)),
            ],
          ),
          style: TextStyle(color: AppColors.textBright, fontSize: 14),
        ),
        _sectionTitle('Free rooms', Icons.meeting_room_rounded, AppColors.greenBright),
        if (free.isEmpty)
          Text('No free rooms at this time.', style: TextStyle(color: AppColors.muted, fontSize: 13))
        else
          _grid([for (final r in free) _card(r, true)]),
        if (busy.isNotEmpty) ...[
          _sectionTitle('In use', Icons.door_front_door_rounded, AppColors.redBright),
          _grid([for (final r in busy) _card(r, false)]),
        ],
        const SizedBox(height: 16),
        Text(
          'Rooms come from the department class routine. A room missing from the routine is not listed, and makeup or extra classes are not shown.',
          style: TextStyle(color: AppColors.muted, fontSize: 11.5),
        ),
      ],
    );
  }

  Widget _sectionTitle(String text, IconData icon, Color color) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Text(
          text.toUpperCase(),
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
      ],
    ),
  );

  Widget _grid(List<Widget> cards) => LayoutBuilder(
    builder: (context, c) {
      final cols = c.maxWidth >= 520 ? 3 : 2;
      final w = (c.maxWidth - 10 * (cols - 1)) / cols;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [for (final card in cards) SizedBox(width: w, child: card)],
      );
    },
  );

  Widget _card(RoomState r, bool free) {
    final color = free ? AppColors.greenBright : AppColors.redBright;
    final until = free
        ? (r.until == null ? 'Free for the rest of the day' : 'Free until ${formatMinutes(r.until!)}')
        : 'In use until ${formatMinutes(r.until!)}';
    final meta = r.classes.map((c) => '${c.code} · ${c.group}').join('\n');
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            r.room,
            style: TextStyle(color: AppColors.textBright, fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 3),
          Text(until, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12)),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              free ? 'Next: $meta' : meta,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 11, height: 1.35),
            ),
          ],
        ],
      ),
    );
  }

  Widget _empty() => ListView(
    children: [
      const SizedBox(height: 120),
      Icon(Icons.meeting_room_outlined, size: 48, color: AppColors.muted),
      const SizedBox(height: 12),
      Center(
        child: Text('No rooms found in the routine.', style: TextStyle(color: AppColors.textSecondary)),
      ),
    ],
  );
}
