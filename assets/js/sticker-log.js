// The Sticker log (sticker-log.sql): every sticker code a member sent on
// Clocking → Sticker, whether it worked or not, with the code, the server time,
// the result and the reason. Used by the member's Clocking history and the club's
// Clocking page.
import { supabase, escapeHTML, formatDateSeconds, tableRows } from './shared.js';

export const STICKER_RESULTS = {
  accepted: ['is-ok', '✓ Clocked'],
  duplicate: ['', 'Already clocked'],
  rejected: ['is-dq', '✗ Not clocked'],
  locked: ['is-dq', '✗ Paused'],
};

// The newest attempts first, or { error } when sticker-log.sql has not been run.
export async function loadStickerLog(limit = 500) {
  try {
    const { data, error } = await supabase.from('member_sticker_log').select('*').order('created_at', { ascending: false }).limit(limit);
    if (error) return { rows: [], error: /member_sticker_log/.test(error.message || '') ? 'The Sticker log is not set up yet. Run avilonx-update.sql in the Supabase SQL Editor.' : error.message };
    return { rows: data || [], error: '' };
  } catch (error) { return { rows: [], error: error.message }; }
}

const result = row => { const [cls, text] = STICKER_RESULTS[row.status] || ['', row.status || '—']; return `<span class="pc-pill sticker-result ${cls}">${escapeHTML(text)}</span>`; };
const raceRing = row => [row.race_name, row.pigeon_ring].filter(Boolean).join(' · ') || '—';
// "Clocked in …" repeats the result: only refusals have a reason worth showing.
const reason = row => row.status === 'rejected' || row.status === 'locked' ? row.message || '' : '';

// A table (desktop) and one card per attempt (phones). memberName(row) adds a
// Member column (club view).
export function stickerLogHtml(rows, { empty = 'No sticker codes sent yet.', memberName = null } = {}) {
  const columns = [
    { key: 'created_at', label: 'Time · PH', render: r => escapeHTML(formatDateSeconds(r.created_at)) },
    ...(memberName ? [{ key: 'member', label: 'Member', render: r => escapeHTML(memberName(r)) }] : []),
    { key: 'code', label: 'Code', render: r => `<code class="sticker-code">${escapeHTML(r.code)}</code>` },
    { key: 'status', label: 'Result', render: result },
    { key: 'race', label: 'Race · Ring', render: r => escapeHTML(raceRing(r)) },
    { key: 'message', label: 'Reason', render: r => escapeHTML(reason(r) || '—') },
  ];
  const cards = rows.length ? `<ul class="public-cards sticker-log-cards">${rows.map(r => `<li class="public-card${r.status === 'rejected' || r.status === 'locked' ? ' is-dq' : ''}"><div class="pc-head"><code class="sticker-code">${escapeHTML(r.code)}</code>${result(r)}</div><div class="pc-line pc-mono"><span>${escapeHTML(formatDateSeconds(r.created_at))}</span></div>${memberName ? `<div class="pc-line"><span>${escapeHTML(memberName(r))}</span></div>` : ''}${r.race_name || r.pigeon_ring ? `<div class="pc-line"><span>${escapeHTML(raceRing(r))}</span></div>` : ''}${reason(r) ? `<div class="pc-line sticker-reason"><span>${escapeHTML(reason(r))}</span></div>` : ''}</li>`).join('')}</ul>` : '';
  return `<div class="sticker-log">${tableRows(rows, columns, empty, false)}${cards}</div>`;
}
