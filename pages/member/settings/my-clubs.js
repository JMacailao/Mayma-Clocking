// Member Settings → My clubs: the clubs this member belongs to (On / Off), join
// requests waiting for approval, and "Join another club" (member-clubs.sql).
import { supabase, escapeHTML, message, authError } from '../../../assets/js/shared.js';
import { dmsText } from '../../../assets/js/my-coordinates.js';

// The club already has a member with this member's name, or a loft with this
// loft name (join-duplicates.sql): a warning only, the request can still be sent.
export function joinWarning(r, loft = r?.loft_name) {
  const notes = [];
  if (r?.same_name) notes.push('A member with your name is already in this club. The club may have added you before: say so in the message, so the admin does not make a second record.');
  if (r?.same_loft_name) notes.push(`The loft name “${loft || ''}” is already used in this club. Use your own loft name, or explain in the message.`);
  return notes.length ? `<span class="join-same" role="note">${notes.map(n => `<span>${escapeHTML(n)}</span>`).join('')}</span>` : '';
}

export async function mountMyClubs(panel) {
  const [{ data, error }, { data: allClubs }] = await Promise.all([supabase.rpc('member_my_clubs'), supabase.rpc('public_result_clubs')]);
  if (error) { panel.hidden = true; console.warn('My clubs unavailable:', error.message); return; }
  panel.hidden = false;
  const clubs = data?.clubs || [], requests = data?.requests || [], pending = requests.filter(r => r.status === 'pending');
  const taken = new Set([...clubs.map(c => c.club_id), ...pending.map(r => r.club_id)]);
  const free = (allClubs || []).filter(c => !taken.has(c.club_id));
  const firstLoft = clubs.find(c => c.is_first)?.loft_name || clubs[0]?.loft_name || '';
  const firstClub = clubs.find(c => c.is_first)?.club_name || clubs[0]?.club_name || 'my first club';
  const onCount = clubs.filter(c => c.is_on).length;
  panel.innerHTML = `<div class="panel-heading"><h3>My clubs</h3><span class="count-pill">${clubs.filter(c => c.is_on).length} on</span></div>
    <p class="small">Switch a club Off to hide it: you cannot clock in its races while it is Off. At least one club stays On. To clock in a club, your bird must be entered in its race (its NFC tag or sticker on that club's Race entries).</p>
    <ul class="my-clubs">${clubs.map(c => `<li class="${c.is_on ? 'is-on' : 'is-off'}">
      <div><strong>${escapeHTML(c.club_name)}</strong><span class="small">Member ID ${escapeHTML(c.member_no || '—')} · ${escapeHTML(c.loft_name || '')}</span></div>
      <label class="my-club-switch"><input type="checkbox" role="switch" data-club-on="${c.club_id}" ${c.is_on ? 'checked' : ''} ${c.is_on && onCount === 1 ? 'disabled title="Keep at least one club On"' : ''} aria-label="${escapeHTML(c.club_name)} on or off"><span>${c.is_on ? 'On' : 'Off'}</span></label></li>`).join('')}</ul>
    ${requests.length ? `<h4 class="my-clubs-sub">Join requests</h4><ul class="my-clubs my-clubs-requests">${requests.map(r => `<li><div><strong>${escapeHTML(r.club_name)}</strong><span class="small">${r.status === 'pending' ? 'Waiting for the club to approve' : r.status === 'approved' ? 'Approved' : 'Declined by the club'}</span>${r.status === 'pending' ? joinWarning(r) : ''}</div>${r.status === 'pending' ? `<button class="text-button danger-text" type="button" data-cancel-join="${r.id}">Cancel</button>` : `<span class="tag ${r.status === 'approved' ? 'verified' : 'closed'}">${r.status === 'approved' ? 'Approved' : 'Declined'}</span>`}</li>`).join('')}</ul>` : ''}
    <details class="my-clubs-join"${free.length ? '' : ' hidden'}><summary class="button secondary">＋ Join another club</summary>
      <form class="form-grid" data-join-form>
        <label class="field"><span>Club</span><select name="club_id" required><option value="">Choose a club</option>${free.map(c => `<option value="${c.club_id}">${escapeHTML(c.club_name)}</option>`).join('')}</select></label>
        <label class="field"><span>Loft name in that club</span><input name="loft_name" required minlength="2" maxlength="120" value="${escapeHTML(firstLoft)}"></label>
        <div class="my-clubs-check" data-join-check aria-live="polite"></div>
        <label class="my-clubs-same"><input type="checkbox" name="same_loft" checked> <span>Same loft (same location) as in ${escapeHTML(firstClub)}</span></label>
        <div class="my-clubs-loft" data-loft-location hidden>
          <p class="small">Race distances are measured to this loft. Stand at the loft and press the button, or type the decimal coordinates.</p>
          <div class="form-actions"><button class="button secondary" type="button" data-loft-gps>Use my phone's location here</button><span class="small" data-loft-gps-status role="status"></span></div>
          <div class="form-grid"><label class="field"><span>Latitude (decimal)</span><input name="latitude" inputmode="decimal" placeholder="e.g. 13.9411"></label><label class="field"><span>Longitude (decimal)</span><input name="longitude" inputmode="decimal" placeholder="e.g. 121.1631"></label></div>
        </div>
        <label class="field"><span>Message (optional)</span><input name="message" maxlength="500" placeholder="e.g. I race with my loft in Lipa"></label>
        <div class="form-actions"><button class="button primary" type="submit">Send request</button></div>
      </form></details>`;
  panel.querySelectorAll('[data-club-on]').forEach(box => box.onchange = async () => {
    box.disabled = true;
    const { error: setError } = await supabase.rpc('member_set_club_on', { p_club_id: Number(box.dataset.clubOn), p_on: box.checked });
    box.disabled = false;
    if (setError) { box.checked = !box.checked; message(authError(setError), 'error'); return; }
    box.nextElementSibling.textContent = box.checked ? 'On' : 'Off'; box.closest('li').className = box.checked ? 'is-on' : 'is-off';
    // The last club On cannot be switched Off.
    const boxes = [...panel.querySelectorAll('[data-club-on]')], on = boxes.filter(b => b.checked).length;
    boxes.forEach(b => { b.disabled = b.checked && on === 1; b.title = b.disabled ? 'Keep at least one club On' : ''; });
    message(box.checked ? 'Club switched On: its races are open to you.' : 'Club switched Off: hidden, no clocking there.', 'success');
    window.dispatchEvent(new Event('app:refresh'));
  });
  panel.querySelectorAll('[data-cancel-join]').forEach(button => button.onclick = async () => {
    const { error: cancelError } = await supabase.rpc('member_cancel_join', { p_request_id: Number(button.dataset.cancelJoin) });
    if (cancelError) { message(authError(cancelError), 'error'); return; }
    message('Request cancelled.', 'success'); mountMyClubs(panel);
  });
  const form = panel.querySelector('[data-join-form]');
  if (form) {
    // A different loft: its location, from the phone's GPS or typed in.
    const loftBox = form.querySelector('[data-loft-location]'), gpsStatus = form.querySelector('[data-loft-gps-status]');
    form.elements.same_loft.onchange = () => { loftBox.hidden = form.elements.same_loft.checked; };
    // Before sending: is the name or loft name already in the chosen club?
    const checkBox = form.querySelector('[data-join-check]');
    let timer = 0, asked = 0;
    const check = async () => {
      const club = Number(form.elements.club_id.value), loft = form.elements.loft_name.value.trim(), ask = ++asked;
      if (!club) { checkBox.innerHTML = ''; return; }
      const { data: found, error: checkError } = await supabase.rpc('member_join_check', { p_club_id: club, p_loft_name: loft });
      if (ask !== asked) return;
      checkBox.innerHTML = checkError ? '' : joinWarning(found, loft);
    };
    form.elements.club_id.onchange = check;
    form.elements.loft_name.oninput = () => { clearTimeout(timer); timer = setTimeout(check, 400); };
    form.querySelector('[data-loft-gps]').onclick = () => {
      if (!('geolocation' in navigator)) { gpsStatus.textContent = 'This browser cannot read the location. Type the coordinates.'; return; }
      gpsStatus.textContent = 'Getting the location… keep the phone still, outdoors.';
      navigator.geolocation.getCurrentPosition(({ coords }) => {
        form.elements.latitude.value = coords.latitude.toFixed(7); form.elements.longitude.value = coords.longitude.toFixed(7);
        gpsStatus.textContent = `${dmsText(coords.latitude, 'latitude')}  ${dmsText(coords.longitude, 'longitude')} · about ${Math.round(coords.accuracy)} m${coords.accuracy > 30 ? '. Not very exact: try again outdoors, or use My coordinates.' : ''}`;
      }, () => { gpsStatus.textContent = 'Could not get the location. Allow location, turn on GPS, or type the coordinates.'; }, { enableHighAccuracy: true, timeout: 30000, maximumAge: 0 });
    };
    form.onsubmit = async event => {
    event.preventDefault();
    let lat = null, lng = null;
    if (!form.elements.same_loft.checked) {
      lat = Number(form.elements.latitude.value); lng = Number(form.elements.longitude.value);
      if (!form.elements.latitude.value.trim() || !form.elements.longitude.value.trim() || !(Math.abs(lat) <= 90) || !(Math.abs(lng) <= 180)) {
        message('Enter the new loft\'s location (press "Use my phone\'s location here" at the loft), or tick "Same loft".', 'error'); return;
      }
    }
    const button = form.querySelector('[type=submit]'); button.disabled = true;
    const args = { p_club_id: Number(form.elements.club_id.value), p_loft_name: form.elements.loft_name.value, p_message: form.elements.message.value };
    if (lat !== null) Object.assign(args, { p_latitude: lat, p_longitude: lng });
    const { error: joinError } = await supabase.rpc('member_join_club', args);
    button.disabled = false;
    if (joinError) { message(authError(joinError), 'error'); return; }
    message('Request sent. The club admin will approve it.', 'success'); mountMyClubs(panel);
    };
  }
}
