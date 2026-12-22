// Reusable UI primitives: toasts, modals, confirm dialog, menus, buttons, fields, states.
import { h, icon, append, clear, placeFloating, overlayRoot, toastRoot } from './dom.js?v=1';

// ------------------------------------------------------------------- toasts
const TOAST_ICON = { success: 'check-circle', error: 'alert-circle', warning: 'alert', info: 'info' };
const TOAST_TITLE = { success: 'Success', error: 'Error', warning: 'Warning', info: 'Info' };

function showToast(type, message, { title, duration } = {}) {
  const root = toastRoot();
  const ms = duration || (type === 'error' ? 6000 : 3800);
  const close = () => { el.classList.add('out'); setTimeout(() => el.remove(), 250); };
  const el = h('div', { class: 'toast ' + type, role: type === 'error' ? 'alert' : 'status' },
    h('div', { class: 't-ic' }, icon(TOAST_ICON[type], 17)),
    h('div', { class: 't-body' }, h('div', { class: 't-title' }, title || TOAST_TITLE[type]), h('div', { class: 't-msg' }, message)),
    h('button', { class: 't-x', 'aria-label': 'Dismiss', onClick: close }, icon('x', 15)),
    h('div', { class: 't-bar', style: { animationDuration: ms + 'ms' } }));
  let timer = setTimeout(close, ms);
  el.addEventListener('mouseenter', () => { clearTimeout(timer); el.querySelector('.t-bar').style.animationPlayState = 'paused'; });
  el.addEventListener('mouseleave', () => { timer = setTimeout(close, 1800); el.querySelector('.t-bar').style.animationPlayState = 'running'; });
  root.appendChild(el);
  while (root.children.length > 5) root.firstChild.remove();
}

export const toast = {
  success: (m, o) => showToast('success', m, o),
  error: (m, o) => showToast('error', m, o),
  warning: (m, o) => showToast('warning', m, o),
  info: (m, o) => showToast('info', m, o),
  /** maps an ApiError to the right toast */
  fromError(e, fallback = 'Something went wrong.') {
    if (!e) return;
    if (e.name === 'AbortError') return;
    if (e.status === 422 || (e.status === 400 && e.errors)) showToast('error', e.message === 'Validation failed.' ? 'Validation failed. Please correct the highlighted fields.' : e.message, { title: 'Validation failed' });
    else if (e.status === 409) showToast('warning', e.message, { title: e.message.startsWith('Duplicate') ? 'Duplicate record found' : 'Action blocked' });
    else showToast('error', e.message || fallback);
  },
};

// ------------------------------------------------------------------- modal
let modalDepth = 0;
const openModals = new Set();   // so the host can close them when the screen is left
export function closeAllModals() { [...openModals].forEach((m) => m.close()); }
export function modal({ title, subtitle, body, footer, size = '', iconName, iconClass = '', onClose, dismissible = true }) {
  const backdrop = h('div', { class: 'modal-backdrop' });
  const closeBtn = h('button', { class: 'icon-btn', 'aria-label': 'Close', onClick: () => api.close() }, icon('x', 18));
  const head = h('div', { class: 'modal-head' },
    iconName ? h('div', { class: 'confirm-ic ' + iconClass }, icon(iconName, 22)) : null,
    h('div', null, h('h3', null, title), subtitle ? h('p', null, subtitle) : null),
    dismissible ? closeBtn : null);
  const bodyEl = h('div', { class: 'modal-body' });
  const footEl = h('div', { class: 'modal-foot' });
  if (body) append(bodyEl, [body]);
  if (footer) append(footEl, [footer]);
  const dlg = h('div', { class: 'modal ' + size, role: 'dialog', 'aria-modal': 'true' }, head, bodyEl, footer ? footEl : null);
  backdrop.appendChild(dlg);
  let closed = false;
  const onKey = (e) => { if (e.key === 'Escape' && dismissible && modalDepth === myDepth) api.close(); };
  const api = {
    el: dlg, body: bodyEl, foot: footEl,
    setFooter(...nodes) { clear(footEl); append(footEl, nodes); if (!footEl.parentNode) dlg.appendChild(footEl); },
    setBody(...nodes) { clear(bodyEl); append(bodyEl, nodes); },
    close(result) {
      if (closed) return; closed = true; modalDepth--; openModals.delete(api);
      document.removeEventListener('keydown', onKey);
      backdrop.classList.add('out');
      setTimeout(() => backdrop.remove(), 200);
      if (onClose) onClose(result);
    },
  };
  backdrop.addEventListener('mousedown', (e) => { if (e.target === backdrop && dismissible) api.close(); });
  document.addEventListener('keydown', onKey);
  const myDepth = ++modalDepth;
  overlayRoot().appendChild(backdrop);
  openModals.add(api);
  setTimeout(() => { const f = dlg.querySelector('input:not([type=hidden]):not([disabled]), .select-control, textarea'); if (f) f.focus(); }, 60);
  return api;
}

