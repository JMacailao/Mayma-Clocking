import { myMemberIds, labelRacesWithClub } from '../../../assets/js/member-clubs.js';
import { supabase, message, escapeHTML, formatDate, formatDateSeconds, number, distanceKm } from '../../../assets/js/shared.js';
import { normalizeNfcUid, formatNfcUid, phoneNfcSupported, startPhoneNfc, NFC_HELP, isIos, nfcSetupGuideHtml, listenForReaderKeys } from '../../../assets/js/nfc.js';
import { createRadarScan } from '../../../assets/js/radar-scan.js';
import { addClockVideo } from '../../../assets/js/clock-video.js';

export async function render(view,identity,setPageCleanup) {
 const memberId=identity.profile.member_id;if(!memberId)throw new Error('This account is missing its member record.');
 const [{data:races,error:a},{data:entries,error:b}]=await Promise.all([supabase.from('races').select('id,name,club_id,release_location,status,release_at_utc').eq('status','open').order('id',{ascending:false}),supabase.from('race_entries').select('id,race_id,pigeon_ring,member_id').in('member_id',await myMemberIds(identity))]);if(a||b)throw a||b;await labelRacesWithClub(races);
 const eligible=races.filter(r=>entries.some(e=>e.race_id===r.id));
 view.innerHTML=`<div class="split-heading"><div><h2>Record your pigeon</h2><p>Choose a way to clock your pigeon in the current race.</p></div></div><div class="clock-tabs" data-clock-tabs><div class="clock-tab-bar" role="tablist" aria-label="Ways to clock"><button type="button" role="tab" id="clock-tab-sticker" data-clock-tab="sticker" aria-selected="true"><svg class="clock-tab-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h2v2h-2zM18 18h2v2h-2zM14 18h2M18 14h2"/></svg>Sticker</button><button type="button" role="tab" id="clock-tab-eclock" data-clock-tab="eclock" aria-selected="false" tabindex="-1"><svg class="clock-tab-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M7.5 8.5a5 5 0 0 0 0 7M16.5 8.5a5 5 0 0 1 0 7M4.5 5.5a9 9 0 0 0 0 13M19.5 5.5a9 9 0 0 1 0 13"/><circle cx="12" cy="12" r="1.6" fill="currentColor"/></svg>Eclock</button></div><div role="tabpanel" aria-labelledby="clock-tab-sticker" data-clock-panel="sticker"><section class="panel narrow"><h3>Clock with sticker scratch code</h3><form id="member-clock-form" class="form-grid"><p class="small sticker-open-races" data-open-races>${eligible.length?`Open now: ${eligible.map(r=>escapeHTML(r.name)).join(', ')}. The race is found from the sticker.`:'No race of yours is open right now.'}</p><div class="field barcode-field"><label for="member-barcode">Scratch code</label><div class="barcode-entry"><input id="member-barcode" name="barcode" required maxlength="120" autocomplete="off" autocapitalize="none" autocorrect="off" inputmode="text" placeholder="Type or scan the code"><button class="barcode-scan-button" id="camera-button" type="button" aria-label="Scan scratch code with camera" title="Scan scratch code" aria-controls="camera-dialog"><svg viewBox="0 0 24 24" fill="none" aria-hidden="true"><path d="M4 8V5h3M17 5h3v3M20 16v3h-3M7 19H4v-3M8 12h8M10 9v6M14 9v6"/></svg></button></div></div><div class="form-actions"><button class="button primary">Submit clocking</button></div></form></section></div><div role="tabpanel" aria-labelledby="clock-tab-eclock" data-clock-panel="eclock" hidden><section class="panel narrow nfc-clock-panel"><div class="nfc-head"><span class="nfc-head-icon"><svg class="" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7.5 8.5a5 5 0 0 0 0 7M16.5 8.5a5 5 0 0 1 0 7M4.5 5.5a9 9 0 0 0 0 13M19.5 5.5a9 9 0 0 1 0 13"/><circle cx="12" cy="12" r="1.6" fill="currentColor"/></svg></span><div><h3>Clock with NFC tag</h3><p>Use your phone's NFC to scan the pigeon's tag and record its arrival.</p></div></div><div class="callout nfc-callout"><svg class="nfc-callout-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8h.01"/></svg><span>${phoneNfcSupported()?'Press Start scanning, then hold each arriving pigeon\'s tag against the back of this phone. Each tap is sent straight away.':isIos()?'<strong>On iPhone:</strong> unlock it, hold its top edge near the pigeon\'s tag and tap the notification. This page opens and clocks the pigeon. You can also use a USB NFC reader below.':'Use a USB NFC reader below: click in its box, then tap each arriving pigeon\'s tag. Each tap is sent straight away.'}</span></div><label class="field nfc-race-field"><span>Race</span><span class="select-with-icon"><svg class="" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M8 4h8v4a4 4 0 0 1-8 0zM8 6H5a3 3 0 0 0 3 3M16 6h3a3 3 0 0 1-3 3M12 12v4M9 20h6M10 16h4"/></svg><select data-nfc-race><option value="">Any open race I'm entered in</option>${eligible.map(r=>`<option value="${r.id}">${escapeHTML(r.name)} · ${escapeHTML(r.release_location)}</option>`).join('')}</select></span></label><div class="nfc-start-row"><button class="button primary radar-open nfc-start-big" type="button" data-radar-open><svg class="" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M7.5 8.5a5 5 0 0 0 0 7M16.5 8.5a5 5 0 0 1 0 7M4.5 5.5a9 9 0 0 0 0 13M19.5 5.5a9 9 0 0 1 0 13"/><circle cx="12" cy="12" r="1.6" fill="currentColor"/></svg> Start scanning</button>${phoneNfcSupported()?'<button class="button secondary nfc-phone-button" type="button" data-nfc-start aria-pressed="false">Start phone NFC</button>':''}</div><div class="or-divider" aria-hidden="true"><span>OR</span></div><div class="usb-card"><div class="nfc-head nfc-head-small"><span class="nfc-head-icon"><svg class="" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 3h6v5H9zM7 8h10v7a5 5 0 0 1-10 0z"/><path d="M12 13v3"/></svg></span><div><h4>USB NFC reader</h4><p>Use a USB NFC reader to clock pigeons.</p></div></div><label class="usb-input"><svg class="" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 3h6v5H9zM7 8h10v7a5 5 0 0 1-10 0z"/><path d="M12 13v3"/></svg><input data-nfc-input maxlength="40" autocomplete="off" autocapitalize="characters" autocorrect="off" spellcheck="false" placeholder="Click here, then tap the tag on the reader" aria-label="USB NFC reader: click here, then tap the tag on the reader"></label><p class="usb-auto"><svg class="" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="m8 12 3 3 5-6"/></svg> Each tap is sent automatically.</p></div><p class="nfc-status" data-nfc-status aria-live="polite" hidden></p><ol class="nfc-log" data-nfc-log></ol>${nfcSetupGuideHtml()}</section></div></div><dialog class="scanner-dialog scanner-camera-dialog" id="camera-dialog" aria-label="Barcode camera scanner"><div class="scanner-dialog-content"><div class="scanner-preview"><div class="scanner-placeholder" id="camera-placeholder"><span class="scanner-placeholder-mark" aria-hidden="true">⌗</span><span>Camera preview will appear here.</span></div><video id="camera" playsinline autoplay muted hidden aria-label="Live barcode scanner preview"></video><div class="scanner-top-controls"><button class="scanner-close-button" type="button" data-close-camera aria-label="Close scanner">×</button><span class="scanner-live-indicator"><span></span>Scan barcode</span></div><div class="scanner-viewfinder" aria-hidden="true"><span class="scanner-corner top-left"></span><span class="scanner-corner top-right"></span><span class="scanner-corner bottom-left"></span><span class="scanner-corner bottom-right"></span></div><div class="scanner-bottom-controls"><p class="barcode-scan-status" id="camera-status" aria-live="polite" aria-atomic="true" hidden></p><button class="scanner-flash-button" type="button" data-camera-flash aria-label="Flashlight unavailable" title="Flashlight unavailable" aria-pressed="false" disabled><svg viewBox="0 0 24 24" fill="none" aria-hidden="true"><path d="M8 3h8l1 6-3 3v8a2 2 0 0 1-4 0v-8L7 9l1-6Z"/><path d="M9 7h6M12 15v3"/></svg></button></div></div></div></dialog><dialog class="clock-receipt-dialog" data-receipt-dialog aria-labelledby="clock-receipt-title"><div class="clock-receipt"><h3 id="clock-receipt-title" data-receipt-title>Clocked</h3><p class="small" data-receipt-subtitle></p><dl class="clock-receipt-list" data-receipt-list></dl><div class="form-actions"><button class="button primary" type="button" data-receipt-close>OK</button><button class="button secondary" type="button" data-receipt-video hidden>＋ Add a short video</button></div></div></dialog>`;
 // Two tabs: Sticker (first) and Eclock (NFC tag / RFID). Arrow keys move between
 // them and selection follows focus; the last choice is remembered. Tag taps on a
 // reader still clock whichever tab is shown.
 const clockTabs=[...view.querySelectorAll('[data-clock-tab]')];
 const selectClockTab=(name,focus=false)=>{
  clockTabs.forEach(tab=>{const on=tab.dataset.clockTab===name;tab.setAttribute('aria-selected',String(on));tab.tabIndex=on?0:-1;if(on&&focus)tab.focus();});
  view.querySelectorAll('[data-clock-panel]').forEach(panel=>{panel.hidden=panel.dataset.clockPanel!==name;});
  try{localStorage.setItem('avilonx.clockTab',name);}catch{/* storage unavailable */}
 };
 clockTabs.forEach((tab,index)=>{
  tab.addEventListener('click',()=>selectClockTab(tab.dataset.clockTab));
  tab.addEventListener('keydown',event=>{
   const to={ArrowRight:index+1,ArrowLeft:index-1,Home:0,End:clockTabs.length-1}[event.key];
   if(to===undefined)return;event.preventDefault();
   selectClockTab(clockTabs[(to+clockTabs.length)%clockTabs.length].dataset.clockTab,true);
  });
 });
 try{const saved=localStorage.getItem('avilonx.clockTab');if(saved==='eclock')selectClockTab('eclock');}catch{/* storage unavailable */}
 // Pop-up after clocking: release point, release date and time, distance,
 // flying time and speed, as worked out by the server.
 const receiptDialog=view.querySelector('[data-receipt-dialog]');
 const flyingTime=seconds=>{if(seconds==null)return '—';const s=Math.round(Number(seconds)),h=Math.floor(s/3600),m=Math.floor(s%3600/60),sec=s%60;return `${h} h ${String(m).padStart(2,'0')} min ${String(sec).padStart(2,'0')} s`;};
 const showReceipt=data=>{
  if(!data||!receiptDialog)return;
  // Tell the result watcher this receipt was already shown here.
  if(data.receipt_id)window.dispatchEvent(new CustomEvent('avilonx:receipt-shown',{detail:{id:data.receipt_id}}));
  // While scanning, the radar's card shows the result instead.
  if(document.documentElement.classList.contains('radar-is-open'))return;
  const accepted=data.status==='accepted';
  receiptDialog.querySelector('[data-receipt-title]').textContent=accepted?'Pigeon clocked':'Already clocked';
  receiptDialog.querySelector('[data-receipt-subtitle]').textContent=accepted?'Provisional until verified by the club.':'This pigeon already had a receipt; here are its details.';
  const distance=distanceKm(data.distance_m);
  const speed=data.speed_m_per_min==null?'—':`${number(data.speed_m_per_min)} m/min`;
  const rows=[['Race',data.race],...(data.club_name?[['Club',data.club_name]]:[]),['Pigeon ring',data.pigeon_ring],['Release point',data.release_location],['Release date & time',formatDateSeconds(data.release_at_utc)],['Arrival time',formatDateSeconds(data.received_at_utc)],['Flying time',flyingTime(data.flight_seconds)],['Distance',distance],['Speed',speed]];
  receiptDialog.querySelector('[data-receipt-list]').innerHTML=rows.map(([label,value])=>`<dt>${escapeHTML(label)}</dt><dd>${escapeHTML(value??'—')}</dd>`).join('');
  const videoButton=receiptDialog.querySelector('[data-receipt-video]');videoButton.hidden=!data.receipt_id;videoButton.dataset.clockId=data.receipt_id||'';
  if(receiptDialog.open)receiptDialog.close();receiptDialog.showModal();receiptDialog.querySelector('[data-receipt-close]').focus();
 };
 receiptDialog?.querySelector('[data-receipt-close]').addEventListener('click',()=>receiptDialog.close());
 // A short video of the arrival, saved with this clocking (the club sees it on Show up).
 receiptDialog?.querySelector('[data-receipt-video]').addEventListener('click',async event=>{const button=event.currentTarget;if(await addClockVideo(button,async()=>{const clockId=Number(button.dataset.clockId);const {data:clock}=await supabase.from('clock_events').select('race_entry_id').eq('id',clockId).maybeSingle();const entry=entries.find(e=>e.id===clock?.race_entry_id);const race=races.find(r=>r.id===entry?.race_id);return {clockId,clubId:race?.club_id??identity.profile.club_id,memberId:entry?.member_id??identity.profile.member_id};})){button.hidden=true;receiptDialog.close();}});
 receiptDialog?.addEventListener('click',event=>{if(event.target===receiptDialog)receiptDialog.close();});
 view.querySelector('#member-clock-form').onsubmit=async e=>{e.preventDefault();const f=e.currentTarget;const code=f.barcode.value.trim();if(!code){f.barcode.focus();return;}
  // The server finds the race (and club) where this sticker is entered.
  let {data,error}=await supabase.rpc('submit_member_sticker_clock',{p_code:code});
  // Before sticker-auto-race.sql is installed: the one open race of the member, if there is only one.
  if(error&&(error.code==='PGRST202'||/submit_member_sticker_clock/.test(error.message||''))){if(eligible.length===1)({data,error}=await supabase.rpc('submit_member_clock',{p_race_id:eligible[0].id,p_barcode:code}));else{message('Clocking without choosing a race is not set up yet. Ask your club to run avilonx-update.sql.','error');return;}}
  if(error){message(error.message,'error');return;}const ok=data?.status==='accepted'||data?.status==='duplicate';message(data?.message||'Clocking received.',data?.status==='accepted'?'success':ok?'info':'error');if(ok){f.reset();showReceipt(data);}else f.barcode.select();};
 const camera=view.querySelector('#camera'),status=view.querySelector('#camera-status'),cameraButton=view.querySelector('#camera-button'),cameraDialog=view.querySelector('#camera-dialog'),cameraPlaceholder=view.querySelector('#camera-placeholder'),cameraFlash=view.querySelector('[data-camera-flash]'),barcode=view.querySelector('[name="barcode"]');
 let scannerControls=null,scannerActive=false,scannerStarting=false,scannerSession=0,cameraTrack=null,torchActive=false;
 const setStatus=text=>{status.textContent=text;status.hidden=!text;};
 const resetFlash=()=>{cameraTrack=null;torchActive=false;cameraFlash.disabled=true;cameraFlash.classList.remove('is-on');cameraFlash.setAttribute('aria-pressed','false');cameraFlash.setAttribute('aria-label','Flashlight unavailable');cameraFlash.title='Flashlight unavailable on this camera';};
 const stopCamera=(statusText='Camera stopped.')=>{
  scannerSession++;scannerActive=false;scannerStarting=false;scannerControls?.stop();scannerControls=null;
  camera.pause();camera.srcObject?.getTracks().forEach(track=>track.stop());camera.srcObject=null;camera.hidden=true;cameraPlaceholder.hidden=false;cameraButton.disabled=false;cameraButton.removeAttribute('aria-busy');resetFlash();if(cameraDialog.open)cameraDialog.close();setStatus(statusText);
 };
 const acceptBarcode=(value,controls)=>{
  const code=String(value||'').trim();if(!code||!scannerActive)return;
  scannerSession++;scannerActive=false;scannerStarting=false;const activeControls=controls||scannerControls;scannerControls=null;activeControls?.stop();
  camera.pause();camera.srcObject?.getTracks().forEach(track=>track.stop());camera.srcObject=null;camera.hidden=true;cameraPlaceholder.hidden=false;cameraButton.disabled=false;cameraButton.removeAttribute('aria-busy');resetFlash();if(cameraDialog.open)cameraDialog.close();
  barcode.value=code;barcode.focus();message('Code captured. Confirm the race and submit the clocking.','info');
 };
 const cameraError=(error)=>{
  if(!window.isSecureContext)return 'Camera access needs a secure HTTPS page. Open this site using its HTTPS address.';
  if(!navigator.mediaDevices?.getUserMedia)return 'This browser does not provide camera access. Update the browser or type the barcode manually.';
  if(error?.name==='NotAllowedError'||error?.name==='PermissionDeniedError')return 'Camera permission was blocked. Allow camera access in your browser settings, then try again.';
  if(error?.name==='NotFoundError'||error?.name==='DevicesNotFoundError')return 'No camera was found on this device.';
  if(error?.name==='NotReadableError'||error?.name==='TrackStartError')return 'The camera is busy in another app. Close it and try again.';
  if(error instanceof TypeError)return 'The barcode scanner could not load. Check your internet connection or type the barcode manually.';
  return 'Could not start the camera. Check permission and try again, or type the barcode manually.';
 };
 cameraButton.onclick=async()=>{
  if(scannerActive||scannerStarting)return;
  cameraDialog.showModal();cameraPlaceholder.querySelector('span:last-child').textContent='Waiting for camera access…';setStatus('Starting camera…');
  if(!window.isSecureContext||!navigator.mediaDevices?.getUserMedia){cameraPlaceholder.querySelector('span:last-child').textContent='Camera access requires a secure HTTPS page.';setStatus(cameraError());return;}
  const session=++scannerSession;scannerStarting=true;cameraButton.setAttribute('aria-busy','true');setStatus('Allow camera access to scan the barcode.');
  let cameraStream=null;
  try{
   cameraStream=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'},width:{ideal:1280},height:{ideal:720}},audio:false});
   if(session!==scannerSession){cameraStream.getTracks().forEach(track=>track.stop());return;}
   cameraTrack=cameraStream.getVideoTracks()[0]||null;let torchAvailable=false;try{torchAvailable=Boolean(cameraTrack?.getCapabilities?.().torch);}catch{}
   cameraFlash.disabled=!torchAvailable;cameraFlash.setAttribute('aria-label',torchAvailable?'Turn flashlight on':'Flashlight unavailable');cameraFlash.title=torchAvailable?'Turn flashlight on':'Flashlight unavailable on this camera';
   camera.srcObject=cameraStream;camera.hidden=false;cameraPlaceholder.hidden=true;camera.play().catch(()=>{});
   setStatus('Loading scanner…');
   const {BrowserMultiFormatReader}=await import('https://cdn.jsdelivr.net/npm/@zxing/browser@0.1.5/+esm');
   if(session!==scannerSession){cameraStream.getTracks().forEach(track=>track.stop());return;}
   const reader=new BrowserMultiFormatReader();
   scannerActive=true;setStatus('Camera on. Hold the barcode steady in the frame.');
   const controls=await reader.decodeFromStream(cameraStream,camera,(result,_error,scanControls)=>{
    if(result)acceptBarcode(result.getText(),scanControls);
   });
   if(session!==scannerSession||!scannerActive){controls?.stop();return;}
   scannerControls=controls;
   scannerStarting=false;cameraButton.disabled=false;cameraButton.removeAttribute('aria-busy');setStatus('Camera on. Hold the barcode steady in the frame.');
  }catch(error){
   if(session!==scannerSession)return;
   scannerActive=false;scannerStarting=false;scannerControls?.stop();scannerControls=null;camera.pause();cameraStream?.getTracks().forEach(track=>track.stop());camera.srcObject?.getTracks().forEach(track=>track.stop());camera.srcObject=null;camera.hidden=true;cameraPlaceholder.hidden=false;cameraPlaceholder.querySelector('span:last-child').textContent='Camera preview is unavailable.';cameraButton.disabled=false;cameraButton.removeAttribute('aria-busy');resetFlash();setStatus(cameraError(error));console.error('Camera scanner could not start:',error);
  }
 };
 cameraFlash.onclick=async()=>{
  if(!cameraTrack||cameraFlash.disabled)return;
  const nextState=!torchActive;
  try{await cameraTrack.applyConstraints({advanced:[{torch:nextState}]});torchActive=nextState;cameraFlash.classList.toggle('is-on',torchActive);cameraFlash.setAttribute('aria-pressed',String(torchActive));cameraFlash.setAttribute('aria-label',torchActive?'Turn flashlight off':'Turn flashlight on');cameraFlash.title=torchActive?'Turn flashlight off':'Turn flashlight on';setStatus(torchActive?'Flashlight on.':'Flashlight off.');}
  catch(error){setStatus('The flashlight is unavailable on this camera.');console.warn('Could not toggle camera flashlight:',error);}
 };
 view.querySelectorAll('[data-close-camera],[data-cancel-camera]').forEach(button=>button.addEventListener('click',()=>stopCamera()));
 cameraDialog.addEventListener('cancel',event=>{event.preventDefault();stopCamera();});
 cameraDialog.addEventListener('click',event=>{if(event.target===cameraDialog)stopCamera();});
 const releaseCameraOnPageHide=()=>stopCamera('Camera stopped.');
 const onVisibilityChange=()=>{if(document.hidden&&(scannerActive||scannerStarting))releaseCameraOnPageHide();};
 document.addEventListener('visibilitychange',onVisibilityChange);
 window.addEventListener('pagehide',releaseCameraOnPageHide);
 // NFC clocking: phone (Web NFC) or USB reader in keyboard mode.
 const nfcRace=view.querySelector('[data-nfc-race]'),nfcStart=view.querySelector('[data-nfc-start]'),nfcInput=view.querySelector('[data-nfc-input]'),nfcStatus=view.querySelector('[data-nfc-status]'),nfcLog=view.querySelector('[data-nfc-log]');
 let stopNfc=null;const pending=new Set();
 const nfcSay=(text,kind='info')=>{nfcStatus.textContent=text;nfcStatus.className=`nfc-status notice ${kind}`;nfcStatus.hidden=!text;};
 const logNfc=(text,kind)=>{const item=document.createElement('li');item.className=`nfc-log-item ${kind}`;item.textContent=text;nfcLog.prepend(item);while(nfcLog.children.length>20)nfcLog.lastElementChild.remove();};
 // Start scanning: the full-screen radar shows each tag as it is clocked.
 const radar=createRadarScan({title:'Scanning',raceLabel:()=>nfcRace.selectedOptions[0]?.textContent||'',phoneButton:nfcStart});
 view.querySelector('[data-radar-open]').onclick=()=>radar.open();
 // Phone NFC: a bottom sheet, "Ready to Scan" while waiting, "Scan Complete" after a tag.
 const PHONE_ART=`<svg class="nfc-sheet-art" viewBox="0 0 160 140" aria-hidden="true"><g transform="rotate(-12 122 36)"><rect x="96" y="14" width="54" height="42" rx="9" fill="#fff" stroke="#1d4ed8" stroke-width="2.5"/><path d="M114 30a7 7 0 0 1 0 10M119 25a14 14 0 0 1 0 20M124 20a21 21 0 0 1 0 30" stroke="#ff7a00" stroke-width="4" fill="none" stroke-linecap="round"/></g><rect x="56" y="28" width="52" height="94" rx="10" fill="#2563eb" stroke="#0f2a5c" stroke-width="3"/><path d="M78 62a8 8 0 0 1 0 12M84 56a16 16 0 0 1 0 24M90 50a24 24 0 0 1 0 36" stroke="#fff" stroke-width="3.5" fill="none" stroke-linecap="round"/><path d="M30 136c2-18 8-30 20-40l8-6v30c0 8-6 14-14 16z" fill="#fff" stroke="#0f2a5c" stroke-width="2.5" stroke-linejoin="round"/><path d="M58 98c8-6 18-6 22 0 3 5-2 10-10 12l-12 4" fill="#fff" stroke="#0f2a5c" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round"/></svg>`;
 const DONE_ART=`<svg class="nfc-sheet-art" viewBox="0 0 160 140" aria-hidden="true"><rect x="56" y="28" width="52" height="94" rx="10" fill="#2563eb" stroke="#0f2a5c" stroke-width="3"/><path d="M78 62a8 8 0 0 1 0 12M84 56a16 16 0 0 1 0 24M90 50a24 24 0 0 1 0 36" stroke="#fff" stroke-width="3.5" fill="none" stroke-linecap="round"/><path d="M30 136c2-18 8-30 20-40l8-6v30c0 8-6 14-14 16z" fill="#fff" stroke="#0f2a5c" stroke-width="2.5" stroke-linejoin="round"/><path d="M58 98c8-6 18-6 22 0 3 5-2 10-10 12l-12 4" fill="#fff" stroke="#0f2a5c" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round"/><rect x="96" y="12" width="40" height="40" rx="9" fill="#22a447"/><path d="m105 32 7 7 15-15" stroke="#fff" stroke-width="5" fill="none" stroke-linecap="round" stroke-linejoin="round"/></svg>`;
 const ERROR_ART=`<svg class="nfc-sheet-art" viewBox="0 0 160 140" aria-hidden="true"><rect x="56" y="28" width="52" height="94" rx="10" fill="#2563eb" stroke="#0f2a5c" stroke-width="3"/><path d="M78 62a8 8 0 0 1 0 12M84 56a16 16 0 0 1 0 24M90 50a24 24 0 0 1 0 36" stroke="#fff" stroke-width="3.5" fill="none" stroke-linecap="round"/><path d="M30 136c2-18 8-30 20-40l8-6v30c0 8-6 14-14 16z" fill="#fff" stroke="#0f2a5c" stroke-width="2.5" stroke-linejoin="round"/><path d="M58 98c8-6 18-6 22 0 3 5-2 10-10 12l-12 4" fill="#fff" stroke="#0f2a5c" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round"/><rect x="96" y="12" width="40" height="40" rx="9" fill="#dc2626"/><path d="m108 24 16 16M124 24l-16 16" stroke="#fff" stroke-width="5" stroke-linecap="round"/></svg>`;
 const sheet=document.createElement('dialog');sheet.className='nfc-sheet';sheet.setAttribute('aria-labelledby','nfc-sheet-title');view.append(sheet);
 const sheetShow=(state,{title,text,detail=''}={})=>{
  sheet.dataset.state=state;
  sheet.innerHTML=`<div class="nfc-sheet-grip" aria-hidden="true"></div><h2 id="nfc-sheet-title">${escapeHTML(title)}</h2>${state==='ready'?PHONE_ART:state==='done'?DONE_ART:ERROR_ART}<p class="nfc-sheet-text">${escapeHTML(text)}</p>${detail?`<p class="nfc-sheet-detail">${escapeHTML(detail)}</p>`:''}
   <div class="nfc-sheet-actions">${state==='ready'?'<button class="button primary" type="button" data-sheet-cancel>Cancel</button>':'<button class="button primary" type="button" data-sheet-next>Scan next</button><button class="button secondary" type="button" data-sheet-done>Done</button>'}</div>`;
  sheet.querySelector('[data-sheet-cancel]')?.addEventListener('click',()=>{sheet.close();endNfc();});
  sheet.querySelector('[data-sheet-done]')?.addEventListener('click',()=>{sheet.close();endNfc();});
  sheet.querySelector('[data-sheet-next]')?.addEventListener('click',()=>sheetShow('ready',READY));
  if(!sheet.open)sheet.showModal();
 };
 const READY={title:'Ready to Scan',text:'Hold the pigeon\'s tag near the back of your phone.'};
 sheet.addEventListener('cancel',event=>{event.preventDefault();sheet.close();endNfc();});
 const clockTag=async uid=>{
  if(pending.has(uid))return;pending.add(uid);nfcSay(`Sending tag ${formatNfcUid(uid)}…`);
  try{
   const {data,error}=await supabase.rpc('submit_member_nfc_clock',{p_tag:uid,p_race_id:nfcRace.value?Number(nfcRace.value):null});
   if(error){const text=error.code==='PGRST202'?'NFC clocking is not set up yet. Ask your club to run nfc-tags.sql.':error.message;nfcSay(text,'error');if(sheet.open)sheetShow('error',{title:'Not clocked',text,detail:`Tag ${formatNfcUid(uid)}`});logNfc(`${formatNfcUid(uid)} · ${text}`,'error');if(radar.isOpen())radar.report({kind:'error',ring:formatNfcUid(uid),detail:text});else navigator.vibrate?.([80,60,80]);return;}
   radar.report({kind:data.status==='accepted'?'success':'info',ring:data.pigeon_ring||formatNfcUid(uid),detail:data.message||'',time:data.received_at_utc||null});
   const time=data.received_at_utc?` Received ${formatDateSeconds(data.received_at_utc)}.`:'';
   nfcSay(`${data.message}${time}`,data.status==='accepted'?'success':'info');
   if(sheet.open)sheetShow('done',{title:data.status==='accepted'?'Scan Complete':'Already clocked',text:`${data.pigeon_ring||formatNfcUid(uid)} ${data.status==='accepted'?'clocked':'already has a receipt'}`,detail:data.received_at_utc?`${formatDateSeconds(data.received_at_utc)} · ${data.race||''}`:(data.message||'')});else showReceipt(data);logNfc(`${data.pigeon_ring} · ${data.status==='accepted'?'Clocked':'Already clocked'}${data.received_at_utc?` at ${formatDateSeconds(data.received_at_utc)}`:''}`,data.status==='accepted'?'success':'info');navigator.vibrate?.(120);
  }catch(error){const text=error.message||'Could not send the clocking. Check your internet connection and tap again.';nfcSay(text,'error');if(sheet.open)sheetShow('error',{title:'Not clocked',text});radar.report({kind:'error',ring:formatNfcUid(uid),detail:text});}
  finally{pending.delete(uid);}
 };
 nfcInput.addEventListener('keydown',event=>{if(event.key!=='Enter')return;event.preventDefault();const uid=normalizeNfcUid(nfcInput.value);nfcInput.value='';if(uid)clockTag(uid);else if(uid===null)nfcSay(NFC_HELP,'error');});
 const endNfc=(text='Phone NFC stopped.')=>{if(sheet.open)sheet.close();stopNfc?.();stopNfc=null;if(nfcStart){nfcStart.textContent='Start phone NFC';nfcStart.setAttribute('aria-pressed','false');}if(text)nfcSay(text);};
 if(nfcStart)nfcStart.onclick=async()=>{
  if(stopNfc){endNfc();return;}
  nfcStart.disabled=true;
  try{stopNfc=await startPhoneNfc(clockTag,error=>{nfcSay(error.message,'error');if(sheet.open)sheetShow('error',{title:'Could not read the tag',text:error.message});});nfcStart.textContent='Stop phone NFC';nfcStart.setAttribute('aria-pressed','true');nfcSay('Ready. Hold a tag against the back of the phone.');sheetShow('ready',READY);}
  catch(error){nfcSay(error.message,'error');}
  finally{nfcStart.disabled=false;}
 };
 const onNfcHidden=()=>{if(document.hidden&&stopNfc)endNfc('Phone NFC paused while the app was in the background. Press Start again.');};
 document.addEventListener('visibilitychange',onNfcHidden);
 // On a laptop or desktop, also take taps from the AvilonX ACR122U helper
 // (it sends tags to the page instead of typing them). Phones and Macs skip it.
 const desktopHelper=()=>!/Android|iPhone|iPad|iPod|Macintosh/i.test(navigator.userAgent);
 const stopReaderKeys=listenForReaderKeys(uid=>clockTag(uid),{helper:desktopHelper,onBurst:state=>radar.readerState(state)});
 // Opened from the link written on a tag (iPhone): clock that tag straight away,
 // then drop the tag from the address so a refresh does not send it again.
 const linkParams=new URLSearchParams(location.search);
 if(linkParams.has('nfc')){
  const linkUid=normalizeNfcUid(linkParams.get('nfc'));
  linkParams.delete('nfc');history.replaceState(history.state,'',location.pathname+(linkParams.toString()?`?${linkParams}`:'')+location.hash);
  view.querySelector('.nfc-clock-panel')?.scrollIntoView({block:'start'});
  if(linkUid)clockTag(linkUid);else nfcSay('This tag link is not valid. Ask your club to rewrite the tag.','error');
 }
 setPageCleanup(()=>{radar.destroy();document.removeEventListener('visibilitychange',onVisibilityChange);document.removeEventListener('visibilitychange',onNfcHidden);stopReaderKeys();window.removeEventListener('pagehide',releaseCameraOnPageHide);stopCamera('');endNfc('');setPageCleanup(()=>{});});
}
