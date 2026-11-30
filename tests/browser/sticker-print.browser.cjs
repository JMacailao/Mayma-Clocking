// Super Admin → Generate Sticker: Print prints from this page (a hidden frame),
// without opening a new tab.
module.exports = async (page, { open, check }) => {
  await page.addInitScript(() => {
    window.__opened = 0; window.open = () => { window.__opened++; return null; };
    // Stand-in for the barcode library (the real one comes from the internet).
    window.JsBarcode = (svg, value) => { svg.setAttribute('viewBox', '0 0 120 40'); svg.setAttribute('width', '120'); svg.setAttribute('height', '40'); svg.innerHTML = '<rect x="0" y="0" width="120" height="40" fill="#fff"/><rect x="10" y="4" width="4" height="32" fill="#000"/>'; };
  });
  await open('/repo/pages/superadmin/stickers/generate/page.js', `F.identity={profile:{role:'superadmin'}};
    F.rpc.superadmin_generate_sticker_batch=a=>Array.from({length:a.p_quantity},(_,i)=>({barcode_number:String(100+i),scratch_code:'S'+(1000+i),registered:a.p_register}));`);
  await page.fill('#sticker-batch-form [name="quantity"]', '3');
  await page.locator('#sticker-batch-form [type="submit"]').click();
  await page.waitForTimeout(600);
  await page.click('[data-print-stickers]');
  await page.waitForFunction(() => (document.querySelector('iframe[data-print-frame]')?.contentDocument?.body?.innerHTML || '').length > 100, null, { timeout: 8000 }).catch(() => {});
  const html = await page.evaluate(() => document.querySelector('iframe[data-print-frame]')?.contentDocument?.body?.innerHTML || '');
  check(await page.evaluate(() => window.__opened) === 0, 'Print opens no new tab');
  check(/100/.test(html) && /102/.test(html), `the sticker sheet is printed from this page (${html.length} characters)`);
  check(await page.evaluate(() => { const f = document.querySelector('iframe[data-print-frame]'); const r = f.getBoundingClientRect(); return r.width === 0 && r.height === 0; }), 'the print frame is not visible');
};
