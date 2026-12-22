// Get and Clear, the same on every screen (styles: wwwroot/css/rp-get-clear.css): Get first, then Clear.
// The console screens write the same buttons with RP.getButton / RP.clearButton (Scripts/rp-app.js); keep the icon paths in step.
// Built on ui.js's button(), so setLoading / withLoading keep working.
import { button } from './ui.js?v=1';

const SVG_NS = 'http://www.w3.org/2000/svg';
export const GET_CLEAR_ICONS = {
  get: '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
  clear: '<path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/>',
};

function svg(kind) {
  const s = document.createElementNS(SVG_NS, 'svg');
  s.setAttribute('viewBox', '0 0 24 24');
  s.setAttribute('aria-hidden', 'true');
  s.innerHTML = GET_CLEAR_ICONS[kind];
  return s;
}

/** The Get button. o: the options of button() (onClick, title, disabled, perm); o.label to name it otherwise. */
export function getButton(o = {}) {
  const b = button(o.label || 'Get', { ...o, variant: 'navy', size: '', iconName: null, className: 'rp-get' });
  b.prepend(svg('get'));
  return b;
}

/** The Clear button. o: as getButton. */
export function clearButton(o = {}) {
  const b = button(o.label || 'Clear', { ...o, variant: 'secondary', size: '', iconName: null, className: 'rp-clear' });
  b.prepend(svg('clear'));
  return b;
}
