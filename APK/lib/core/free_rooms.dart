/// Free room finder logic, shared shape with the website's
/// `pages/info/free-rooms.js`. Pure Dart so it can be unit-tested.
library;

class RoomClass {
  final String code, group;
  const RoomClass(this.code, this.group);
}

class RoomPeriod {
  final int start, end;
  final List<RoomClass> classes;
  const RoomPeriod(this.start, this.end, this.classes);
}

class RoomBlock {
  final int start;
  int end;
  final List<RoomClass> classes;
  final List<RoomPeriod> periods;
  RoomBlock(this.start, this.end, this.classes, this.periods);
}

class RoomDay {
  final List<({int start, int end})> slots;
  final Map<String, List<RoomBlock>> busy;
  const RoomDay(this.slots, this.busy);
}

class FreeRoomsData {
  final List<String> rooms;
  final Map<String, RoomDay> byDay;
  const FreeRoomsData(this.rooms, this.byDay);
}

class RoomState {
  final String room;
  final int? until; // free: next class start (null = rest of day); busy: end of block
  final List<RoomClass> classes; // busy: current class; free: next class
  final RoomPeriod? next; // free: the next class period
  const RoomState(this.room, this.until, this.classes, [this.next]);
}

class DaySlot {
  final int start, end;
  const DaySlot(this.start, this.end);
  bool get isBreak => end - start < 30;
}

class RoomStatus {
  final List<RoomState> free, busy;
  final int? dayStart, dayEnd;
  final bool hasClasses;
  const RoomStatus(this.free, this.busy, this.dayStart, this.dayEnd, this.hasClasses);
}

/// "acl 3", "ACL - 3" → "ACL-3"
String normalizeRoom(String raw) {
  var r = raw.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  r = r.replaceAll(RegExp(r'\s*[-–]\s*'), '-');
  return r.replaceFirstMapped(RegExp(r'^([A-Z]+) (\d)'), (m) => '${m[1]}-${m[2]}');
}

/// RKB, RAB or LAB (everything else: ACL, NL, ECL, Physics Lab…)
String roomBuilding(String room) {
  if (RegExp(r'^RKB\b').hasMatch(room)) return 'RKB';
  if (RegExp(r'^RAB\b').hasMatch(room)) return 'RAB';
  return 'LAB';
}

int _clock(String h, String m, String? ap) {
  var hh = int.parse(h);
  final mm = int.parse(m);
  final a = (ap ?? '').toUpperCase();
  if (a == 'PM' && hh < 12) {
    hh += 12;
  } else if (a == 'AM' && hh == 12) {
    hh = 0;
  } else if (a.isEmpty && hh < 8) {
    hh += 12;
  }
  return hh * 60 + mm;
}

/// "12:50-1:10PM" → (start: 770, end: 790)
({int start, int end})? parseSlot(String label) {
  final m = RegExp(
    r'(\d{1,2}):(\d{2})\s*(AM|PM)?\s*(?:-|–|to)\s*(\d{1,2}):(\d{2})\s*(AM|PM)?',
    caseSensitive: false,
  ).firstMatch(label);
  if (m == null) return null;
  final start = _clock(m[1]!, m[2]!, m[3]);
  var end = _clock(m[4]!, m[5]!, m[6]);
  if (end <= start) end += 12 * 60;
  return (start: start, end: end);
}

String formatMinutes(int min) {
  var h = (min ~/ 60) % 24;
  final m = min % 60;
  final ap = h >= 12 ? 'PM' : 'AM';
  h = h % 12 == 0 ? 12 : h % 12;
  return '$h:${m.toString().padLeft(2, '0')} $ap';
}

String _fixCode(String cell) => cell.replaceFirstMapped(
  RegExp(r'^\s*([A-Za-z]{2,5})\s*[-–]\s*(?=\d)'),
  (m) => '${m[1]}-',
);

String _cellRoom(String cell) {
  final parts = cell.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.length >= 3) return parts.sublist(2).join(' ');
  if (parts.length == 2) return parts[1];
  return '';
}

