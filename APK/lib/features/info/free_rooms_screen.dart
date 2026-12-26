import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_colors.dart';
import '../../core/free_rooms.dart';
import '../../data/routine_grid_repository.dart';

/// Free Rooms — which rooms are free on a day and time (Asia/Dhaka, live by
/// default), built from the shared routine. Mirrors the website's Free Rooms tab.
class FreeRoomsScreen extends StatefulWidget {
  const FreeRoomsScreen({super.key, this.loader, this.now});

  final Future<FreeRoomsData> Function()? loader;
  final DateTime Function()? now;

  @override
  State<FreeRoomsScreen> createState() => _FreeRoomsScreenState();
}

class _FreeRoomsScreenState extends State<FreeRoomsScreen> {
  late Future<FreeRoomsData> _future = _load();

  Future<FreeRoomsData> _load() =>
      widget.loader?.call() ?? RoutineGridRepository.instance.loadFreeRooms();
  late String _day;
  late int _min;
  bool _live = true;
  String _filter = 'ALL';
  String? _view; // 'now' | 'day'; null = pick by the time
  String? _room; // one room from the search box
  final _roomCtl = TextEditingController();
  final _roomFocus = FocusNode();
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
    _roomCtl.dispose();
    _roomFocus.dispose();
    super.dispose();
  }

  void _goNow() {
    final n = dhakaNow(widget.now?.call());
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
              setState(() => _future = _load());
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
    final info = data.byDay[_day];
    final slots = daySlots(info);
    final outside = !st.hasClasses || _min < st.dayStart! || _min >= st.dayEnd!;
    final view = _view ?? (outside && st.hasClasses ? 'day' : 'now');
    final curIdx = slots.indexWhere((s) => _min >= s.start && _min < s.end);

    String? note;
    if (!st.hasClasses) {
      note = 'No classes on ${_dayLabel(_day)}, so every room is free.';
    } else if (_min < st.dayStart!) {
      note = 'Classes start at ${formatMinutes(st.dayStart!)}.';
    } else if (_min >= st.dayEnd!) {
      note = 'Classes are over for the day.';
    }

    final List<Widget> content;
    if (_room != null) {
      content = _roomView(data, _room!, st, slots, curIdx);
    } else if (view == 'day') {
      content = _dayView(data, info, slots, curIdx, note, st.hasClasses);
    } else {
      content = _nowView(data, st, info, slots, curIdx, note);
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        DropdownButtonFormField<String>(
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
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickTime,
                icon: const Icon(Icons.schedule_rounded, size: 18),
                label: Text(formatMinutes(_min)),
              ),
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
        Autocomplete<String>(
          textEditingController: _roomCtl,
          focusNode: _roomFocus,
          optionsBuilder: (v) {
            final q = v.text.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
            if (q.isEmpty) return const <String>[];
            return data.rooms.where((r) => r.replaceAll(RegExp(r'[^A-Z0-9]'), '').contains(q));
          },
          onSelected: (r) => setState(() => _room = r),
          fieldViewBuilder: (context, ctl, focus, onSubmit) => TextField(
            controller: ctl,
            focusNode: focus,
            textCapitalization: TextCapitalization.characters,
            onChanged: (v) => setState(() => _room = findRoom(data.rooms, v)),
            onSubmitted: (_) => onSubmit(),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search a room, e.g. ACL-4',
              prefixIcon: Icon(Icons.search, size: 18, color: AppColors.muted),
              suffixIcon: _room == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() {
                        ctl.clear();
                        _room = null;
                      }),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (_room == null) ...[
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'now', label: Text('Right now')),
              ButtonSegment(value: 'day', label: Text('Whole day')),
            ],
            selected: {view},
            onSelectionChanged: (v) => setState(() => _view = v.first),
          ),
          const SizedBox(height: 10),
          if (slots.isNotEmpty)
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final s in slots.where((s) => !s.isBreak))
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(formatMinutes(s.start)),
                        selected: !_live && _min >= s.start && _min < s.end,
                        onSelected: (_) => setState(() {
                          _live = false;
                          _min = s.start;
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
        ],
        const SizedBox(height: 14),
        Text(
          '${_live ? 'Now' : _dayLabel(_day)}, ${formatMinutes(_min)} · Asia/Dhaka',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 6),
        ...content,
        const SizedBox(height: 16),
        Text(
          'Rooms come from the department class routine. A room missing from the routine is not listed, and makeup or extra classes are not shown.',
          style: TextStyle(color: AppColors.muted, fontSize: 11.5),
        ),
      ],
    );
  }

  bool _keep(String room) => _filter == 'ALL' || roomBuilding(room) == _filter;

  String _cls(List<RoomClass> list) => list.map((c) => '${c.code} · ${c.group}').join('\n');

  List<Widget> _nowView(
    FreeRoomsData data,
    RoomStatus st,
    RoomDay? info,
    List<DaySlot> slots,
    int curIdx,
    String? note,
  ) {
    final free = st.free.where((r) => _keep(r.room)).toList();
    final busy = st.busy.where((r) => _keep(r.room)).toList();
    return [
      Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '${free.length}',
              style: const TextStyle(color: _accent, fontWeight: FontWeight.w800),
            ),
            TextSpan(text: ' of ${free.length + busy.length} rooms free at ${formatMinutes(_min)}.'),
            if (note != null) TextSpan(text: ' $note', style: TextStyle(color: AppColors.textSecondary)),
          ],
        ),
        style: TextStyle(color: AppColors.textBright, fontSize: 14),
      ),
      if (slots.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(
          'The bar under each room is its whole day: green free, red class.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 11.5),
        ),
      ],
      _sectionTitle('Free rooms', Icons.meeting_room_rounded, AppColors.greenBright),
      if (free.isEmpty)
        Text('No free rooms at this time.', style: TextStyle(color: AppColors.muted, fontSize: 13))
      else
        _grid([for (final r in free) _card(r, true, info, slots, curIdx)]),
      if (busy.isNotEmpty) ...[
        _sectionTitle('In use', Icons.door_front_door_rounded, AppColors.redBright),
        _grid([for (final r in busy) _card(r, false, info, slots, curIdx)]),
      ],
    ];
  }

  List<Widget> _dayView(
    FreeRoomsData data,
    RoomDay? info,
    List<DaySlot> slots,
    int curIdx,
    String? note,
    bool hasClasses,
  ) {
    if (!hasClasses) {
      return [Text(note ?? '', style: TextStyle(color: AppColors.textBright, fontSize: 14))];
    }
    final rooms = data.rooms.where(_keep).toList();
    Widget cell(String text, Color bg, {Color? fg, bool cur = false, double w = 92}) => Container(
      width: w,
      height: 44,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: cur ? _accent : AppColors.border, width: cur ? 2 : 0.5),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: fg ?? AppColors.textBright, fontSize: 10.5, height: 1.2),
      ),
    );
    return [
      Text(
        '${_dayLabel(_day)}: each room\'s free and busy periods. Tap a time to pick it.',
        style: TextStyle(color: AppColors.textBright, fontSize: 14),
      ),
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                cell('Room', AppColors.card, fg: AppColors.textSecondary, w: 96),
                for (var i = 0; i < slots.length; i++)
                  GestureDetector(
                    onTap: () => setState(() {
                      _live = false;
                      _min = slots[i].start;
                    }),
                    child: cell(
                      slots[i].isBreak
                          ? 'Break'
                          : '${formatMinutes(slots[i].start)}\n${formatMinutes(slots[i].end)}',
                      i == curIdx ? _accent.withValues(alpha: 0.18) : AppColors.card,
                      fg: i == curIdx ? _accent : AppColors.textSecondary,
                      w: slots[i].isBreak ? 52 : 92,
                    ),
                  ),
              ],
            ),
            for (final room in rooms)
              Row(
                children: [
                  cell(room, AppColors.card, w: 96),
                  for (final (i, p) in roomSlots(info, room).indexed)
                    slots[i].isBreak
                        ? cell('–', AppColors.tint, fg: AppColors.muted, cur: i == curIdx, w: 52)
                        : p == null
                        ? cell('Free', AppColors.greenBright.withValues(alpha: 0.1),
                            fg: AppColors.greenBright, cur: i == curIdx)
                        : cell(
                            '${p.classes.first.code}\n${p.classes.first.group}${p.classes.length > 1 ? ' +${p.classes.length - 1}' : ''}',
                            AppColors.redBright.withValues(alpha: 0.1),
                            cur: i == curIdx,
                          ),
                ],
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _roomView(
    FreeRoomsData data,
    String room,
    RoomStatus st,
    List<DaySlot> slots,
    int curIdx,
  ) {
    final info = data.byDay[_day];
    final at = _live ? 'now' : 'at ${formatMinutes(_min)}';
    final busy = st.busy.where((r) => r.room == room).firstOrNull;
    final free = st.free.where((r) => r.room == room).firstOrNull;
    final String status;
    final Color color;
    if (busy != null) {
      status = 'In use $at until ${formatMinutes(busy.until!)} (${_cls(busy.classes).replaceAll('\n', ', ')})';
      color = AppColors.redBright;
    } else if (free?.until != null) {
      status = 'Free $at until ${formatMinutes(free!.until!)}';
      color = AppColors.greenBright;
    } else {
      status = 'Free $at for the rest of ${_dayLabel(_day)}';
      color = AppColors.greenBright;
    }

    Widget row(String left, String right, Color rc, {bool cur = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: cur ? _accent : Colors.transparent, width: 3),
          bottom: BorderSide(color: AppColors.border, width: 0.5),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 116,
            child: Text(left, style: TextStyle(color: AppColors.textBright, fontWeight: FontWeight.w700, fontSize: 12)),
          ),
          Expanded(child: Text(right, style: TextStyle(color: rc, fontSize: 12, height: 1.35))),
        ],
      ),
    );

    final week = <Widget>[];
    for (final d in _days) {
      final di = data.byDay[d];
      final String txt;
      if (di == null || di.busy.isEmpty) {
        txt = 'Free all day (no classes)';
      } else {
        final gaps = freeGaps(di, room).where((g) => g.end - g.start >= 30).toList();
        txt = gaps.isEmpty
            ? 'No free period in class hours'
            : 'Free ${gaps.map((g) => '${formatMinutes(g.start)}–${formatMinutes(g.end)}').join(', ')}';
      }
      week.add(row(_dayLabel(d), txt, AppColors.textSecondary, cur: d == _day));
    }

    return [
      Text(room, style: TextStyle(color: AppColors.textBright, fontWeight: FontWeight.w800, fontSize: 18)),
      const SizedBox(height: 4),
      Text(status, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13.5)),
      _sectionTitle(_dayLabel(_day), Icons.today_rounded, _accent),
      if (slots.isEmpty)
        Text('No classes on ${_dayLabel(_day)}, so $room is free all day.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13))
      else
        for (final (i, p) in roomSlots(info, room).indexed)
          row(
            '${formatMinutes(slots[i].start)} – ${formatMinutes(slots[i].end)}',
            slots[i].isBreak ? 'Break' : p == null ? 'Free' : 'Class: ${_cls(p.classes).replaceAll('\n', ', ')}',
            slots[i].isBreak ? AppColors.muted : p == null ? AppColors.greenBright : AppColors.redBright,
            cur: i == curIdx,
          ),
      _sectionTitle('This week', Icons.date_range_rounded, _accent),
      ...week,
    ];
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

  Widget _card(RoomState r, bool free, RoomDay? info, List<DaySlot> slots, int curIdx) {
    final color = free ? AppColors.greenBright : AppColors.redBright;
    final until = free
        ? (r.until == null ? 'Free for the rest of the day' : 'Free until ${formatMinutes(r.until!)}')
        : 'In use until ${formatMinutes(r.until!)}';
    final meta = free
        ? (r.next == null
              ? ''
              : 'Next class ${formatMinutes(r.next!.start)}–${formatMinutes(r.next!.end)}: ${_cls(r.next!.classes)}')
        : _cls(r.classes);
    final day = roomSlots(info, r.room);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() {
        _roomCtl.text = r.room;
        _room = r.room;
      }),
      child: Container(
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
              Text(meta, style: TextStyle(color: AppColors.textSecondary, fontSize: 11, height: 1.35)),
            ],
            if (slots.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var i = 0; i < slots.length; i++)
                    Expanded(
                      child: Container(
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          color: slots[i].isBreak
                              ? AppColors.muted.withValues(alpha: 0.3)
                              : day[i] == null
                              ? AppColors.greenBright.withValues(alpha: 0.5)
                              : AppColors.redBright.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(2),
                          border: i == curIdx ? Border.all(color: AppColors.textBright, width: 1.5) : null,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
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
