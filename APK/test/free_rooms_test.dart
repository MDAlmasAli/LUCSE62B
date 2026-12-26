// Rows copied from the Spring 2027 department routine's Sunday tab.
import 'package:flutter_test/flutter_test.dart';

import 'package:lucse62b/core/free_rooms.dart';

const _days = ['SATURDAY', 'SUNDAY', 'MONDAY', 'TUESDAY', 'WEDNESDAY', 'THURSDAY', 'FRIDAY'];

const _sunday = <List<String>>[
  ['Leading University\nDepartment of Computer Science & Engineering\nClass Routine, Spring-2027'],
  ['SUNDAY', 'Batch', 'Section', '08:50-09:50AM', '09:50-10:50AM', '10:50-11:50AM', '11:50-12:50PM', '12:50-1:10PM', '1:10-2:10PM', '2:10-3:10PM', '3:10-4:10PM'],
  ['', '70', 'A', 'CSE-1102 EBH ACL-4', 'CSE-1151 FBM RKB-403', '', '', 'B'],
  ['', '70', 'B', 'MAT-1151 MMH RKB-403', 'CSE-1102 EBH ACL-4'],
  ['', '70', 'C', '', '', 'MAT-1151 MMH RAB-401', 'GED-1131 AO RAB-401', '', '', 'CSE-1151 FHD RAB-401', 'CSE-1102 MJR ACL-4'],
  ['', '68', 'B', '', '', '', '', '', 'PHY-1272 MSU PHYSICS LAB', '', 'EEE-1221 FMS RAB-111 (LL)'],
  ['', '62', 'A', 'CSE-4267 SKB RAB-401', 'CSE-4267 SKB RAB-401', 'CSE-4268 SKB ACL-2'],
  ['', '62', 'C', 'CSE-4267 AMD ACL-2', 'CSE-4267 AMD ACL-2', 'CSE-4268 AMD ACL-4', 'CSE-4203 TNA RKB-403'],
  ['', '62', 'G', '', '', '', 'CSE-4262 MHH ACL-2', '', 'CSE-4267 JAC ACL-2', 'CSE-4267 JAC ACL-2', 'CSE-4268 JAC ACL-2'],
  ['', '67', 'C', 'CSE-2211 MMR RAB-G-2', 'CSE -2212 MMR acl 1', '', '', 'E'],
];

FreeRoomsData _data() => buildFreeRooms(_days, [
  for (final d in _days)
    d == 'SUNDAY' ? (cols: <String>[], rows: _sunday) : (cols: <String>[], rows: <List<String>>[]),
]);

RoomState _find(RoomStatus s, String room) =>
    [...s.free, ...s.busy].firstWhere((r) => r.room == room);

void main() {
  test('reads slot labels with and without AM/PM', () {
    expect(parseSlot('08:50-09:50AM'), (start: 530, end: 590));
    expect(parseSlot('12:50-1:10PM'), (start: 770, end: 790));
    expect(parseSlot('11:50-12:50PM'), (start: 710, end: 770));
    expect(parseSlot('3:10-4:10PM'), (start: 910, end: 970));
    expect(parseSlot('Batch'), isNull);
  });

  test('cleans room names', () {
    expect(normalizeRoom('acl 3'), 'ACL-3');
    expect(normalizeRoom('ACL - 3'), 'ACL-3');
    expect(normalizeRoom('RAB-111 (LL)'), 'RAB-111 (LL)');
    expect(roomBuilding('RKB-403'), 'RKB');
    expect(roomBuilding('NL'), 'LAB');
  });

  test('formats times', () {
    expect(formatMinutes(790), '1:10 PM');
    expect(formatMinutes(0), '12:00 AM');
    expect(formatMinutes(720), '12:00 PM');
  });

  test('lists every room and skips break letters', () {
    final d = _data();
    expect(d.rooms, ['ACL-1', 'ACL-2', 'ACL-4', 'PHYSICS LAB', 'RAB-111 (LL)', 'RAB-401', 'RAB-G-2', 'RKB-403']);
    expect(d.byDay.keys, ['SUNDAY']);
  });

  test('back-to-back periods make one busy block', () {
    final s = roomStatus(_data(), 'SUNDAY', 9 * 60);
    final a2 = _find(s, 'ACL-2');
    expect(s.busy.contains(a2), isTrue);
    expect(a2.until, 770);
    expect(a2.classes.single.group, '62-C');
    expect(_find(s, 'RAB-401').until, 770);
    final a1 = _find(s, 'ACL-1');
    expect(s.free.contains(a1), isTrue);
    expect(a1.until, 590);
  });

  test('free rooms say until when, and what comes next', () {
    final s = roomStatus(_data(), 'SUNDAY', 9 * 60);
    final lab = _find(s, 'PHYSICS LAB');
    expect(s.free.contains(lab), isTrue);
    expect(lab.until, 790);
    expect(lab.classes.single.code, 'PHY-1272');
  });

  test('break, after classes and a day off', () {
    final d = _data();
    final brk = roomStatus(d, 'SUNDAY', 775);
    expect(brk.busy, isEmpty);
    expect(_find(brk, 'ACL-2').until, 790);
    final late = roomStatus(d, 'SUNDAY', 16 * 60 + 30);
    expect(late.busy, isEmpty);
    expect(late.free.every((r) => r.until == null), isTrue);
    expect(late.dayStart, 530);
    expect(late.dayEnd, 970);
    final fri = roomStatus(d, 'FRIDAY', 600);
    expect(fri.hasClasses, isFalse);
    expect(fri.free.length, d.rooms.length);
  });

  test('Dhaka time is UTC+6', () {
    expect(dhakaNow(DateTime.utc(2026, 12, 26, 18, 30)), (day: 'SUNDAY', min: 30));
    expect(dhakaNow(DateTime.utc(2026, 12, 27, 3, 0)), (day: 'SUNDAY', min: 540));
  });
}
