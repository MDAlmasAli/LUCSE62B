/* ─── Free Rooms ─── */
/* Globals from info.html: fetchAllRoutineDays, parseDayResults, parseClassCell,
   ROUTINE_DAY_NAMES, DAY_DISPLAY, escH */

let _frDayResults = null;
let _frData       = null;   /* { rooms, byDay } built from the routine */
let _frDay        = null;   /* selected day, e.g. 'SUNDAY' */
let _frMin        = null;   /* selected time in minutes since midnight */
let _frLive       = true;   /* following the clock (Asia/Dhaka) */
let _frFilter     = 'ALL';
let _frTimer      = null;

const _FR_BUILDINGS = {
  RKB: 'Rabeya Khatun Building',
  RAB: 'Ragib Ali Building',
  LAB: 'Labs',
};

/* "acl 3", "ACL - 3", "ACL-3" → "ACL-3" */
function _frRoomName(raw) {
  let r = String(raw || '').toUpperCase().replace(/\s+/g, ' ').trim();
  r = r.replace(/\s*[-–]\s*/g, '-').replace(/^([A-Z]+) (\d)/, '$1-$2');
  return r;
}

function _frBuildingOf(room) {
  if (/^RKB\b/.test(room)) return 'RKB';
  if (/^RAB\b/.test(room)) return 'RAB';
  return 'LAB';
}

/* One time like "1:10PM", "09:50", "12:50" → minutes. With no AM/PM, hours
   before 8 are afternoon, as in timeToMin. */
function _frClock(h, m, ap) {
  h = parseInt(h, 10); m = parseInt(m, 10);
  ap = (ap || '').toUpperCase();
  if (ap === 'PM' && h < 12) h += 12;
  else if (ap === 'AM' && h === 12) h = 0;
  else if (!ap && h < 8) h += 12;
  return h * 60 + m;
}

/* "12:50-1:10PM" → { start: 770, end: 790 } */
function _frParseSlot(label) {
  const m = String(label || '').match(
    /(\d{1,2}):(\d{2})\s*(AM|PM)?\s*(?:-|–|to)\s*(\d{1,2}):(\d{2})\s*(AM|PM)?/i);
  if (!m) return null;
  const start = _frClock(m[1], m[2], m[3]);
  let end = _frClock(m[4], m[5], m[6]);
  if (end <= start) end += 12 * 60;
  return { start, end };
}

function _frFmt(min) {
  let h = Math.floor(min / 60) % 24;
  const m = min % 60;
  const ap = h >= 12 ? 'PM' : 'AM';
  h = h % 12 || 12;
  return `${h}:${String(m).padStart(2, '0')} ${ap}`;
}

function _frDhakaNow() {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone: 'Asia/Dhaka', weekday: 'long', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
  }).formatToParts(new Date());
  const get = t => (parts.find(p => p.type === t) || {}).value || '';
  return {
    day: get('weekday').toUpperCase(),
    min: (parseInt(get('hour'), 10) % 24) * 60 + parseInt(get('minute'), 10),
  };
}

/* Routine → { rooms: ['ACL-1', …], byDay: { SUNDAY: { slots, busy: { room: [block] } } } } */
function _frBuild(dayResults) {
  const { schedule, dayTimeframes } = parseDayResults(dayResults, (cells, cell) => {
    const batch   = (cells[1] || '').replace(/\.0+$/, '');
    const section = (cells[2] || '').trim().toUpperCase();
    const parsed  = parseClassCell(cell);
    if (!/^\d+$/.test(batch) || !parsed?.room) return null;
    return { batch, section };
  });

  const rooms = new Set();
  const byDay = {};

  ROUTINE_DAY_NAMES.forEach(day => {
    const slots = (dayTimeframes[day] || []).map(_frParseSlot).filter(Boolean);
    const busy = {};
    (schedule[day] || []).forEach(s => {
      if (s.isBreak || !s.room) return;
      const t = _frParseSlot(s.time);
      if (!t) return;
      const room = _frRoomName(s.room);
      rooms.add(room);
      (busy[room] ||= []).push({
        start: t.start, end: t.end,
        classes: [{ code: (s.code || '').toUpperCase(), initials: s.initials || '',
                    group: `${s.batch}${s.section ? '-' + s.section : ''}` }],
      });
    });

    /* Back-to-back periods in a room become one block, so "in use until"
       is the end of the lab, not of its first hour. */
    Object.keys(busy).forEach(room => {
      const list = busy[room].sort((a, b) => a.start - b.start);
      const merged = [];
      list.forEach(b => {
        const last = merged[merged.length - 1];
        if (last && b.start <= last.end) {
          last.end = Math.max(last.end, b.end);
          b.classes.forEach(c => {
            if (!last.classes.some(x => x.code === c.code && x.group === c.group)) last.classes.push(c);
          });
          last.periods.push({ start: b.start, end: b.end, classes: b.classes });
        } else {
          merged.push({ ...b, classes: [...b.classes], periods: [{ start: b.start, end: b.end, classes: b.classes }] });
        }
      });
      busy[room] = merged;
    });

    if (slots.length || Object.keys(busy).length) byDay[day] = { slots, busy };
  });

  return { rooms: [...rooms].sort((a, b) => a.localeCompare(b, 'en', { numeric: true })), byDay };
}

