import { supabase, escapeHTML, message, formatDate } from '../../../assets/js/shared.js';

// Settings → Telegram: every member can connect their Telegram and clock by
// sending the sticker's scratch code to the AvilonX bot (chat-clock.sql).
// Members who own a loft RFID reader also get each clock result there.
export async function mountTelegram(container){
  const {data:status,error}=await supabase.rpc('member_telegram_status');
  if(error||!status?.eligible){container.hidden=true;return;}
  container.hidden=false;
  const bot=status.bot_username?`@${status.bot_username}`:'the AvilonX bot';
  const draw=state=>{
    container.innerHTML=`<div class="panel-heading"><h3>Clock by Telegram</h3>${state.linked?'<span class="telegram-state is-on">Connected</span>':''}</div>
      <p class="small">Connect your Telegram, then clock a pigeon by sending its sticker's scratch code to ${escapeHTML(bot)}. The bot answers right away. The arrival time is when AvilonX receives your message, the same as on Clocking.${state.reader_owner?' You also get each clock result there, because you own a loft reader.':''}</p>
      ${!state.ready?'<div class="notice">Telegram is not set up yet. The AvilonX Super Admin turns it on.</div>':state.linked
        ?`<ol class="telegram-steps"><li>Open the chat with ${escapeHTML(bot)} in Telegram.</li><li>Type or paste the scratch code of the arriving pigeon (for example <strong>A7K2Q9</strong>) and send it.</li><li>The bot answers: <strong>Clocked</strong> with the time and speed, <strong>Already clocked</strong>, or why not.</li></ol>
          <p class="small">Connected${state.linked_at?` ${escapeHTML(formatDate(state.linked_at))}`:''}. Every code you send is in Clocking history → Clock log.</p>
          <div class="form-actions"><a class="button primary" href="https://t.me/${escapeHTML(state.bot_username||'')}" target="_blank" rel="noopener">Open Telegram</a><button class="button secondary" type="button" data-telegram-unlink>Disconnect Telegram</button></div>`
        :`<ol class="telegram-steps"><li>Press <strong>Connect Telegram</strong>. Telegram opens the AvilonX bot.</li><li>Press <strong>Start</strong> in Telegram. The bot says "Connected".</li><li>Come back here and press <strong>Check</strong>.</li></ol><div class="form-actions"><button class="button primary" type="button" data-telegram-link>Connect Telegram</button><button class="button secondary" type="button" data-telegram-refresh>Check</button></div>`}`;
    container.querySelector('[data-telegram-link]')?.addEventListener('click',async()=>{
      const {data,error:linkError}=await supabase.rpc('member_telegram_link');
      if(linkError){message(linkError.message,'error');return;}
      // Opened in Telegram (app or web); the link works for 30 minutes.
      window.open(data.url,'_blank','noopener')||(location.href=data.url);
      message('Telegram opened: press Start there, then come back and press Check.','info');
    });
    container.querySelector('[data-telegram-refresh]')?.addEventListener('click',refresh);
    container.querySelector('[data-telegram-unlink]')?.addEventListener('click',async()=>{
      if(!confirm('Disconnect Telegram? You can no longer clock by Telegram until you connect it again.'))return;
      const {error:unlinkError}=await supabase.rpc('member_telegram_unlink');
      if(unlinkError){message(unlinkError.message,'error');return;}
      message('Telegram disconnected.','success');refresh();
    });
  };
  const refresh=async()=>{const {data}=await supabase.rpc('member_telegram_status');if(data)draw(data);if(data?.linked)message('Telegram is connected. Send a scratch code to clock.','success');};
  draw(status);
}
