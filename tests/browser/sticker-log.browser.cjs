// Sticker log: every sticker code a member sent, clocked or not, with the code,
// the time, the result and the reason. Members see theirs on Clocking history;
// the club sees all on Clocking.
module.exports = async (page, { open, check, sample, OUT }) => {
  const now = Date.now(), iso = ms => new Date(ms).toISOString();
  const log = `F.tables.member_sticker_log=[
    {id:3,user_id:'u7',member_id:7,club_id:1,code:'A7K2Q9',status:'accepted',message:'Clocked in Batangas Derby (Mayma Club).',race_id:1,race_name:'Batangas Derby',pigeon_ring:'PH-1',created_at:'${iso(now - 5 * 60e3)}'},
    {id:2,user_id:'u7',member_id:7,club_id:1,code:'A7K2QG',status:'rejected',message:'This code does not match a sticker registered to you in any race. 9 tries left.',race_id:null,race_name:null,pigeon_ring:null,created_at:'${iso(now - 6 * 60e3)}'},
    {id:4,user_id:'u7',member_id:7,club_id:1,method:'nfc',code:'04A2B3C4',status:'rejected',message:'Batangas Derby has not been released yet.',race_id:1,race_name:'Batangas Derby',pigeon_ring:'PH-2',created_at:'${iso(now - 7 * 60e3)}'},
    {id:1,user_id:'u7',member_id:7,club_id:1,code:'OLD1',status:'duplicate',message:'This pigeon already has a receipt.',race_id:1,race_name:'Batangas Derby',pigeon_ring:'PH-1',created_at:'${iso(now - 3 * 86400e3)}'}];`;
  const member = sample + log + `F.identity={profile:{role:'member',member_id:7,club_id:1}};`;
  await open('/repo/pages/member/history/page.js', member);
  check(await page.locator('[data-history-tab=receipts]').getAttribute('aria-selected') === 'true', 'opens on Receipts');
  await page.click('[data-history-tab=stickers]'); await page.waitForTimeout(100);
  const rows = async () => page.locator('[data-history-list] tbody tr').evaluateAll(trs => trs.filter(tr => !tr.querySelector('.empty-cell')).map(tr => tr.innerText.replace(/\s+/g, ' ')));
  let shown = await rows();
  check(shown.length === 3, `Clock log opens on today's codes and taps (${shown.length})`);
  check(/NFC tag/.test(shown[2]) && /04:A2:B3:C4/.test(shown[2]) && /Not clocked/.test(shown[2]) && /not been released/.test(shown[2]) && /Batangas Derby · PH-2/.test(shown[2]), `an NFC tap: tag ID, result, reason, race and ring (${shown[2]})`);
  check(/Sticker/.test(shown[0]), 'a sticker code says Sticker');
  check(/A7K2Q9/.test(shown[0]) && /Clocked/.test(shown[0]) && /Batangas Derby · PH-1/.test(shown[0]) && /\d{1,2}:\d\d:\d\d/.test(shown[0]), `a clocked code: code, time, result, race and ring (${shown[0]})`);
  check(/A7K2QG/.test(shown[1]) && /Not clocked/.test(shown[1]) && /does not match a sticker/.test(shown[1]), `a refused code: code, result and reason (${shown[1]})`);
  check(await page.locator('[data-history-list] tbody tr').first().locator('.sticker-result.is-ok').count() === 1 && await page.locator('[data-history-list] tbody tr').nth(1).locator('.sticker-result.is-dq').count() === 1, 'green for clocked, red for not clocked');
  await page.click('[data-history-all]'); await page.waitForTimeout(100);
  shown = await rows();
  check(shown.length === 4 && /OLD1/.test(shown[3]) && /Already clocked/.test(shown[3]), 'All dates: everything, newest first');
  await page.click('[data-history-tab=receipts]'); await page.waitForTimeout(100);
  check(!/A7K2Q9/.test(await page.locator('[data-history-list]').innerText()), 'Receipts tab: the receipts, not the log');
  // Phone: one card per code.
  await open('/repo/pages/member/history/page.js', member, { viewport: { width: 360, height: 800 } });
  await page.click('[data-history-tab=stickers]'); await page.waitForTimeout(100);
  check(await page.locator('.sticker-log-cards .public-card').count() === 3, 'phone: a card per code or tap today');
  const over = await page.evaluate(() => document.documentElement.scrollWidth - innerWidth);
  check(over <= 0, `phone: fits the screen (${over}px too wide)`);
  await page.screenshot({ path: `${OUT}/sticker-log-member-360.png` });

  // Club: Clocking → Members' sticker log, with the member's name.
  await open('/repo/pages/admin/clocking/page.js', sample + log + `F.identity={profile:{role:'admin',club_id:1}};`);
  const club = await page.locator('[data-sticker-log] tbody tr').evaluateAll(trs => trs.filter(tr => !tr.querySelector('.empty-cell')).map(tr => tr.innerText.replace(/\s+/g, ' ')));
  check(club.length === 3 && club.every(text => /\(/.test(text)), `club: today's codes and taps with the member (${club.join(' | ')})`);
  check(/3 sent · 2 not clocked/.test(await page.locator('[data-sticker-log-count]').innerText()), 'club: count of codes and refusals');
  await page.click('[data-sticker-log-all]'); await page.waitForTimeout(100);
  check(await page.locator('[data-sticker-log] tbody tr').count() === 4, 'club: All dates');
  await page.locator('[data-sticker-log-panel]').screenshot({ path: `${OUT}/sticker-log-club.png` });
};
