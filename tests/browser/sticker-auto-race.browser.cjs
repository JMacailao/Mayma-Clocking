// Clocking → Sticker: no race to choose; the server finds it from the sticker,
// and the receipt shows the race and the club.
module.exports = async (page, { open, check, sample, OUT }) => {
  await open('/repo/pages/member/clocking/page.js', sample + `F.identity={profile:{role:'member',member_id:8,username:'ana',club_id:1}};F.rpc.member_list_rfid_devices=[];
    F.rpc.submit_member_sticker_clock=a=>({status:'accepted',message:'Clocked in Batangas Derby (JMB Club).',receipt_id:102,pigeon_ring:'PH-2',race:'Batangas Derby',club_name:'JMB Club',received_at_utc:'2026-11-26 13:30:55'});`);
  await page.waitForSelector('#member-clock-form');
  check(await page.locator('#member-clock-form select[name="race_id"]').count() === 0, 'no race to choose');
  check(/Open now: Batangas Derby/.test(await page.locator('[data-open-races]').innerText()), 'shows the races open now');
  await page.fill('#member-clock-form [name="barcode"]', '4827 1936');
  await page.getByRole('button', { name: 'Submit clocking' }).click();
  await page.waitForTimeout(400);
  const sent = await page.evaluate(() => window.FAKE.ops.find(o => o[1] === 'submit_member_sticker_clock')?.[2]);
  check(sent?.p_code === '4827 1936', `sends only the code (${JSON.stringify(sent)})`);
  const receipt = await page.locator('[data-receipt-list]').innerText().catch(() => '');
  check(/Batangas Derby/.test(receipt) && /Club\s+JMB Club/.test(receipt), `receipt shows race and club (${receipt.replace(/\s+/g, ' ').slice(0, 120)})`);
  await page.keyboard.press('Escape');
  await page.locator('#member-clock-form').screenshot({ path: `${OUT}/sticker-no-race.png` });
};
