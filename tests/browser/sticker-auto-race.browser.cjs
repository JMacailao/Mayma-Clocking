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
  // One sticker in two clubs: one receipt, one line per club.
  await page.evaluate(() => { window.FAKE.rpc.submit_member_sticker_clock = () => ({ status: 'accepted', receipt_id: 103, pigeon_ring: 'PH-2', race: 'Batangas Derby', club_name: 'JMB Club', received_at_utc: '2026-11-26 02:42:15',
    results: [{ status: 'accepted', club_name: 'JMB Club', race: 'Batangas Derby', received_at_utc: '2026-11-26 02:42:15', flight_seconds: 11535, speed_m_per_min: 1234.567 },
      { status: 'accepted', club_name: 'Lipa Flyers', race: 'Lipa Derby', received_at_utc: '2026-11-26 02:42:15', flight_seconds: 11235, speed_m_per_min: 1198.33 },
      { status: 'rejected', club_name: 'Quezon Racers', race: 'Quezon Derby', message: 'Quezon Derby (Quezon Racers) has not been released yet.' }] }); });
  await page.fill('#member-clock-form [name="barcode"]', '4827 1936');
  await page.getByRole('button', { name: 'Submit clocking' }).click();
  await page.waitForTimeout(400);
  const multi = await page.locator('[data-receipt-dialog]').innerText().catch(() => '');
  check(/Pigeon clocked · 2 clubs/.test(multi) && /JMB Club · Batangas Derby/.test(multi) && /Lipa Flyers · Lipa Derby/.test(multi) && /1,198\.330 m\/min/.test(multi) && /Quezon Racers[\s\S]*not been released yet/.test(multi) && !/Release point/.test(multi), `receipt lists each club (${multi.replace(/\s+/g, ' ').slice(0, 220)})`);
  await page.locator('[data-receipt-dialog] .clock-receipt').screenshot({ path: `${OUT}/sticker-many-clubs.png` });
  await page.keyboard.press('Escape');
  await page.locator('#member-clock-form').screenshot({ path: `${OUT}/sticker-no-race.png` });
};
