// Members & lofts → Join requests: members of other clubs asking to join this
// club. Approve or decline one by one, or tick several (Select all) and do them
// together; Member IDs are filled in with the next free numbers (member-clubs.sql).
import { supabase, escapeHTML, message, authError, formatDate } from '../../../assets/js/shared.js';
import { dmsText } from '../../../assets/js/my-coordinates.js';

// The member's name or loft name is already used in this club: maybe the same
// person added by hand, or another member's loft. Shown before approving.
const who = list => list.map(m => `${m.full_name || '—'} (ID ${m.member_no}${m.loft_name ? `, ${m.loft_name}` : ''})`).join('; ');
export function sameText(r) {
  const name = r.same_name || [], loft = r.same_loft_name || [];
  if (!name.length && !loft.length) return '';
  return `<span class="join-same" role="note">${name.length ? `<span><strong>Name already in your club:</strong> ${escapeHTML(who(name))}</span>` : ''}${loft.length ? `<span><strong>Loft name already in your club:</strong> ${escapeHTML(who(loft))}</span>` : ''}</span>`;
}

// Same name as a record of this club: merge the login into that record (keeps
// its Member ID, loft and history) or create a new member (sticker-many-clubs.sql).
export function mergeChoiceHTML(r) {
  const name = r.same_name || [];
  if (!name.length) return '';
  const free = name.filter(m => !m.has_account && m.member_id), taken = name.filter(m => m.has_account);
  return `<fieldset class="join-merge"><legend class="small">Is this the same person?</legend>
    ${free.map(m => `<label class="join-merge-pick"><input type="radio" name="join-merge-${r.id}" data-join-merge="${r.id}" value="${Number(m.member_id)}"> <span>Merge with ${escapeHTML(m.full_name || '—')} (ID ${escapeHTML(m.member_no)}): keep that ID, loft, birds and race history</span></label>`).join('')}
    ${taken.map(m => `<span class="small">${escapeHTML(m.full_name || '—')} (ID ${escapeHTML(m.member_no)}) has an AvilonX account: cannot be merged.</span>`).join('')}
    <label class="join-merge-pick"><input type="radio" name="join-merge-${r.id}" data-join-merge="${r.id}" value="new" checked> <span>Create a new member</span></label></fieldset>`;
}

