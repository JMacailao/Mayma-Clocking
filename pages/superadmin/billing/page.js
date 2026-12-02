// Super Admin → Billing: prepaid credits (credits.sql). Credit requests to
// approve or decline (with the receipt photo), every club's balance, and per
// club: add or remove credits, price per bird, warning, close / reopen, its
// credit history and its old bills (billing.sql).
import { supabase, escapeHTML, message, authError, formatDate, loadSpreadsheetParser } from '../../../assets/js/shared.js';
import { mountPush } from '../../../assets/js/push.js';
import { money, credits, requestTag, ledgerTable, printCreditReceipt, RECEIPT_BUCKET, QR_BUCKET, paymentCardsHtml, bindCopyButtons, period, statusTag, printBill } from '../../../assets/js/billing.js';

export async function render(view) {
  let clubs = [], requests = [];
  view.innerHTML = `<div class="split-heading"><div><h2>Billing</h2><p>Manage club credits, payments, and billing settings. 1 credit = ₱1; each bird entered uses the club's price per bird. Non-refundable; practice races are free.</p></div></div>
  <div class="billing-tabs" role="tablist" aria-label="Billing">
    <button type="button" role="tab" data-billing-tab="clubs" aria-selected="true">Clubs</button>
    <button type="button" role="tab" data-billing-tab="requests" aria-selected="false">Requests <span class="tab-badge" data-requests-badge hidden></span></button>
    <button type="button" role="tab" data-billing-tab="payment" aria-selected="false">Payment details</button>
    <button type="button" role="tab" data-billing-tab="notifications" aria-selected="false">Notifications</button>
  </div>
  <div data-billing-pane="clubs" role="tabpanel">
    <div class="billing-stats"><article class="billing-stat"><span>Credits bought</span><strong data-stat-bought>—</strong><small>This month</small></article><article class="billing-stat"><span>Credits used</span><strong data-stat-used>—</strong><small>This month</small></article><article class="billing-stat"><span>Credits left</span><strong data-stat-left>—</strong><small>All clubs now</small></article></div>
    <section class="panel"><div class="panel-heading"><h3>Club accounts</h3><button class="text-button billing-export" type="button" data-bill-export><svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 4v11M7 10l5 5 5-5M5 20h14"/></svg>Export Excel</button></div>
    <form class="billing-inline price-all" data-price-all><label class="field"><span>Price per bird, all clubs (₱)</span><input type="number" name="price" min="0" max="10000" step="0.01" required placeholder="e.g. 5"></label><button class="button secondary" type="submit">Apply to all clubs</button><small class="small">New entries in every club use this price. You can still change one club's price by opening it.</small></form>
    <div data-bill-table></div></section>
  </div>
  <div data-billing-pane="requests" role="tabpanel" hidden>
  <section class="panel" data-requests-panel><div class="panel-heading"><h3>Credit requests</h3><span class="count-pill" data-requests-count></span></div><div data-requests></div></section>
  </div>
  <div data-billing-pane="payment" role="tabpanel" hidden>
  <section class="panel" data-pay-panel><div class="panel-heading"><div><h3>Payment details for clubs</h3><p class="small">Clubs see these on Billing → Buy credits: scan the QR or send to the number.</p></div><button class="button secondary" type="button" data-pay-add>＋ Add payment details</button></div>
    <form class="form-grid pay-form" data-pay-form hidden>
      <label class="field"><span>Name</span><input name="label" maxlength="60" required list="pay-labels" placeholder="e.g. GCash, Maya, BDO"><datalist id="pay-labels"><option>GCash</option><option>Maya</option><option>BDO</option><option>BPI</option><option>Metrobank</option><option>Landbank</option><option>Security Bank</option><option>UnionBank</option></datalist></label>
      <label class="field"><span>Account name</span><input name="account_name" maxlength="120" placeholder="e.g. Juan Dela Cruz"></label>
      <label class="field"><span>Account / mobile number</span><input name="account_number" maxlength="60" placeholder="e.g. 0917 123 4567"></label>
      <label class="field"><span>QR code image</span><input type="file" name="qr" accept="image/png,image/jpeg,image/webp"><small class="small" data-pay-qr-now></small></label>
      <label class="field"><span>Note (optional)</span><input name="note" maxlength="300" placeholder="e.g. Send a screenshot after paying"></label>
      <label class="field"><span>Order</span><input type="number" name="sort_order" value="0" step="1"></label>
      <label class="billing-check"><input type="checkbox" name="is_active" checked> Show to clubs</label>
      <div class="form-actions"><button class="button primary" type="submit">Save</button><button class="button secondary" type="button" data-pay-cancel>Cancel</button></div>
    </form>
    <div class="pay-admin-list" data-pay-list></div></section>
  </div>
  <div data-billing-pane="notifications" role="tabpanel" hidden>
  <section class="panel narrow" data-push-panel hidden></section>
  </div>
  <dialog class="billing-dialog" data-club-dialog aria-labelledby="billing-club-title"><section class="panel" data-club-panel></section></dialog>`;
  const table = view.querySelector('[data-bill-table]'), dialog = view.querySelector('[data-club-dialog]'), panel = view.querySelector('[data-club-panel]');
  const clubName = id => clubs.find(c => Number(c.club_id) === Number(id))?.club_name || `Club ${id}`;
  const statusHtml = c => `${Number(c.balance) < Number(c.bird_price) ? '<span class="tag rejected">No credits</span>' : Number(c.balance) < Number(c.bird_price) * 40 ? '<span class="tag pending">Low</span>' : '<span class="tag verified">OK</span>'}${Number(c.pending) ? ` <span class="tag pending">${c.pending} waiting</span>` : ''}${c.is_closed ? ' <span class="tag closed">Closed</span>' : ''}${Number(c.open_warnings) ? ' <span class="tag pending">Warning not seen</span>' : ''}`;
  const rpc = async (name, args, done) => { const { data, error } = await supabase.rpc(name, args); if (error) { message(authError(error), 'error'); return null; } if (done) message(done, 'success'); await load(); return data ?? true; };
  // The receipt photo (or PDF) in a pop-up on this page.
  const receiptLink = async path => {
    const { data, error } = await supabase.storage.from(RECEIPT_BUCKET).createSignedUrl(path, 600);
    if (error) { message(`The receipt photo could not be opened: ${error.message}`, 'error'); return; }
    const box = document.createElement('dialog'); box.className = 'credit-receipt-dialog'; box.setAttribute('aria-label', 'Payment receipt');
    box.innerHTML = `<div class="credit-receipt-head"><strong>Payment receipt</strong><button class="race-point-close" type="button" aria-label="Close">×</button></div>${/\.pdf$/i.test(path) ? `<iframe src="${escapeHTML(data.signedUrl)}" title="Payment receipt"></iframe>` : `<img src="${escapeHTML(data.signedUrl)}" alt="Payment receipt">`}`;
    document.body.append(box); box.querySelector('button').onclick = () => box.close(); box.addEventListener('close', () => box.remove()); box.showModal();
  };

  // Payment details for clubs (payment-methods.sql): add, edit, hide, remove, with a QR image.
  const payForm = view.querySelector('[data-pay-form]'), payList = view.querySelector('[data-pay-list]');
  const qrUrl = path => supabase.storage.from(QR_BUCKET).getPublicUrl(path).data.publicUrl;
  let payMethods = [], editing = null;
  const openPayForm = method => {
    editing = method || null; payForm.reset(); payForm.hidden = false;
    for (const name of ['label', 'account_name', 'account_number', 'note']) payForm.elements[name].value = method?.[name] || '';
    payForm.elements.sort_order.value = method?.sort_order ?? payMethods.length;
    payForm.elements.is_active.checked = method ? method.is_active !== false : true;
    payForm.querySelector('[data-pay-qr-now]').textContent = method?.qr_path ? 'A QR image is saved. Choose a new one to replace it.' : 'PNG or JPG, up to 2 MB.';
    payForm.elements.label.focus();
  };
  const loadPay = async () => {
    const { data, error } = await supabase.from('payment_methods').select('*').order('sort_order').order('id');
    if (error) { payList.innerHTML = `<p class="notice warning">${escapeHTML(/payment_methods/.test(error.message || '') ? 'Payment details are not set up yet. Run avilonx-update.sql in the Supabase SQL Editor.' : authError(error))}</p>`; return; }
    payMethods = data || [];
    payList.innerHTML = payMethods.length ? paymentCardsHtml(payMethods, qrUrl) : '<p class="small">No payment details yet. Add your GCash or bank account so clubs know where to pay.</p>';
    payList.querySelectorAll('[data-pay-method]').forEach(card => {
      const m = payMethods.find(x => String(x.id) === card.dataset.payMethod);
      card.insertAdjacentHTML('beforeend', `<div class="pay-admin-actions"><button class="button secondary" type="button" data-pay-edit>Edit</button><button class="button secondary" type="button" data-pay-toggle>${m.is_active ? 'Hide from clubs' : 'Show to clubs'}</button><button class="text-button danger-text" type="button" data-pay-remove>Remove</button></div>`);
      card.querySelector('[data-pay-edit]').onclick = () => openPayForm(m);
      card.querySelector('[data-pay-toggle]').onclick = async () => { const { error: toggleError } = await supabase.from('payment_methods').update({ is_active: !m.is_active, updated_at: new Date().toISOString() }).eq('id', m.id); if (toggleError) { message(authError(toggleError), 'error'); return; } message(m.is_active ? 'Hidden from clubs.' : 'Shown to clubs.', 'success'); loadPay(); };
      card.querySelector('[data-pay-remove]').onclick = async () => {
        if (!confirm(`Remove ${m.label}${m.account_number ? ` (${m.account_number})` : ''}? Clubs will no longer see it.`)) return;
        const { error: removeError } = await supabase.from('payment_methods').delete().eq('id', m.id);
        if (removeError) { message(authError(removeError), 'error'); return; }
        if (m.qr_path) await supabase.storage.from(QR_BUCKET).remove([m.qr_path]);
        message('Removed.', 'success'); loadPay();
      };
    });
    bindCopyButtons(payList, text => message(text, 'success'));
  };
  view.querySelector('[data-pay-add]').onclick = () => openPayForm(null);
  payForm.querySelector('[data-pay-cancel]').onclick = () => { payForm.hidden = true; editing = null; };
  payForm.onsubmit = async event => {
    event.preventDefault();
    const file = payForm.elements.qr.files[0], button = payForm.querySelector('[type=submit]');
    const row = { label: payForm.elements.label.value.trim(), account_name: payForm.elements.account_name.value.trim() || null, account_number: payForm.elements.account_number.value.trim() || null,
      note: payForm.elements.note.value.trim() || null, sort_order: Number(payForm.elements.sort_order.value) || 0, is_active: payForm.elements.is_active.checked, updated_at: new Date().toISOString() };
    if (row.label.length < 2) { message('Enter the name, for example GCash or BDO.', 'error'); return; }
    if (!file && !editing?.qr_path && !row.account_number) { message('Add the account number or a QR code image.', 'error'); return; }
    if (file && file.size > 2 * 1024 * 1024) { message('The QR image is over 2 MB. Choose a smaller one.', 'error'); return; }
    button.disabled = true;
    try {
      let oldQr = null;
      if (file) {
        const ext = (file.name.split('.').pop() || 'png').toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 5) || 'png', path = `${Date.now()}.${ext}`;
        const { error: uploadError } = await supabase.storage.from(QR_BUCKET).upload(path, file, { contentType: file.type || 'image/png', upsert: false });
        if (uploadError) throw new Error(`The QR image could not be uploaded: ${uploadError.message}`);
        row.qr_path = path; oldQr = editing?.qr_path || null;
      }
      const { error: saveError } = editing ? await supabase.from('payment_methods').update(row).eq('id', editing.id) : await supabase.from('payment_methods').insert(row);
      if (saveError) { if (row.qr_path) await supabase.storage.from(QR_BUCKET).remove([row.qr_path]); throw new Error(authError(saveError)); }
      if (oldQr) await supabase.storage.from(QR_BUCKET).remove([oldQr]);
      message(editing ? 'Payment details saved.' : 'Payment details added. Clubs see them on Buy credits.', 'success');
      payForm.hidden = true; editing = null; await loadPay();
    } catch (saveError) { message(saveError.message, 'error'); } finally { button.disabled = false; }
  };

  const drawRequests = () => {
    const waiting = requests.filter(r => r.status === 'pending');
    view.querySelector('[data-requests-count]').textContent = `${waiting.length} waiting`;
    const badge = view.querySelector('[data-requests-badge]'); badge.hidden = !waiting.length; badge.textContent = String(waiting.length);
    view.querySelector('[data-requests]').innerHTML = waiting.length ? `<ul class="billing-bills credit-requests">${waiting.map(r => `<li data-request="${r.id}"><div><strong>${escapeHTML(clubName(r.club_id))}</strong> · ${escapeHTML(credits(r.credits))} · <strong>${money(r.amount)}</strong><br>
      <span class="small">Sent ${escapeHTML(formatDate(r.requested_at))} · ${escapeHTML(r.pay_method)}${r.pay_reference ? ` · Ref. <strong>${escapeHTML(r.pay_reference)}</strong>` : ''}${r.pay_note ? ` · ${escapeHTML(r.pay_note)}` : ''}</span></div>
      <div class="billing-bill-actions">${r.receipt_path ? `<button class="button secondary" type="button" data-view-receipt="${r.id}">View receipt</button>` : ''}<button class="button primary" type="button" data-approve="${r.id}">Approve</button><button class="text-button danger-text" type="button" data-decline="${r.id}">Decline</button></div></li>`).join('')}</ul>`
      : '<p class="small">No requests waiting.</p>';
    view.querySelectorAll('[data-view-receipt]').forEach(button => button.onclick = () => receiptLink(requests.find(r => String(r.id) === button.dataset.viewReceipt).receipt_path));
    view.querySelectorAll('[data-approve]').forEach(button => button.onclick = async () => {
      const r = requests.find(x => String(x.id) === button.dataset.approve);
      if (!confirm(`Approve ${credits(r.credits)} for ${clubName(r.club_id)}?\n\nOnly approve after you received ${money(r.amount)}${r.pay_reference ? ` (Ref. ${r.pay_reference})` : ''}.`)) return;
      button.disabled = true;
      const done = await rpc('superadmin_approve_credits', { p_id: r.id, p_note: '' });
      if (done) message(`Approved. ${credits(r.credits)} added to ${clubName(r.club_id)}. Receipt ${done.receipt_no}.`, 'success');
      else button.disabled = false;
    });
    view.querySelectorAll('[data-decline]').forEach(button => button.onclick = async () => {
      const r = requests.find(x => String(x.id) === button.dataset.decline);
      const reason = prompt(`Decline ${credits(r.credits)} for ${clubName(r.club_id)}? Write the reason (the club admin sees it):`, 'Payment not received');
      if (!reason) return;
      await rpc('superadmin_decline_credits', { p_id: r.id, p_reason: reason }, 'Request declined.');
    });
  };
  const draw = () => {
    const balance = clubs.reduce((n, c) => n + Number(c.balance), 0), used = clubs.reduce((n, c) => n + Number(c.used_this_month), 0), bought = clubs.reduce((n, c) => n + Number(c.bought_this_month), 0);
    const fmt = n => Number(n).toLocaleString('en-PH', { maximumFractionDigits: 2 });
    view.querySelector('[data-stat-bought]').textContent = fmt(bought); view.querySelector('[data-stat-used]').textContent = fmt(used); view.querySelector('[data-stat-left]').textContent = fmt(balance);
    table.innerHTML = `<div class="table-scroll"><table class="billing-table"><thead><tr><th>Club</th><th>Credits left</th><th>Price/bird</th><th>Status</th></tr></thead><tbody>${clubs.length ? clubs.map(c => `<tr>
      <td data-label="Club"><button class="race-point-open" type="button" data-open-club="${escapeHTML(c.club_id)}">${escapeHTML(c.club_name)}</button></td>
      <td data-label="Credits left">${fmt(c.balance)}</td>
      <td data-label="Price/bird">${money(c.bird_price).replace(/\.00$/, '')}</td>
      <td data-label="Status">${statusHtml(c)}</td></tr>`).join('') : '<tr><td colspan="4" class="empty-cell">No clubs yet.</td></tr>'}</tbody></table></div>`;
    table.querySelectorAll('[data-open-club]').forEach(button => button.onclick = () => openClub(Number(button.dataset.openClub)));
  };
  async function load() {
    const [{ data, error }, { data: reqs, error: reqError }] = await Promise.all([
      supabase.rpc('superadmin_credit_overview'),
      supabase.from('credit_purchases').select('*').order('requested_at', { ascending: true }).limit(1000)]);
    if (error || reqError) { message(/superadmin_credit_overview|credit_purchases/.test(String((error || reqError).message || '')) ? 'Credits are not set up yet. Run avilonx-update.sql in the Supabase SQL Editor.' : authError(error || reqError), 'error'); return; }
    clubs = data || []; requests = reqs || [];
    draw(); drawRequests();
    if (dialog.open && panel.dataset.club) openClub(Number(panel.dataset.club));
  }

  view.querySelector('[data-bill-export]').onclick = async () => {
    try {
      const XLSX = await loadSpreadsheetParser(), book = XLSX.utils.book_new();
      const sheet = XLSX.utils.aoa_to_sheet([['Club', 'Credits left', 'Price per bird', 'Used this month', 'Bought this month', 'Requests waiting', 'Closed'],
        ...clubs.map(c => [c.club_name, Number(c.balance), Number(c.bird_price), Number(c.used_this_month), Number(c.bought_this_month), Number(c.pending), c.is_closed ? 'Yes' : 'No'])]);
      XLSX.utils.book_append_sheet(book, sheet, 'Credits'); XLSX.writeFile(book, `avilonx-credits-${new Date().toISOString().slice(0, 10)}.xlsx`);
    } catch (error) { message(error.message || 'Could not export.', 'error'); }
  };

  // One club: add or remove credits, price, warning, close / reopen, history, old bills.
  async function openClub(clubId) {
    const club = clubs.find(c => Number(c.club_id) === clubId); if (!club) return;
    panel.dataset.club = String(clubId);
    const [{ data: ledger }, { data: warnings }, { data: bills }] = await Promise.all([
      supabase.from('credit_ledger').select('*').eq('club_id', clubId).order('created_at', { ascending: false }).limit(300),
      supabase.rpc('superadmin_billing_warnings', { p_club_id: clubId }),
      Promise.resolve(supabase.rpc('billing_bills', { p_club_id: clubId })).catch(() => ({ data: [] }))]);
    const clubRequests = requests.filter(r => Number(r.club_id) === clubId).slice().reverse();
    panel.innerHTML = `<div class="panel-heading billing-dialog-head"><div><h3 id="billing-club-title">${escapeHTML(club.club_name)}</h3><p class="small">${statusHtml(club)}</p></div><button class="race-point-close" type="button" data-close-club aria-label="Close">×</button></div>
    <div class="billing-sections">
      <section><h4>Credits left: ${Number(club.balance).toLocaleString('en-PH', { maximumFractionDigits: 2 })}</h4><p class="small">Add credits (for example a free bonus) or remove them (a minus number). The club admin sees the reason in their credit history.</p>
        <div class="billing-inline"><label class="field"><span>Credits (+ add, − remove)</span><input type="number" step="1" data-adjust placeholder="e.g. 500 or -100"></label><label class="field"><span>Reason</span><input maxlength="300" data-adjust-reason placeholder="e.g. Bonus for the derby"></label><button class="button secondary" type="button" data-save-adjust>Save</button></div></section>
      <section><h4>Price per bird</h4><div class="billing-inline"><label class="field"><span>Credits per bird (₱)</span><input type="number" min="0" max="10000" step="0.01" data-price value="${escapeHTML(club.bird_price)}"></label><button class="button secondary" type="button" data-save-price>Save price</button></div><p class="small">New entries use the new price. 0 = birds are free.</p></section>
      <section><h4>Send a warning</h4><p class="small">It pops up on the club admin's screen until they close it.</p><label class="field"><span>Message</span><textarea rows="3" maxlength="1000" data-warning-text>${Number(club.balance) < Number(club.bird_price) * 40 ? `Your AvilonX credits are low (${escapeHTML(credits(club.balance))}). Buy credits on Billing before race day.` : ''}</textarea></label><button class="button secondary" type="button" data-send-warning>Send warning</button>
        ${(warnings || []).length ? `<ul class="billing-log">${warnings.map(w => `<li>${escapeHTML(formatDate(w.created_at))}: ${escapeHTML(w.message)} — ${w.seen_at ? `<span class="tag verified">Seen ${escapeHTML(formatDate(w.seen_at))}</span>` : '<span class="tag pending">Not seen yet</span>'}</li>`).join('')}</ul>` : ''}</section>
      <section><h4>Club account</h4>${club.is_closed ? `<p><span class="tag closed">Closed</span> ${escapeHTML(club.closed_reason || '')}</p><button class="button primary" type="button" data-reopen>Reopen club account</button>`
        : `<p class="small">Closing locks out the club admin and staff (members and loft readers keep clocking) until you reopen it.</p><label class="field"><span>Reason (the club admin sees it)</span><input maxlength="500" data-close-reason></label><button class="button danger-button" type="button" data-close-account>Close club account</button>`}</section>
      <details class="billing-more" open><summary>Credit requests (${clubRequests.length})</summary>${clubRequests.length ? `<ul class="billing-bills credit-requests">${clubRequests.map(r => `<li><div><strong>${escapeHTML(credits(r.credits))}</strong> · ${money(r.amount)} ${requestTag(r)}<br><span class="small">${escapeHTML(formatDate(r.requested_at))} · ${escapeHTML(r.pay_method)}${r.pay_reference ? ` · Ref. ${escapeHTML(r.pay_reference)}` : ''}${r.receipt_no ? ` · ${escapeHTML(r.receipt_no)}` : ''}${r.decision_note ? ` · ${escapeHTML(r.decision_note)}` : ''}</span></div><div class="billing-bill-actions">${r.receipt_path ? `<button class="button secondary" type="button" data-club-receipt="${r.id}">View receipt</button>` : ''}${r.status === 'approved' ? `<button class="button secondary" type="button" data-print-receipt="${r.id}">Print receipt</button>` : ''}</div></li>`).join('')}</ul>` : '<p class="small">No requests yet.</p>'}</details>
      <details class="billing-more"><summary>Credit history</summary>${ledgerTable(ledger || [])}</details>
      ${(bills || []).length ? `<details class="billing-more"><summary>Old bills (before credits)</summary><ul class="billing-bills">${bills.map(b => `<li><div><strong>${escapeHTML(period(b))}</strong> ${statusTag(b)}<br><span class="small">${Number(b.birds).toLocaleString('en-PH')} birds · ${money(b.amount)}${b.invoice_no ? ` · ${escapeHTML(b.invoice_no)}` : ''}</span></div><div class="billing-bill-actions"><button class="button secondary" type="button" data-print-bill="${b.id}">Print</button></div></li>`).join('')}</ul></details>` : ''}
    </div>`;
    if (!dialog.open) dialog.showModal();
    panel.querySelector('[data-close-club]').onclick = () => dialog.close();
    panel.querySelector('[data-save-adjust]').onclick = async () => {
      const change = Number(panel.querySelector('[data-adjust]').value), reason = panel.querySelector('[data-adjust-reason]').value.trim();
      if (!change) { message('Enter the credits to add (or a minus number to remove).', 'error'); return; }
      if (reason.length < 3) { message('Write the reason (the club admin sees it).', 'error'); return; }
      if (!confirm(`${change > 0 ? 'Add' : 'Remove'} ${credits(Math.abs(change))} ${change > 0 ? 'to' : 'from'} ${club.club_name}?`)) return;
      await rpc('superadmin_adjust_credits', { p_club_id: clubId, p_change: change, p_reason: reason }, `${change > 0 ? 'Added' : 'Removed'} ${credits(Math.abs(change))}.`);
    };
    panel.querySelector('[data-save-price]').onclick = () => rpc('superadmin_set_bird_price', { p_club_id: clubId, p_price: Number(panel.querySelector('[data-price]').value) }, 'Price saved.');
    panel.querySelector('[data-send-warning]').onclick = () => rpc('superadmin_send_warning', { p_club_id: clubId, p_message: panel.querySelector('[data-warning-text]').value, p_bill_id: null }, 'Warning sent. It pops up on the club admin\'s screen.');
    panel.querySelector('[data-close-account]')?.addEventListener('click', () => {
      if (!confirm(`Close ${club.club_name}? Its club admin and staff are locked out until you reopen it.`)) return;
      rpc('superadmin_set_club_closed', { p_club_id: clubId, p_closed: true, p_reason: panel.querySelector('[data-close-reason]').value }, 'Club account closed.');
    });
    panel.querySelector('[data-reopen]')?.addEventListener('click', () => rpc('superadmin_set_club_closed', { p_club_id: clubId, p_closed: false, p_reason: '' }, 'Club account reopened.'));
    panel.querySelectorAll('[data-club-receipt]').forEach(button => button.onclick = () => receiptLink(clubRequests.find(r => String(r.id) === button.dataset.clubReceipt).receipt_path));
    panel.querySelectorAll('[data-print-receipt]').forEach(button => button.onclick = async () => {
      try { await printCreditReceipt({ request: clubRequests.find(r => String(r.id) === button.dataset.printReceipt), clubName: club.club_name }); } catch (error) { message(error.message, 'error'); }
    });
    panel.querySelectorAll('[data-print-bill]').forEach(button => button.onclick = async () => {
      try { await printBill({ bill: bills.find(b => String(b.id) === button.dataset.printBill), clubName: club.club_name }); } catch (error) { message(error.message, 'error'); }
    });
  }
  // Tabs: Clubs, Requests, Payment details, Notifications (remembered for this visit).
  const tabs = [...view.querySelectorAll('[data-billing-tab]')];
  const showTab = name => {
    tabs.forEach(tab => tab.setAttribute('aria-selected', String(tab.dataset.billingTab === name)));
    view.querySelectorAll('[data-billing-pane]').forEach(pane => { pane.hidden = pane.dataset.billingPane !== name; });
    try { sessionStorage.setItem('avilonx.billingTab', name); } catch { /* storage unavailable */ }
  };
  tabs.forEach(tab => tab.onclick = () => showTab(tab.dataset.billingTab));
  try { const saved = sessionStorage.getItem('avilonx.billingTab'); if (tabs.some(tab => tab.dataset.billingTab === saved)) showTab(saved); } catch { /* storage unavailable */ }
  // One price per bird for every club at once.
  const priceAll = view.querySelector('[data-price-all]');
  priceAll.onsubmit = async event => {
    event.preventDefault();
    const price = Number(priceAll.elements.price.value);
    if (!(price >= 0 && price <= 10000)) { message('Enter a price from 0 to 10,000.', 'error'); return; }
    if (!confirm(`Set the price per bird to ${credits(price)} for all ${clubs.length} clubs?\n\nNew race entries in every club use it. Entries already made keep the credits they used.`)) return;
    const done = await rpc('superadmin_set_bird_price_all', { p_price: price });
    if (done !== null) { message(`Price per bird is now ${credits(price)} in every club.`, 'success'); priceAll.reset(); }
  };
  dialog.addEventListener('close', () => { delete panel.dataset.club; });
  // Notifications on this phone or computer when a club buys credits (push.sql).
  mountPush(view.querySelector('[data-push-panel]'), { what: 'Get a notification on this phone or computer when a club buys credits (and when a club asks for AvilonX on the website).' }).catch(error => console.warn('Notification settings unavailable:', error));
  await Promise.all([load(), loadPay()]);
}
