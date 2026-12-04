import test from 'node:test';
import assert from 'node:assert/strict';
import { clockResultsHTML } from '../../assets/js/clock-results.js';

const a = { status: 'accepted', club_name: 'Club A', race: 'Sunday Race', received_at_utc: '2026-12-06T02:42:15', flight_seconds: 11535, speed_m_per_min: 1234.567 };
const c = { status: 'duplicate', club_name: 'Club C', race: 'Sunday Race', received_at_utc: '2026-12-06T02:40:02' };
const d = { status: 'rejected', club_name: 'Club D', race: 'Sunday Race', message: 'Sunday Race (Club D) has not been released yet.' };

test('clock results: one line per club, clocked first', () => {
  const html = clockResultsHTML({ results: [a, c, d] });
  assert.match(html, /✓<\/span>\s*<strong>Club A · Sunday Race<\/strong>/);
  assert.match(html, /10:42:15 AM/);
  assert.match(html, /Flying 3:12:15/);
  assert.match(html, /1,234\.567 m\/min/);
  assert.match(html, /Club C · Sunday Race<\/strong>[\s\S]*Already clocked at 10:40:02 AM/);
  assert.match(html, /✗[\s\S]*Club D[\s\S]*has not been released yet/);
  assert.match(html, /Clocked in 1 of 3 races/);
});

test('clock results: a single race uses the usual receipt', () => {
  assert.equal(clockResultsHTML({ results: [a] }), '');
  assert.equal(clockResultsHTML({ status: 'rejected' }), '');
});

test('clock results: names are escaped', () => {
  assert.doesNotMatch(clockResultsHTML({ results: [{ ...a, club_name: '<b>x' }, d] }), /<b>x/);
});
