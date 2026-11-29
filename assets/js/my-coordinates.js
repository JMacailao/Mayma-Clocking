// My coordinates (club admin and members): the phone's GPS position in
// degrees, minutes and seconds (seconds with 2 decimals), to copy or check on
// a map. Nothing is saved.
import { escapeHTML } from './shared.js';

// 12.879519, 'latitude' → { hemisphere: 'N', degrees: 12, minutes: 52, seconds: '46.27' }
export function dmsParts(value, axis) {
  const decimal = Number(value);
  if (value === null || value === undefined || String(value).trim() === '' || !Number.isFinite(decimal)) return null;
  const total = Math.round(Math.abs(decimal) * 3600 * 100) / 100;
  const degrees = Math.floor(total / 3600), minutes = Math.floor((total - degrees * 3600) / 60), seconds = (total - degrees * 3600 - minutes * 60).toFixed(2);
  return { hemisphere: axis === 'latitude' ? (decimal < 0 ? 'S' : 'N') : (decimal < 0 ? 'W' : 'E'), degrees, minutes, seconds };
}
// 12.879519, 'latitude' → N 12°52'46.27
export function dmsText(value, axis) {
  const p = dmsParts(value, axis);
  return p ? `${p.hemisphere} ${p.degrees}°${String(p.minutes).padStart(2, '0')}'${p.seconds.padStart(5, '0')}` : '—';
}

// The best spot from many GPS readings: only readings close to the best
// accuracy count, each weighted by how sure the phone was (1 / accuracy²).
export function bestFix(samples) {
  const good = samples.filter(x => Number.isFinite(x.latitude) && Number.isFinite(x.longitude) && x.accuracy > 0);
  if (!good.length) return null;
  const best = Math.min(...good.map(x => x.accuracy));
  const used = good.filter(x => x.accuracy <= Math.max(best * 1.5, best + 3));
  let w = 0, lat = 0, lng = 0;
  used.forEach(x => { const k = 1 / (x.accuracy * x.accuracy); w += k; lat += x.latitude * k; lng += x.longitude * k; });
  return { latitude: lat / w, longitude: lng / w, accuracy: best, readings: used.length };
}
// How good a reading is, in words.
export const quality = m => m <= 5 ? ['Excellent', 'ok'] : m <= 10 ? ['Good', 'ok'] : m <= 30 ? ['Fair', 'warn'] : ['Poor', 'error'];
export const LISTEN_MS = 45000, TARGET_M = 5;

