// Race entries: RFID tap, sticker, race expiry, last-race birds, rules.
module.exports = async (page, { open, check, sample, toast }) => {
  const setup = sample + `F.tables.races.unshift({id:6,name:'Lucena Open',status:'open',release_location:'Lucena',release_at_utc:null,open_date:'2026-11-20',end_date:'2026-11-21',club_id:1,nfc_expiry_days:3});
    F.tables.nfc_tags=[{tag_uid:'843519DB'},{tag_uid:'6C811F4A'}];F.tables.barcode_stickers=[{barcode_number:'555',is_registered:true}];F.tables.entry_remark_options=[{label:'P1',is_active:true}];
    F.tables.race_entries.find(e=>e.id===13).nfc_expires_at=new Date(Date.now()-3600e3).toISOString();`;
  const tap = async uid => { await page.locator('body').click({ position: { x: 5, y: 5 } }); await page.keyboard.type(uid, { delay: 5 }); await page.keyboard.press('Enter'); await page.waitForTimeout(300); };
  await open('/repo/pages/admin/entries/page.js', setup, { fn: 'entriesPage' });
  await page.selectOption('#entry-race', '6');
  check(/3 days after release/.test(await page.locator('[data-race-expiry]').innerText()), 'shows the race tag expiry');
  check((await page.locator('[name=nfc_expiry_days]').count()) === 0, 'no expiry choice per pigeon');
  // PH-1's tag is still active in the open Batangas Derby.
  await page.check('#entry-form [name=nfc_read_with][value=wired]');
  await tap('843519DB');
  check(/still active in Batangas Derby/.test(await page.locator('.entry-bird-warning').innerText().catch(() => '')), 'warns: tag still active in another race');
  await page.fill('[name=barcode]', '555'); await page.click('#entry-form button.primary'); await page.waitForTimeout(300);
  check(/still active/.test(await toast()), 'refuses to save it');
  // PH-3's tag expired in that race: it can be entered.
  await tap('6C811F4A');
  check(/Tag read successfully: PH-3/.test(await page.locator('[data-tag-status]').innerText()), 'a tap shows the bird');
  await page.fill('[name=barcode]', '555'); await page.check('[name=remarks][value=P1]'); await page.click('#entry-form button.primary'); await page.waitForTimeout(400);
  const saved = await page.evaluate(() => window.FAKE.ops.filter(o => o[0] === 'insert' && o[1] === 'race_entries').at(-1)?.[2] || {});
  check(saved.pigeon_id === 3 && saved.race_id === 6 && saved.barcode === '555' && saved.remarks?.[0] === 'P1', 'saves the entry with bird, sticker and remarks');
  check(!('nfc_expires_at' in saved), 'the expiry is left to the database (from the race)');
  await tap('6C811F4A');
  check(/already entered/.test(await toast()), 'the same bird cannot be entered twice');
  check((await page.locator('[data-registered-entries] tbody tr').count()) === 1, 'the new entry is listed');
  // Edit / delete until the race has a release date and time.
  await page.click('[data-registered-entries] [data-edit-entry]');
  await page.selectOption('.entry-edit-dialog [name=category]', 'Young Bird');
  await page.fill('.entry-edit-dialog [name=barcode]', '556');
  await page.click('.entry-edit-dialog [type=submit]'); await page.waitForTimeout(300);
  const edited = await page.evaluate(() => window.FAKE.ops.filter(o => o[0] === 'update' && o[1] === 'race_entries').at(-1)?.[2] || {});
  check(edited.category === 'Young Bird' && edited.barcode === '556' && !('pigeon_ring' in edited), 'Edit saves the changes (a bonded bird keeps its ring)');
  check(/Young Bird|556/.test(await page.locator('[data-registered-entries]').innerText()) || /updated/.test(await toast()), 'the list shows the edit');
  page.once('dialog', d => d.accept());
  await page.click('[data-registered-entries] [data-delete-entry]'); await page.waitForTimeout(300);
  check(await page.evaluate(() => window.FAKE.ops.some(o => o[0] === 'delete' && o[1] === 'race_entries')), 'Delete removes the entry');
  check((await page.locator('[data-registered-entries] [data-edit-entry]').count()) === 0, 'the deleted entry is gone from the list');
  const released = await page.evaluate(() => window.FAKE.tables.races.find(r => r.release_at_utc && window.FAKE.tables.race_entries.some(e => e.race_id === r.id))?.id);
  await page.selectOption('#entry-race', String(released));
  check((await page.locator('[data-registered-entries] .entry-locked').count()) >= 1 && (await page.locator('[data-registered-entries] [data-edit-entry]').count()) === 0, 'a released race: entries show Released, no Edit or Delete');
  await page.selectOption('#entry-race', '6');
  // Sticker entries: last race birds, and a tap switches to RFID entries.
  await page.click('[data-entry-tab=sticker]'); await page.selectOption('#entry-form [name=member_id]', '7');
  check((await page.locator('[data-last-bird]').count()) >= 1, 'offers the member\'s birds from the last race');
  await tap('843519DB');
  check((await page.locator('#entry-form').getAttribute('data-mode')) === 'rfid', 'an RFID tap on Sticker entries switches to RFID entries');
  // Bonded birds only (per race): unticked, any pigeon by ring number.
  await page.click('[data-entry-tab=rfid]');
  await page.selectOption('#entry-race', '6');
  check(await page.locator('[data-race-bonding]').isChecked(), 'Bonded birds only is ticked by default');
  await page.locator('[data-race-bonding]').uncheck(); await page.waitForTimeout(300);
  const bondOp = await page.evaluate(() => window.FAKE.ops.filter(o => o[0] === 'update' && o[1] === 'races').at(-1)?.[2] || {});
  check(bondOp.requires_bonding === false, 'unticking saves it on the race');
  check(await page.locator('.entries-bird').isHidden() && !(await page.locator('#entry-form [name=pigeon_ring]').evaluate(i => i.readOnly)), 'unticked: no bonded-bird box, the ring number can be typed');
  await page.click('[data-entry-tab=sticker]');
  await page.selectOption('#entry-form [name=member_id]', '7');
  await page.fill('#entry-form [name=pigeon_ring]', 'pha-free-9'); await page.fill('#entry-form [name=barcode]', '555');
  await page.click('#entry-form button.primary'); await page.waitForTimeout(400);
  const free = await page.evaluate(() => window.FAKE.ops.filter(o => o[0] === 'insert' && o[1] === 'race_entries').at(-1)?.[2] || {});
  check(free.pigeon_ring === 'PHA-FREE-9' && !free.pigeon_id && free.barcode === '555', 'saves an unbonded pigeon by ring number');
  const releasedRace = await page.evaluate(() => window.FAKE.tables.races.find(r => r.release_at_utc)?.id);
  await page.selectOption('#entry-race', String(releasedRace));
  check(await page.locator('[data-race-bonding]').isDisabled(), 'a released race: the checkbox is locked');
};
