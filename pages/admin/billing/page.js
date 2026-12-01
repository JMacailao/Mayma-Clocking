// Club admin → Billing: prepaid credits (credits.sql). The balance, Buy credits
// (the Super Admin approves each request), the requests and their receipts,
// and every change to the balance. Bills from before credits stay readable.
import { supabase, escapeHTML, message, authError, formatDate } from '../../../assets/js/shared.js';
import { money, credits, requestTag, ledgerTable, printCreditReceipt, RECEIPT_BUCKET, QR_BUCKET, paymentCardsHtml, bindCopyButtons, period, statusTag, thisMonth, dateFilterHtml, bindDateFilter, printBill } from '../../../assets/js/billing.js';

const QUICK = [1000, 5000, 10000];
const day = value => new Date(value).toLocaleDateString('en-CA', { timeZone: 'Asia/Manila' });

export async function render(view) {
  const [{ data: status, error }, { data: requests, error: requestsError }, { data: oldBills }, { data: payMethods }] = await Promise.all([
    supabase.rpc('club_credit_status'),
    supabase.from('credit_purchases').select('*').order('requested_at', { ascending: false }).limit(100),
    Promise.resolve(supabase.rpc('billing_bills', { p_club_id: null })).catch(() => ({ data: [] })),
    Promise.resolve(supabase.from('payment_methods').select('*').eq('is_active', true).order('sort_order').order('id')).catch(() => ({ data: [] }))]);
  const methods = payMethods || [], qrUrl = path => supabase.storage.from(QR_BUCKET).getPublicUrl(path).data.publicUrl;
  if (error || requestsError) {
    const text = /club_credit_status|credit_purchases/.test(String((error || requestsError).message || '')) ? 'Credits are not set up yet. Ask the Super Admin to run avilonx-update.sql in the Supabase SQL Editor.' : authError(error || requestsError);
    view.innerHTML = `<div class="notice error">${escapeHTML(text)}</div>`; return;
  }
  const list = requests || [], price = Number(status.bird_price), balance = Number(status.balance);
  let [start, end] = thisMonth();
  view.innerHTML = `<div class="split-heading"><div><h2>Billing</h2><p>Prepaid credits: 1 credit = ₱1. Each bird entered in a race entry uses <strong>${escapeHTML(credits(price))}</strong>. Practice races are free. Credits are non-refundable.</p></div></div>
  <section class="credit-balance ${balance < price ? 'is-empty' : status.low ? 'is-low' : 'is-ok'}" data-credit-balance>
    <div><span class="credit-balance-label">Credits left</span><strong>${Number(balance).toLocaleString('en-PH', { maximumFractionDigits: 2 })}</strong><span>${status.birds_left == null ? 'Birds are free' : `enough for about ${Number(status.birds_left).toLocaleString('en-PH')} bird${Number(status.birds_left) === 1 ? '' : 's'}`}</span></div>
    <p>${balance < price ? 'Not enough credits to enter a bird. Buy credits below.' : status.low ? 'Running low. Buy credits before race day.' : 'You can enter birds.'}${Number(status.pending) ? ` <span class="tag pending">${escapeHTML(credits(status.pending_credits))} waiting for approval</span>` : ''}</p>
  </section>
  <section class="panel"><div class="panel-heading"><h3>Buy credits</h3></div>
    <ol class="credit-steps"><li>Pay AvilonX the amount (₱1 per credit)${methods.length ? ': scan a QR code below or send to the number shown.' : ' by GCash, bank transfer or cash. Ask the Super Admin for the payment details.'}</li><li>Send this request with the reference number or a photo of the receipt.</li><li>The Super Admin checks the payment and approves it. The credits are then added.</li></ol>
    ${paymentCardsHtml(methods, qrUrl)}
    <form class="form-grid credit-buy" data-credit-buy>
      <div class="field credit-amount"><span>Credits to buy</span><div class="credit-quick">${QUICK.map(n => `<button class="button secondary" type="button" data-credit-quick="${n}">${n.toLocaleString('en-PH')}</button>`).join('')}</div>
        <input type="number" name="credits" min="100" max="1000000" step="1" required placeholder="e.g. 5000"><small class="small" data-credit-pay>Pay ₱0.00</small></div>
      <label class="field"><span>Paid by</span><select name="method"><option>GCash</option><option>Bank transfer</option><option>Cash</option><option>Other</option></select></label>
      <label class="field"><span>Reference no.</span><input name="reference" maxlength="80" autocomplete="off" placeholder="GCash or bank reference"></label>
      <label class="field"><span>Receipt photo (optional)</span><input type="file" name="receipt" accept="image/*,application/pdf"></label>
      <label class="field"><span>Note (optional)</span><input name="note" maxlength="300"></label>
      <div class="form-actions"><button class="button primary" type="submit">Send request</button></div>
    </form></section>
  <section class="panel"><div class="panel-heading"><h3>Requests</h3><span class="count-pill">${list.length}</span></div>
    ${list.length ? `<ul class="billing-bills credit-requests">${list.map(r => `<li><div><strong>${escapeHTML(credits(r.credits))}</strong> · ${money(r.amount)} ${requestTag(r)}<br>
      <span class="small">Sent ${escapeHTML(formatDate(r.requested_at))} · ${escapeHTML(r.pay_method)}${r.pay_reference ? ` · Ref. ${escapeHTML(r.pay_reference)}` : ''}${r.receipt_no ? ` · Receipt ${escapeHTML(r.receipt_no)}` : ''}${r.status === 'declined' && r.decision_note ? ` · <strong class="danger-text">${escapeHTML(r.decision_note)}</strong>` : ''}</span></div>
      <div class="billing-bill-actions">${r.status === 'approved' ? `<button class="button secondary" type="button" data-print-receipt="${r.id}">Print receipt</button>` : ''}${r.status === 'pending' ? `<button class="text-button danger-text" type="button" data-cancel-request="${r.id}">Cancel</button>` : ''}</div></li>`).join('')}</ul>` : '<p class="small">No requests yet.</p>'}
  </section>
  <section class="panel"><div class="panel-heading"><h3>Credit history</h3><span class="count-pill" data-ledger-count></span></div>${dateFilterHtml(start, end)}<div data-ledger></div></section>
  ${(oldBills || []).length ? `<details class="panel billing-more"><summary>Old bills (before credits)</summary><ul class="billing-bills">${oldBills.map(b => `<li><div><strong>${escapeHTML(period(b))}</strong> ${statusTag(b)}<br><span class="small">${Number(b.birds).toLocaleString('en-PH')} birds · ${money(b.amount)}${b.invoice_no ? ` · ${escapeHTML(b.invoice_no)}` : ''}</span></div><div class="billing-bill-actions"><button class="button secondary" type="button" data-print-bill="${b.id}">${b.settled_at ? 'Print invoice' : 'Print statement'}</button></div></li>`).join('')}</ul></details>` : ''}`;

  // Buy credits.
  bindCopyButtons(view, text => message(text, 'success'));
  const form = view.querySelector('[data-credit-buy]'), pay = view.querySelector('[data-credit-pay]');
  const showPay = () => { pay.textContent = `Pay ${money(Number(form.elements.credits.value) || 0)}${price > 0 && Number(form.elements.credits.value) ? ` · about ${Math.floor(Number(form.elements.credits.value) / price).toLocaleString('en-PH')} birds` : ''}`; };
  form.elements.credits.addEventListener('input', showPay);
  view.querySelectorAll('[data-credit-quick]').forEach(button => button.onclick = () => { form.elements.credits.value = button.dataset.creditQuick; showPay(); form.elements.reference.focus(); });
  form.onsubmit = async event => {
    event.preventDefault();
    const amount = Math.round(Number(form.elements.credits.value)), file = form.elements.receipt.files[0];
    if (!(amount >= 100 && amount <= 1000000)) { message('Buy from 100 to 1,000,000 credits.', 'error'); return; }
    if (form.elements.method.value !== 'Cash' && form.elements.reference.value.trim().length < 3 && !file) { message('Enter the payment reference number or add a photo of the receipt.', 'error'); form.elements.reference.focus(); return; }
    if (file && file.size > 5 * 1024 * 1024) { message('The receipt photo is over 5 MB. Choose a smaller one.', 'error'); return; }
    const button = form.querySelector('[type=submit]'); button.disabled = true;
    try {
      let path = null;
      if (file) {
        const ext = (file.name.split('.').pop() || 'jpg').toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 5) || 'jpg';
        path = `${status.club_id}/${Date.now()}.${ext}`;
        const { error: uploadError } = await supabase.storage.from(RECEIPT_BUCKET).upload(path, file, { contentType: file.type || 'image/jpeg', upsert: false });
        if (uploadError) throw new Error(`The receipt photo could not be uploaded: ${uploadError.message}`);
      }
      const { error: requestError } = await supabase.rpc('club_request_credits', { p_credits: amount, p_method: form.elements.method.value, p_reference: form.elements.reference.value, p_note: form.elements.note.value, p_receipt_path: path });
      if (requestError) throw new Error(authError(requestError));
      message(`Request sent: ${credits(amount)}. The Super Admin will approve it after checking the payment.`, 'success');
      await render(view);
    } catch (sendError) { message(sendError.message, 'error'); } finally { button.disabled = false; }
  };
  view.querySelectorAll('[data-cancel-request]').forEach(button => button.onclick = async () => {
    if (!confirm('Cancel this request?')) return;
    const { error: cancelError } = await supabase.rpc('club_cancel_credit_request', { p_id: Number(button.dataset.cancelRequest) });
    if (cancelError) { message(authError(cancelError), 'error'); return; }
    message('Request cancelled.', 'success'); await render(view);
  });
  view.querySelectorAll('[data-print-receipt]').forEach(button => button.onclick = async () => {
    const request = list.find(r => String(r.id) === button.dataset.printReceipt);
    try { await printCreditReceipt({ request, clubName: status.club_name }); } catch (printError) { message(printError.message, 'error'); }
  });
  view.querySelectorAll('[data-print-bill]').forEach(button => button.onclick = async () => {
    const bill = oldBills.find(b => String(b.id) === button.dataset.printBill);
    try { await printBill({ bill, clubName: status.club_name }); } catch (printError) { message(printError.message, 'error'); }
  });

  // Credit history for the chosen dates (Philippine dates).
  const loadLedger = async () => {
    const { data, error: ledgerError } = await supabase.from('credit_ledger').select('*').order('created_at', { ascending: false }).limit(2000);
    if (ledgerError) { message(authError(ledgerError), 'error'); return; }
    const rows = (data || []).filter(l => { const d = day(l.created_at); return (!start || d >= start) && (!end || d <= end); });
    const used = rows.filter(l => l.kind === 'entry').reduce((n, l) => n - Number(l.change), 0), birds = rows.filter(l => l.kind === 'entry').length;
    view.querySelector('[data-ledger-count]').textContent = `${birds.toLocaleString('en-PH')} bird${birds === 1 ? '' : 's'} · ${credits(used)} used`;
    view.querySelector('[data-ledger]').innerHTML = ledgerTable(rows);
  };
  bindDateFilter(view, (s, e) => { start = s; end = e; loadLedger(); });
  await loadLedger();
}
