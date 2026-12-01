import { supabase, escapeHTML, formatDate, stateTag, tableRows, message, ringLabel, pageUrl as url, formatDateSeconds } from '../../../assets/js/shared.js';
import { normalizeNfcUid, formatNfcUid, phoneNfcSupported, startPhoneNfc, nfcSetupGuideHtml, listenForReaderKeys, NFC_HELP } from '../../../assets/js/nfc.js';
import { bindStickerScanner, stickerScannerDialogHtml } from '../../superadmin/stickers/shared.js';
import { createRadarScan } from '../../../assets/js/radar-scan.js';
import { loadStickerLog, stickerLogHtml } from '../../../assets/js/sticker-log.js';
import { icon } from '../../../assets/js/icons.js';

// Club clocking: record an arriving pigeon by its NFC tag, its sticker
// reference number or its ring number. Supabase stamps the receipt time.
export async function render(view,identity,setPageCleanup=()=>{}) {
  const [{data:races,error:a},{data:entries,error:b},{data:members},{data:allRaces}]=await Promise.all([
    supabase.from('races').select('id,name,status,release_at_utc,release_location').eq('status','open').order('id',{ascending:false}),
    supabase.from('race_entries').select('*').order('id'),
    supabase.from('members').select('id,member_no,full_name'),
    supabase.from('races').select('id,name')
  ]);if(a||b)throw a||b;
  const openIds=new Set(races.map(race=>race.id)),openEntries=entries.filter(entry=>openIds.has(entry.race_id));
  const raceOptions=races.map(race=>`<option value="${race.id}">${escapeHTML(race.name)}${race.release_location?` · ${escapeHTML(race.release_location)}`:''}</option>`).join('');
  const memberName=entry=>members?.find(member=>member.id===entry.member_id)?.full_name||'';
  const entryLabel=entry=>`${ringLabel(entry.pigeon_ring,entry.remarks)}${memberName(entry)?` (${memberName(entry)})`:''}`;

  view.innerHTML=`<div class="split-heading"><div><h2>Record an arrival</h2></div></div>
  ${races.length?'':'<div class="notice error">No race is open right now. Open a race on Race schedules before clocking.</div>'}
  <section class="panel narrow nfc-clock-panel"><h3>Clock with NFC tag</h3><div class="callout"><span class="callout-icon">◉</span><span>${phoneNfcSupported()?'Press Start, then hold each arriving pigeon\'s tag against the back of this phone, or tap it on your USB NFC reader. Each tap is sent straight away.':'Click in the NFC reader field below, then tap each arriving pigeon\'s tag on your USB NFC reader. Each tap is sent straight away.'}</span></div>
  <div class="form-grid"><label class="field"><span>Race</span><select data-nfc-race><option value="">Any open race</option>${raceOptions}</select></label><div class="form-actions"><button class="button primary radar-open" type="button" data-radar-open>${icon('radar')} Start scanning</button></div>${phoneNfcSupported()?'<div class="form-actions"><button class="button primary" type="button" data-nfc-start aria-pressed="false">Start phone NFC</button></div>':''}<label class="field"><span>USB NFC reader</span><input data-nfc-input maxlength="40" autocomplete="off" autocapitalize="characters" autocorrect="off" spellcheck="false" placeholder="Click here, then tap the tag on the reader"><small class="small">Each tap is sent automatically.</small></label></div>
  <ol class="nfc-log" data-nfc-log></ol>${nfcSetupGuideHtml()}</section>
  <section class="panel narrow"><h3>Clock with sticker or ring number</h3><div class="callout"><span class="callout-icon">◷</span><span>The receipt time comes from Supabase when the submission reaches the server. Clockings are provisional until verified.</span></div>
  <form id="admin-clock-form" class="form-grid"><label class="field"><span>Open race</span><select name="race_id" required><option value="">Choose a race</option>${raceOptions}</select></label><div class="field barcode-field"><label for="admin-clock-code">Sticker reference or ring number</label><div class="barcode-entry"><input id="admin-clock-code" name="code" required maxlength="120" autocomplete="off" autocapitalize="characters" autocorrect="off" spellcheck="false" placeholder="Scan the sticker stub or type the number" list="admin-clock-rings"><button class="barcode-scan-button" type="button" data-sticker-scan-for="code" aria-label="Scan the sticker's reference barcode with camera" title="Scan reference barcode"><svg viewBox="0 0 24 24" fill="none" aria-hidden="true"><path d="M4 8V5h3M17 5h3v3M20 16v3h-3M7 19H4v-3M8 12h8M10 9v6M14 9v6"/></svg></button></div><datalist id="admin-clock-rings"></datalist></div><div class="form-actions"><button class="button primary">Submit clocking</button></div></form></section>
  <section class="panel"><div class="panel-heading"><h3>Recent receipts</h3><a class="quiet-link" href="${url('pages/admin/results/index.html')}">View results ↗</a></div><div data-receipts>Loading…</div></section>
  <section class="panel" data-sticker-log-panel><div class="panel-heading"><div><h3>Members' clock log</h3><p class="small">Every sticker code members sent and NFC tag they tapped, clocked or not. Kept 90 days.</p></div><button class="button secondary" type="button" data-sticker-log-refresh>Refresh</button></div><form class="history-filter" data-sticker-log-filter><label class="field"><span>Day</span><input type="date" name="day"></label><label class="field"><span>Member</span><select name="member"><option value="">All members</option>${(members||[]).slice().sort((x,y)=>String(x.full_name).localeCompare(String(y.full_name))).map(member=>`<option value="${member.id}">${escapeHTML(member.full_name)}</option>`).join('')}</select></label><button class="button secondary" type="button" data-sticker-log-all>All dates</button><span class="small history-count" data-sticker-log-count role="status"></span></form><div data-sticker-log>Loading…</div></section>`;
  view.insertAdjacentHTML('beforeend',stickerScannerDialogHtml());

  const form=view.querySelector('#admin-clock-form'),nfcRace=view.querySelector('[data-nfc-race]'),nfcInput=view.querySelector('[data-nfc-input]'),log=view.querySelector('[data-nfc-log]'),startButton=view.querySelector('[data-nfc-start]'),rings=view.querySelector('#admin-clock-rings');
  const fillRings=()=>{const raceId=Number(form.elements.race_id.value);rings.innerHTML=openEntries.filter(entry=>!raceId||entry.race_id===raceId).map(entry=>`<option value="${escapeHTML(entry.pigeon_ring)}">${escapeHTML(memberName(entry))}</option>`).join('');};
  form.elements.race_id.onchange=fillRings;fillRings();
  const addLog=(text,kind)=>{log.insertAdjacentHTML('afterbegin',`<li class="nfc-log-item ${kind}">${escapeHTML(new Date().toLocaleTimeString('en-PH',{timeZone:'Asia/Manila'}))} · ${escapeHTML(text)}</li>`);while(log.children.length>8)log.lastElementChild.remove();};

  // Records the entry and reports the result. Returns true when a receipt now exists.
  const clockEntry=async entry=>{
    const {data,error}=await supabase.rpc('admin_record_clock',{p_entry_id:entry.id});
    if(error)return {ok:false,text:error.message};
    await loadClocks();
    return {ok:true,duplicate:data?.status==='duplicate',text:`${entryLabel(entry)}: ${data?.message||'Clocking received.'}`,message:data?.message||'',time:data?.received_at_utc||null};
  };

  // Tags are clocked one after another, in the order read (two tags read
  // together by the ACR122U both count; none is dropped while one is sending).
  let nfcQueue=Promise.resolve();
  const clockTag=uid=>(nfcQueue=nfcQueue.then(()=>clockOneTag(uid)).catch(error=>message(error.message,'error')));
  const clockOneTag=async uid=>{
    const raceId=Number(nfcRace.value),matches=openEntries.filter(entry=>entry.nfc_tag===uid&&(!raceId||entry.race_id===raceId));
    if(!matches.length){const text=`Tag ${formatNfcUid(uid)} is not registered to a pigeon in ${raceId?'this race':'an open race'}.`;addLog(text,'error');say(text,'error');radar.report({kind:'error',ring:formatNfcUid(uid),detail:text});return;}
    if(matches.length>1){const text=`Tag ${formatNfcUid(uid)} is entered in more than one open race. Choose the race first.`;addLog(text,'error');say(text,'error');radar.report({kind:'error',ring:formatNfcUid(uid),detail:text});if(!radar.isOpen())nfcRace.focus();return;}
    const entry=matches[0],result=await clockEntry(entry),kind=result.ok?(result.duplicate?'info':'success'):'error';
    addLog(result.text,result.ok&&!result.duplicate?'success':'error');say(result.text,kind);
    radar.report({kind,ring:ringLabel(entry.pigeon_ring,entry.remarks),name:memberName(entry),detail:kind==='error'?result.text:(result.message||''),time:result.time});
  };
  nfcInput.addEventListener('keydown',event=>{if(event.key!=='Enter')return;event.preventDefault();const uid=normalizeNfcUid(nfcInput.value);nfcInput.value='';if(uid)clockTag(uid);else if(uid===null)message(NFC_HELP,'error');});
  // Start scanning: the full-screen radar shows each tag as it is clocked.
  const radar=createRadarScan({title:'Scanning',raceLabel:()=>nfcRace.selectedOptions[0]?.textContent||'',phoneButton:startButton});
  view.querySelector('[data-radar-open]').onclick=()=>radar.open();
  const say=(text,kind)=>{if(!radar.isOpen())message(text,kind);};// the radar shows (and sounds) results itself
  const stopReaderKeys=listenForReaderKeys(clockTag,{helper:true,onBurst:state=>radar.readerState(state)});
  let stopPhoneNfc=()=>{};
  if(startButton)startButton.onclick=async()=>{
    if(startButton.getAttribute('aria-pressed')==='true'){stopPhoneNfc();stopPhoneNfc=()=>{};startButton.setAttribute('aria-pressed','false');startButton.textContent='Start phone NFC';return;}
    try{stopPhoneNfc=await startPhoneNfc(clockTag,error=>message(error.message,'error'));startButton.setAttribute('aria-pressed','true');startButton.textContent='Stop phone NFC';message('Phone NFC is on. Hold each tag against the back of the phone.','info');}
    catch(error){message(error.message,'error');}
  };
  const stopScanner=bindStickerScanner(view,form);
  setPageCleanup(()=>{stopReaderKeys();stopPhoneNfc();stopScanner?.();radar.destroy();});

  form.onsubmit=async event=>{
    event.preventDefault();
    const raceId=Number(form.elements.race_id.value),code=form.elements.code.value.trim(),key=code.toUpperCase();if(!raceId||!code)return;
    const inRace=openEntries.filter(entry=>entry.race_id===raceId),entry=inRace.find(item=>item.barcode&&String(item.barcode)===code)||inRace.find(item=>String(item.pigeon_ring).toUpperCase()===key);
    if(!entry){message(`No pigeon with sticker or ring number ${code} is entered in this race.`,'error');return;}
    const button=form.querySelector('button.primary');button.disabled=true;
    try{const result=await clockEntry(entry);message(result.text,result.ok?(result.duplicate?'info':'success'):'error');if(result.ok&&!result.duplicate){form.elements.code.value='';form.elements.code.focus();}}finally{button.disabled=false;}
  };

  async function loadClocks(){const {data,error}=await supabase.from('clock_events').select('*').order('received_at_utc',{ascending:false}).limit(20);if(error){view.querySelector('[data-receipts]').textContent='Could not load receipts.';return;}const mapped=(data||[]).map(c=>{const entry=entries.find(e=>e.id===c.race_entry_id);return {...c,entry,member:memberName(entry||{}),race:(allRaces||races).find(r=>r.id===entry?.race_id)};});view.querySelector('[data-receipts]').innerHTML=tableRows(mapped,[{key:'received_at_utc',label:'Received',render:r=>`${escapeHTML(formatDateSeconds(r.received_at_utc))}${r.time_source==='reader'?'<br><span class="small" title="Tapped on an RFID reader and sent later; this is the time the tag was tapped.">Reader tap time</span>':''}`},{key:'race',label:'Race',render:r=>escapeHTML(r.race?.name||'—')},{key:'member',label:'Member',render:r=>escapeHTML(r.member||'—')},{key:'entry',label:'Ring',render:r=>escapeHTML(r.entry?ringLabel(r.entry.pigeon_ring,r.entry.remarks):(r.pigeon_ring||'—'))},{key:'verification',label:'Status',render:r=>stateTag(r.verification)}],'No arrivals have been recorded.',false);}
  await loadClocks();
  // Members' clock log (sticker-log.sql, nfc-log.sql), opens on today (Philippine date).
  const logPanel=view.querySelector('[data-sticker-log-panel]'),logForm=logPanel.querySelector('[data-sticker-log-filter]');
  const PH_DAY=new Intl.DateTimeFormat('en-CA',{year:'numeric',month:'2-digit',day:'2-digit',timeZone:'Asia/Manila'});
  const logDay=value=>{const d=new Date(value);return Number.isNaN(d.valueOf())?'':PH_DAY.format(d);};
  const logMember=row=>{const member=members?.find(item=>item.id===row.member_id);return member?`${member.full_name} (${member.member_no})`:'—';};
  let stickerLog={rows:[],error:''};
  const drawLog=()=>{
    const day=logForm.elements.day.value,member=logForm.elements.member.value;
    const shown=stickerLog.rows.filter(row=>(!day||logDay(row.created_at)===day)&&(!member||String(row.member_id)===member));
    logPanel.querySelector('[data-sticker-log]').innerHTML=(stickerLog.error?`<p class="notice warning">${escapeHTML(stickerLog.error)}</p>`:'')+stickerLogHtml(shown,{memberName:logMember,empty:day?'Nothing sent on this day.':'Nothing sent yet.'});
    const refused=shown.filter(row=>row.status==='rejected'||row.status==='locked').length;
    logPanel.querySelector('[data-sticker-log-count]').textContent=`${shown.length} sent${refused?` · ${refused} not clocked`:''}`;
  };
  const loadLog=async()=>{stickerLog=await loadStickerLog(1000);drawLog();};
  logForm.elements.day.value=PH_DAY.format(new Date());
  logForm.addEventListener('input',drawLog);logForm.addEventListener('submit',event=>event.preventDefault());
  logPanel.querySelector('[data-sticker-log-all]').onclick=()=>{logForm.elements.day.value='';drawLog();};
  logPanel.querySelector('[data-sticker-log-refresh]').onclick=loadLog;
  await loadLog();
}
