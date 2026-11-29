// My coordinates (admin and member): the phone's location in degrees, minutes,
// seconds with 2 decimals; blocked location explained.
module.exports = async (page, { open, check, BASE }) => {
  const context = page.context();
  await context.grantPermissions(['geolocation'], { origin: BASE });
  await context.setGeolocation({ latitude: 12.879519, longitude: 121.448333, accuracy: 8 });
  await open('/repo/assets/js/my-coordinates.js');
  await page.click('[data-get-coords]');
  await page.waitForFunction(() => /±8 m · Good/.test(document.querySelector('[data-coords-acc]')?.textContent || ''), null, { timeout: 5000 }).catch(() => {});
  check(await page.locator('[data-coords-live]').isVisible(), 'keeps listening and shows the accuracy live');
  await page.click('[data-coords-stop]');
  await page.waitForSelector('[data-coords-result]:not([hidden])', { timeout: 5000 }).catch(() => {});
  check(/Done: good reading \(about 8 m\)/.test(await page.locator('[data-coords-status]').innerText()) && await page.locator('[data-coords-live]').isHidden(), 'Use this reading now finishes');
  const lat = await page.locator('[data-coords-lat]').innerText().catch(() => ''), lng = await page.locator('[data-coords-lng]').innerText().catch(() => '');
  check(lat === "N 12°52'46.27" && lng === "E 121°26'54.00", `degrees, minutes, seconds with 2 decimals (${lat} ${lng})`);
  check(/Good, accurate to about 8 m · average of 1 reading/.test(await page.locator('[data-coords-extra]').innerText()), 'shows the accuracy');
  const avg = await page.evaluate(async () => { const c = await import('/repo/assets/js/my-coordinates.js');
    return c.bestFix([{ latitude: 13, longitude: 121, accuracy: 300 }, { latitude: 13.00001, longitude: 121.00001, accuracy: 4 }, { latitude: 13.00003, longitude: 121.00003, accuracy: 4 }, { latitude: 13.1, longitude: 121.1, accuracy: 20 }]); });
  check(avg.readings === 2 && Math.abs(avg.latitude - 13.00002) < 1e-9 && avg.accuracy === 4, `averages only the best readings (${JSON.stringify(avg)})`);
  check(/google\.com\/maps\?q=12\.879519/.test(await page.locator('[data-map-coords]').getAttribute('href')), 'opens the spot on Google Maps');
  const mapSrc = () => page.locator('[data-coords-map]').getAttribute('src');
  check(/maps\.google\.com\/maps\?q=12\.8795190%2C121\.4483330&t=k&z=19.*output=embed/.test(await mapSrc() || ''), `shows the spot on a satellite Google map (${await mapSrc()})`);
  await page.click('[data-map-type="m"]');
  check(/&t=m&/.test(await mapSrc() || '') && await page.locator('[data-map-type="m"]').getAttribute('aria-pressed') === 'true', 'Map / Satellite switch');
  const m = await page.evaluate(async () => { const c = await import('/repo/assets/js/my-coordinates.js'); return [c.dmsText(-33.8688, 'latitude'), c.dmsText(151.2093, 'longitude'), c.dmsText(14.99999999, 'latitude'), c.dmsText(null, 'latitude')]; });
  check(JSON.stringify(m) === JSON.stringify(["S 33°52'07.68", "E 151°12'33.48", "N 15°00'00.00", '—']), `south, west and rounding ${JSON.stringify(m)}`);
  // Location blocked.
  await context.clearPermissions();
  await page.evaluate(() => { navigator.geolocation.watchPosition = (ok, fail) => { fail({ code: 1 }); return 1; }; });
  await page.click('[data-get-coords]');
  check(/Location is blocked/.test(await page.locator('[data-coords-status]').innerText()), 'blocked location is explained');
};