/// [tables] is aligned with [days]; each is (cols, rows) as the routine
/// repository keeps it.
FreeRoomsData buildFreeRooms(
  List<String> days,
  List<({List<String> cols, List<List<String>> rows})> tables,
) {
  final rooms = <String>{};
  final byDay = <String, RoomDay>{};
  final timeRe = RegExp(r'\d+:\d+');

  for (var d = 0; d < days.length && d < tables.length; d++) {
    final t = tables[d];
    if (t.rows.isEmpty) continue;

    var timeSlots = t.cols.length > 3 ? t.cols.sublist(3) : <String>[];
    var dataStart = 0;
    if (!timeSlots.any(timeRe.hasMatch)) {
      for (var r = 0; r < t.rows.length && r < 3; r++) {
        final cells = t.rows[r];
        if (cells.length > 3 && cells.sublist(3).any(timeRe.hasMatch)) {
          timeSlots = cells.sublist(3);
          dataStart = r + 1;
          break;
        }
      }
    }
    final parsed = timeSlots.map((s) => parseSlot(s.trim())).toList();
    final slots = parsed.whereType<({int start, int end})>().toList();
    if (slots.isEmpty) continue;

    final raw = <String, List<RoomBlock>>{};
    final seen = <String>{};
    for (var r = dataStart; r < t.rows.length; r++) {
      final cells = t.rows[r];
      final batch = (cells.length > 1 ? cells[1].trim() : '').replaceAll(RegExp(r'\.0+$'), '');
      final section = cells.length > 2 ? cells[2].trim().toUpperCase() : '';
      if (!RegExp(r'^\d+$').hasMatch(batch)) continue;
      for (var i = 0; i < parsed.length; i++) {
        final slot = parsed[i];
        final ci = i + 3;
        if (slot == null || ci >= cells.length) continue;
        final cell = _fixCode(cells[ci].trim());
        if (cell.isEmpty || cell.toUpperCase() == 'BREAK') continue;
        final roomRaw = _cellRoom(cell);
        if (roomRaw.isEmpty) continue;
        final room = normalizeRoom(roomRaw);
        final code = cell.split(RegExp(r'\s+')).first.toUpperCase();
        final group = section.isEmpty ? batch : '$batch-$section';
        if (!seen.add('$room|$i|$code|$group')) continue;
        rooms.add(room);
        final cls = RoomClass(code, group);
        raw.putIfAbsent(room, () => []).add(
          RoomBlock(slot.start, slot.end, [cls], [RoomPeriod(slot.start, slot.end, [cls])]),
        );
      }
    }

    // Back-to-back periods in a room become one block.
    final busy = <String, List<RoomBlock>>{};
    raw.forEach((room, list) {
      list.sort((a, b) => a.start.compareTo(b.start));
      final merged = <RoomBlock>[];
      for (final b in list) {
        final last = merged.isEmpty ? null : merged.last;
        if (last != null && b.start <= last.end) {
          if (b.end > last.end) last.end = b.end;
          for (final c in b.classes) {
            if (!last.classes.any((x) => x.code == c.code && x.group == c.group)) last.classes.add(c);
          }
          final p = last.periods.where((p) => p.start == b.start).firstOrNull;
          if (p != null) {
            p.classes.addAll(b.classes);
          } else {
            last.periods.add(RoomPeriod(b.start, b.end, [...b.classes]));
          }
        } else {
          merged.add(RoomBlock(b.start, b.end, [...b.classes], [RoomPeriod(b.start, b.end, [...b.classes])]));
        }
      }
      busy[room] = merged;
    });

    byDay[days[d]] = RoomDay(slots, busy);
  }

  final sorted = rooms.toList()..sort(_roomCompare);
  return FreeRoomsData(sorted, byDay);
}

