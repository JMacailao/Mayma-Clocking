// Members in several clubs: Settings → My clubs (On / Off, join, cancel), and
// the club admin's Join requests (Select all, Member IDs, approve / decline).
module.exports = async (page, { open, check, sample, toast }) => {
  const rpcs = name => page.evaluate(n => window.FAKE.ops.filter(o => o[0] === 'rpc' && o[1] === n).map(o => o[2]), name);
  await open('/repo/pages/member/settings/page.js', sample + `F.identity={profile:{role:'member',member_id:8,username:'ana',club_id:1}};
    F.rpc.member_my_clubs={clubs:[{club_id:1,club_name:'JMB Club',member_id:8,member_no:'M-02',loft_name:'Sea Loft',is_on:true,racing:true,racing_race:'Sunday Derby',is_first:true},{club_id:2,club_name:'Lipa Flyers',member_id:30,member_no:'101',loft_name:'Sea Loft',is_on:false,racing:false,racing_race:null,is_first:false}],requests:[{id:5,club_id:3,club_name:'Batangas Club',status:'pending',created_at:'2026-11-28T01:00:00Z',loft_name:'Sea Loft',same_name:false,same_loft_name:true}]};
    F.rpc.public_result_clubs=[{club_id:1,club_name:'JMB Club'},{club_id:2,club_name:'Lipa Flyers'},{club_id:3,club_name:'Batangas Club'},{club_id:4,club_name:'Quezon Racers'}];
    F.rpc.member_set_club_on=a=>{F.rpc.member_my_clubs.clubs.find(c=>c.club_id===a.p_club_id).is_on=a.p_on;return null;};F.rpc.member_join_club=null;F.rpc.member_join_check=a=>({same_name:true,same_loft_name:a.p_loft_name.trim().toLowerCase()==='sea loft'});F.rpc.member_cancel_join=null;F.rpc.telegram_status={};`);
  await page.waitForSelector('[data-my-clubs]:not([hidden])', { timeout: 5000 }).catch(() => {});
  const text = await page.locator('[data-my-clubs]').innerText().catch(() => '');
  check(/“Sea Loft” is already used in this club/.test(text) && !/your name/.test(text), 'the waiting request shows the loft name warning to the member');
  check(/JMB Club/.test(text) && /Lipa Flyers/.test(text) && /Member ID 101/.test(text) && /Waiting for the club to approve/.test(text), `My clubs lists clubs and the waiting request (${text.replace(/\s+/g, ' ').slice(0, 160)})`);
  check(await page.locator('[data-club-on]').count() === 0, 'no On / Off switch any more');
  check(/Racing · Sunday Derby/.test(await page.locator('[data-club-status="1"]').innerText()) && /No race now/.test(await page.locator('[data-club-status="2"]').innerText()), 'each club shows whether it is racing');
  const options = await page.locator('[data-join-form] [name=club_id] option').evaluateAll(l => l.map(o => o.textContent));
  check(JSON.stringify(options) === JSON.stringify(['Choose a club', 'Quezon Racers']), `joinable clubs: not already a member or waiting (${options.join(', ')})`);
  await page.click('.my-clubs-join > summary');
  await page.selectOption('[data-join-form] [name=club_id]', '4'); await page.waitForTimeout(300);
  let warn = await page.locator('[data-join-check]').innerText();
  check(/your name is already in this club/.test(warn) && /“Sea Loft” is already used/.test(warn) && JSON.stringify((await rpcs('member_join_check')).at(-1)) === JSON.stringify({ p_club_id: 4, p_loft_name: 'Sea Loft' }), `before sending, the member is warned (${warn})`);
  await page.fill('[data-join-form] [name=loft_name]', 'River Loft'); await page.waitForTimeout(700);
  warn = await page.locator('[data-join-check]').innerText();
  check(/your name/.test(warn) && !/already used/.test(warn), `a new loft name clears the loft warning (${warn})`);
  await page.fill('[data-join-form] [name=loft_name]', 'Sea Loft');
  await page.click('[data-join-form] [type=submit]'); await page.waitForTimeout(300);
  const join = (await rpcs('member_join_club'))[0];
  check(join?.p_club_id === 4 && join.p_loft_name === 'Sea Loft' && !('p_latitude' in join), `join request sent with the loft name, same loft (${JSON.stringify(join)})`);
  // A different loft: its location is needed and sent.
  await page.click('.my-clubs-join > summary').catch(() => {});
  await page.selectOption('[data-join-form] [name=club_id]', '4');
  await page.uncheck('[data-join-form] [name=same_loft]');
  check(await page.locator('[data-loft-location]').isVisible(), 'different loft: asks for its location');
  await page.click('[data-join-form] [type=submit]'); await page.waitForTimeout(200);
  check((await rpcs('member_join_club')).length === 1 && /new loft/.test(await toast()), 'refused without the location');
  await page.fill('[data-join-form] [name=latitude]', '13.9411'); await page.fill('[data-join-form] [name=longitude]', '121.1631');
  await page.click('[data-join-form] [type=submit]'); await page.waitForTimeout(300);
  const join2 = (await rpcs('member_join_club')).at(-1);
  check(join2?.p_latitude === 13.9411 && join2.p_longitude === 121.1631, `sent with the new loft's location (${JSON.stringify(join2)})`);
  await page.click('[data-cancel-join="5"]'); await page.waitForTimeout(300);
  check((await rpcs('member_cancel_join'))[0]?.p_request_id === 5, 'a waiting request can be cancelled');

  // Club admin: Join requests.
  await open('/repo/pages/admin/members/page.js', sample + `F.tables.members.forEach(m=>{m.latitude=14;m.longitude=121;});
    F.rpc.admin_join_requests={next_member_no:51,requests:[{id:11,loft_name:'Hill Loft',full_name:'Ben Reyes',phone:'0917',clubs:'Lipa Flyers',created_at:'2026-11-28T01:00:00Z',same_loft:false,latitude:13.9411,longitude:121.1631,same_name:[{member_id:70,member_no:'7',full_name:'Ben Reyes',loft_name:'Old Loft',has_account:false},{member_id:71,member_no:'8',full_name:'Ben Reyes',loft_name:'Far Loft',has_account:true}],same_loft_name:[{member_no:'9',full_name:'Ana Diaz',loft_name:'Hill Loft'}]},{id:12,loft_name:'Sky Loft',full_name:'Carla Cruz',phone:null,clubs:'Quezon Racers',created_at:'2026-11-28T02:00:00Z',message:'Hello'},{id:13,loft_name:'Sun Loft',full_name:'Dan Lim',clubs:'Lipa Flyers',created_at:'2026-11-28T03:00:00Z'}]};
    F.rpc.admin_decide_join_requests=a=>({done:a.p_ids.length});`);
  await page.waitForFunction(() => document.querySelector('[data-requests-badge]')?.textContent === '3', null, { timeout: 5000 }).catch(() => {});
  check(await page.locator('[data-requests-badge]').innerText() === '3' && !(await page.locator('[data-member-pane="list"]').isHidden()), 'Members tab first; Member requests tab shows 3');
  await page.click('[data-member-tab="requests"]');
  check(await page.locator('[data-member-pane="list"]').isHidden() && await page.locator('[data-join-requests]').isVisible(), 'Member requests tab opens the requests');
  check(await page.locator('.join-list > li').count() === 3 && JSON.stringify(await page.locator('[data-join-no]').evaluateAll(l => l.map(i => i.value))) === '["51","52","53"]', 'requests listed with the next Member IDs');
  check(/Different loft:.*N 13°56'27\.96/.test(await page.locator('[data-join-row="11"]').innerText()), 'admin sees the different loft location');
  check(/Name already in your club: Ben Reyes \(ID 7, Old Loft\)/.test(await page.locator('[data-join-row="11"] .join-same').innerText()) && /Loft name already in your club: Ana Diaz \(ID 9, Hill Loft\)/.test(await page.locator('[data-join-row="11"] .join-same').innerText()), 'name and loft name already in the club are shown');
  check(await page.locator('[data-join-row="12"] .join-same').count() === 0 && !/already in your club|new to your club/.test(await page.locator('[data-join-row="12"]').innerText()), 'no match: no warning line');
  // Merge with the club's existing record, or create a new member.
  check(await page.locator('[data-join-merge="11"]').count() === 2 && await page.locator('[data-join-merge="11"][value="new"]').isChecked() && await page.locator('[data-join-merge="11"][value="71"]').count() === 0, 'merge choices: the record without an account, or a new member');
  check(/Ben Reyes \(ID 8\) has an AvilonX account/.test(await page.locator('[data-join-row="11"]').innerText()), 'a record with an account cannot be chosen');
  check(await page.locator('[data-join-row="12"] [data-join-merge]').count() === 0, 'no match: no merge choice');
  await page.check('[data-join-merge="11"][value="70"]');
  check(await page.locator('[data-join-no="11"]').isHidden(), 'merge: no new Member ID needed');
  check(await page.locator('[data-join-approve]').isDisabled(), 'nothing selected: Approve disabled');
  await page.check('[data-join-all]');
  check(/Approve 3/.test(await page.locator('[data-join-approve]').innerText()) && (await page.locator('[data-join-pick]:checked').count()) === 3, 'Select all ticks every request');
  await page.uncheck('[data-join-pick="13"]');
  check(await page.locator('[data-join-all]').evaluate(e => e.indeterminate) && /Approve 2/.test(await page.locator('[data-join-approve]').innerText()), 'unticking one: Select all is partly ticked');
  page.once('dialog', d => d.accept());
  await page.click('[data-join-approve]'); await page.waitForTimeout(300);
  const decided = (await rpcs('admin_decide_join_requests'))[0];
  check(JSON.stringify(decided) === JSON.stringify({ p_ids: [11, 12], p_approve: true, p_member_nos: [null, '52'], p_merge_member_ids: [70, null] }), `approve selected with their Member IDs (${JSON.stringify(decided)})`);
  check(/2 requests approved/.test(await toast()), 'confirms the approval');
  page.once('dialog', d => d.accept());
  await page.click('[data-join-no-one="13"]'); await page.waitForTimeout(300);
  check((await rpcs('admin_decide_join_requests')).at(-1)?.p_approve === false, 'decline one');
};