/* Where every room stands on `day` at `min` */
function _frStatus(data, day, min) {
  const info = data.byDay[day];
  const dayStart = info?.slots.length ? Math.min(...info.slots.map(s => s.start)) : null;
  const dayEnd   = info?.slots.length ? Math.max(...info.slots.map(s => s.end))   : null;
  const free = [], busy = [];

  data.rooms.forEach(room => {
    const blocks = info?.busy[room] || [];
    const now = blocks.find(b => b.start <= min && min < b.end);
    if (now) {
      const period = now.periods.find(p => p.start <= min && min < p.end) || now.periods[0];
      busy.push({ room, until: now.end, classes: period.classes });
      return;
    }
    const next = blocks.find(b => b.start > min);
    free.push({ room, until: next ? next.start : null, next: next ? next.classes : null });
  });

  free.sort((a, b) => (b.until ?? 1e9) - (a.until ?? 1e9) || a.room.localeCompare(b.room, 'en', { numeric: true }));
  busy.sort((a, b) => a.until - b.until || a.room.localeCompare(b.room, 'en', { numeric: true }));
  return { free, busy, dayStart, dayEnd, hasClasses: !!(info && Object.keys(info.busy).length) };
}

function _frInjectCSS() {
  if (document.getElementById('fr-style')) return;
  const s = document.createElement('style');
  s.id = 'fr-style';
  s.textContent = `
    .fr-controls{display:flex;flex-wrap:wrap;gap:10px;align-items:center;margin-bottom:12px;}
    .fr-select,.fr-time{padding:9px 12px;border-radius:12px;background:rgba(255,255,255,0.05);
      border:1px solid var(--border);color:var(--text);font-size:0.85rem;font-weight:600;
      font-family:'Inter',sans-serif;outline:none;color-scheme:dark;}
    html[data-theme="light"] .fr-select,html[data-theme="light"] .fr-time{color-scheme:light;background:rgba(0,0,0,0.03);}
    .fr-select option{background:var(--surface);color:var(--text);}
    .fr-now-btn{padding:9px 14px;border-radius:12px;border:1px solid rgba(45,212,191,0.4);
      background:rgba(45,212,191,0.1);color:#2dd4bf;font-size:0.8rem;font-weight:700;cursor:pointer;
      font-family:'Inter',sans-serif;display:inline-flex;align-items:center;gap:6px;}
    .fr-now-btn.on{background:#2dd4bf;color:#04211d;}
    .fr-chips{display:flex;flex-wrap:wrap;gap:6px;margin-bottom:16px;}
    .fr-chip{padding:5px 10px;border-radius:999px;border:1px solid var(--border);background:transparent;
      color:var(--text-secondary);font-size:0.7rem;font-weight:600;cursor:pointer;font-family:'Inter',sans-serif;}
    .fr-chip.on{border-color:#2dd4bf;color:#2dd4bf;background:rgba(45,212,191,0.1);}
    .fr-summary{font-size:0.85rem;color:var(--text);margin-bottom:14px;line-height:1.5;}
    .fr-summary strong{color:#2dd4bf;}
    .fr-sec-title{font-size:0.72rem;font-weight:700;color:var(--text-secondary);letter-spacing:0.05em;
      text-transform:uppercase;margin:18px 0 10px;}
    .fr-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:10px;}
    .fr-card{border-radius:12px;padding:11px 12px;border:1px solid var(--border);}
    .fr-card.free{background:rgba(16,185,129,0.07);border-color:rgba(16,185,129,0.3);}
    .fr-card.busy{background:rgba(244,63,94,0.06);border-color:rgba(244,63,94,0.25);}
    .fr-room{font-size:0.92rem;font-weight:800;color:var(--text);letter-spacing:0.02em;}
    .fr-until{font-size:0.72rem;font-weight:600;margin-top:3px;}
    .fr-card.free .fr-until{color:#10b981;}
    .fr-card.busy .fr-until{color:#f43f5e;}
    .fr-meta{font-size:0.66rem;color:var(--text-secondary);margin-top:3px;line-height:1.35;}
    .fr-empty{font-size:0.78rem;color:var(--text-secondary);opacity:0.7;}`;
  document.head.appendChild(s);
}

