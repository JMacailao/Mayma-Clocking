import { supabase, escapeHTML, formatDate, stateTag, tableRows, pageUrl as url } from '../../../assets/js/shared.js';
import { icon } from '../../../assets/js/icons.js';

export async function render(view,identity) {
  const queries=[['members','Registered members'],['race_points','Race points'],['races','Race schedules'],['race_entries','Race entries']];
  const results=await Promise.all(queries.map(async([table,label])=>{const {count,error}=await supabase.from(table).select('*',{count:'exact',head:true});if(error)throw error;return [label,count||0];}));
  const {data:races,error}=await supabase.from('races').select('id,name,status,release_location,release_at_utc').order('id',{ascending:false}).limit(5);if(error)throw error;
  view.innerHTML=`<div class="welcome-row"><div><h2>Your club at a glance</h2></div><a class="button primary" href="${url('pages/admin/races/index.html')}">＋ Create a race</a></div><div class="stats-grid">${results.map(([label,count],i)=>`<article class="stat-card"><div class="stat-label"><span class="stat-glyph">${icon(['members','pin','calendar','list'][i])}</span>${label}</div><strong>${count.toLocaleString()}</strong><span class="stat-foot">Current records</span></article>`).join('')}</div><section class="panel"><div class="panel-heading"><div><h2>Recent races</h2></div><a class="quiet-link" href="${url('pages/admin/races/index.html')}">All races ↗</a></div>${tableRows(races||[],[{key:'name',label:'Race'},{key:'release_location',label:'Release point'},{key:'release_at_utc',label:'Release time',render:r=>escapeHTML(formatDate(r.release_at_utc))},{key:'status',label:'Status',render:r=>stateTag(r.status)}],'Create a race schedule to begin.',false)}</section>`;
  // Prepaid credits (credits.sql): a reminder when they are low or used up.
  try{const {data:credit,error:creditError}=await supabase.rpc('club_credit_status');const price=Number(credit?.bird_price)||0,balance=Number(credit?.balance)||0;
    if(!creditError&&credit&&price>0&&(credit.low||balance<price)){const note=document.createElement('div');note.className=`notice ${balance<price?'error':'warning'}`;note.dataset.creditNotice='';
      note.innerHTML=`${balance<price?'<strong>No credits left.</strong> Birds cannot be entered in races until you buy credits.':`<strong>Credits are low:</strong> ${escapeHTML(balance.toLocaleString('en-PH'))} credits, about ${Math.floor(balance/price)} birds.`}${identity?.profile?.role==='admin'?` <a href="${url('pages/admin/billing/index.html')}">Buy credits</a>`:' Ask your club administrator to buy credits.'}`;
      view.prepend(note);}}catch{/* credits not set up */}
  // Staff have no Club settings page: their notification switch is here.
  if(identity?.profile?.role==='staff'){const panel=document.createElement('section');panel.className='panel narrow';panel.hidden=true;view.append(panel);import('../../../assets/js/push.js').then(({mountPush})=>mountPush(panel,{what:'Get a notification on this phone or computer each time a pigeon in your club is clocked.'})).catch(error=>console.warn('Notification settings unavailable:',error));}
}
