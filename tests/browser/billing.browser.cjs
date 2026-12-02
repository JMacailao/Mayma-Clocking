// Billing with prepaid credits: the club admin buys credits (the Super Admin
// approves), sees the balance and every change; the Super Admin approves or
// declines requests, adds or removes credits, sets the price, warns and closes
// a club. Also the warning pop-up and the closed-club lock screen.
module.exports = async (page, { open, app, check, BASE, sample, toast }) => {
  const rpcs = name => page.evaluate(n => window.FAKE.ops.filter(o => o[0] === 'rpc' && o[1] === n).map(o => o[2]), name);
  // Printing happens in a hidden frame on the page; a new tab (window.open) must not be used.
  await page.addInitScript(() => { window.__opened = 0; window.open = () => { window.__opened++; return null; }; });
  const lastPrinted = () => page.waitForFunction(() => document.querySelector('iframe[data-print-frame]')?.contentDocument?.body?.innerHTML.length > 50, null, { timeout: 5000 }).catch(() => {})
    .then(() => page.evaluate(() => document.querySelector('iframe[data-print-frame]')?.contentDocument?.documentElement.outerHTML || ''));
  const now = Date.now(), iso = ms => new Date(ms).toISOString();
  const data = `F.tables.credit_purchases=[
      {id:21,club_id:1,credits:5000,amount:5000,pay_method:'GCash',pay_reference:'GC-5000',status:'pending',requested_at:'${iso(now - 3600e3)}',receipt_path:'1/111.jpg'},
      {id:20,club_id:1,credits:1000,amount:1000,pay_method:'Bank transfer',pay_reference:'BDO-1',status:'approved',receipt_no:'AVX-2026-0007',requested_at:'${iso(now - 86400e3)}',decided_at:'${iso(now - 80000e3)}'},
      {id:19,club_id:1,credits:2000,amount:2000,pay_method:'Cash',status:'declined',decision_note:'No payment received',requested_at:'${iso(now - 2 * 86400e3)}'}];
    F.tables.credit_ledger=[
      {id:3,club_id:1,change:-5,balance_after:1495,kind:'entry',race_name:'Derby',member_no:'161',member_name:'Ana',pigeon_ring:'PH-1',created_at:'${iso(now - 600e3)}'},
      {id:2,club_id:1,change:1000,balance_after:1500,kind:'purchase',note:'AVX-2026-0007',created_at:'${iso(now - 80000e3)}'},
      {id:1,club_id:1,change:500,balance_after:500,kind:'starter',note:'Free starting credits',created_at:'${iso(now - 90000e3)}'}];
    F.rpc.superadmin_credit_overview=[{club_id:1,club_name:'JMB Club',balance:1495,bird_price:5,pending:1,pending_credits:5000,used_this_month:5,bought_this_month:1000,is_closed:false,closed_reason:null,open_warnings:1},
      {club_id:2,club_name:'Lipa Flyers',balance:3,bird_price:5,pending:0,pending_credits:0,used_this_month:497,bought_this_month:0,is_closed:true,closed_reason:'x',open_warnings:0}];
    F.rpc.superadmin_approve_credits=a=>({id:a.p_id,status:'approved',receipt_no:'AVX-2026-0008'});F.rpc.superadmin_decline_credits=a=>({id:a.p_id,status:'declined'});
    F.rpc.superadmin_adjust_credits=1995;F.rpc.superadmin_billing_warnings=[];F.rpc.billing_bills=[];
    F.rpc.superadmin_send_warning=null;F.rpc.superadmin_set_club_closed=null;F.rpc.superadmin_set_bird_price=null;F.rpc.superadmin_set_bird_price_all=2;`;

  // Super Admin: requests waiting, clubs, approve / decline.
  await open('/repo/pages/superadmin/billing/page.js', sample + data);
  // Tabs: Clubs first, with the totals; Requests shows how many are waiting.
  check(await page.locator('[data-billing-tab=clubs]').getAttribute('aria-selected') === 'true' && await page.locator('[data-billing-pane=requests]').isHidden(), 'opens on the Clubs tab');
  check(await page.locator('[data-stat-bought]').innerText() === '1,000' && await page.locator('[data-stat-used]').innerText() === '502' && await page.locator('[data-stat-left]').innerText() === '1,498', 'Credits bought, used and left');
  check(await page.locator('[data-requests-badge]').innerText() === '1', 'Requests tab shows 1 waiting');
  await page.click('[data-billing-tab=requests]');
  const waiting = await page.locator('[data-requests]').innerText();
  check(/JMB Club/.test(waiting) && /5,000 credits/.test(waiting) && /₱5,000\.00/.test(waiting) && /GC-5000/.test(waiting) && (await page.locator('[data-requests] [data-approve]').count()) === 1, `requests waiting: club, credits, amount, reference (${waiting.replace(/\s+/g, ' ')})`);
  await page.click('[data-billing-tab=clubs]');
  const clubsText = (await page.locator('.billing-table tbody').innerText()).replace(/\s+/g, ' ');
  check(/JMB Club 1,495/.test(clubsText) && /1 waiting/.test(clubsText) && /Lipa Flyers 3/.test(clubsText) && /No credits/.test(clubsText) && /Closed/.test(clubsText), `clubs: balance and status (${clubsText})`);
  await page.click('[data-billing-tab=requests]');
  await page.click('[data-view-receipt="21"]'); await page.waitForTimeout(300);
  check(await page.locator('dialog.credit-receipt-dialog img').count() === 1 && await page.evaluate(() => window.__opened) === 0, 'the receipt photo opens in a pop-up, not a new tab');
  await page.click('dialog.credit-receipt-dialog button'); await page.waitForTimeout(100);
  page.once('dialog', d => d.accept());
  await page.click('[data-approve="21"]'); await page.waitForTimeout(400);
  check((await rpcs('superadmin_approve_credits'))[0]?.p_id === 21 && /AVX-2026-0008/.test(await toast()), 'Approve: credits added, receipt number shown');
  await page.evaluate(() => { window.FAKE.tables.credit_purchases[0].status = 'pending'; });
  // One price per bird for all clubs.
  await page.click('[data-billing-tab=clubs]');
  await page.fill('[data-price-all] [name=price]', '6');
  page.once('dialog', d => d.accept());
  await page.click('[data-price-all] [type=submit]'); await page.waitForTimeout(300);
  check((await rpcs('superadmin_set_bird_price_all'))[0]?.p_price === 6 && /6 credits in every club/.test(await toast()), 'Apply to all clubs sets one price for every club');
  // One club: add credits, price, warning, close.
  await page.click('[data-open-club="1"]'); await page.waitForTimeout(300);
  check(/Credits left: 1,495/.test(await page.locator('[data-club-panel]').innerText()), 'club: credits left');
  await page.fill('[data-adjust]', '500'); await page.fill('[data-adjust-reason]', 'Derby bonus');
  page.once('dialog', d => d.accept());
  await page.click('[data-save-adjust]'); await page.waitForTimeout(300);
  check(JSON.stringify((await rpcs('superadmin_adjust_credits'))[0]) === JSON.stringify({ p_club_id: 1, p_change: 500, p_reason: 'Derby bonus' }), 'add credits with a reason');
  await page.fill('[data-price]', '6'); await page.click('[data-save-price]'); await page.waitForTimeout(200);
  check((await rpcs('superadmin_set_bird_price'))[0]?.p_price === 6, 'price per bird saved');
  await page.fill('[data-warning-text]', 'Buy credits please'); await page.click('[data-send-warning]'); await page.waitForTimeout(200);
  check((await rpcs('superadmin_send_warning'))[0]?.p_message === 'Buy credits please', 'warning sent');
  await page.fill('[data-close-reason]', 'No credits');
  page.once('dialog', d => d.accept());
  await page.click('[data-close-account]'); await page.waitForTimeout(200);
  check((await rpcs('superadmin_set_club_closed'))[0]?.p_closed === true, 'close account');
  await page.click('[data-print-receipt="20"]'); await page.waitForTimeout(400);
  const printed = await lastPrinted();
  check(/OFFICIAL RECEIPT/.test(printed) && /AVX-2026-0007/.test(printed) && /1,000/.test(printed) && /PAID/.test(printed) && await page.evaluate(() => window.__opened) === 0, 'approved request prints its receipt (no new tab)');
  await page.click('[data-close-club]');
  page.once('dialog', d => d.accept('Wrong reference'));
  await page.click('[data-billing-tab=requests]');
  await page.click('[data-decline="21"]'); await page.waitForTimeout(300);
  check(JSON.stringify((await rpcs('superadmin_decline_credits'))[0]) === JSON.stringify({ p_id: 21, p_reason: 'Wrong reference' }), 'Decline with a reason');

  // Super Admin: payment details for clubs (GCash / bank, QR image).
  await open('/repo/pages/superadmin/billing/page.js', sample + data + `F.tables.payment_methods=[];`);
  check(/No payment details yet/.test(await page.locator('[data-pay-list]').innerText()), 'no payment details yet');
  await page.click('[data-billing-tab=payment]');
  await page.click('[data-pay-add]');
  await page.fill('[data-pay-form] [name=label]', 'GCash'); await page.fill('[data-pay-form] [name=account_name]', 'AvilonX Admin'); await page.fill('[data-pay-form] [name=account_number]', '0917 123 4567');
  await page.locator('[data-pay-form] [name=qr]').setInputFiles({ name: 'gcash.png', mimeType: 'image/png', buffer: Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]) });
  await page.click('[data-pay-form] [type=submit]'); await page.waitForTimeout(400);
  const payAdded = await page.evaluate(() => window.FAKE.ops.filter(o => o[0] === 'insert' && o[1] === 'payment_methods').at(-1)?.[2] || {}), qrUpload = await page.evaluate(() => window.FAKE.ops.find(o => o[0] === 'upload' && o[1] === 'payment-qr'));
  check(payAdded.label === 'GCash' && payAdded.account_number === '0917 123 4567' && payAdded.is_active === true && payAdded.qr_path && qrUpload?.[2] === payAdded.qr_path, `added with its QR image (${JSON.stringify(payAdded)})`);
  check(/GCash/.test(await page.locator('[data-pay-list]').innerText()) && await page.locator('[data-pay-list] .pay-qr img').count() === 1, 'listed with the QR');
  await page.click('[data-pay-list] [data-pay-toggle]'); await page.waitForTimeout(300);
  check(await page.evaluate(() => window.FAKE.ops.some(o => o[0] === 'update' && o[1] === 'payment_methods' && o[2].is_active === false)), 'Hide from clubs');

  // Club admin: balance, buy credits, requests, history.
  const club = sample + data + `F.rpc.club_credit_status={club_id:1,club_name:'JMB Club',balance:1495,bird_price:5,birds_left:299,low:false,pending:1,pending_credits:5000};F.rpc.club_request_credits=a=>({id:22,status:'pending',credits:a.p_credits});F.rpc.club_cancel_credit_request=null;
    F.tables.payment_methods=[{id:1,label:'GCash',account_name:'AvilonX Admin',account_number:'0917 123 4567',qr_path:'gcash.png',is_active:true,sort_order:0},{id:2,label:'Old bank',account_number:'1',is_active:false,sort_order:1}];`;
  await open('/repo/pages/admin/billing/page.js', club);
  const balance = (await page.locator('[data-credit-balance]').innerText()).replace(/\s+/g, ' ');
  check(/1,495/.test(balance) && /about 299 birds/.test(balance) && /5,000 credits waiting for approval/.test(balance), `balance, birds left, waiting (${balance})`);
  const reqs = await page.locator('.credit-requests').innerText();
  check(/Waiting for approval/.test(reqs) && /Approved/.test(reqs) && /AVX-2026-0007/.test(reqs) && /No payment received/.test(reqs) && (await page.locator('[data-cancel-request]').count()) === 1, 'requests with their status, receipt number and decline reason');
  const payCard = (await page.locator('.credit-buy').locator('xpath=..').locator('.pay-methods').innerText().catch(() => '')).replace(/\s+/g, ' ');
  check(/GCash/.test(payCard) && /AvilonX Admin/.test(payCard) && /0917 123 4567/.test(payCard) && await page.locator('.pay-methods .pay-qr img').count() === 1 && !/Old bank/.test(payCard), `Buy credits shows where to pay: QR, name, number (${payCard})`);
  await page.click('[data-credit-quick="5000"]');
  check(/Pay ₱5,000\.00 · about 1,000 birds/.test(await page.locator('[data-credit-pay]').innerText()), 'quick 5,000: pay ₱5,000 for about 1,000 birds');
  await page.click('[data-credit-buy] [type=submit]'); await page.waitForTimeout(200);
  check(/reference number or add a photo/.test(await toast()) && (await rpcs('club_request_credits')).length === 0, 'GCash needs the reference or a photo');
  await page.fill('[data-credit-buy] [name=reference]', 'GC-777');
  await page.locator('[data-credit-buy] [name=receipt]').setInputFiles({ name: 'receipt.jpg', mimeType: 'image/jpeg', buffer: Buffer.from([255, 216, 255, 224, 0, 16]) });
  await page.click('[data-credit-buy] [type=submit]'); await page.waitForTimeout(400);
  const sent = (await rpcs('club_request_credits'))[0], upload = await page.evaluate(() => window.FAKE.ops.find(o => o[0] === 'upload'));
  check(sent?.p_credits === 5000 && sent.p_method === 'GCash' && sent.p_reference === 'GC-777' && /^1\/\d+\.jpg$/.test(sent.p_receipt_path || '') && upload?.[1] === 'credit-receipts' && upload[2] === sent.p_receipt_path, `request sent with the receipt photo in the club's folder (${JSON.stringify(sent)})`);
  const ledger = (await page.locator('[data-ledger]').innerText()).replace(/\s+/g, ' ');
  check(/Bird entered · Derby/.test(ledger) && /PH-1/.test(ledger) && /−5/.test(ledger) && /1,495/.test(ledger), `credit history: birds entered with the balance (${ledger.slice(0, 160)})`);
  check(/1 bird · 5 credits used/.test(await page.locator('[data-ledger-count]').innerText()), 'birds and credits used this month');
  await open('/repo/pages/admin/billing/page.js', sample + data + `F.rpc.club_credit_status={club_id:1,club_name:'JMB Club',balance:3,bird_price:5,birds_left:0,low:true,pending:0,pending_credits:0};`);
  check(/Not enough credits to enter a bird/.test(await page.locator('[data-credit-balance]').innerText()) && await page.locator('.credit-balance.is-empty').count() === 1, 'no credits: says so in red');

  // Race entries show the credits left.
  await open('/repo/pages/admin/entries/page.js', sample + `F.rpc.club_credit_status={club_id:1,balance:1495,bird_price:5,birds_left:299,low:false,pending:0};`, { fn: 'entriesPage' });
  await page.waitForSelector('[data-entry-credits]:not([hidden])', { timeout: 3000 }).catch(() => {});
  check(/1,495 credits · 299 birds/.test(await page.locator('[data-entry-credits]').innerText().catch(() => '')), 'Race entries: credits left in the header');

  // Warning pop-up and lock screen (whole app, club admin).
  const base = `F.rpc.has_admin_account=true;F.rpc.check_account_device={status:'ok'};F.session={user:{id:'u'}};F.tables.app_profiles=[{id:'u',role:'admin',username:'admin',club_id:1,is_active:true}];F.tables.clubs=[{id:1,name:'JMB Club'}];F.rpc.club_dismiss_warning=null;`;
  await app(sample + base + `F.rpc.club_account_status={is_closed:false,warnings:[{id:7,message:'Unpaid AvilonX bill: Nov 1–15 (₱2,100). Please pay.',created_at:'2026-11-20T01:00:00Z'}]};`);
  await page.goto(`${BASE}/repo/pages/admin/dashboard/index.html`);
  await page.waitForSelector('dialog.club-warning[open]', { timeout: 8000 }).catch(() => {});
  check(/Please pay/.test(await page.locator('dialog.club-warning').innerText().catch(() => '')), 'warning pops up for the club admin');
  await page.click('[data-warning-close]'); await page.waitForTimeout(300);
  check(!(await page.locator('dialog.club-warning').count()) && (await rpcs('club_dismiss_warning'))[0]?.p_id === 7, 'closing it marks it seen');
  await app(sample + base + `F.rpc.club_account_status={is_closed:true,closed_reason:'Unpaid bill Nov 1–15 (₱2,100)',club_name:'JMB Club',warnings:[]};`);
  await page.goto(`${BASE}/repo/pages/admin/members/index.html`);
  await page.waitForSelector('.club-lock', { timeout: 8000 }).catch(() => {});
  const lock = await page.locator('.club-lock').innerText().catch(() => '');
  check(/This club account is closed/.test(lock) && /Unpaid bill Nov 1–15/.test(lock) && !(await page.locator('#app-sidebar').count()), `closed club: lock screen only (${lock.replace(/\s+/g, ' ')})`);
  await page.click('[data-lock-signout]'); await page.waitForTimeout(800);
  check(await page.evaluate(() => sessionStorage.getItem('avilonx.route')) === 'pages/login/index.html', 'Sign out works from the lock screen');
};
