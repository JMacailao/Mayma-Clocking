// The Telegram Edge Function, run in Node with a stand-in Deno, Telegram and Supabase.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

async function loadFunction() {
  const calls = [];
  let handler;
  globalThis.Deno = {
    env: { get: name => ({ TELEGRAM_BOT_TOKEN: 'BOT', AVILONX_TELEGRAM_SECRET: 'sekret', SUPABASE_URL: 'https://db.example', SUPABASE_SERVICE_ROLE_KEY: 'svc' })[name] },
    serve: fn => { handler = fn; }
  };
  globalThis.fetch = async (url, options = {}) => {
    const body = options.body ? JSON.parse(options.body) : null;
    calls.push({ url: String(url), body, headers: options.headers });
    const json = data => ({ ok: true, status: 200, json: async () => data, text: async () => JSON.stringify(data) });
    if (String(url).includes('/rpc/telegram_link_by_code')) return json(body.p_code === 'goodcode0123456789' ? { ok: true, member: 'Ana Cruz' } : { ok: false });
    if (String(url).includes('/rpc/telegram_take_message')) return json({ chat_id: 42, text: 'PH-1 was clocked' });
    if (String(url).includes('/rpc/telegram_sticker_clock')) return json(({
      A7K2Q9: { status: 'accepted', pigeon_ring: 'PH-1', race: 'Lipa Derby', club_name: 'JMB Club', received_at_utc: '2026-12-01 01:41:07', flight_seconds: 7867, speed_m_per_min: 1203.5544 },
      OLD123: { status: 'duplicate', pigeon_ring: 'PH-2', race: 'Lipa Derby', received_at_utc: '2026-12-01 01:00:00' },
      MANY12: { status: 'accepted', pigeon_ring: 'PH-3', race: 'Sunday Race', club_name: 'Club A', received_at_utc: '2026-12-01 02:42:15', results: [
        { status: 'accepted', pigeon_ring: 'PH-3', race: 'Sunday Race', club_name: 'Club A', received_at_utc: '2026-12-01 02:42:15', flight_seconds: 11535, speed_m_per_min: 1234.567 },
        { status: 'accepted', pigeon_ring: 'PH-3', race: 'Sunday Race', club_name: 'Club B', received_at_utc: '2026-12-01 02:42:15', flight_seconds: 11235, speed_m_per_min: 1198.33 },
        { status: 'duplicate', pigeon_ring: 'PH-3', race: 'Sunday Race', club_name: 'Club C', received_at_utc: '2026-12-01 02:40:02' },
        { status: 'rejected', pigeon_ring: 'PH-3', race: 'Sunday Race', club_name: 'Club D', message: 'Club D does not allow clocking by chat. Clock in the AvilonX app or on the website.' }] },
      NOPE12: { status: 'rejected', message: 'This code does not match a sticker registered to you in any race. 9 tries left.' },
    })[body.p_code] ?? { status: 'not_linked' });
    if (String(url).includes('/rpc/')) return json(1);
    return json({ ok: true });
  };
  const source = stripTypeScriptTypes(readFileSync(new URL('../../supabase/functions/avilonx-telegram/index.ts', import.meta.url), 'utf8'));
  // A fresh copy each time (the same text would come from the module cache and not register again).
  await import(`data:text/javascript,${encodeURIComponent(`${source}\n// load ${Math.random()}`)}`);
  return { handler, calls };
}

test('Telegram bot: setup, connecting a member, sending a result, refusing strangers', async () => {
  const { handler, calls } = await loadFunction();
  const base = 'https://x.supabase.co/functions/v1/avilonx-telegram';

  let response = await handler(new Request(`${base}?setup=sekret`));
  assert.equal(response.status, 200);
  assert.deepEqual(calls.at(-1).body, { url: base, secret_token: 'sekret', allowed_updates: ['message'] }, 'webhook points back to the function');

  response = await handler(new Request(base, { method: 'POST', headers: { 'x-telegram-bot-api-secret-token': 'sekret' }, body: JSON.stringify({ message: { chat: { id: 42 }, text: '/start goodcode0123456789' } }) }));
  assert.equal(response.status, 200);
  assert.deepEqual(calls.find(c => c.url.endsWith('/rpc/telegram_link_by_code')).body, { p_code: 'goodcode0123456789', p_chat_id: 42 });
  assert.match(calls.at(-1).body.text, /^Connected: Ana Cruz/);
  assert.match(calls.at(-1).body.text, /scratch code/, 'tells the member how to clock');

  response = await handler(new Request(base, { method: 'POST', headers: { 'x-telegram-bot-api-secret-token': 'wrong' }, body: '{}' }));
  assert.equal(response.status, 403, 'fake Telegram requests are refused');

  response = await handler(new Request(base, { method: 'POST', headers: { authorization: 'Bearer wrong' }, body: JSON.stringify({ outbox_id: 7 }) }));
  assert.equal(response.status, 403, 'only the database may ask to send');

  const before = calls.length;
  response = await handler(new Request(base, { method: 'POST', headers: { authorization: 'Bearer sekret' }, body: JSON.stringify({ outbox_id: 7 }) }));
  assert.equal(response.status, 200);
  const sent = calls.slice(before);
  assert.deepEqual(sent.find(c => c.url.includes('/sendMessage')).body, { chat_id: 42, text: 'PH-1 was clocked' });
  assert.deepEqual(sent.find(c => c.url.endsWith('/rpc/telegram_mark_sent')).body, { p_id: 7, p_error: null });
});

test('Telegram bot: a scratch code clocks the pigeon and the bot answers', async () => {
  const { handler, calls } = await loadFunction();
  const base = 'https://x.supabase.co/functions/v1/avilonx-telegram';
  const send = async (text, chat = 42) => {
    const before = calls.length;
    await handler(new Request(base, { method: 'POST', headers: { 'x-telegram-bot-api-secret-token': 'sekret' }, body: JSON.stringify({ message: { message_id: 5, date: 1764553267, chat: { id: chat }, text } }) }));
    const made = calls.slice(before);
    return { clock: made.find(c => c.url.endsWith('/rpc/telegram_sticker_clock'))?.body, reply: made.find(c => c.url.includes('/sendMessage'))?.body };
  };
  let r = await send(' A7K2Q9 ');
  assert.deepEqual(r.clock, { p_chat_id: 42, p_code: 'A7K2Q9', p_sent_at: '2025-12-01T01:41:07.000Z' }, 'the code and the time Telegram says it was sent');
  assert.match(r.reply.text, /^✓ Clocked: PH-1/);
  assert.match(r.reply.text, /Lipa Derby \(JMB Club\)/);
  assert.match(r.reply.text, /Arrival: 9:41:07\sAM \(PH\)/);
  assert.match(r.reply.text, /Flying time: 02:11:07/);
  assert.match(r.reply.text, /Speed: 1,203\.554 m\/min/);
  assert.equal(r.reply.reply_to_message_id, 5, 'answers the message with the code');
  r = await send('OLD123');
  assert.match(r.reply.text, /^Already clocked: PH-2/);
  r = await send('MANY12');
  assert.match(r.reply.text, /^Pigeon PH-3 clocked at 10:42:15\sAM \(PH\)\n/, 'one arrival time for every club');
  assert.match(r.reply.text, /✓ Club A · Sunday Race\n   Flying 03:12:15 · 1,234\.567 m\/min/);
  assert.match(r.reply.text, /✓ Club B · Sunday Race\n   Flying 03:07:15 · 1,198\.33 m\/min/);
  assert.match(r.reply.text, /– Club C · Sunday Race · Already clocked 10:40:02\sAM/);
  assert.match(r.reply.text, /✗ Club D · Sunday Race\n   Club D does not allow clocking by chat/);
  assert.equal((r.reply.text.match(/Arrival|clocked at/g) || []).length, 1, 'the time is said once');
  r = await send('NOPE12');
  assert.match(r.reply.text, /^✗ Not clocked\nThis code does not match a sticker registered to you in any race\. 9 tries left\./);
  r = await send('ABC999', 77);
  assert.match(r.reply.text, /not connected to AvilonX/);
  r = await send('hello how are you today');
  assert.equal(r.clock, undefined, 'a sentence is not sent as a code');
  assert.match(r.reply.text, /does not look like a scratch code/);
  r = await send('/help');
  assert.equal(r.clock, undefined);
  assert.match(r.reply.text, /Send the scratch code/);
});
