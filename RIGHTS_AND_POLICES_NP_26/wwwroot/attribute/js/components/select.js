// Searchable single / multi select with keyboard support and optional remote loading.
import { h, icon, clear, debounce, placeFloating, overlayRoot } from '../core/dom.js?v=1';

/**
 * options: [{value, label, sub?, disabled?}]
 * load(search) → Promise<options>   (remote mode, debounced)
 */
export function Select({
  options = [], value = null, multiple = false, placeholder = 'Select…', searchable = true, clearable = true,
  disabled = false, onChange, load, emptyText = 'No matching options', maxTags = 2, panelWidth, searchPlaceholder = 'Type to search…',
  creatable = false, createLabel = (q) => `Add "${q}"`, maxCreateLength, hideUntilTyped = false, typeHint = 'Type to search', maxMatches,
} = {}) {
  let opts = options.slice();
  let val = multiple ? (Array.isArray(value) ? value.slice() : []) : value;
  const labels = new Map(); // value → label (keeps labels when remote options change)
  const remember = (list) => list.forEach((o) => labels.set(String(o.value), o.label));
  remember(opts);
  let open = false, query = '', active = 0, isDisabled = disabled, loading = false, reqId = 0;

  const valueEl = h('span', { class: 'select-value' });
  const clearBtn = h('span', { class: 'select-clear', role: 'button', 'aria-label': 'Clear', tabindex: '-1' }, icon('x', 14));
  const control = h('button', { type: 'button', class: 'select-control', 'aria-haspopup': 'listbox' }, valueEl, clearBtn, icon('chev-down', 16, 'select-chev'));
  const root = h('div', { class: 'select' }, control);

  const searchInput = h('input', { class: 'input', placeholder: searchPlaceholder, autocomplete: 'off', spellcheck: 'false' });
  const list = h('div', { class: 'select-list', role: 'listbox' });
  const foot = multiple ? h('div', { class: 'select-foot' },
    h('button', { type: 'button', class: 'btn btn-ghost xs', onClick: () => { const all = filtered().filter((o) => !o.disabled).map((o) => o.value); setValue([...new Set([...val, ...all])], false); renderList(); } }, 'Select all'),
    h('button', { type: 'button', class: 'btn btn-ghost xs', onClick: () => { setValue([], false); renderList(); } }, 'Clear')) : null;
  const panel = h('div', { class: 'select-panel' }, searchable ? h('div', { class: 'select-search' }, searchInput) : null, list, foot);

  const isSel = (v) => (multiple ? val.some((x) => String(x) === String(v)) : val != null && String(val) === String(v));
  const filtered = () => {
    if (!query && hideUntilTyped) return []; // nothing is listed until the user types; then only the matches
    if (load || !query) return opts;
    const q = query.toLowerCase();
    const hits = opts.filter((o) => o.label.toLowerCase().includes(q) || (o.sub && o.sub.toLowerCase().includes(q)));
    if (hideUntilTyped) {
      // best matches on top: exact name, then names starting with the text, then names containing it (then A–Z)
      const rank = (o) => { const l = o.label.toLowerCase(); return l === q ? 0 : l.startsWith(q) ? 1 : l.includes(q) ? 2 : 3; };
      hits.sort((a, b) => rank(a) - rank(b) || a.label.localeCompare(b.label, undefined, { sensitivity: 'base' }));
      if (maxMatches) hits.splice(maxMatches); // only the top matches are shown
    }
    // creatable: a typed value that is not an option yet can be picked as a new value (value = the typed text)
    if (creatable && !multiple && !opts.some((o) => o.label.toLowerCase() === q)) {
      const text = query.replace(/\s+/g, ' ').slice(0, maxCreateLength || undefined);
      hits.push({ value: text, label: text, sub: createLabel(text), isNew: true });
    }
    return hits;
  };

  function renderValue() {
    clear(valueEl);
    const has = multiple ? val.length > 0 : val != null && val !== '';
    valueEl.classList.toggle('placeholder', !has);
    clearBtn.style.display = clearable && has && !isDisabled ? '' : 'none';
    // Accessible name: placeholder (describes the field) plus the current selection.
    const selText = !has ? '' : multiple ? val.map((v) => labels.get(String(v)) ?? String(v)).join(', ') : (labels.get(String(val)) ?? String(val));
    control.setAttribute('aria-label', has ? `${placeholder}: ${selText}` : placeholder);
    if (!has) { valueEl.textContent = placeholder; return; }
    if (!multiple) { valueEl.textContent = labels.get(String(val)) ?? String(val); return; }
    val.slice(0, maxTags).forEach((v) => {
      valueEl.appendChild(h('span', { class: 'select-tag' }, h('span', null, labels.get(String(v)) ?? String(v)),
        h('span', { class: 'tag-x', role: 'button', 'aria-label': 'Remove', onClick: (e) => { e.stopPropagation(); setValue(val.filter((x) => String(x) !== String(v)), false); } }, icon('x', 12))));
    });
    if (val.length > maxTags) valueEl.appendChild(h('span', { class: 'select-more' }, '+' + (val.length - maxTags) + ' more'));
  }

  function renderList() {
    clear(list);
    if (loading && !opts.length) { list.appendChild(h('div', { class: 'select-empty' }, 'Loading…')); return; }
    const items = filtered();
    if (!items.length) { list.appendChild(h('div', { class: 'select-empty' }, !query && hideUntilTyped ? typeHint : creatable ? 'Type a name to add a new one' : emptyText)); return; }
    active = Math.min(active, items.length - 1);
    items.slice(0, 300).forEach((o, i) => {
      const el = h('div', { class: 'select-option' + (isSel(o.value) ? ' selected' : '') + (i === active ? ' active' : '') + (o.disabled ? ' disabled' : ''), role: 'option', 'aria-selected': isSel(o.value) },
        multiple ? h('span', { class: 'box' }, isSel(o.value) ? icon('check', 12) : null) : null,
        o.isNew ? icon('plus', 14) : null,
        h('div', { class: 'opt-main' }, o.label, o.sub ? h('small', null, o.sub) : null),
        !multiple ? icon('check', 16, 'tick') : null);
      el.addEventListener('mousedown', (e) => { e.preventDefault(); pick(o); });
      el.addEventListener('mousemove', () => { if (active !== i) { active = i; highlight(); } });
      list.appendChild(el);
    });
    if (items.length > 300) list.appendChild(h('div', { class: 'select-empty' }, 'Showing first 300 — refine your search'));
  }

  function highlight() {
    [...list.querySelectorAll('.select-option')].forEach((el, i) => el.classList.toggle('active', i === active));
    const a = list.querySelector('.select-option.active');
    if (a) a.scrollIntoView({ block: 'nearest' });
  }

  function pick(o) {
    if (o.disabled) return;
    labels.set(String(o.value), o.label);
    if (multiple) {
      setValue(isSel(o.value) ? val.filter((x) => String(x) !== String(o.value)) : [...val, o.value], false);
      renderList();
    } else {
      setValue(o.value, false);
      close();
      control.focus();
    }
  }

  const remote = debounce(async () => {
    const my = ++reqId;
    loading = true; renderList();
    try {
      const res = await load(query);
      if (my !== reqId) return;
      opts = res; remember(res);
    } catch { if (my === reqId) opts = []; }
    loading = false; active = 0;
    if (open) { renderList(); reposition(); }
  }, 250);

  function reposition() { if (open) placeFloating(panel, control, { width: panelWidth || Math.max(control.offsetWidth, 220) }); }

  function openPanel() {
    if (open || isDisabled) return;
    open = true; query = ''; searchInput.value = ''; active = Math.max(0, filtered().findIndex((o) => isSel(o.value)));
    root.classList.add('open');
    overlayRoot().appendChild(panel);
    renderList(); reposition();
    if (load) remote();
    (searchable ? searchInput : control).focus();
    document.addEventListener('mousedown', onDoc, true);
    window.addEventListener('scroll', onScroll, true);
    window.addEventListener('resize', close);
  }
  function close() {
    if (!open) return;
    open = false; root.classList.remove('open'); panel.remove();
    document.removeEventListener('mousedown', onDoc, true);
    window.removeEventListener('scroll', onScroll, true);
    window.removeEventListener('resize', close);
  }
  const onDoc = (e) => { if (!panel.contains(e.target) && !root.contains(e.target)) close(); };
  const onScroll = (e) => { if (!panel.contains(e.target)) reposition(); };

  function onKey(e) {
    const items = filtered();
    if (e.key === 'ArrowDown') { e.preventDefault(); if (!open) return openPanel(); active = Math.min(items.length - 1, active + 1); highlight(); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); active = Math.max(0, active - 1); highlight(); }
    else if (e.key === 'Enter') { if (open) { e.preventDefault(); if (items[active]) pick(items[active]); } }
    else if (e.key === 'Escape') { if (open) { e.preventDefault(); e.stopPropagation(); close(); control.focus(); } }
    else if (e.key === 'Tab') close();
  }

  control.addEventListener('click', () => (open ? close() : openPanel()));
  control.addEventListener('keydown', (e) => {
    if (!open && searchable && e.key.length === 1 && !e.ctrlKey && !e.metaKey) { openPanel(); searchInput.value = e.key; query = e.key; setTimeout(() => { load ? remote() : renderList(); }, 0); return; }
    onKey(e);
  });
  searchInput.addEventListener('keydown', onKey);
  searchInput.addEventListener('input', () => { query = searchInput.value.trim(); active = 0; if (load) remote(); else renderList(); });
  clearBtn.addEventListener('click', (e) => { e.stopPropagation(); setValue(multiple ? [] : null, false); });

  function setValue(v, silent = true) {
    val = multiple ? (Array.isArray(v) ? v.slice() : []) : (v === '' || v === undefined ? null : v);
    renderValue();
    if (!silent && onChange) onChange(api.getValue(), api);
  }

  const api = {
    el: root,
    control,
    getValue: () => (multiple ? val.slice() : val),
    setValue: (v, silent = true) => setValue(v, silent),
    getLabel: () => (multiple ? val.map((v) => labels.get(String(v))) : labels.get(String(val))),
    setOptions(list) {
      opts = list.slice(); remember(opts);
      if (open) renderList();
      renderValue();
    },
    getOptions: () => opts.slice(),
    rememberLabel(v, label) { labels.set(String(v), label); renderValue(); },
    setDisabled(d) { isDisabled = d; root.classList.toggle('disabled', d); control.disabled = d; if (d) close(); renderValue(); },
    setPlaceholder(p) { placeholder = p; renderValue(); },
    focus: () => control.focus(),
    close,
  };
  renderValue();
  if (disabled) api.setDisabled(true);
  return api;
}
