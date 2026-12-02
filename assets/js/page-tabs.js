// Tabs across the top of a page (the blue pill tabs of Billing). Each tab shows
// one [data-tab-pane]; the chosen tab is remembered while the page is open.
import { escapeHTML } from './shared.js';

// tabs: [[key, label, badgeAttr?]]
export const pageTabsHtml = (label, tabs) => `<div class="billing-tabs page-tabs" role="tablist" aria-label="${escapeHTML(label)}" style="grid-template-columns:repeat(${tabs.length},minmax(0,1fr))">${tabs.map(([key, text, badge], i) =>
  `<button type="button" role="tab" data-page-tab="${key}" aria-selected="${i === 0}">${escapeHTML(text)}${badge ? ` <span class="tab-badge" ${badge} hidden></span>` : ''}</button>`).join('')}</div>`;

export function bindPageTabs(root, storageKey) {
  const tabs = [...root.querySelectorAll('[data-page-tab]')];
  const show = name => {
    tabs.forEach(tab => tab.setAttribute('aria-selected', String(tab.dataset.pageTab === name)));
    root.querySelectorAll('[data-tab-pane]').forEach(pane => { pane.hidden = pane.dataset.tabPane !== name; });
    try { sessionStorage.setItem(storageKey, name); } catch { /* storage unavailable */ }
  };
  tabs.forEach(tab => tab.onclick = () => show(tab.dataset.pageTab));
  let first = tabs[0]?.dataset.pageTab;
  try { const saved = sessionStorage.getItem(storageKey); if (tabs.some(tab => tab.dataset.pageTab === saved)) first = saved; } catch { /* storage unavailable */ }
  if (first) show(first);
  return show;
}
