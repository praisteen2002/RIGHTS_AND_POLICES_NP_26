// Row actions, the same on every screen (styles: wwwroot/css/rp-row-actions.css): the Edit icon, then the Delete icon, on the right.
// The console screens write the same markup with RP.rowActions (Scripts/rp-app.js); keep the two icon paths in step.
import { h } from './dom.js?v=1';

const SVG_NS = 'http://www.w3.org/2000/svg';
export const ROW_ICONS = {
  edit: '<path d="M4 20h4L19 9a2.8 2.8 0 0 0-4-4L4 16v4Z"/><path d="m13.5 6.5 4 4"/>',
  del: '<path d="M4 7h16M10 11v6M14 11v6"/><path d="M6 7l1 12a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-12M9 7V4h6v3"/>',
};

function svg(kind) {
  const s = document.createElementNS(SVG_NS, 'svg');
  s.setAttribute('viewBox', '0 0 24 24');
  s.setAttribute('aria-hidden', 'true');
  s.innerHTML = ROW_ICONS[kind];
  return s;
}

/** One action button. o: { title, onClick, disabled, perm } (perm: the data-perm the screen's rights check reads). */
export function rowAction(kind, o = {}) {
  return h('button', {
    type: 'button', class: 'rp-act ' + (kind === 'edit' ? 'rp-act-edit' : 'rp-act-del'),
    title: o.title, 'aria-label': o.title, 'data-tip': o.title, 'data-perm': o.perm, disabled: o.disabled, onClick: o.onClick,
  }, svg(kind));
}

/** Edit then Delete, right-aligned; either may be left out (null). edit / del: the options of rowAction, or a ready button. */
export function rowActions(edit, del) {
  const b = (kind, o) => (!o ? null : o instanceof Node ? o : rowAction(kind, o));
  return h('div', { class: 'rp-row-actions' }, b('edit', edit), b('del', del));
}
