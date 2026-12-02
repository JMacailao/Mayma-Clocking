import { supabase, escapeHTML, formatDate, number, tableRows, distanceKm, formatDateSeconds, raceSummaryHtml } from '../../assets/js/shared.js';
import { formatNfcUid } from '../../assets/js/nfc.js';

function publicResultsMarkup() {
 return `<div class="public-results-content"><form class="form-grid public-results-filter" data-public-results-form><label class="field"><span>Club</span><select name="club_id" required><option value="">Choose a club</option></select></label><label class="field"><span>Race date (Philippines)</span><input name="race_date" type="date" required></label><div class="form-actions"><button class="button primary" type="submit">Show results</button></div></form><div class="notice error public-results-error" data-public-results-error role="alert" hidden><span data-error-text></span><button class="text-button" type="button" data-retry-clubs>Try again</button></div><div class="public-results-toolbar" data-public-results-toolbar hidden><span data-public-results-count></span><button class="button secondary clock-history-open" type="button" data-open-clock-history><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/></svg>Clock history</button></div><div class="race-summaries" data-public-race-summaries hidden></div><div data-public-results-table><div class="public-results-empty"><svg class="results-podium" viewBox="0 0 120 90" fill="none" aria-hidden="true"><path d="M60 6v8M44 14l4 5M76 14l-4 5M36 26h7M77 26h7" stroke="#8aa0b6" stroke-width="2.4" stroke-linecap="round"/><path d="m60 18 3.6 7.4 8.1 1.2-5.9 5.7 1.4 8.1L60 36.6l-7.2 3.8 1.4-8.1-5.9-5.7 8.1-1.2z" stroke="#f05a00" stroke-width="2.6" stroke-linejoin="round"/><path d="M47 48h26v30H47zM21 60h26v18H21zM73 60h26v18H73z" stroke="#00345f" stroke-width="3" stroke-linejoin="round"/><ellipse cx="60" cy="82" rx="46" ry="4" fill="#e3eaf1"/></svg><p>Choose a club and race date to view results.</p></div></div><dialog class="clock-history-dialog" data-clock-history-dialog aria-label="Clock history"><button class="clock-history-close" type="button" data-close-clock-history aria-label="Close">×</button><section class="clock-history" data-public-clock-history></section></dialog></div>`;
}
async function mountPublicResults(panel) {
 panel.innerHTML=publicResultsMarkup();
 const form=panel.querySelector('[data-public-results-form]'),clubSelect=form.elements.club_id,errorBox=panel.querySelector('[data-public-results-error]'),errorText=panel.querySelector('[data-error-text]'),retryButton=panel.querySelector('[data-retry-clubs]'),toolbar=panel.querySelector('[data-public-results-toolbar]'),count=panel.querySelector('[data-public-results-count]'),table=panel.querySelector('[data-public-results-table]');
 let rows=[],refused=[];
 const setError=text=>{errorText.textContent=text;errorBox.hidden=!text;};
 // Sorting: click a column heading (again to reverse). Default: fastest first,
 // disqualified last, each race together.
 let sortKey='speed_m_per_min',sortDir=-1;
 const STATUS_ORDER=r=>r.disqualified?2:r.race_status==='closed'?1:0;
 const VERIFY_ORDER=r=>r.verification==='verified'?0:r.disqualified?2:1;
 const sortValue=(r,key)=>key==='race_status'?STATUS_ORDER(r):key==='verification'?VERIFY_ORDER(r):r[key];
 const compare=(a,b,key)=>{
  const av=sortValue(a,key),bv=sortValue(b,key);
  if(av==null||av===''){return bv==null||bv===''?0:1;} if(bv==null||bv==='')return -1;   // empty always last
  const n=typeof av==='number'||(!Number.isNaN(Number(av))&&!Number.isNaN(Number(bv))&&key!=='pigeon_ring'&&key!=='barcode'&&key!=='loft_name'&&key!=='race_name'&&key!=='arrival_at_utc');
  return (n?Number(av)-Number(bv):String(av).localeCompare(String(bv),undefined,{numeric:true,sensitivity:'base'}))*sortDir;
 };
 const draw=()=>{
  const manyRaces=new Set(rows.map(r=>r.race_name)).size>1;
  const byDefault=(a,b)=>{if(Boolean(a.disqualified)!==Boolean(b.disqualified))return a.disqualified?1:-1;const av=a.speed_m_per_min,bv=b.speed_m_per_min;if(av==null&&bv!=null)return 1;if(av!=null&&bv==null)return -1;return (Number(bv)||0)-(Number(av)||0);};
  const sorted=rows.slice().sort((a,b)=>{
   if(sortKey!=='race_name'){const byRace=String(a.race_name||'').localeCompare(String(b.race_name||''));if(byRace)return byRace;}
   // Speed and rank: disqualified birds stay last whichever way.
   if((sortKey==='speed_m_per_min'||sortKey==='rank')&&Boolean(a.disqualified)!==Boolean(b.disqualified))return a.disqualified?1:-1;
   return compare(a,b,sortKey)||byDefault(a,b);
  });
  count.textContent=`${rows.length} result${rows.length===1?'':'s'}`;
  drawClockHistory(panel.querySelector('[data-public-clock-history]'),rows,refused);
  // The race header above names the race: a Race column only when the date has more than one race.
  const columns=[{key:'rank',label:'Rank',render:r=>r.rank?`<strong class="public-rank">${escapeHTML(String(r.rank))}</strong>`:'—'},...(manyRaces?[{key:'race_name',label:'Race'}]:[]),{key:'loft_name',label:'Loft'},{key:'distance_m',label:'Distance',render:r=>distanceKm(r.distance_m)},{key:'pigeon_ring',label:'Pigeon ring',render:r=>escapeHTML(r.pigeon_ring||'—')},{key:'barcode',label:'Code',render:r=>escapeHTML(r.barcode||'—')},{key:'arrival_at_utc',label:'Arrival · PH',render:r=>escapeHTML(formatDateSeconds(r.arrival_at_utc))},{key:'flight_seconds',label:'Flight',render:r=>escapeHTML(formatFlight(r.flight_seconds))},{key:'speed_m_per_min',label:'Speed · m/min',render:r=>r.speed_m_per_min==null?'—':number(r.speed_m_per_min)},{key:'race_status',label:'Status',render:r=>r.disqualified?'<span class="tag rejected" title="Disqualified: not brought to the club for Show up before the race closed">DQ</span>':r.race_status==='closed'?'<span class="tag closed">Closed · final</span>':'<span class="tag">Open</span>'},{key:'verification',label:'Verified',render:r=>r.verification==='verified'?'<span class="tag verified">✓ Verified</span>':r.disqualified?'<span class="tag pending">Not verified</span>':r.show_up_required===false?'<span class="tag">No show up</span>':'<span class="tag pending">Provisional</span>'}];
  table.innerHTML=tableRows(sorted,columns,'No results were found for that club and date.',false)+resultCards(sorted,manyRaces);
  // Headings become sort buttons.
  table.querySelectorAll('thead th').forEach((th,i)=>{
   const col=columns[i];if(!col)return;
   const active=col.key===sortKey;
   th.setAttribute('aria-sort',active?(sortDir>0?'ascending':'descending'):'none');
   th.innerHTML=`<button type="button" class="th-sort${active?' is-active':''}" data-sort-key="${col.key}">${escapeHTML(col.label)}<span class="th-sort-arrow" aria-hidden="true">${active?(sortDir>0?'↑':'↓'):'↕'}</span></button>`;
  });
  table.querySelectorAll('[data-sort-key]').forEach(button=>button.onclick=()=>{
   const key=button.dataset.sortKey;
   // First click: the natural way (fastest, newest, longest first for numbers and times; A to Z for names).
   if(key===sortKey)sortDir=-sortDir;else{sortKey=key;sortDir=['speed_m_per_min','distance_m'].includes(key)?-1:1;}
   draw();table.querySelector(`[data-sort-key="${key}"]`)?.focus();
  });
 };
 const loadClubs=async()=>{
  retryButton.disabled=true;setError('');clubSelect.disabled=true;clubSelect.innerHTML='<option value="">Loading clubs…</option>';
  const {data,error}=await supabase.rpc('public_result_clubs');
  if(error){clubSelect.innerHTML='<option value="">Clubs unavailable</option>';setError('Public results are not configured yet. Ask the administrator to run public-results.sql in Supabase.');console.error('Could not load public result clubs:',error);retryButton.disabled=false;return;}
  clubSelect.innerHTML='<option value="">Choose a club</option>';
  (data||[]).forEach(club=>{const option=document.createElement('option');option.value=club.club_id;option.textContent=club.club_name;clubSelect.append(option);});
  clubSelect.disabled=false;retryButton.disabled=false;
  if(!data?.length)setError('No clubs are available yet.');
 };
 retryButton.onclick=loadClubs;
 // Clock history opens in a pop-up.
 const historyDialog=panel.querySelector('[data-clock-history-dialog]');
 panel.querySelector('[data-open-clock-history]').onclick=()=>historyDialog.showModal();
 panel.querySelector('[data-close-clock-history]').onclick=()=>historyDialog.close();
 historyDialog.addEventListener('click',event=>{if(event.target===historyDialog)historyDialog.close();});
 form.onsubmit=async event=>{
  event.preventDefault();const button=form.querySelector('[type="submit"]');button.disabled=true;button.textContent='Loading results…';setError('');rows=[];toolbar.hidden=true;table.innerHTML='<p class="public-results-empty">Loading results…</p>';
  const args={p_club_id:Number(clubSelect.value),p_race_date:form.elements.race_date.value};
  const [{data,error},summaries,refusedResult]=await Promise.all([supabase.rpc('public_race_results',args),Promise.resolve(supabase.rpc('public_race_summaries',args)).catch(()=>({data:null})),Promise.resolve(supabase.rpc('public_refused_clocks',args)).catch(()=>({data:null}))]);
  // Clock-ins not accepted (public-refused-clocks.sql); without it the history shows accepted ones only.
  refused=refusedResult?.error?[]:(refusedResult?.data||[]);
  // Race headers need public_race_summaries (entry-remarks.sql); without it the results still show.
  const summaryBox=panel.querySelector('[data-public-race-summaries]'),races=error?[]:(summaries?.data||[]);
  summaryBox.innerHTML=races.map(race=>raceSummaryHtml({name:race.race_name,lap:race.lap,location:race.release_location,latitude:race.release_latitude,longitude:race.release_longitude,release_at_utc:race.release_at_utc,status:race.race_status,entered:race.birds_entered,clocked:race.birds_clocked})).join('');summaryBox.hidden=!races.length;
  button.disabled=false;button.textContent='Show results';
  if(error){setError('Could not load these results. Check your connection and try again.');table.innerHTML='';toolbar.hidden=true;console.error('Could not load public race results:',error);return;}
  rows=(data||[]).map(row=>({...row,speed_m_per_min:row.speed_m_per_min==null?null:Number(row.speed_m_per_min)}));sortKey='speed_m_per_min';sortDir=-1;toolbar.hidden=false;draw();
 };
 await loadClubs();
 // A link with ?results=<club id>&date=<YYYY-MM-DD> (the QR on the basketing sheet) opens those results.
 const params=new URLSearchParams(location.search),club=params.get('results'),date=params.get('date');
 if(club&&/^\d+$/.test(club)&&/^\d{4}-\d{2}-\d{2}$/.test(date||'')&&[...clubSelect.options].some(o=>o.value===club)){clubSelect.value=club;form.elements.race_date.value=date;form.requestSubmit();}
}
// Phones only (CSS swaps them for the table): one compact card per bird.
function resultCards(sorted,manyRaces=true) {
 if(!sorted.length)return '';
 const pill=r=>r.disqualified?'<span class="pc-pill is-dq" title="Disqualified: not brought to the club for Show up before the race closed">DQ</span>':r.verification==='verified'?'<span class="pc-pill is-ok">✓ Verified</span>':r.show_up_required===false?'<span class="pc-pill">No show up</span>':'<span class="pc-pill">Provisional</span>';
 return `<ul class="public-cards">${sorted.map(r=>`<li class="public-card${r.disqualified?' is-dq':''}"><div class="pc-head"><span class="pc-rank" aria-label="Rank">${r.rank?escapeHTML(String(r.rank)):'–'}</span><strong class="pc-loft">${escapeHTML(String(r.loft_name||'—').toUpperCase())}</strong></div><div class="pc-line pc-mono"><span>${escapeHTML(r.pigeon_ring||'—')}</span><span>${escapeHTML(formatDateSeconds(r.arrival_at_utc))}</span></div><div class="pc-line">${manyRaces?`<span>${escapeHTML(r.race_name||'—')}</span>`:''}<span>${escapeHTML(distanceKm(r.distance_m))}</span><span>${escapeHTML(formatFlight(r.flight_seconds))}</span></div><div class="pc-line"><span class="pc-label">Speed</span><strong class="pc-mono">${r.speed_m_per_min==null?'—':`${escapeHTML(number(r.speed_m_per_min))} m/min`}</strong>${pill(r)}</div><div class="pc-line"><span class="pc-status${r.race_status==='closed'?' is-closed':''}">${r.disqualified?'Not ranked':r.race_status==='closed'?'Closed · final':'Open'}</span>${r.barcode?`<span class="pc-label">Code</span><span>${escapeHTML(r.barcode)}</span>`:''}</div></li>`).join('')}</ul>`;
}
// Clock history: every clock-in of each race, in the order they came in.
function drawClockHistory(box,rows,refused=[]) {
 if(!box)return;
 if(!rows.length&&!refused.length){box.innerHTML='';return;}
 const at=value=>new Date(`${String(value).replace(' ','T')}${/[zZ]|[+-]\d\d:?\d\d$/.test(String(value))?'':'Z'}`);
 const time=value=>{const d=at(value);return Number.isNaN(d.getTime())?'—':d.toLocaleTimeString('en-PH',{timeZone:'Asia/Manila',hour:'numeric',minute:'2-digit',second:'2-digit'});};
 const day=value=>{const d=at(value);return Number.isNaN(d.getTime())?'':d.toLocaleDateString('en-PH',{timeZone:'Asia/Manila',month:'short',day:'numeric',year:'numeric'});};
 const pill=r=>r.disqualified?'<span class="pc-pill is-dq">DQ</span>':r.verification==='verified'?'<span class="pc-pill is-ok">✓ Verified</span>':r.show_up_required===false?'':'<span class="pc-pill">Provisional</span>';
 // A code or tag that was not accepted: its time stamp, the loft, what was sent and why.
 const sent=r=>r.method==='nfc'&&/^[0-9A-F]+$/.test(r.code||'')?`Tag ${formatNfcUid(r.code)}`:`Code ${r.code||'—'}`;
 const how=r=>({telegram:' · Telegram',messenger:' · Messenger',nfc:' · NFC'})[r.method]||'';
 const refusedItem=r=>`<li class="is-refused"><span class="ch-n" aria-hidden="true"><svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round"><path d="M6 6l12 12M18 6L6 18"/></svg></span><span class="ch-time"><strong>${escapeHTML(time(r.attempt_at))}</strong><small>${escapeHTML(day(r.attempt_at))}</small></span><span class="ch-who"><strong>${escapeHTML(String(r.loft_name||'—').toUpperCase())}</strong><small class="ch-code">${escapeHTML(sent(r))}${escapeHTML(how(r))}</small>${r.reason?`<small class="ch-reason">${escapeHTML(r.reason)}</small>`:''}</span><span class="pc-pill is-dq">Not accepted</span></li>`;
 const acceptedItem=(r,n)=>`<li class="${r.disqualified?'is-dq':''}"><span class="ch-n">${n}</span><span class="ch-time"><strong>${escapeHTML(time(r.arrival_at_utc))}</strong><small>${escapeHTML(day(r.arrival_at_utc))}</small></span><span class="ch-who"><strong>${escapeHTML(String(r.loft_name||'—').toUpperCase())}</strong><small>${escapeHTML(r.pigeon_ring||'—')}</small></span>${pill(r)}</li>`;
 const races=[...new Set([...rows.map(r=>r.race_name||''),...refused.filter(r=>r.race_name).map(r=>r.race_name)])].sort((a,b)=>a.localeCompare(b));
 const loose=refused.filter(r=>!r.race_name||!races.includes(r.race_name));
 box.innerHTML=`<div class="clock-history-head"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/></svg><div><h3>Clock history</h3><p>Who clocked in, in the order they came in, and the codes not accepted</p></div></div>${races.map(name=>{
  // Accepted clock-ins (numbered) and refused ones, in time order.
  const items=[...rows.filter(r=>(r.race_name||'')===name&&r.arrival_at_utc).map(r=>({t:at(r.arrival_at_utc).getTime(),ok:r})),...refused.filter(r=>r.race_name===name).map(r=>({t:at(r.attempt_at).getTime(),no:r}))].sort((a,b)=>a.t-b.t);
  const accepted=items.filter(i=>i.ok).length,notAccepted=items.length-accepted;let n=0;
  return `<details class="clock-history-race" open><summary><span>${escapeHTML(name||'Race')}</span><span class="ch-counts"><span class="count-pill">${accepted} clock-in${accepted===1?'':'s'}</span>${notAccepted?`<span class="count-pill is-refused">${notAccepted} not accepted</span>`:''}</span></summary><ol class="clock-history-list">${items.map(i=>i.ok?acceptedItem(i.ok,++n):refusedItem(i.no)).join('')}</ol></details>`;
 }).join('')}${loose.length?`<details class="clock-history-race is-refused" open><summary><span>Not accepted</span><span class="count-pill is-refused">${loose.length}</span></summary><p class="small ch-note">Codes that did not match a pigeon in this club's races.</p><ol class="clock-history-list">${loose.map(refusedItem).join('')}</ol></details>`:''}`;
}
function formatFlight(seconds) {
 if(seconds==null||!Number.isFinite(Number(seconds))||Number(seconds)<0)return '—';
 const total=Math.round(Number(seconds)),hours=Math.floor(total/3600),minutes=Math.floor((total%3600)/60),remainder=total%60;
 return `${String(hours).padStart(2,'0')}:${String(minutes).padStart(2,'0')}:${String(remainder).padStart(2,'0')}`;
}
export { mountPublicResults };
