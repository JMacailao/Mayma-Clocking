// Super Admin → Setup → Telegram bot: the bot's username and the Edge
// Function address (telegram.sql). Saving makes the secret for the function and
// the one-time link that connects the bot (docs/TELEGRAM.md).
import { supabase, escapeHTML, message, authError } from '../../../assets/js/shared.js';
import { SUPABASE_URL } from '../../../assets/js/config.js';

export async function mountTelegramSetup(panel) {
  const { data: state, error } = await supabase.rpc('superadmin_get_telegram');
  if (error) { panel.innerHTML = `<h3>Telegram bot</h3><div class="notice warning">${escapeHTML(/superadmin_get_telegram/.test(error.message || '') ? 'Telegram is not set up in the database yet. Run avilonx-update.sql in the Supabase SQL Editor.' : authError(error))}</div>`; return; }
  const fnUrl = state.function_url || `${SUPABASE_URL}/functions/v1/avilonx-telegram`;
  const ready = Boolean(state.bot_username && state.function_url);
  panel.innerHTML = `<div class="panel-heading"><h3>Telegram bot</h3>${ready ? '<span class="tag active">On</span>' : '<span class="tag pending">Not set up</span>'}</div>
    <p class="small">Members connect their Telegram on Settings and clock by sending the sticker's scratch code to the bot. Loft reader owners also get each clock result there. The full steps are in <strong>docs/TELEGRAM.md</strong>.</p>
    <ol class="setup-steps"><li>In Telegram, talk to <strong>@BotFather</strong>: send <code>/newbot</code>, choose a name and a username ending in <em>bot</em>. Copy the <strong>token</strong> it gives.</li>
      <li>In Supabase → <strong>Edge Functions</strong>, deploy <strong>avilonx-telegram</strong> with <em>Verify JWT</em> off.</li>
      <li>Fill in the bot's username below and press <strong>Save</strong>.</li>
      <li>In Supabase → Edge Functions → <strong>Secrets</strong>, add <code>TELEGRAM_BOT_TOKEN</code> (the token) and <code>AVILONX_TELEGRAM_SECRET</code> (the secret shown below).</li>
      <li>Press <strong>Connect the bot</strong> once. It should say "Connected".</li></ol>
    <form class="form-grid" data-telegram-form>
      <label class="field"><span>Bot username</span><input name="bot" maxlength="41" placeholder="e.g. AvilonXBot" value="${escapeHTML(state.bot_username || '')}"></label>
      <label class="field"><span>Edge Function address</span><input name="url" maxlength="300" value="${escapeHTML(fnUrl)}"></label>
      <div class="form-actions"><button class="button primary" type="submit">Save</button></div>
    </form>
    ${state.secret ? `<div class="telegram-secret"><p class="small">Secret for <code>AVILONX_TELEGRAM_SECRET</code>:</p><code data-telegram-secret>${escapeHTML(state.secret)}</code> <button class="text-button" type="button" data-copy-secret>Copy</button>
      <div class="form-actions"><a class="button secondary" href="${escapeHTML(`${state.function_url}?setup=${encodeURIComponent(state.secret)}`)}" target="_blank" rel="noopener" ${ready ? '' : 'hidden'}>Connect the bot</a></div></div>` : ''}
    <p class="small">${Number(state.linked_members || 0)} member${Number(state.linked_members) === 1 ? '' : 's'} connected · ${Number(state.sent || 0)} results sent${Number(state.failed) ? ` · <span class="danger-text">${Number(state.failed)} failed: ${escapeHTML(state.last_error || '')}</span>` : ''}</p>`;
  panel.querySelector('[data-telegram-form]').onsubmit = async event => {
    event.preventDefault();
    const form = event.currentTarget, bot = form.elements.bot.value.trim().replace(/^@/, ''), url = form.elements.url.value.trim();
    if (!/^[A-Za-z0-9_]{5,40}$/.test(bot)) { message('Enter the bot username from @BotFather (letters, numbers and _).', 'error'); return; }
    if (!/^https:\/\//.test(url)) { message('Enter the Edge Function address (https://…).', 'error'); return; }
    const { error: saveError } = await supabase.rpc('superadmin_set_telegram', { p_bot_username: bot, p_function_url: url, p_new_secret: false });
    if (saveError) { message(authError(saveError), 'error'); return; }
    message('Saved. Add the secret to Supabase, then press Connect the bot.', 'success');
    mountTelegramSetup(panel);
  };
  panel.querySelector('[data-copy-secret]')?.addEventListener('click', async () => {
    try { await navigator.clipboard.writeText(state.secret); message('Secret copied.', 'success'); } catch { message('Select the secret and copy it.', 'info'); }
  });
}
