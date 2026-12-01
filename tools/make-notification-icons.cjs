// Draws the push notification icons (assets/images/notify/*.png) with the
// pre-installed Chromium. Run: node tools/make-notification-icons.cjs
const path = require('path');
const { chromium } = require('playwright');
const OUT = path.join(__dirname, '..', 'assets', 'images', 'notify');
const G = { blue: ['#063a8c', '#0a5bd3'], orange: ['#ff5e1a', '#ff8a00'], green: ['#0f7a3d', '#22a45a'], red: ['#a11d1d', '#e03b3b'], teal: ['#05607a', '#0d8fb3'] };
// White line glyphs on a 192 × 192 canvas.
const glyphs = {
  clocked: '<circle cx="96" cy="106" r="50"/><path d="M82 46h28M96 46v10M96 106V78M96 106l20 14M138 64l10-10"/>',
  race: '<path d="M62 160V36"/><path d="M62 42c20-12 40 12 64 0s30-6 30-6v62s-8 10-30 6-44-12-64 0"/>',
  credits: '<rect x="40" y="62" width="112" height="80" rx="14"/><path d="M40 86h112"/><circle cx="128" cy="114" r="9" fill="#fff"/><path d="M60 62l52-24 10 24"/>',
  approved: '<circle cx="96" cy="96" r="56"/><path d="M70 98l18 18 36-38"/>',
  declined: '<circle cx="96" cy="96" r="56"/><path d="M74 74l44 44M118 74l-44 44"/>',
  club: '<circle cx="74" cy="72" r="18"/><circle cx="124" cy="78" r="14"/><path d="M38 144c4-26 18-40 36-40s32 14 36 40"/><path d="M118 104c16 0 30 12 34 36"/>',
  member: '<circle cx="84" cy="70" r="22"/><path d="M42 150c4-30 20-46 42-46s38 16 42 46"/><path d="M146 66v40M126 86h40"/>',
};
const colours = { clocked: 'blue', race: 'teal', credits: 'orange', approved: 'green', declined: 'red', club: 'blue', member: 'teal' };
const icon = (name) => `<svg xmlns="http://www.w3.org/2000/svg" width="192" height="192" viewBox="0 0 192 192"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${G[colours[name]][0]}"/><stop offset="1" stop-color="${G[colours[name]][1]}"/></linearGradient></defs>
  <rect width="192" height="192" rx="44" fill="url(#g)"/><g fill="none" stroke="#fff" stroke-width="12" stroke-linecap="round" stroke-linejoin="round">${glyphs[name]}</g></svg>`;
// Android status bar badge: a white silhouette on transparent (the system tints it).
const badge = `<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 192 192"><g fill="none" stroke="#fff" stroke-width="16" stroke-linecap="round" stroke-linejoin="round">${glyphs.clocked}</g></svg>`;
(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ deviceScaleFactor: 1 });
  const shot = async (svg, size, file) => {
    await page.setViewportSize({ width: size, height: size });
    await page.setContent(`<html><body style="margin:0;background:transparent">${svg.replace(/width="\d+" height="\d+"/, `width="${size}" height="${size}"`)}</body></html>`);
    await page.locator('svg').screenshot({ path: path.join(OUT, file), omitBackground: true });
  };
  for (const name of Object.keys(glyphs)) await shot(icon(name), 192, `${name}.png`);
  await shot(badge, 96, 'badge.png');
  await browser.close();
  console.log('Wrote', Object.keys(glyphs).length + 1, 'icons to', OUT);
})();
