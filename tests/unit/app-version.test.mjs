import test from 'node:test';
import assert from 'node:assert/strict';
import { versionNumber, versionName, parseRelease, isNewer } from '../../assets/js/app-version.js';

const apk = { name: 'AvilonX.apk', browser_download_url: 'https://github.com/x/AvilonX.apk' };

test('app version: release tags of any version are read', () => {
  assert.deepEqual(parseRelease({ tag_name: 'android-1.0.8', assets: [apk] }), { versionName: '1.0.8', apk: apk.browser_download_url });
  assert.deepEqual(parseRelease({ tag_name: 'android-1.1.1', assets: [apk] }), { versionName: '1.1.1', apk: apk.browser_download_url });
  assert.equal(parseRelease({ tag_name: 'v2', assets: [apk] }), null);
  assert.equal(parseRelease({ tag_name: 'android-1.1.1', assets: [] }), null);
  assert.equal(parseRelease({ tag_name: 'android-1.1.1', assets: [{ ...apk, browser_download_url: 'http://x' }] }), null);
});

test('app version: the first app (1.0.3–1.0.8) is offered 1.1.x', () => {
  assert.equal(versionName(8), '1.0.8');
  assert.equal(versionName(9), null, 'the Flutter app checks for itself');
  assert.ok(versionNumber('1.10.0') > versionNumber('1.9.9'));
  assert.equal(isNewer(8, { versionName: '1.1.1' }), true);
  assert.equal(isNewer(3, { versionName: '1.0.8' }), true);
  assert.equal(isNewer(8, { versionName: '1.0.8' }), false);
  assert.equal(isNewer(9, { versionName: '1.1.1' }), false);
  assert.equal(isNewer(null, { versionName: '1.1.1' }), false);
});
