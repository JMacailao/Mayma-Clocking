// Clock → Eclock with phone NFC: "Ready to Scan" sheet, then "Scan Complete"
// with the pigeon; Scan next goes back to ready; Done stops NFC.
module.exports = async (page, { open, check, sample, OUT }) => {
  await page.addInitScript(() => { window.NDEFReader = class { constructor() { window.__nfc = this; } async scan() {} }; });
  await open('/repo/pages/member/clocking/page.js', sample + `F.identity={profile:{role:'member',member_id:8,username:'ana',club_id:1}};F.rpc.member_list_rfid_devices=[];
    F.rpc.submit_member_nfc_clock={status:'accepted',message:'Clocked.',pigeon_ring:'PH-1',race:'Batangas Derby',received_at_utc:'2026-11-30 05:30:55'};`, { viewport: { width: 390, height: 844 } });
  await page.click('[data-clock-tab="eclock"]');
  check(await page.locator('.nfc-head h3').innerText() === 'Clock with NFC tag' && await page.locator('.usb-card [data-nfc-input]').count() === 1 && await page.locator('.or-divider').count() === 1, 'Eclock card: heading, OR, USB reader box');
  check(await page.locator('[data-nfc-start]').count() === 0, 'one Start scanning button');
  await page.click('[data-radar-open]'); await page.waitForTimeout(300);
  check(await page.locator('.nfc-sheet').evaluate(d => d.open) && /Ready to Scan/.test(await page.locator('.nfc-sheet h2').innerText()) && /Hold your phone near the pigeon/.test(await page.locator('.nfc-sheet').innerText()), 'Start scanning opens Ready to Scan');
  await page.locator('.nfc-sheet').screenshot({ path: `${OUT}/nfc-sheet-ready.png` });
  await page.evaluate(() => window.__nfc.onreading({ serialNumber: '04:a2:b3:c4' })); await page.waitForTimeout(500);
  const text = await page.locator('.nfc-sheet').innerText();
  check(/Scan Complete/.test(text) && /PH-1 clocked/.test(text) && /Batangas Derby/.test(text), `Scan Complete with the pigeon (${text.replace(/\s+/g, ' ')})`);
  check(await page.locator('[data-receipt-dialog]').evaluate(d => !d.open), 'no second pop-up behind the sheet');
  await page.click('[data-sheet-next]');
  check(/Ready to Scan/.test(await page.locator('.nfc-sheet h2').innerText()), 'Scan next: ready again');
  await page.click('[data-sheet-cancel]'); await page.waitForTimeout(200);
  check(!(await page.locator('.nfc-sheet').evaluate(d => d.open)), 'Cancel closes it');
  // A computer without phone NFC: the sheet asks for a tap on the USB reader; reader taps clock.
  await page.evaluate(() => { delete window.NDEFReader; });
  await page.click('[data-radar-open]'); await page.waitForTimeout(200);
  check(/USB NFC reader/.test(await page.locator('.nfc-sheet').innerText()), 'computer: tap on the USB reader');
  await page.keyboard.type('04A2B3C5', { delay: 10 }); await page.keyboard.press('Enter'); await page.waitForTimeout(600);
  check(/Scan Complete/.test(await page.locator('.nfc-sheet h2').innerText()), 'a USB reader tap completes the scan');
  await page.locator('.nfc-sheet').screenshot({ path: `${OUT}/nfc-sheet-done.png` });
  // A refused tap comes back as { status: 'rejected', message } (nfc-log.sql): Not clocked, with the reason.
  await page.evaluate(() => { window.FAKE.rpc.submit_member_nfc_clock = { status: 'rejected', tag: '04A2B3C6', message: 'This NFC tag is not on any of your pigeons in an open race.' }; });
  await page.click('[data-sheet-next]').catch(() => {});
  await page.keyboard.type('04A2B3C6', { delay: 10 }); await page.keyboard.press('Enter'); await page.waitForTimeout(600);
  const refused = (await page.locator('.nfc-sheet').innerText()).replace(/\s+/g, ' ');
  check(/Not clocked/.test(refused) && /not on any of your pigeons/.test(refused) && !/Already clocked|Scan Complete/.test(refused), `a refused tap shows Not clocked with the reason (${refused})`);
};
