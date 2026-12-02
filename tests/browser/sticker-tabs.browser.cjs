// Super Admin → Stickers: tabs (Register, This season's stickers, New season).
module.exports = async (page, { open, check, OUT }) => {
  const rows = Array.from({ length: 6 }, (_, i) => ({ barcode_number: `0044${i}826`, source: 'generated', created_at: '2026-12-02T01:48:00Z', has_scratch_code: true, is_registered: true }));
  await open('/repo/pages/superadmin/stickers/register/page.js', `F.tables.barcode_stickers=${JSON.stringify(rows)};F.rpc.superadmin_register_sticker=null;`, { viewport: { width: 900, height: 700 } });
  await page.evaluate(() => { try { sessionStorage.clear(); } catch {} });
  await open('/repo/pages/superadmin/stickers/register/page.js', `F.tables.barcode_stickers=${JSON.stringify(rows)};F.rpc.superadmin_register_sticker=null;`, { viewport: { width: 900, height: 700 } });
  check(await page.locator('#sticker-register-form').isVisible() && await page.locator('[data-sticker-table]').isHidden() && await page.locator('#sticker-season-form').isHidden(), 'opens on Register only');
  await page.screenshot({ path: `${OUT}/stickers-register.png` });
  await page.click('[data-page-tab=list]'); await page.waitForTimeout(200);
  check(await page.locator('[data-sticker-table]').isVisible() && await page.locator('#sticker-register-form').isHidden(), 'This season\'s stickers tab');
  await page.screenshot({ path: `${OUT}/stickers-list.png` });
  await page.click('[data-page-tab=season]');
  check(await page.locator('#sticker-season-form').isVisible(), 'New season tab');
  await page.click('[data-page-tab=register]');
  await page.fill('#sticker-barcode-number', '00012326'); await page.click('#sticker-register-form [type=submit]'); await page.waitForTimeout(400);
  check(await page.locator('[data-page-tab=list]').getAttribute('aria-selected') === 'true', 'after registering, the list shows');
};
