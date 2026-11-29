// Member Settings → My clubs: the clubs this member belongs to (On / Off), join
// requests waiting for approval, and "Join another club" (member-clubs.sql).
import { supabase, escapeHTML, message, authError } from '../../../assets/js/shared.js';

export async function mountMyClubs(panel) {
  const [{ data, error }, { data: allClubs }] = await Promise.all([supabase.rpc('member_my_clubs'), supabase.rpc('public_result_clubs')]);
  if (error) { panel.hidden = true; console.warn('My clubs unavailable:', error.message); return; }
  panel.hidden = false;
  const clubs = data?.clubs || [], requests = data?.requests || [], pending = requests.filter(r => r.status === 'pending');
  const taken = new Set([...clubs.map(c => c.club_id), ...pending.map(r => r.club_id)]);
  const free = (allClubs || []).filter(c => !taken.has(c.club_id));
  const firstLoft = clubs.find(c => c.is_first)?.loft_name || clubs[0]?.loft_name || '';
  panel.innerHTML = `<div class="panel-heading"><h3>My clubs</h3><span class="count-pill">${clubs.filter(c => c.is_on).length} on</span></div>
    <p class="small">Switch a club Off to hide it: you cannot clock in its races while it is Off. To clock in a club, your bird must be entered in its race (its NFC tag or sticker on that club's Race entries).</p>
    <ul class="my-clubs">${clubs.map(c => `<li class="${c.is_on ? 'is-on' : 'is-off'}">
      <div><strong>${escapeHTML(c.club_name)}</strong><span class="small">Member ID ${escapeHTML(c.member_no || '—')} · ${escapeHTML(c.loft_name || '')}</span></div>
      <label class="my-club-switch"><input type="checkbox" role="switch" data-club-on="${c.club_id}" ${c.is_on ? 'checked' : ''} aria-label="${escapeHTML(c.club_name)} on or off"><span>${c.is_on ? 'On' : 'Off'}</span></label></li>`).join('')}</ul>
    ${requests.length ? `<h4 class="my-clubs-sub">Join requests</h4><ul class="my-clubs my-clubs-requests">${requests.map(r => `<li><div><strong>${escapeHTML(r.club_name)}</strong><span class="small">${r.status === 'pending' ? 'Waiting for the club to approve' : r.status === 'approved' ? 'Approved' : 'Declined by the club'}</span></div>${r.status === 'pending' ? `<button class="text-button danger-text" type="button" data-cancel-join="${r.id}">Cancel</button>` : `<span class="tag ${r.status === 'approved' ? 'verified' : 'closed'}">${r.status === 'approved' ? 'Approved' : 'Declined'}</span>`}</li>`).join('')}</ul>` : ''}
    <details class="my-clubs-join"${free.length ? '' : ' hidden'}><summary class="button secondary">＋ Join another club</summary>
      <form class="form-grid" data-join-form>
        <label class="field"><span>Club</span><select name="club_id" required><option value="">Choose a club</option>${free.map(c => `<option value="${c.club_id}">${escapeHTML(c.club_name)}</option>`).join('')}</select></label>
        <label class="field"><span>Loft name in that club</span><input name="loft_name" required minlength="2" maxlength="120" value="${escapeHTML(firstLoft)}"></label>
        <label class="field"><span>Message (optional)</span><input name="message" maxlength="500" placeholder="e.g. I race with my loft in Lipa"></label>
        <div class="form-actions"><button class="button primary" type="submit">Send request</button></div>
      </form></details>`;
  panel.querySelectorAll('[data-club-on]').forEach(box => box.onchange = async () => {
    box.disabled = true;
    const { error: setError } = await supabase.rpc('member_set_club_on', { p_club_id: Number(box.dataset.clubOn), p_on: box.checked });
    box.disabled = false;
    if (setError) { box.checked = !box.checked; message(authError(setError), 'error'); return; }
    box.nextElementSibling.textContent = box.checked ? 'On' : 'Off'; box.closest('li').className = box.checked ? 'is-on' : 'is-off';
    message(box.checked ? 'Club switched On: its races are open to you.' : 'Club switched Off: hidden, no clocking there.', 'success');
    window.dispatchEvent(new Event('app:refresh'));
  });
  panel.querySelectorAll('[data-cancel-join]').forEach(button => button.onclick = async () => {
    const { error: cancelError } = await supabase.rpc('member_cancel_join', { p_request_id: Number(button.dataset.cancelJoin) });
    if (cancelError) { message(authError(cancelError), 'error'); return; }
    message('Request cancelled.', 'success'); mountMyClubs(panel);
  });
  const form = panel.querySelector('[data-join-form]');
  if (form) form.onsubmit = async event => {
    event.preventDefault();
    const button = form.querySelector('[type=submit]'); button.disabled = true;
    const { error: joinError } = await supabase.rpc('member_join_club', { p_club_id: Number(form.elements.club_id.value), p_loft_name: form.elements.loft_name.value, p_message: form.elements.message.value });
    button.disabled = false;
    if (joinError) { message(authError(joinError), 'error'); return; }
    message('Request sent. The club admin will approve it.', 'success'); mountMyClubs(panel);
  };
}
