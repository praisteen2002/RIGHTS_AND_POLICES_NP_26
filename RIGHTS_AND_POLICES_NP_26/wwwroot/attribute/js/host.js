// Entry of the screens of this mini-app for their host. The console (Scripts/rp-attribute.js, Scripts/rp-grouping.js) and the test harness load this module:
//   const h = mount(root, layer, shell, page)   root  = the page container (<div class="attr-app">)
//                                               layer = the overlay root (<div class="attr-app attr-layer">) for modals, toasts, select panels, menus
//                                               page  = 'attribute' (default, Dynamic Attribute Management) | 'grouping' (Hierarchy and Attribute Grouping)
//   h.pending()  → text of the changes that are not saved yet ('' when none)
//   h.dispose()  → closes the overlays, stops the page's listeners and removes the overlay root
import { setOverlayRoot, releaseOverlayRoot } from './core/dom.js?v=1';
import { closeAllModals } from './core/ui.js?v=1';
import mountAttribute from './pages/attributeCreation.js?v=34';
import mountGrouping from './pages/grouping.js?v=8';

const PAGES = { attribute: mountAttribute, grouping: mountGrouping };

export function mount(root, layer, shell = {}, page = 'attribute') {
  const mountPage = PAGES[page];
  if (!mountPage) throw new Error('Unknown page: ' + page);
  setOverlayRoot(layer);
  const dispose = mountPage(root, shell);
  let done = false;
  return {
    pending: () => (dispose.pending ? dispose.pending() : ''),
    dispose() {
      if (done) return;
      done = true;
      // open dropdown panels and menus close on an outside mousedown
      document.body.dispatchEvent(new MouseEvent('mousedown', { bubbles: true }));
      closeAllModals();
      try { dispose(); } catch (e) { console.error(e); }
      releaseOverlayRoot();
    },
  };
}