int _roomCompare(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final pa = re.allMatches(a).map((m) => m[0]!).toList();
  final pb = re.allMatches(b).map((m) => m[0]!).toList();
  for (var i = 0; i < pa.length && i < pb.length; i++) {
    final na = int.tryParse(pa[i]), nb = int.tryParse(pb[i]);
    final c = (na != null && nb != null) ? na.compareTo(nb) : pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return pa.length.compareTo(pb.length);
}

/// Where every room stands on [day] at [min] (minutes since midnight).
RoomStatus roomStatus(FreeRoomsData data, String day, int min) {
  final info = data.byDay[day];
  final slots = info?.slots ?? const [];
  final dayStart = slots.isEmpty ? null : slots.map((s) => s.start).reduce((a, b) => a < b ? a : b);
  final dayEnd = slots.isEmpty ? null : slots.map((s) => s.end).reduce((a, b) => a > b ? a : b);
  final free = <RoomState>[], busy = <RoomState>[];

  for (final room in data.rooms) {
    final blocks = info?.busy[room] ?? const <RoomBlock>[];
    final now = blocks.where((b) => b.start <= min && min < b.end).firstOrNull;
    if (now != null) {
      final period = now.periods.where((p) => p.start <= min && min < p.end).firstOrNull ?? now.periods.first;
      busy.add(RoomState(room, now.end, period.classes));
      continue;
    }
    final next = blocks.where((b) => b.start > min).firstOrNull;
    final np = next?.periods.first;
    free.add(RoomState(room, next?.start, np?.classes ?? const [], np));
  }

  free.sort((a, b) {
    final c = (b.until ?? 1 << 30).compareTo(a.until ?? 1 << 30);
    return c != 0 ? c : _roomCompare(a.room, b.room);
  });
  busy.sort((a, b) {
    final c = a.until!.compareTo(b.until!);
    return c != 0 ? c : _roomCompare(a.room, b.room);
  });
  return RoomStatus(free, busy, dayStart, dayEnd, info != null && info.busy.isNotEmpty);
}

/// Day name ('SUNDAY') and minutes since midnight in Asia/Dhaka (UTC+6, no DST).
({String day, int min}) dhakaNow([DateTime? at]) {
  final t = (at ?? DateTime.now()).toUtc().add(const Duration(hours: 6));
  const names = ['MONDAY', 'TUESDAY', 'WEDNESDAY', 'THURSDAY', 'FRIDAY', 'SATURDAY', 'SUNDAY'];
  return (day: names[t.weekday - 1], min: t.hour * 60 + t.minute);
}

/// The day's periods, in order, one per start time.
List<DaySlot> daySlots(RoomDay? info) {
  final seen = <int>{};
  final out = <DaySlot>[
    for (final s in info?.slots ?? const <({int start, int end})>[])
      if (seen.add(s.start)) DaySlot(s.start, s.end),
  ]..sort((a, b) => a.start.compareTo(b.start));
  return out;
}

/// For each of [daySlots], the class in [room] then, or null when free.
List<RoomPeriod?> roomSlots(RoomDay? info, String room) {
  final periods = [for (final b in info?.busy[room] ?? const <RoomBlock>[]) ...b.periods];
  return [
    for (final sl in daySlots(info))
      periods.where((p) => p.start < sl.end && sl.start < p.end).firstOrNull,
  ];
}

/// Free windows in [room] during the day's class hours, back-to-back periods joined.
List<({int start, int end})> freeGaps(RoomDay? info, String room) {
  final slots = daySlots(info);
  final busy = roomSlots(info, room);
  final gaps = <({int start, int end})>[];
  for (var i = 0; i < slots.length; i++) {
    if (busy[i] != null) continue;
    if (gaps.isNotEmpty && gaps.last.end >= slots[i].start) {
      final last = gaps.removeLast();
      gaps.add((start: last.start, end: slots[i].end > last.end ? slots[i].end : last.end));
    } else {
      gaps.add((start: slots[i].start, end: slots[i].end));
    }
  }
  return gaps;
}

/// "acl4", "ACL 4" → "ACL-4" when the routine has it.
String? findRoom(List<String> rooms, String query) {
  final q = normalizeRoom(query);
  if (q.isEmpty) return null;
  if (rooms.contains(q)) return q;
  String bare(String s) => s.replaceAll(RegExp(r'[^A-Z0-9]'), '');
  return rooms.where((r) => bare(r) == bare(q)).firstOrNull;
}