/* ── UI entry point ── */
async function loadFreeRooms(body) {
  _frInjectCSS();
  body.innerHTML = '<div class="info-loading-spin"><div class="spin-sm"></div> Loading routine...</div>';
  try {
    if (!_frDayResults) {
      _frDayResults = (typeof _allDayResults !== 'undefined' && _allDayResults)
                   || (typeof _trDayResults !== 'undefined' && _trDayResults)
                   || await fetchAllRoutineDays();
    }
    _frData = _frBuild(_frDayResults);
  } catch (e) {
    body.innerHTML = `<div class="info-placeholder">
      <i class="fa-solid fa-triangle-exclamation" style="color:#f87171;opacity:0.4;"></i>
      <p style="color:#f87171;font-weight:600;">Could not load the routine.</p>
      <p style="font-size:0.78rem;margin-top:6px;">${escH(e.message || '')}</p>
    </div>`;
    return;
  }

  if (!_frData.rooms.length) {
    body.innerHTML = `<div class="info-placeholder">
      <i class="fa-solid fa-door-open" style="opacity:0.2;"></i>
      <p style="font-weight:600;">No rooms found in the routine.</p>
    </div>`;
    return;
  }

  _frLive = true;
  const now = _frDhakaNow();
  _frDay = now.day; _frMin = now.min;

  const dayOpts = ROUTINE_DAY_NAMES.map(d => `<option value="${d}">${DAY_DISPLAY[d]}</option>`).join('');
  const filterOpts = ['ALL', 'RKB', 'RAB', 'LAB']
    .filter(k => k === 'ALL' || _frData.rooms.some(r => _frBuildingOf(r) === k))
    .map(k => `<option value="${k}">${k === 'ALL' ? 'All buildings' : _FR_BUILDINGS[k]}</option>`).join('');

  body.innerHTML = `
    <div class="fr-controls">
      <select id="frDay" class="fr-select" aria-label="Day">${dayOpts}</select>
      <input id="frTime" class="fr-time" type="time" aria-label="Time" />
      <button id="frNow" class="fr-now-btn" type="button"><i class="fa-solid fa-clock"></i> Now</button>
      <select id="frFilter" class="fr-select" aria-label="Building">${filterOpts}</select>
    </div>
    <div id="frChips" class="fr-chips"></div>
    <div id="frResult"></div>`;

  const daySel = document.getElementById('frDay');
  const timeIn = document.getElementById('frTime');
  daySel.addEventListener('change', () => { _frLive = false; _frDay = daySel.value; _frRender(); });
  timeIn.addEventListener('change', () => {
    const [h, m] = (timeIn.value || '').split(':').map(Number);
    if (isNaN(h) || isNaN(m)) return;
    _frLive = false; _frMin = h * 60 + m; _frRender();
  });
  document.getElementById('frNow').addEventListener('click', () => {
    const n = _frDhakaNow();
    _frLive = true; _frDay = n.day; _frMin = n.min; _frRender();
  });
  document.getElementById('frFilter').addEventListener('change', e => { _frFilter = e.target.value; _frRender(); });
  document.getElementById('frFilter').value = _frFilter;
  document.getElementById('frChips').addEventListener('click', e => {
    const b = e.target.closest('.fr-chip');
    if (b) _frPick(Number(b.dataset.min));
  });

  clearInterval(_frTimer);
  _frTimer = setInterval(() => {
    if (!document.getElementById('frResult')) { clearInterval(_frTimer); return; }
    if (!_frLive) return;
    const n = _frDhakaNow();
    _frDay = n.day; _frMin = n.min; _frRender();
  }, 60000);

  _frRender();
}

