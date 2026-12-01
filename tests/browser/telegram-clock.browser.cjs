// Clock by Telegram: every member sees the Telegram panel (not only loft
// reader owners); the club can turn chat clocking off; the Super Admin sets up
// the bot; the Clock log names Telegram codes.
module.exports = async (page, { open, check, sample }) => {
  const member = sample + `F.identity={profile:{role:'member',member_id:7,club_id:1,username:'ana'}};F.rpc.member_telegram_link={url:'https://t.me/AvilonXBot?start=abc'};F.rpc.member_telegram_unlink=null;`;
  // Not connected yet (a member without a loft reader).
  await open('/repo/pages/member/settings/page.js', member + `F.rpc.member_telegram_status={eligible:true,reader_owner:false,linked:false,ready:true,bot_username:'AvilonXBot'};`);
  await page.waitForSelector('[data-telegram]:not([hidden])', { timeout: 4000 }).catch(() => {});
  const off = (await page.locator('[data-telegram]').innerText().catch(() => '')).replace(/\s+/g, ' ');
  check(/Clock by Telegram/.test(off) && /@AvilonXBot/.test(off) && (await page.locator('[data-telegram-link]').count()) === 1 && !/loft reader/.test(off), `any member can connect Telegram to clock (${off.slice(0, 160)})`);
  // Connected: how to clock.
  await open('/repo/pages/member/settings/page.js', member + `F.rpc.member_telegram_status={eligible:true,reader_owner:true,linked:true,linked_at:'2026-12-01T01:00:00Z',ready:true,bot_username:'AvilonXBot'};`);
  await page.waitForSelector('[data-telegram]:not([hidden])', { timeout: 4000 }).catch(() => {});
  const on = (await page.locator('[data-telegram]').innerText().catch(() => '')).replace(/\s+/g, ' ');
  check(/Connected/.test(on) && /scratch code/.test(on) && /A7K2Q9/.test(on) && /loft reader/.test(on) && await page.locator('[data-telegram] a[href="https://t.me/AvilonXBot"]').count() === 1, `connected: how to clock, Open Telegram (${on.slice(0, 160)})`);

  // Club settings: Clocking by chat, on by default; turning it off is saved.
  await open('/repo/pages/admin/settings/page.js', `F.tables.clubs=[{id:1,name:'Mayma Club',rfid_entry_sticker:'required',single_device:false,chat_clocking:true}];F.rpc.admin_update_club_settings=a=>({rfid_entry_sticker:a.p_rfid_entry_sticker});F.rpc.admin_set_chat_clocking=a=>({chat_clocking:a.p_on});`);
  check(await page.locator('[name=chat_clocking][value=on]').isChecked(), 'Clocking by chat: Allowed by default');
  await page.check('[name=chat_clocking][value=off]'); await page.click('[data-save-settings]'); await page.waitForTimeout(300);
  check((await page.evaluate(() => window.FAKE.ops.filter(o => o[0] === 'rpc' && o[1] === 'admin_set_chat_clocking').map(o => o[2])))[0]?.p_on === false, 'turning chat clocking off is saved');

  // Super Admin: Setup → Telegram bot.
  await open('/repo/pages/superadmin/setup/page.js', `F.rpc.setup_status={};F.rpc.account_email_status={};F.rpc.superadmin_get_telegram={bot_username:'',function_url:'',secret:'',linked_members:0,sent:0,failed:0};F.rpc.superadmin_set_telegram=a=>({bot_username:a.p_bot_username,function_url:a.p_function_url,secret:'s3cr3t'});`);
  await page.waitForSelector('[data-telegram-form]', { timeout: 4000 }).catch(() => {});
  check(/functions\/v1\/avilonx-telegram$/.test(await page.inputValue('[data-telegram-form] [name=url]')) && /Not set up/.test(await page.locator('[data-telegram-panel]').innerText()), 'Telegram bot: the function address is filled in');
  await page.fill('[data-telegram-form] [name=bot]', '@AvilonXBot'); await page.click('[data-telegram-form] [type=submit]'); await page.waitForTimeout(300);
  const saved = (await page.evaluate(() => window.FAKE.ops.filter(o => o[0] === 'rpc' && o[1] === 'superadmin_set_telegram').map(o => o[2])))[0];
  check(saved?.p_bot_username === 'AvilonXBot' && /avilonx-telegram$/.test(saved.p_function_url), `bot saved (${JSON.stringify(saved)})`);

  // Clock log: Telegram codes say Telegram.
  await open('/repo/pages/member/history/page.js', sample + `F.identity={profile:{role:'member',member_id:7,club_id:1}};F.tables.member_sticker_log=[{id:1,method:'telegram',code:'A7K2Q9',status:'accepted',race_name:'Derby',pigeon_ring:'PH-1',created_at:'${new Date().toISOString()}'}];`);
  await page.click('[data-history-tab=stickers]'); await page.waitForTimeout(150);
  check(/Telegram/.test(await page.locator('[data-history-list] tbody').innerText()), 'Clock log: Telegram');
};