/** Promise-based confirmation dialog. */
export function confirmDialog({ title = 'Are you sure?', message, confirmText = 'Confirm', cancelText = 'Cancel', tone = 'danger', details } = {}) {
  return new Promise((resolve) => {
    let result = false;
    const ok = button(confirmText, { variant: tone === 'danger' ? 'danger' : 'primary', onClick: () => { result = true; m.close(); } });
    const m = modal({
      title, iconName: tone === 'danger' ? 'trash' : tone === 'warning' ? 'alert' : 'info', iconClass: tone,
      body: h('div', null, h('p', { style: { margin: '0', color: 'var(--text-2)' } }, message), details || null),
      footer: [button(cancelText, { variant: 'secondary', onClick: () => m.close() }), ok],
      onClose: () => resolve(result),
    });
    setTimeout(() => ok.focus(), 80);
  });
}

// ------------------------------------------------------------------- menu
export function openMenu(anchor, items, { align = 'right', width = 230 } = {}) {
  const menu = h('div', { class: 'menu', role: 'menu' });
  for (const it of items) {
    if (it === '-') { menu.appendChild(h('div', { class: 'menu-sep' })); continue; }
    if (it.label && !it.onClick) { menu.appendChild(h('div', { class: 'menu-label' }, it.label)); continue; }
    menu.appendChild(h('button', { class: 'menu-item', role: 'menuitem', onClick: () => { close(); it.onClick(); } },
      it.icon ? icon(it.icon, 17) : null, h('div', null, it.text, it.hint ? h('small', null, it.hint) : null)));
  }
  overlayRoot().appendChild(menu);
  placeFloating(menu, anchor, { width, align });
  const onDoc = (e) => { if (!menu.contains(e.target) && !anchor.contains(e.target)) close(); };
  const onKey = (e) => { if (e.key === 'Escape') close(); };
  function close() { menu.remove(); document.removeEventListener('mousedown', onDoc, true); document.removeEventListener('keydown', onKey); window.removeEventListener('scroll', close, true); }
  setTimeout(() => { document.addEventListener('mousedown', onDoc, true); document.addEventListener('keydown', onKey); window.addEventListener('scroll', close, true); });
  return close;
}

// ------------------------------------------------------------------- buttons
// `perm` ('create' | 'edit' | 'delete' | 'upload' | 'download') marks a control that needs that module right;
// the shell hides it when the open module's permissions deny the action (see core/permissions.js).
export function button(label, { variant = 'secondary', size = '', iconName, onClick, type = 'button', title, disabled, className = '', perm } = {}) {
  const b = h('button', { type, class: `btn btn-${variant} ${size} ${className}`.trim(), title, disabled, onClick, 'data-perm': perm },
    iconName ? icon(iconName, size === 'xs' ? 14 : size === 'sm' ? 15 : 17) : null, label ? h('span', null, label) : null);
  b.setLoading = (on) => { b.classList.toggle('loading', !!on); b.disabled = !!on; };
  b.setLabel = (text, ic) => { clear(b); if (ic) b.appendChild(icon(ic, size === 'sm' ? 15 : 17)); b.appendChild(h('span', null, text)); };
  return b;
}

/** Runs an async action while showing the button's loading state. */
export async function withLoading(btn, fn) {
  btn.setLoading(true);
  try { return await fn(); } finally { btn.setLoading(false); }
}

export function iconButton(name, { title, onClick, tone = '', size = '', disabled, perm } = {}) {
  return h('button', { type: 'button', class: `icon-btn ${tone} ${size}`.trim(), 'aria-label': title, 'data-tip': title, onClick, disabled, 'data-perm': perm }, icon(name, size === 'sm' ? 15 : 17));
}

// ------------------------------------------------------------------- fields
/** Wraps a control with label + error slot. Returns {el, setError, clearError}. */
export function field(label, control, { required, hint, className = '' } = {}) {
  const err = h('div', { class: 'err' }, icon('alert-circle', 13), h('span'));
  const el = h('div', { class: 'field ' + className },
    label ? h('label', null, label, required ? h('span', { class: 'req' }, '*') : null) : null,
    control.el || control, hint ? h('div', { class: 'hint' }, hint) : null, err);
  return {
    el, control,
    setError(msg) { el.classList.toggle('invalid', !!msg); err.lastChild.textContent = msg || ''; },
    clearError() { el.classList.remove('invalid'); },
  };
}

export function input({ placeholder, value = '', type = 'text', maxLength, onInput, onEnter, className = '', min, max, step } = {}) {
  const el = h('input', { class: 'input ' + className, type, placeholder, value, maxlength: maxLength, min, max, step, autocomplete: 'off', spellcheck: 'false' });
  if (onInput) el.addEventListener('input', () => onInput(el.value));
  if (onEnter) el.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); onEnter(); } });
  return el;
}

