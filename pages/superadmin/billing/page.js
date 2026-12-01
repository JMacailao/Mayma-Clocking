// Super Admin → Billing: prepaid credits (credits.sql). Credit requests to
// approve or decline (with the receipt photo), every club's balance, and per
// club: add or remove credits, price per bird, warning, close / reopen, its
// credit history and its old bills (billing.sql).
import { supabase, escapeHTML, message, authError, formatDate, loadSpreadsheetParser } from '../../../assets/js/shared.js';
import { money, credits, requestTag, ledgerTable, printCreditReceipt, RECEIPT_BUCKET, period, statusTag, printBill } from '../../../assets/js/billing.js';

export async function render(view) {
  let clubs = [], requests = [];
  view.innerHTML = `<div class="split-heading"><div><h2>Billing</h2><p>Prepaid credits: 1 credit = ₱1. Clubs buy credits; you approve them after checking the payment. Each bird entered uses the club's price in credits. Non-refundable; practice races are free.</p></div></div>
  <section class="panel" data-requests-panel><div class="panel-heading"><h3>Credit requests waiting</h3><span class="count-pill" data-requests-count></span></div><div data-requests></div></section>
  <section class="panel"><div class="panel-heading"><h3>Clubs</h3><div class="billing-toolbar"><span class="count-pill" data-club-totals></span><button class="button secondary" type="button" data-bill-export>Export Excel</button></div></div><div data-bill-table></div></section>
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

  const drawRequests = () => {
    const waiting = requests.filter(r => r.status === 'pending');
    view.querySelector('[data-requests-count]').textContent = `${waiting.length} waiting`;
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
    view.querySelector('[data-club-totals]').textContent = `This month: ${credits(bought)} bought · ${credits(used)} used · ${credits(balance)} left in all clubs`;
    table.innerHTML = `<div class="table-scroll"><table class="billing-table"><thead><tr><th>Club</th><th>Credits left</th><th>Price per bird</th><th>Used this month</th><th>Bought this month</th><th>Status</th></tr></thead><tbody>${clubs.length ? clubs.map(c => `<tr>
      <td data-label="Club"><button class="race-point-open" type="button" data-open-club="${escapeHTML(c.club_id)}">${escapeHTML(c.club_name)}</button></td>
      <td data-label="Credits left"><strong>${Number(c.balance).toLocaleString('en-PH', { maximumFractionDigits: 2 })}</strong></td>
      <td data-label="Price per bird">${escapeHTML(credits(c.bird_price))}</td>
      <td data-label="Used this month">${Number(c.used_this_month).toLocaleString('en-PH')}</td>
      <td data-label="Bought this month">${Number(c.bought_this_month).toLocaleString('en-PH')}</td>
      <td data-label="Status">${statusHtml(c)}</td></tr>`).join('') : '<tr><td colspan="6" class="empty-cell">No clubs yet.</td></tr>'}</tbody></table></div>`;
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
  dialog.addEventListener('close', () => { delete panel.dataset.club; });
  await load();
}
