// Server-side data table: paging, sorting, debounced global search, sticky header,
// skeleton/empty/error states, windowed (virtual) rendering for large pages and
// optional drag-and-drop row reordering.
import { h, icon, clear, append, debounce, fmtNum } from '../core/dom.js?v=1';
import { searchInput, emptyState, errorState } from '../core/ui.js?v=1';

const ROW_H = 48;

/**
 * columns: [{ key, title, sortable, width, align, className, render(row, index, table) }]
 *   key 'sno' → serial number, key 'drag' → drag handle (when draggable)
 * loader(params) → Promise<{items, total}>   params: {page, pageSize, search, sortBy, sortDir, ...extra}
 */
export function DataTable({
  columns, loader, pageSize = 10, pageSizes = [10, 25, 50, 100], searchable = true, searchPlaceholder = 'Search records…',
  toolbarLeft, toolbarRight, rowKey = 'id', emptyTitle = 'No records found', emptyText = 'Try a different search or add a new record.',
  emptyIcon = 'inbox', maxHeight, draggable = false, canDrag, onReorder, rowClass, sortBy = null, sortDir = 'asc',
  autoLoad = true, virtualThreshold = 120, onLoaded, compact = false,
  renderEmpty,   // optional (state) => element: replaces the default "no records" content
} = {}) {
  const state = { page: 1, pageSize, search: '', sortBy, sortDir, extra: {}, items: [], total: 0, loading: false, error: null, loadedOnce: false };
  let reqId = 0, controller = null;

  const onSearchInput = debounce((v) => { state.search = v.trim(); state.page = 1; load(); }, 350);
  const search = searchable ? searchInput({ placeholder: searchPlaceholder, size: 'sm', onSearch: onSearchInput }) : null;
  const toolbar = (searchable || toolbarLeft || toolbarRight)
    ? h('div', { class: 'dt-toolbar' }, toolbarLeft || null, search, h('div', { class: 'spacer' }), toolbarRight || null) : null;

  const thead = h('thead');
  const tbody = h('tbody');
  const table = h('table', null, thead, tbody);
  const progress = h('div', { class: 'dt-progress' });
  const scroll = h('div', { class: 'dt-scroll', style: maxHeight ? { maxHeight: typeof maxHeight === 'number' ? maxHeight + 'px' : maxHeight } : null }, progress, table);
  const info = h('span');
  const sizeSel = h('select', { class: 'native sm', 'aria-label': 'Rows per page', style: { width: '76px' } }, pageSizes.map((n) => h('option', { value: n, selected: n === pageSize }, n)));
  sizeSel.addEventListener('change', () => { state.pageSize = +sizeSel.value; state.page = 1; load(); });
  const pager = h('div', { class: 'pager' });
  const footer = h('div', { class: 'dt-footer' }, info, h('div', { class: 'spacer' }), h('span', null, 'Rows'), sizeSel, pager);
  const root = h('div', { class: 'dt' + (compact ? ' compact' : '') }, toolbar, scroll, footer);

  // ---------------------------------------------------------------- header
  function renderHead() {
    clear(thead);
    const tr = h('tr');
    for (const c of columns) {
      const sorted = state.sortBy === c.key;
      const th = h('th', { class: [c.sortable ? 'sortable' : '', sorted ? 'sorted' : '', c.align || ''].join(' '), style: c.width ? { width: c.width, minWidth: c.width } : null },
        h('span', { class: 'th' }, c.title ?? '', c.sortable ? icon(sorted ? (state.sortDir === 'asc' ? 'sort-asc' : 'sort-desc') : 'sort', 14, 'sort-ic') : null));
      if (c.sortable) {
        th.setAttribute('aria-sort', sorted ? (state.sortDir === 'asc' ? 'ascending' : 'descending') : 'none');
        th.addEventListener('click', () => {
          if (state.sortBy === c.key) state.sortDir = state.sortDir === 'asc' ? 'desc' : 'asc';
          else { state.sortBy = c.key; state.sortDir = 'asc'; }
          state.page = 1; renderHead(); load();
        });
      }
      tr.appendChild(th);
    }
    thead.appendChild(tr);
  }

  // ---------------------------------------------------------------- body
  function cell(c, row, i) {
    const td = h('td', { class: [c.align || '', c.className || ''].join(' ') });
    if (c.key === 'sno') { td.classList.add('sno'); td.textContent = (state.page - 1) * state.pageSize + i + 1; return td; }
    if (c.key === 'drag') {
      const enabled = draggable && (!canDrag || canDrag());
      const handle = h('span', { class: 'drag-handle', title: enabled ? 'Drag to reorder' : 'Reordering is available when sorted by order without search' }, icon('grip', 16));
      if (!enabled) handle.style.opacity = '.25';
      else handle.addEventListener('mousedown', () => { td.parentNode.draggable = true; });
      td.appendChild(handle);
      return td;
    }
    const v = c.render ? c.render(row, i, api) : row[c.key];
    if (v instanceof Node) td.appendChild(v);
    else if (Array.isArray(v)) append(td, v);
    else td.textContent = v == null || v === '' ? '—' : v;
    return td;
  }

  function rowEl(row, i) {
    const extra = rowClass ? rowClass(row) : '';
    const tr = h('tr', { class: extra || null, dataset: { key: row[rowKey] } });
    for (const c of columns) tr.appendChild(cell(c, row, i));
    if (draggable) wireDrag(tr, i);
    return tr;
  }

  let virtual = false, vStart = -1;
  function renderBody() {
    clear(tbody);
    vStart = -1;
    if (!state.items.length) {
      const td = h('td', { colspan: columns.length });
      td.appendChild(state.error
        ? errorState({ text: state.error, onRetry: () => load() })
        : renderEmpty ? renderEmpty(state)
        : emptyState({ iconName: emptyIcon, title: state.search ? 'No matching records' : emptyTitle, text: state.search ? 'No records match "' + state.search + '".' : emptyText }));
      tbody.appendChild(h('tr', { class: 'state-row' }, td));
      return;
    }
    virtual = state.items.length > virtualThreshold && !draggable;
    if (!virtual) { state.items.forEach((r, i) => tbody.appendChild(rowEl(r, i))); return; }
    if (!maxHeight) scroll.style.maxHeight = '620px';
    renderWindow(true);
  }

  // windowed rendering: only rows in view (+ overscan) are in the DOM
  function renderWindow(force) {
    const viewH = scroll.clientHeight || 600;
    const head = thead.offsetHeight || 42;
    const top = Math.max(0, scroll.scrollTop - head);
    const start = Math.max(0, Math.floor(top / ROW_H) - 10);
    const end = Math.min(state.items.length, start + Math.ceil(viewH / ROW_H) + 20);
    if (!force && start === vStart) return;
    vStart = start;
    clear(tbody);
    tbody.appendChild(h('tr', { class: 'spacer-row', 'aria-hidden': 'true' }, h('td', { colspan: columns.length, style: { height: start * ROW_H + 'px' } })));
    for (let i = start; i < end; i++) { const tr = rowEl(state.items[i], i); tr.style.height = ROW_H + 'px'; tbody.appendChild(tr); }
    tbody.appendChild(h('tr', { class: 'spacer-row', 'aria-hidden': 'true' }, h('td', { colspan: columns.length, style: { height: (state.items.length - end) * ROW_H + 'px' } })));
  }
  let raf = 0;
  scroll.addEventListener('scroll', () => { if (!virtual) return; cancelAnimationFrame(raf); raf = requestAnimationFrame(() => renderWindow(false)); });

  function renderSkeleton() {
    clear(tbody);
    const n = Math.min(state.pageSize, 8);
    for (let r = 0; r < n; r++) {
      tbody.appendChild(h('tr', null, columns.map((c, i) => h('td', null, h('span', { class: 'skel', style: { width: (i === 0 ? 24 : 40 + ((r * 37 + i * 23) % 50)) + '%' } })))));
    }
  }

  // ---------------------------------------------------------------- footer
  function renderFooter() {
    const { page, pageSize: size, total } = state;
    const from = total ? (page - 1) * size + 1 : 0;
    const to = Math.min(total, page * size);
    info.textContent = total ? `Showing ${fmtNum(from)}–${fmtNum(to)} of ${fmtNum(total)}` : 'No records';
    clear(pager);
    const pages = Math.max(1, Math.ceil(total / size));
    const btn = (content, p, opts = {}) => h('button', { type: 'button', class: opts.on ? 'on' : '', disabled: opts.disabled, 'aria-label': opts.label, onClick: () => go(p) }, content);
    pager.appendChild(btn(icon('chevs-left', 15), 1, { disabled: page === 1, label: 'First page' }));
    pager.appendChild(btn(icon('chev-left', 15), page - 1, { disabled: page === 1, label: 'Previous page' }));
    const nums = new Set([1, pages, page - 1, page, page + 1].filter((p) => p >= 1 && p <= pages));
    let prev = 0;
    for (const p of [...nums].sort((a, b) => a - b)) {
      if (p - prev > 1) pager.appendChild(h('span', { class: 'gap' }, '…'));
      pager.appendChild(btn(String(p), p, { on: p === page }));
      prev = p;
    }
    pager.appendChild(btn(icon('chev-right', 15), page + 1, { disabled: page >= pages, label: 'Next page' }));
    pager.appendChild(btn(icon('chevs-right', 15), pages, { disabled: page >= pages, label: 'Last page' }));
  }
  function go(p) { state.page = p; load(); scroll.scrollTop = 0; }

  // ---------------------------------------------------------------- loading
  async function load({ silent = false } = {}) {
    const my = ++reqId;
    if (controller) controller.abort();
    controller = new AbortController();
    state.loading = true; state.error = null;
    root.classList.add('busy');
    if (!state.loadedOnce && !silent) renderSkeleton();
    try {
      const res = await loader({ page: state.page, pageSize: state.pageSize, search: state.search, sortBy: state.sortBy, sortDir: state.sortDir, ...state.extra }, controller.signal);
      if (my !== reqId) return null;
      state.items = res.items || [];
      state.total = res.total ?? state.items.length;
      // page went out of range (e.g. after a delete) → step back
      if (!state.items.length && state.page > 1 && state.total > 0) { state.page = Math.max(1, Math.ceil(state.total / state.pageSize)); return load({ silent }); }
      state.loadedOnce = true;
      renderBody(); renderFooter();
      if (onLoaded) onLoaded(res, api);
      return res;
    } catch (e) {
      if (e.name === 'AbortError' || my !== reqId) return null;
      state.items = []; state.total = 0; state.error = e.message || 'Unexpected error';
      renderBody(); renderFooter();
      throw e;
    } finally {
      if (my === reqId) { state.loading = false; root.classList.remove('busy'); }
    }
  }

  // ---------------------------------------------------------------- drag & drop
  let dragFrom = -1;
  function wireDrag(tr, i) {
    tr.addEventListener('dragstart', (e) => { dragFrom = i; tr.classList.add('dragging'); e.dataTransfer.effectAllowed = 'move'; e.dataTransfer.setData('text/plain', String(i)); });
    tr.addEventListener('dragend', () => { tr.draggable = false; tr.classList.remove('dragging'); tbody.querySelectorAll('.drop-before,.drop-after').forEach((x) => x.classList.remove('drop-before', 'drop-after')); });
    tr.addEventListener('dragover', (e) => {
      if (dragFrom < 0) return;
      e.preventDefault();
      const r = tr.getBoundingClientRect();
      const after = e.clientY > r.top + r.height / 2;
      tbody.querySelectorAll('.drop-before,.drop-after').forEach((x) => x.classList.remove('drop-before', 'drop-after'));
      tr.classList.add(after ? 'drop-after' : 'drop-before');
    });
    tr.addEventListener('drop', async (e) => {
      e.preventDefault();
      if (dragFrom < 0) return;
      const r = tr.getBoundingClientRect();
      let to = e.clientY > r.top + r.height / 2 ? i + 1 : i;
      const from = dragFrom; dragFrom = -1;
      if (to > from) to--;
      if (to === from) return;
      const before = state.items.slice();
      const items = state.items.slice();
      const [moved] = items.splice(from, 1);
      items.splice(to, 0, moved);
      state.items = items; renderBody(); // optimistic
      try { if (onReorder) await onReorder(items, before, api); }
      catch { state.items = before; renderBody(); }
    });
  }

  const api = {
    el: root,
    load,
    reload: (opts) => load(opts),
    /** sets extra filter params and reloads from page 1 */
    setParams(extra, { reload = true } = {}) { state.extra = { ...extra }; state.page = 1; return reload ? load() : Promise.resolve(); },
    /** clears filters + search text, goes to page 1 with the given sort, and reloads (e.g. to show freshly inserted rows) */
    resetView({ sortBy: sb = state.sortBy, sortDir: sd = state.sortDir } = {}) {
      onSearchInput.cancel();   // text typed just before the reset must not search afterwards
      state.extra = {}; state.search = ''; state.page = 1; state.sortBy = sb; state.sortDir = sd;
      if (search && search.input) search.input.value = '';
      renderHead();
      return load();
    },
    getParams: () => ({ ...state.extra }),
    getState: () => ({ ...state }),
    getItems: () => state.items,
    /** re-renders rows without fetching (e.g. after edit-mode changes) */
    refresh() { renderBody(); },
    updateRow(key, patch) {
      const idx = state.items.findIndex((r) => String(r[rowKey]) === String(key));
      if (idx < 0) return;
      state.items[idx] = { ...state.items[idx], ...patch };
      if (virtual) { renderWindow(true); return; }
      const old = tbody.querySelector(`tr[data-key="${CSS.escape(String(key))}"]`);
      if (old) old.replaceWith(rowEl(state.items[idx], idx));
    },
    flash(key) {
      requestAnimationFrame(() => { const tr = tbody.querySelector(`tr[data-key="${CSS.escape(String(key))}"]`); if (tr) { tr.classList.remove('row-flash'); void tr.offsetWidth; tr.classList.add('row-flash'); } });
    },
    clearSearch() { onSearchInput.cancel(); if (search) search.input.value = ''; state.search = ''; },
    focusSearch() { search?.input.focus(); },
  };

  renderHead();
  renderFooter();
  if (autoLoad) load().catch(() => {});
  else { state.loadedOnce = true; renderBody(); }
  return api;
}
