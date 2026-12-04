// One sticker, many clubs (sticker-many-clubs.sql): after a scan that reached
// two or more races, one line per club: ✓ clocked, – already clocked, ✗ not
// clocked and why. A single race keeps the usual receipt (returns '').
const esc = value => String(value ?? '').replace(/[&<>"']/g, ch => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[ch]);
const utc = value => new Date(/[zZ]|[+-]\d\d:?\d\d$/.test(String(value)) ? value : `${value}Z`);
export const phTime = value => value ? utc(value).toLocaleTimeString('en-US', { timeZone: 'Asia/Manila', hour: 'numeric', minute: '2-digit', second: '2-digit' }) : '—';
export const flying = seconds => {
  const s = Math.round(Number(seconds));
  if (!Number.isFinite(s) || s <= 0) return '';
  return `${Math.floor(s / 3600)}:${String(Math.floor(s / 60) % 60).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
};
const speed = value => value == null ? '' : `${Number(value).toLocaleString('en-PH', { minimumFractionDigits: 3, maximumFractionDigits: 3 })} m/min`;

export function clockResultsHTML(data) {
  const list = Array.isArray(data?.results) ? data.results : [];
  if (list.length < 2) return '';
  const clocked = list.filter(r => r.status === 'accepted').length;
  const line = r => {
    const [mark, kind] = r.status === 'accepted' ? ['✓', 'ok'] : r.status === 'duplicate' ? ['–', 'info'] : ['✗', 'bad'];
    const detail = r.status === 'accepted'
      ? [`Arrival ${phTime(r.received_at_utc)}`, flying(r.flight_seconds) && `Flying ${flying(r.flight_seconds)}`, speed(r.speed_m_per_min)].filter(Boolean).join(' · ')
      : r.status === 'duplicate' ? `Already clocked at ${phTime(r.received_at_utc)}` : (r.message || 'Not clocked.');
    return `<li class="clock-result is-${kind}"><span class="clock-result-mark" aria-hidden="true">${mark}</span> <strong>${esc(r.club_name)} · ${esc(r.race)}</strong><span class="small">${esc(detail)}</span></li>`;
  };
  return `<div class="clock-results"><p class="clock-results-head">Clocked in ${clocked} of ${list.length} races</p><ul>${list.map(line).join('')}</ul></div>`;
}
