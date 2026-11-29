import { supabase, escapeHTML, message, authError } from '../../../assets/js/shared.js';
import { mountAccountEmail } from '../../../assets/js/account-email.js';
import { mountTelegram } from './telegram.js';
import { mountPush } from '../../../assets/js/push.js';
import { mountMyClubs } from './my-clubs.js';

export async function render(view,identity) {
  const memberId=identity.profile.member_id;if(!memberId)throw new Error('This account is missing its member record.');
  const {data:member,error}=await supabase.from('members').select('member_no,full_name,loft_name,phone,address,email,email_confirmed_at').eq('id',memberId).single();if(error)throw error;
  view.innerHTML=`<div class="split-heading"><div><h2>Settings</h2></div></div><section class="panel"><div class="panel-heading"><h3>Member profile</h3></div><dl class="member-settings-grid"><div><dt>Username</dt><dd>${escapeHTML(identity.profile.username||'—')}</dd></div><div><dt>Member ID</dt><dd>${escapeHTML(member.member_no||'—')}</dd></div><div><dt>Full name</dt><dd>${escapeHTML(member.full_name||'—')}</dd></div><div><dt>Loft</dt><dd>${escapeHTML(member.loft_name||'—')}</dd></div><div><dt>Phone</dt><dd>${escapeHTML(member.phone||'—')}</dd></div><div><dt>Address</dt><dd>${escapeHTML(member.address||'—')}</dd></div></dl><p class="member-settings-help">To change your username or member details, contact your club administrator.</p></section><section class="panel" data-my-clubs hidden></section><section class="panel narrow" data-push-panel hidden></section><section class="panel narrow" data-email-panel></section><section class="panel telegram-panel" data-telegram hidden></section><section class="panel narrow"><div class="panel-heading"><h3>Change password</h3></div><form class="form-grid" id="member-password-form"><label class="field"><span>New password · 8 or more characters</span><input name="new_password" type="password" minlength="8" autocomplete="new-password" required></label><label class="field"><span>Confirm new password</span><input name="confirm_password" type="password" minlength="8" autocomplete="new-password" required></label><div class="form-actions"><button class="button primary" type="submit">Update password</button></div></form></section>`;
  mountAccountEmail(view.querySelector('[data-email-panel]'),{memberId,email:member.email??null,confirmed:Boolean(member.email_confirmed_at)});
  mountPush(view.querySelector('[data-push-panel]'),{what:'Get a notification on this phone or computer when one of your pigeons is clocked and when the club opens a race.'}).catch(error=>console.warn('Notification settings unavailable:',error));
  mountMyClubs(view.querySelector('[data-my-clubs]')).catch(error=>console.warn('My clubs unavailable:',error));
  mountTelegram(view.querySelector('[data-telegram]')).catch(error=>console.warn('Telegram settings unavailable:',error));
  const form=view.querySelector('#member-password-form');
  form.onsubmit=async event=>{event.preventDefault();const password=form.elements.new_password.value;if(password.length<8){message('Choose a password with at least 8 characters.','error');return;}if(password!==form.elements.confirm_password.value){message('The passwords do not match.','error');return;}const button=form.querySelector('[type="submit"]');button.disabled=true;button.textContent='Updating…';const {error}=await supabase.auth.updateUser({password});button.disabled=false;button.textContent='Update password';if(error){message(authError(error),'error');return;}form.reset();alert('Your password was updated.');};
}