export async function mountJoinRequests(panel, { onApproved = () => {}, onCount = () => {} } = {}) {
  if (!panel) return;
  const { data, error } = await supabase.rpc('admin_join_requests');
  const list = error ? [] : (data?.requests || []);
  onCount(list.length);
  if (!list.length) {
    panel.innerHTML = `<div class="panel-heading"><div class="join-head"><h3>Member requests</h3><p class="small">Members of other clubs who want to race with your club appear here.</p></div></div><p class="join-empty">${error ? 'Member requests are not set up yet. Run avilonx-update.sql.' : 'No requests right now.'}</p>`;
    return;
  }
  let next = Number(data.next_member_no) || 1;
  panel.innerHTML = `<div class="panel-heading"><div class="join-head"><h3>Member requests</h3><p class="small">Members of other clubs who want to race with your club.</p></div><span class="count-pill">${list.length} waiting</span></div>
    <div class="join-bar"><label class="join-all"><input type="checkbox" data-join-all> Select all</label>
      <button class="button primary" type="button" data-join-approve disabled>Approve selected</button>
      <button class="button secondary" type="button" data-join-decline disabled>Decline selected</button></div>
    <ul class="join-list">${list.map(r => `<li data-join-row="${r.id}">
      <label class="join-pick"><input type="checkbox" data-join-pick="${r.id}" aria-label="Select ${escapeHTML(r.full_name || r.loft_name)}"></label>
      <div class="join-who"><strong>${escapeHTML(r.full_name || '—')}</strong><span class="small">Loft: ${escapeHTML(r.loft_name)}${r.phone ? ` · ${escapeHTML(r.phone)}` : ''}</span>
        <span class="small">Member of: ${escapeHTML(r.clubs || '—')} · asked ${escapeHTML(formatDate(r.created_at))}</span>
        <span class="small join-loft">${r.same_loft === false ? '<strong>Different loft:</strong> ' : 'Same loft as in their first club: '}${r.latitude != null ? `<a href="https://www.google.com/maps?q=${Number(r.latitude)},${Number(r.longitude)}" target="_blank" rel="noopener">${escapeHTML(dmsText(r.latitude, 'latitude'))} ${escapeHTML(dmsText(r.longitude, 'longitude'))}</a>` : '—'}</span>${r.message ? `<span class="small join-msg">“${escapeHTML(r.message)}”</span>` : ''}${sameText(r)}${mergeChoiceHTML(r)}</div>
      <label class="field join-no"><span>Member ID</span><input data-join-no="${r.id}" maxlength="40" value="${next++}"></label>
      <div class="join-actions"><button class="text-button" type="button" data-join-one="${r.id}">Approve</button><button class="text-button danger-text" type="button" data-join-no-one="${r.id}">Decline</button></div></li>`).join('')}</ul>`;
  const picks = [...panel.querySelectorAll('[data-join-pick]')], all = panel.querySelector('[data-join-all]');
  const approveBtn = panel.querySelector('[data-join-approve]'), declineBtn = panel.querySelector('[data-join-decline]');
  const chosen = () => picks.filter(p => p.checked).map(p => Number(p.dataset.joinPick));
  const update = () => {
    const n = chosen().length;
    approveBtn.disabled = declineBtn.disabled = !n;
    approveBtn.textContent = n ? `Approve ${n}` : 'Approve selected'; declineBtn.textContent = n ? `Decline ${n}` : 'Decline selected';
    all.checked = n === picks.length; all.indeterminate = n > 0 && n < picks.length;
  };
  all.onchange = () => { picks.forEach(p => { p.checked = all.checked; }); update(); };
  picks.forEach(p => p.onchange = update);
  // The chosen record to merge with, or null for a new member.
  const mergeOf = id => { const v = panel.querySelector(`[data-join-merge="${id}"]:checked`)?.value; return v && v !== 'new' ? Number(v) : null; };
  panel.querySelectorAll('[data-join-merge]').forEach(radio => radio.onchange = () => {
    const id = radio.dataset.joinMerge; panel.querySelector(`[data-join-no="${id}"]`).closest('.join-no').hidden = mergeOf(id) !== null;
  });
  const decide = async (ids, approve) => {
    if (!ids.length) return;
    const merges = ids.map(mergeOf);
    const nos = ids.map((id, i) => merges[i] !== null ? null : panel.querySelector(`[data-join-no="${id}"]`).value.trim());
    const fresh = nos.filter(no => no !== null);
    if (approve && fresh.some(no => !no)) { message('Give each member a Member ID.', 'error'); return; }
    if (approve && new Set(fresh).size !== fresh.length) { message('Each member needs a different Member ID.', 'error'); return; }
    if (!confirm(`${approve ? 'Approve' : 'Decline'} ${ids.length} join request${ids.length === 1 ? '' : 's'}?`)) return;
    const { data: result, error: decideError } = await supabase.rpc('admin_decide_join_requests', approve
      ? { p_ids: ids, p_approve: true, p_member_nos: nos, p_merge_member_ids: merges }
      : { p_ids: ids, p_approve: false, p_member_nos: null });
    if (decideError) { message(authError(decideError), 'error'); return; }
    message(`${result?.done ?? ids.length} request${(result?.done ?? ids.length) === 1 ? '' : 's'} ${approve ? 'approved: they are now members of your club' : 'declined'}.`, 'success');
    if (approve) onApproved();
    mountJoinRequests(panel, { onApproved, onCount });
  };
  approveBtn.onclick = () => decide(chosen(), true);
  declineBtn.onclick = () => decide(chosen(), false);
  panel.querySelectorAll('[data-join-one]').forEach(b => b.onclick = () => decide([Number(b.dataset.joinOne)], true));
  panel.querySelectorAll('[data-join-no-one]').forEach(b => b.onclick = () => decide([Number(b.dataset.joinNoOne)], false));
}
