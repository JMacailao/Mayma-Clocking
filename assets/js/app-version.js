// Android app versions, kept apart from android-app.js so they can be tested.
// Releases are tagged android-<versionName> (android-1.0.8, android-1.1.0, …).
// The website's update banner is only for the first app (android/, versionCode
// 3–8 = 1.0.3–1.0.8), which opens the site with ?appVersion=<versionCode>. The
// Flutter app (1.1.0 and later) checks for updates itself.

// 1.1.0 → 10100 (null when it is not a version like 1.2.3).
export function versionNumber(name){
  const m=/^(\d+)\.(\d+)\.(\d+)$/.exec(String(name??'').trim());
  return m?Number(m[1])*10000+Number(m[2])*100+Number(m[3]):null;
}

// The version name of the first app's versionCode, or null for any other code.
export const versionName=code=>Number.isInteger(Number(code))&&Number(code)>0&&Number(code)<=8?`1.0.${Number(code)}`:null;

// The newest published APK on GitHub: { versionName, apk } or null.
export function parseRelease(release){
  const match=/^android-(\d+\.\d+\.\d+)$/.exec(String(release?.tag_name||''));
  const asset=(release?.assets||[]).find(item=>item.name==='AvilonX.apk');
  if(!match||!asset||!/^https:\/\//.test(String(asset.browser_download_url)))return null;
  return {versionName:match[1],apk:asset.browser_download_url};
}

// The release is newer than the installed first app (versionCode).
export function isNewer(installed,latest){
  const have=versionNumber(versionName(installed)),next=versionNumber(latest?.versionName);
  return have!=null&&next!=null&&next>have;
}