export function render(view) {
  view.innerHTML = `<div class="split-heading"><div><h2>My coordinates</h2><p>Stand where you want the location (for example at your loft), then press the button. Your phone's GPS is used.</p></div></div>
  <section class="panel my-coords">
    <button class="button primary my-coords-get" type="button" data-get-coords>Get my coordinates</button>
    <div class="my-coords-live" data-coords-live hidden>
      <div class="my-coords-meter"><span data-coords-meter></span></div>
      <p><strong data-coords-acc>Waiting for GPS…</strong> <span class="small" data-coords-count></span></p>
      <button class="button secondary" type="button" data-coords-stop>Use this reading now</button>
    </div>
    <p class="my-coords-status" data-coords-status role="status"></p>
    <ul class="my-coords-tips small"><li>Stand outdoors, away from roofs and tall walls, with Location (GPS) on.</li><li>Keep the phone still. AvilonX listens up to 45 seconds and averages the best readings.</li><li>A computer has no GPS: use your phone.</li></ul>
    <div class="my-coords-result" data-coords-result hidden>
      <dl class="my-coords-values"><div><dt>Latitude</dt><dd data-coords-lat></dd></div><div><dt>Longitude</dt><dd data-coords-lng></dd></div></dl>
      <p class="small my-coords-extra" data-coords-extra></p>
      <div class="my-coords-map"><iframe data-coords-map title="Map of your location" referrerpolicy="no-referrer-when-downgrade" allowfullscreen></iframe>
        <div class="my-coords-map-type" role="group" aria-label="Map type"><button type="button" data-map-type="k" aria-pressed="true">Satellite</button><button type="button" data-map-type="m" aria-pressed="false">Map</button></div></div>
      <div class="form-actions"><button class="button secondary" type="button" data-copy-coords>Copy</button><a class="button secondary" data-map-coords target="_blank" rel="noopener">Open in Google Maps</a></div>
    </div>
  </section>`;
  const button = view.querySelector('[data-get-coords]'), status = view.querySelector('[data-coords-status]'), result = view.querySelector('[data-coords-result]');
  let text = '', spot = '', mapType = 'k';
  // Google Maps with a pin on the spot (satellite by default, to see the loft).
  const frame = view.querySelector('[data-coords-map]');
  const showMap = () => { if (spot) frame.src = `https://maps.google.com/maps?q=${encodeURIComponent(spot)}&t=${mapType}&z=19&hl=en&output=embed`; };
  view.querySelectorAll('[data-map-type]').forEach(choice => choice.onclick = () => {
    mapType = choice.dataset.mapType;
    view.querySelectorAll('[data-map-type]').forEach(other => other.setAttribute('aria-pressed', String(other === choice)));
    showMap();
  });
  const say = (message, kind = '') => { status.textContent = message; status.className = `my-coords-status${kind ? ` is-${kind}` : ''}`; };
  const live = view.querySelector('[data-coords-live]'), meter = view.querySelector('[data-coords-meter]'), accText = view.querySelector('[data-coords-acc]'), countText = view.querySelector('[data-coords-count]');
  let watchId = null, timer = null, samples = [];
  const stop = () => { if (watchId !== null) navigator.geolocation.clearWatch(watchId); watchId = null; clearTimeout(timer); live.hidden = true; button.disabled = false; };
  const show = fix => {
    const lat = dmsText(fix.latitude, 'latitude'), lng = dmsText(fix.longitude, 'longitude');
    text = `${lat}  ${lng}`;
    view.querySelector('[data-coords-lat]').textContent = lat;
    view.querySelector('[data-coords-lng]').textContent = lng;
    const [label] = quality(fix.accuracy);
    view.querySelector('[data-coords-extra]').innerHTML = `Decimal: ${escapeHTML(fix.latitude.toFixed(7))}, ${escapeHTML(fix.longitude.toFixed(7))} · <strong>${escapeHTML(label)}</strong>, accurate to about ${escapeHTML(String(Math.max(1, Math.round(fix.accuracy))))} m · average of ${fix.readings} reading${fix.readings === 1 ? '' : 's'}`;
    view.querySelector('[data-map-coords]').href = `https://www.google.com/maps?q=${fix.latitude.toFixed(7)},${fix.longitude.toFixed(7)}`;
    spot = `${fix.latitude.toFixed(7)},${fix.longitude.toFixed(7)}`; showMap();
    result.hidden = false;
  };
  const finish = () => {
    const fix = bestFix(samples); stop();
    if (!fix) { say('No GPS reading yet. Go outdoors, turn on Location (GPS) and try again.', 'error'); return; }
    show(fix); button.textContent = 'Get my coordinates again';
    const [label, kind] = quality(fix.accuracy);
    say(fix.accuracy <= 10 ? `Done: ${label.toLowerCase()} reading (about ${Math.max(1, Math.round(fix.accuracy))} m).`
      : fix.accuracy > 100 ? 'Done, but this device is guessing from Wi-Fi (no GPS). Use your phone outdoors with Location (GPS) on.'
        : `Done, but only ${label.toLowerCase()} (about ${Math.round(fix.accuracy)} m). Go outdoors, away from roofs, and try again.`, kind);
  };
  button.onclick = () => {
    if (!('geolocation' in navigator)) { say('This browser cannot read the location. Use Chrome or Safari on your phone.', 'error'); return; }
    if (!window.isSecureContext) { say('The location works only on a secure (https://) address.', 'error'); return; }
    samples = []; button.disabled = true; live.hidden = false; meter.style.width = '0%'; accText.textContent = 'Waiting for GPS…'; countText.textContent = '';
    say('Keep the phone still, outdoors if you can.');
    const started = Date.now();
    watchId = navigator.geolocation.watchPosition(position => {
      const { latitude, longitude, accuracy } = position.coords;
      samples.push({ latitude, longitude, accuracy });
      const fix = bestFix(samples), [label] = quality(fix.accuracy);
      accText.textContent = `±${Math.max(1, Math.round(fix.accuracy))} m · ${label}`;
      countText.textContent = `${samples.length} reading${samples.length === 1 ? '' : 's'} · ${Math.max(0, Math.round((LISTEN_MS - (Date.now() - started)) / 1000))} s left`;
      // The bar fills as the accuracy gets closer to 5 m.
      meter.style.width = `${Math.round(Math.min(100, Math.max(5, (TARGET_M / fix.accuracy) * 100)))}%`;
      show(fix);
      // Very good and steady: stop early.
      if (fix.accuracy <= TARGET_M && fix.readings >= 5) finish();
    }, error => {
      if (samples.length) return;   // keep the readings we have; the timer finishes
      stop();
      say(error.code === 1 ? 'Location is blocked. Allow location for AvilonX in your phone or browser settings, then try again.'
        : error.code === 3 ? 'The phone took too long to find its location. Go outdoors, turn on Location (GPS) and try again.'
          : 'Could not get your location. Turn on Location (GPS) and try again.', 'error');
    }, { enableHighAccuracy: true, timeout: LISTEN_MS, maximumAge: 0 });
    timer = setTimeout(finish, LISTEN_MS);
  };
  view.querySelector('[data-coords-stop]').onclick = finish;
  view.querySelector('[data-copy-coords]').onclick = async () => {
    try { await navigator.clipboard.writeText(text); say('Copied.', 'ok'); } catch { say(`Copy this: ${text}`, ''); }
  };
}