function _frPick(min) {
  _frLive = false; _frMin = min; _frRender();
}

function _frRender() {
  const out = document.getElementById('frResult');
  if (!out || !_frData) return;

  document.getElementById('frDay').value = _frDay;
  document.getElementById('frTime').value =
    `${String(Math.floor(_frMin / 60)).padStart(2, '0')}:${String(_frMin % 60).padStart(2, '0')}`;
  document.getElementById('frNow').classList.toggle('on', _frLive);

  const info = _frData.byDay[_frDay];
  const starts = [...new Set((info?.slots || []).map(s => s.start))].sort((a, b) => a - b);
  document.getElementById('frChips').innerHTML = starts.map(st => {
    const slot = info.slots.find(s => s.start === st);
    const on = !_frLive && _frMin >= slot.start && _frMin < slot.end;
    return `<button type="button" class="fr-chip${on ? ' on' : ''}" data-min="${st}">${_frFmt(st)}</button>`;
  }).join('');

  const st = _frStatus(_frData, _frDay, _frMin);
  const keep = x => _frFilter === 'ALL' || _frBuildingOf(x.room) === _frFilter;
  const free = st.free.filter(keep), busy = st.busy.filter(keep);
  const when = `${_frLive ? 'Now' : DAY_DISPLAY[_frDay] || _frDay}, ${_frFmt(_frMin)}`;

  let note = '';
  if (!st.hasClasses) note = `No classes on ${DAY_DISPLAY[_frDay] || _frDay}, so every room is free.`;
  else if (_frMin < st.dayStart) note = `Classes start at ${_frFmt(st.dayStart)}.`;
  else if (_frMin >= st.dayEnd) note = `Classes are over for the day.`;

  const groupTxt = cls => cls.map(c => `${escH(c.code)} · ${escH(c.group)}`).join('<br>');

  const freeCards = free.map(r => `
    <div class="fr-card free">
      <div class="fr-room">${escH(r.room)}</div>
      <div class="fr-until">${r.until == null ? 'Free for the rest of the day' : 'Free until ' + _frFmt(r.until)}</div>
      ${r.next ? `<div class="fr-meta">Next: ${groupTxt(r.next)}</div>` : ''}
    </div>`).join('');

  const busyCards = busy.map(r => `
    <div class="fr-card busy">
      <div class="fr-room">${escH(r.room)}</div>
      <div class="fr-until">In use until ${_frFmt(r.until)}</div>
      <div class="fr-meta">${groupTxt(r.classes)}</div>
    </div>`).join('');

  out.innerHTML = `
    <div class="rt-sync"><div class="rt-sync-dot"></div><span>${when} · Asia/Dhaka</span></div>
    <div class="fr-summary"><strong>${free.length}</strong> of ${free.length + busy.length} rooms free.
      ${note ? `<span style="color:var(--text-secondary);">${note}</span>` : ''}</div>
    <div class="fr-sec-title"><i class="fa-solid fa-door-open" style="margin-right:6px;color:#10b981;"></i>Free rooms</div>
    ${freeCards ? `<div class="fr-grid">${freeCards}</div>` : '<div class="fr-empty">No free rooms at this time.</div>'}
    ${busyCards ? `<div class="fr-sec-title"><i class="fa-solid fa-door-closed" style="margin-right:6px;color:#f43f5e;"></i>In use</div>
      <div class="fr-grid">${busyCards}</div>` : ''}
    <div class="rt-tf-hint" style="margin-top:16px;">Rooms come from the department class routine. A room missing from the routine is not listed, and makeup or extra classes are not shown.</div>`;
}
