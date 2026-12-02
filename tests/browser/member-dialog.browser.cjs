// Members & lofts: Add member and Edit member open in a pop-up; Esc, Cancel
// and × close it; saving closes it; full screen on phones.
module.exports = async (page, { open, check, sample }) => {
  await open('/repo/pages/admin/members/page.js', sample + 'F.tables.members.forEach(m=>{m.latitude=14.5;m.longitude=121.05;m.paid=1;});');
  const dialog = page.locator('[data-member-dialog]');
  check(!(await dialog.isVisible()), 'the form is hidden until Add member');
  await page.click('[data-add-member]');
  check(await dialog.isVisible() && await dialog.evaluate(d => d.matches(':modal')) && await page.locator('#member-dialog-title').innerText() === 'Add a member', 'Add member opens the pop-up');
  check(await page.evaluate(() => document.activeElement?.name) === 'member_no', 'Member ID is ready to type');
  check((await page.locator('#record-form [name=first_name], #record-form [name=middle_name], #record-form [name=last_name]').count()) === 0, 'no First, Middle or Last name fields');
  check(!(await page.locator('#record-form [name=member_no]').evaluate(i => i.required)) && /blank/i.test(await page.locator('#record-form [name=member_no]').getAttribute('placeholder')), 'Member ID can be left blank');
  await page.keyboard.press('Escape');
  check(!(await dialog.isVisible()), 'Esc closes it');
  await page.locator('[data-edit]').first().click();
  check(await dialog.isVisible() && /Edit member/.test(await page.locator('#member-dialog-title').innerText()) && (await page.inputValue('#record-form [name=member_no]')) !== '', 'Edit opens it with the member');
  await page.click('[data-close-member]');
  check(!(await dialog.isVisible()), '× closes it');
  await page.click('[data-add-member]');
  check(await page.inputValue('#record-form [name=member_no]') === '', 'after an edit, Add starts empty');
  await page.click('#cancel-edit');
  check(!(await dialog.isVisible()), 'Cancel closes it');
  // Saving an edit closes the pop-up.
  await page.locator('[data-edit]').first().click();
  await page.fill('#record-form [name=phone]', '09171234567');
  await page.click('#record-form [type=submit]'); await page.waitForTimeout(500);
  check(!(await dialog.isVisible()) && await page.evaluate(() => window.FAKE.tables.members.some(m => m.phone === '09171234567')), 'saving closes it');
  await page.setViewportSize({ width: 390, height: 844 });
  await page.click('[data-add-member]');
  const box = await dialog.boundingBox();
  check(box && Math.round(box.width) === 390, `phone: full screen (${box && Math.round(box.width)})`);
};