export function searchInput({ placeholder = 'Search…', onSearch, size = '' } = {}) {
  const inp = h('input', { class: 'input', type: 'search', placeholder, autocomplete: 'off' });
  const wrap = h('div', { class: 'input-icon ' + size }, icon('search', 16), inp);
  if (onSearch) inp.addEventListener('input', () => onSearch(inp.value));
  wrap.input = inp;
  return wrap;
}

export function checkbox(label, { checked = false, onChange, disabled } = {}) {
  const inp = h('input', { type: 'checkbox', checked, disabled });
  if (onChange) inp.addEventListener('change', () => onChange(inp.checked));
  const el = h('label', { class: 'check' }, inp, label ? h('span', null, label) : null);
  el.input = inp;
  return el;
}

export function switchToggle(label, { checked = false, onChange, disabled, tone = '', title } = {}) {
  const inp = h('input', { type: 'checkbox', checked, disabled, role: 'switch', 'aria-label': label || title });
  const el = h('label', { class: `switch ${tone} ${disabled ? 'disabled' : ''}`.trim(), title }, inp, h('span', { class: 'track' }), label ? h('span', null, label) : null);
  if (onChange) {
    inp.addEventListener('change', async () => {
      const want = inp.checked;
      el.classList.add('busy'); inp.disabled = true;
      try { const ok = await onChange(want); if (ok === false) inp.checked = !want; }
      catch { inp.checked = !want; }
      finally { el.classList.remove('busy'); inp.disabled = !!disabled; }
    });
  }
  el.input = inp;
  return el;
}

export function badge(text, tone = '', withDot = false) {
  return h('span', { class: 'badge ' + tone }, withDot ? h('span', { class: 'dot' }) : null, text);
}

export function statusBadge(active) { return badge(active ? 'Active' : 'Inactive', active ? 'green' : 'red', true); }

export function tabs(items, { active, onChange, variant = '' } = {}) {
  const el = h('div', { class: 'tabs ' + variant, role: 'tablist' });
  const btns = new Map();
  for (const it of items) {
    const b = h('button', { class: 'tab', role: 'tab', type: 'button', onClick: () => set(it.key, true) },
      it.icon ? icon(it.icon, 16) : null, it.label, it.count != null ? h('span', { class: 'count' }, it.count) : null);
    btns.set(it.key, b); el.appendChild(b);
  }
  function set(key, fire) {
    for (const [k, b] of btns) { b.classList.toggle('on', k === key); b.setAttribute('aria-selected', k === key); }
    if (fire && onChange) onChange(key);
  }
  set(active ?? items[0].key, false);
  el.set = set;
  el.setCount = (key, n) => { const c = btns.get(key)?.querySelector('.count'); if (c) c.textContent = n; };
  return el;
}

export function emptyState({ iconName = 'inbox', title = 'No records found', text, action } = {}) {
  return h('div', { class: 'state' }, h('div', { class: 'state-ic' }, icon(iconName, 26)), h('h4', null, title), text ? h('p', null, text) : null, action || null);
}

export function errorState({ title = 'Could not load data', text, onRetry } = {}) {
  return h('div', { class: 'state error' }, h('div', { class: 'state-ic' }, icon('alert-circle', 26)), h('h4', null, title), text ? h('p', null, text) : null,
    onRetry ? button('Try again', { variant: 'secondary', size: 'sm', iconName: 'refresh', onClick: onRetry }) : null);
}

export function banner({ tone = 'blue', iconName = 'info', title, text, actions }) {
  return h('div', { class: 'banner ' + tone }, h('div', { class: 'b-ic' }, icon(iconName, 18)),
    h('div', null, title ? h('h4', null, title) : null, text ? h('p', null, text) : null),
    actions ? h('div', { class: 'b-actions' }, actions) : null);
}

export function stat({ label, value, iconName, tone = 'blue', compact }) {
  const colors = { blue: ['var(--royal-50)', 'var(--royal-600)'], green: ['var(--green-bg)', 'var(--green)'], amber: ['var(--amber-bg)', 'var(--amber)'],
    violet: ['var(--violet-bg)', 'var(--violet)'], cyan: ['var(--cyan-bg)', 'var(--cyan)'], red: ['var(--red-bg)', 'var(--red)'] }[tone];
  const val = h('div', { class: 's-val' }, value);
  const el = h('div', { class: 'stat' + (compact ? ' compact' : '') },
    h('div', { class: 's-ic', style: { background: colors[0], color: colors[1] } }, icon(iconName, 20)),
    h('div', null, val, h('div', { class: 's-lbl' }, label)));
  el.setValue = (v) => { val.textContent = v; };
  return el;
}

/** Applies server-side field errors ({field: message}) to a map of field wrappers. */
export function applyErrors(fields, errors) {
  let first = null;
  for (const [k, f] of Object.entries(fields)) {
    const msg = errors && errors[k];
    f.setError(msg || null);
    if (msg && !first) first = f;
  }
  if (first) { const c = first.el.querySelector('input, .select-control, textarea'); if (c) c.focus(); }
  return !!first;
}

export function clearErrors(fields) { for (const f of Object.values(fields)) f.setError(null); }
