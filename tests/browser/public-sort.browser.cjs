// Public results: no Speed order select; click a heading to sort (again to
// reverse); Clock history opens from a button in a pop-up.
module.exports = async (page, { open, check, OUT }) => {
  await open('/repo/pages/results/public.js', `F.rpc.public_result_clubs=[{club_id:1,club_name:'JMB'}];
    F.rpc.public_race_summaries=[];
    F.rpc.public_race_results=[
      {race_name:'test 7',loft_name:'j11',distance_m:51450,pigeon_ring:'76676',barcode:'',arrival_at_utc:'2026-11-20 16:38:44',flight_seconds:2324,speed_m_per_min:1328.204,rank:1,race_status:'closed',verification:'verified'},
      {race_name:'test 7',loft_name:'ab2',distance_m:52000,pigeon_ring:'11111',barcode:'',arrival_at_utc:'2026-11-20 16:40:00',flight_seconds:2400,speed_m_per_min:1300.5,rank:2,race_status:'closed',verification:'verified'},
      {race_name:'test 7',loft_name:'j11',distance_m:51450,pigeon_ring:'676767',barcode:'',arrival_at_utc:'2026-11-20 16:38:59',flight_seconds:2339,speed_m_per_min:1319.686,rank:null,race_status:'closed',verification:'provisional',disqualified:true}];`, { fn: 'mountPublicResults' });
  await page.selectOption('[name=club_id]', '1'); await page.fill('[name=race_date]', '2026-11-21'); await page.click('[type=submit]');
  await page.waitForSelector('[data-sort-key]', { timeout: 5000 }).catch(() => {});
  check(await page.locator('[data-speed-order]').count() === 0, 'no Speed order select');
  const rings = () => page.locator('[data-public-results-table] tbody tr td:nth-child(4)').allInnerTexts();
  check(JSON.stringify(await rings()) === JSON.stringify(['76676', '11111', '676767']), `default: fastest first, DQ last (${await rings()})`);
  check(await page.locator('th[aria-sort="descending"] [data-sort-key="speed_m_per_min"]').count() === 1, 'speed heading marked as sorted');
  await page.click('[data-sort-key="loft_name"]');
  check(JSON.stringify(await rings()) === JSON.stringify(['11111', '76676', '676767']) || JSON.stringify(await rings()) === JSON.stringify(['11111', '676767', '76676']), `loft A to Z (${await rings()})`);
  check(await page.locator('th[aria-sort="ascending"] [data-sort-key="loft_name"]').count() === 1, 'loft heading ascending');
  await page.click('[data-sort-key="loft_name"]');
  check((await rings())[2] === '11111', 'second click reverses');
  await page.click('[data-sort-key="arrival_at_utc"]');
  check(JSON.stringify(await rings()) === JSON.stringify(['76676', '676767', '11111']), `arrival earliest first (${await rings()})`);
  await page.click('[data-sort-key="speed_m_per_min"]');
  check((await rings())[2] === '676767', 'speed: DQ stays last');
  await page.locator('[data-public-results-toolbar]').evaluate(e => e.scrollIntoView());
  await page.screenshot({ path: `${OUT}/public-sort.png` });
  check(!(await page.locator('[data-clock-history-dialog]').evaluate(d => d.open)), 'Clock history is closed at first');
  await page.click('[data-open-clock-history]');
  check(await page.locator('[data-clock-history-dialog]').evaluate(d => d.open) && /76676/.test(await page.locator('[data-public-clock-history]').innerText()), 'Clock history button opens the pop-up');
  await page.locator('[data-clock-history-dialog]').screenshot({ path: `${OUT}/public-clock-history.png` });
  await page.click('[data-close-clock-history]');
  check(!(await page.locator('[data-clock-history-dialog]').evaluate(d => d.open)), '× closes it');
};
