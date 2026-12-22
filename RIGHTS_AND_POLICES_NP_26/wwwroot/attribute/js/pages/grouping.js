// Screen 4 — Hierarchy and Attribute Grouping (ported unchanged from HIERARCHY_CONFIG_NP6; the console host is Scripts/rp-grouping.js)
//   • Add, edit and delete change the grid only; Update saves everything in one transaction (POST /api/groupings/save).
//   • Hierarchy and Attribute are two independent lists, each numbered 1..n in the stored order; new rows go to the end.
//   • Get shows one type (or all when no Type is chosen); Clear empties the form, the filter and the grid.
import { h, icon, debounce, fmtDateTime } from '../core/dom.js?v=1';
import { api, groupingsChanged } from '../core/api.js?v=2';
import { FEATURES } from '../core/modules.js?v=1';
import { toast, button, field, input, iconButton, searchInput, confirmDialog, applyErrors, clearErrors, switchToggle, withLoading, emptyState, errorState } from '../core/ui.js?v=1';
import { Select } from '../components/select.js?v=1';
import { rowActions } from '../core/rowActions.js?v=1';
import { getButton, clearButton } from '../core/getClear.js?v=1';

const TYPES = ['Hierarchy', 'Attribute'];
const TYPE_INFO = {
  Hierarchy: { sub: 'Offered in Hierarchy Master', icon: 'layers', max: 50 },   // HIR_GROUP_NAME nvarchar(50)
  Attribute: { sub: 'Offered in Attribute Creation', icon: 'tag', max: 150 },
};
const COLS = [
  { key: 'pos', title: '#', cls: 'hg-c-no' },
  { key: 'groupingName', title: 'Grouping Name', sort: true, cls: 'hg-c-name' },
  { key: 'groupingType', title: 'Type' },
  { key: 'createdBy', title: 'Created By', sort: true },
  { key: 'actions', title: 'Actions', cls: 'hg-c-del rp-act-cell' },   // Edit (same as clicking the name), then Delete
];
const plural = (n, w) => `${n} ${w}${n === 1 ? '' : 's'}`;
const same = (a, b) => a.trim().toLowerCase() === b.trim().toLowerCase();
const calm = window.matchMedia('(prefers-reduced-motion: reduce)');
const slide = (el, dy, ms = 200) => { if (dy && !calm.matches) el.animate([{ transform: `translateY(${dy}px)` }, { transform: 'none' }], { duration: ms, easing: 'cubic-bezier(.2,.8,.2,1)' }); };

export default function mount(root, shell = {}) {
  let lists = { Hierarchy: [], Attribute: [] };       // grid rows in position order
  let savedOrder = { Hierarchy: [], Attribute: [] };  // ids in the order stored in the database
  let deleted = [];                                   // saved rows removed from the grid, until Update: { row, type }
  let view = 'all';                                   // 'all' | 'Hierarchy' | 'Attribute' | 'none' (after Clear)
  let loaded = false, loadError = null, saving = false, seq = 0, loadSeq = 0;
  let query = '', sort = null;                        // sort: { key, dir } — display only, positions stay as they are
  let editing = null;                                 // key of the row being edited in place

  // ================================================================ form
  const nameInput = input({ placeholder: 'e.g. Organization Structure', maxLength: 150, onEnter: () => addBtn.click(), onInput: () => f.groupingName.setError(null) });
  const typeSel = Select({ options: TYPES.map((t) => ({ value: t, label: t, sub: TYPE_INFO[t].sub })), placeholder: 'Select type', searchable: false, onChange: () => f.groupingType.setError(null) });
  const f = {
    groupingName: field('Grouping Name', nameInput, { required: true }),
    groupingType: field('Type', typeSel, { required: true }),
  };
  const addBtn = button('Add', { variant: 'primary', iconName: 'plus', onClick: () => add(), perm: 'create' });
  const getBtn = getButton({ onClick: () => get() });
  const clearBtn = clearButton({ onClick: () => clearAll() });
  const formCard = h('section', { class: 'card hg-form', 'aria-label': 'Add new grouping name' },
    h('div', { class: 'hg-form-head' }, h('div', { class: 'hg-mark' }, icon('group', 20)),
      h('div', null, h('h2', null, 'Add New Grouping Name'), h('p', null, 'Added names appear in the grid at once and are stored when you click Update.'))),
    h('div', { class: 'hg-form-row' }, f.groupingName.el, f.groupingType.el, h('div', { class: 'hg-form-actions' }, addBtn, getBtn, clearBtn)));

  // ================================================================ grid
  const search = searchInput({ placeholder: 'Search in the grid…', size: 'sm', onSearch: debounce((v) => { query = v.trim().toLowerCase(); render(); }, 120) });
  const tallies = Object.fromEntries(TYPES.map((t) => [t, h('b', null, '0')]));
  const tallyEls = Object.fromEntries(TYPES.map((t) => [t, h('span', { class: 'hg-tally ' + t.toLowerCase() }, icon(TYPE_INFO[t].icon, 13), t, tallies[t])]));
  // Two tables side by side, Hierarchy on the left and Attribute on the right, each with its own header and scroll bars.
  const headRows = Object.fromEntries(TYPES.map((t) => [t, h('tr')]));
  const bodies = Object.fromEntries(TYPES.map((t) => [t, h('tbody', { class: 'hg-body ' + t.toLowerCase(), 'data-type': t })]));
  const paneCounts = Object.fromEntries(TYPES.map((t) => [t, h('b', { class: 'hg-pane-count' }, '0')]));
  const paneEmpty = Object.fromEntries(TYPES.map((t) => [t, h('div', { class: 'hg-pane-empty' })]));
  const paneScroll = Object.fromEntries(TYPES.map((t) => [t, h('div', { class: 'hg-scroll hg-pane-scroll' },
    h('table', { class: 'hg-table', 'aria-label': t + ' grouping records' }, h('thead', null, headRows[t]), bodies[t]))]));
  const panes = Object.fromEntries(TYPES.map((t) => [t, h('section', { class: 'hg-pane ' + t.toLowerCase(), 'aria-label': t + ' groupings' },
    h('div', { class: 'hg-pane-head' }, h('span', null, icon(TYPE_INFO[t].icon, 14), t, paneCounts[t]), h('small', null, TYPE_INFO[t].sub)),
    paneScroll[t], paneEmpty[t])]));
  const scroller = h('div', { class: 'hg-split' }, panes.Hierarchy, panes.Attribute);
  const stateEl = h('div', { class: 'hg-state' });
  const status = h('div', { class: 'hg-status', 'aria-live': 'polite' });
  const undoBtn = button('Undo last delete', { variant: 'ghost', size: 'sm', iconName: 'undo', onClick: () => undoDelete() });
  const updateBtn = button('Update', { variant: 'primary', iconName: 'save', onClick: () => save() });
  const gridCard = h('section', { class: 'card hg-card' },
    h('div', { class: 'hg-toolbar' }, h('h3', null, 'Grouping Records'), tallyEls.Hierarchy, tallyEls.Attribute, h('div', { class: 'spacer' }), search),
    scroller, stateEl,
    h('div', { class: 'hg-foot' }, status, h('div', { class: 'spacer' }), undoBtn, updateBtn));

  root.append(   // no Back button or page heading: the console's own header names the screen
    formCard, gridCard);

  // ================================================================ data
  const all = () => [...lists.Hierarchy, ...lists.Attribute];
  const makeRow = (d) => ({ ...d, key: d.id == null ? 'n' + (++seq) : String(d.id), error: null,
    orig: d.id == null ? null : { groupingName: d.groupingName, groupingType: d.groupingType, isActive: d.isActive } });
  const isNew = (r) => r.id == null;
  const isEdited = (r) => !isNew(r) && (r.groupingName !== r.orig.groupingName || r.groupingType !== r.orig.groupingType || r.isActive !== r.orig.isActive);
  /** Puts a stored row back at its stored place in its own type; any other row goes to the end. */
  function place(r, type) {
    const rank = (x) => (isNew(x) || x.orig.groupingType !== type ? Infinity : savedOrder[type].indexOf(x.id));
    const i = lists[type].findIndex((x) => rank(x) > rank(r));
    if (i < 0) lists[type].push(r); else lists[type].splice(i, 0, r);
  }
  function changes() {
    const c = { added: all().filter(isNew).length, edited: all().filter(isEdited).length, deleted: deleted.length };
    c.any = !!(c.added || c.edited || c.deleted);
    return c;
  }

  function setData(items) {
    lists = { Hierarchy: [], Attribute: [] };
    items.forEach((d) => lists[d.groupingType].push(makeRow(d)));
    savedOrder = Object.fromEntries(TYPES.map((t) => [t, lists[t].map((r) => r.id)]));
    deleted = []; editing = null; loaded = true; loadError = null;
  }

  async function load() {
    const my = ++loadSeq;
    if (!loaded) showSkeleton();
    try {
      const items = [];
      for (let page = 1; ; page++) {
        const res = await api.get('/api/groupings', { page, pageSize: 1000, sortBy: 'sortOrder', sortDir: 'asc' });
        items.push(...res.items);
        if (!res.items.length || items.length >= res.total) break;
      }
      if (my !== loadSeq) return false;
      setData(items);
      render();
      return true;
    } catch (e) {
      if (my !== loadSeq) return false;
      if (!loaded) { loadError = e.message; render(); }
      throw e;
    }
  }

  const duplicate = (type, name, except) => lists[type].some((r) => r !== except && same(r.groupingName, name));
  /** Returns an error message for a name, or null. */
  function nameError(type, name, except) {
    if (!name) return 'Grouping Name is required.';
    if (type && name.length > TYPE_INFO[type].max && !(except && except.orig && except.orig.groupingName === name && except.orig.groupingType === type)) return `A ${type} grouping name can have at most ${TYPE_INFO[type].max} characters.`;
    if (type && duplicate(type, name, except)) return `This name already exists for type ${type}.`;
    return null;
  }

  // ================================================================ form actions
  async function add() {
    const name = nameInput.value.trim(), type = typeSel.getValue();
    if (!loaded) {                                  // after Clear: positions and duplicates need the stored records
      try { if (!(await withLoading(addBtn, load))) return; } catch (e) { toast.fromError(e); return; }
    }
    const errs = { groupingName: nameError(type, name), groupingType: type ? null : 'Type is required.' };
    if (applyErrors(f, errs)) { toast.error(errs.groupingName && name ? errs.groupingName : 'Please fill in the required fields.', { title: 'Validation failed' }); return; }
    const r = makeRow({ id: null, groupingName: name, groupingType: type, isActive: true, usageCount: 0 });
    lists[type].push(r);
    if (view !== type) view = view === 'none' ? type : 'all';   // the new row is always visible
    resetSearch(); sort = null;
    nameInput.value = ''; clearErrors(f); nameInput.focus();    // Type stays selected for the next name
    render();
    reveal(r, 'hg-enter');
  }

  async function get() {
    const type = typeSel.getValue(), name = nameInput.value.trim();
    try {
      if (!changes().any) { if (!(await withLoading(getBtn, load))) return; }
      else toast.info('Your unsaved changes are kept. Click Update to store them.', { title: 'Unsaved changes' });
    } catch (e) { toast.fromError(e); return; }
    view = type || 'all';
    sort = null;
    query = name.toLowerCase(); search.input.value = name;
    clearErrors(f);
    render();
    toast.success(`${plural(shown().length, type ? type + ' record' : 'record')} found.`, { title: 'Records loaded' });
  }

  async function clearAll() {
    if (changes().any && !(await confirmLoss('Clear the screen?'))) return;
    loadSeq++;
    nameInput.value = ''; typeSel.setValue(null); clearErrors(f);
    setData([]); loaded = false;
    view = 'none'; sort = null; resetSearch();
    render();
    nameInput.focus();
  }

  function resetSearch() { query = ''; search.input.value = ''; }

  // ================================================================ row actions
  function remove(r) {
    if (r.usageCount > 0) {
      toast.warning(`“${r.groupingName}” is linked to ${plural(r.usageCount, 'record')}. Re-assign them before deleting it.`, { title: 'Action blocked' });
      return;
    }
    const type = r.groupingType;
    lists[type].splice(lists[type].indexOf(r), 1);
    deleted = deleted.filter((d) => d.row !== r);
    if (!isNew(r)) deleted.push({ row: r, type });
    if (editing === r.key) editing = null;
    render();
  }

  function undoDelete() {
    const d = deleted.pop();
    if (!d) return;
    if (duplicate(d.type, d.row.groupingName)) { deleted.push(d); toast.warning(`“${d.row.groupingName}” has been added again, so the deleted one cannot be restored.`, { title: 'Action blocked' }); return; }
    place(d.row, d.type);
    render();
    reveal(d.row, 'hg-enter');
  }

  function startEdit(r) {
    if (saving) return;
    const prev = editing && all().find((x) => x.key === editing);
    if (prev && prev !== r && !prev.commit()) return;   // finish the row being edited first
    editing = r.key;
    paint(r);
    const inp = r.el.querySelector('.hg-edit input');
    inp.focus(); inp.select();
  }
  function stopEdit(r) { editing = null; paint(r); chrome(); r.el.querySelector('.hg-name')?.focus(); }

  function applyEdit(r, name, type) {
    const err = nameError(type, name, r);
    if (err) { r.error = err; return false; }
    if (type !== r.groupingType && r.usageCount > 0) { r.error = `Type cannot be changed: linked to ${plural(r.usageCount, 'record')}.`; return false; }
    r.error = null;
    r.groupingName = name;
    editing = null;
    if (type !== r.groupingType) {                 // joins the end of the other sequence (or returns to its own place)
      lists[r.groupingType].splice(lists[r.groupingType].indexOf(r), 1);
      r.groupingType = type;
      place(r, type);
      if (view !== 'all' && view !== type) view = 'all';
    }
    r.el = null;
    render();
    reveal(r);
    return true;
  }

  // ================================================================ save
  async function save() {
    if (saving) return;
    if (editing) { const r = all().find((x) => x.key === editing); if (r && !r.commit()) return; }
    const c = changes();
    if (!c.any) { toast.info('There is nothing to update.', { title: 'No changes' }); return; }
    const rows = all().filter((r) => isNew(r) || isEdited(r));
    const payload = {
      rows: rows.map((r) => ({ key: r.key, id: r.id, groupingName: r.groupingName, groupingType: r.groupingType, isActive: r.isActive })),
      deleted: deleted.map((d) => d.row.id),
      hierarchyOrder: lists.Hierarchy.map((r) => r.key), attributeOrder: lists.Attribute.map((r) => r.key),
    };
    saving = true; gridCard.classList.add('is-saving'); addBtn.disabled = getBtn.disabled = clearBtn.disabled = true;
    try {
      const res = await withLoading(updateBtn, () => api.post('/api/groupings/save', payload));
      setData(res.items);
      groupingsChanged.notify();
      const parts = [c.added && `${c.added} added`, c.edited && `${c.edited} edited`, c.deleted && `${c.deleted} deleted`].filter(Boolean);
      toast.success(parts.join(', ') + '.', { title: 'Groupings updated' });
    } catch (e) {
      const bad = rows.filter((r) => { r.error = (e.errors && (e.errors[`rows.${r.key}.groupingName`] || e.errors[`rows.${r.key}.groupingType`])) || null; r.el = null; return r.error; });
      if (bad.length) { if (view !== 'all' && view !== bad[0].groupingType) view = 'all'; resetSearch(); }
      toast.fromError(e);                        // everything the user changed stays in the grid
      if (bad.length) setTimeout(() => reveal(bad[0]), 0);
    } finally {
      saving = false; gridCard.classList.remove('is-saving'); addBtn.disabled = getBtn.disabled = clearBtn.disabled = false;
      render();
    }
  }

  // ================================================================ render
  const visible = (t) => view === 'all' || view === t;
  function rowsOf(t) {
    let rows = visible(t) ? lists[t] : [];
    if (query) rows = rows.filter((r) => r.groupingName.toLowerCase().includes(query));
    if (sort) rows = rows.slice().sort((a, b) => String(a[sort.key] ?? '').localeCompare(String(b[sort.key] ?? ''), undefined, { sensitivity: 'base', numeric: true }) * sort.dir);
    return rows;
  }
  const shown = () => TYPES.flatMap(rowsOf);

  function renderHead() {
    for (const t of TYPES) headRows[t].replaceChildren(...headCells());
  }
  function headCells() {
    return COLS.map((c) => {
      const on = sort && sort.key === c.key;
      const th = h('th', { class: c.cls || '', scope: 'col', 'aria-label': c.label, 'aria-sort': c.sort ? (on ? (sort.dir > 0 ? 'ascending' : 'descending') : 'none') : null });
      th.append(c.sort ? h('button', { type: 'button', class: 'hg-sort' + (on ? ' on' : ''), onClick: () => { sort = !on ? { key: c.key, dir: 1 } : sort.dir > 0 ? { key: c.key, dir: -1 } : null; render(); } },
        c.title, icon(on ? (sort.dir > 0 ? 'sort-asc' : 'sort-desc') : 'sort', 13)) : c.title);
      return th;
    });
  }

  function render() {
    const tops = new Map(all().filter((r) => r.el && r.el.isConnected).map((r) => [r, r.el.offsetTop]));
    renderHead();
    for (const t of TYPES) {
      const rows = rowsOf(t);
      bodies[t].replaceChildren(...rows.map((r) => { if (!r.el) paint(r); return r.el; }));
      panes[t].hidden = !visible(t);
      paneScroll[t].hidden = !rows.length;
      paneEmpty[t].hidden = !!rows.length;
      paneEmpty[t].textContent = query ? 'No ' + t + ' grouping name matches the search.' : 'No ' + t + ' groupings yet.';
      paneCounts[t].textContent = String(rows.length);
      number(t);
    }
    tops.forEach((top, r) => { if (r.el && r.el.isConnected) slide(r.el, top - r.el.offsetTop); });
    const n = shown().length;
    scroller.hidden = !n;
    stateEl.hidden = !!n;
    if (!n) stateEl.replaceChildren(loadError ? errorState({ text: loadError, onRetry: () => load().catch(toast.fromError) })
      : view === 'none' ? emptyState({ iconName: 'group', title: 'The grid is cleared', text: 'Choose a Type and click Get to load its records, or add a new Grouping Name.' })
        : query ? emptyState({ iconName: 'search', title: 'No matching records', text: `No grouping name contains “${search.input.value.trim()}”.` })
          : emptyState({ iconName: 'group', title: view === 'all' ? 'No groupings yet' : `No ${view} groupings yet`, text: 'Enter a Grouping Name, choose a Type and click Add.' }));
    chrome();
  }

  function showSkeleton() {
    scroller.hidden = true; stateEl.hidden = false;
    stateEl.replaceChildren(h('div', { class: 'hg-skel', role: 'status', 'aria-label': 'Loading groupings' }, [0, 1, 2, 3].map((i) => h('span', { class: 'skel', style: { opacity: String(1 - i * 0.2) } }))));
  }

  /** Position numbers come from the full list of the type, so they are right while searching or sorting too. */
  function number(t) { lists[t].forEach((r, i) => { r.pos = i + 1; if (r.noEl) r.noEl.textContent = String(i + 1); }); }

  function paint(r) {
    const edit = editing === r.key;
    r.noEl = h('span', { class: 'hg-no' }, r.pos || '');
    const when = (v) => h('span', { class: v ? '' : 'hg-none' }, v ? fmtDateTime(v) : '—');
    const who = (v) => h('span', { class: v ? '' : 'hg-none' }, v || '—');
    const cells = {
      pos: r.noEl,
      actions: rowActions(edit ? null : { title: 'Edit', onClick: () => startEdit(r) },
        { title: 'Delete', onClick: () => remove(r), perm: isNew(r) ? null : 'delete' }),
      groupingName: edit ? editor(r) : nameCell(r),
      groupingType: edit ? r.typeInput : h('span', { class: 'hg-type ' + r.groupingType.toLowerCase() }, r.groupingType),
      createdAt: isNew(r) ? h('span', { class: 'hg-none' }, 'Not saved yet') : when(r.createdAt), createdBy: who(r.createdBy),
      updatedAt: when(r.updatedAt), updatedBy: who(r.updatedBy),
    };
    const tr = h('tr', { class: ['hg-row', isNew(r) ? 'is-new' : isEdited(r) ? 'is-edited' : '', edit ? 'is-editing' : '', r.error ? 'has-err' : '', r.isActive || !FEATURES.groupingSelection ? '' : 'is-off'].filter(Boolean).join(' '), 'data-key': r.key },
      COLS.map((c) => h('td', { class: c.cls || '' }, cells[c.key])));
    if (r.el && r.el.isConnected) r.el.replaceWith(tr);
    r.el = tr;
  }

  function nameCell(r) {
    return h('div', { class: 'hg-name-cell' },
      h('div', { class: 'hg-name-main' },
        h('button', { type: 'button', class: 'hg-name', title: 'Click to edit', onClick: () => startEdit(r) }, h('span', null, r.groupingName), icon('edit', 13)),
        isNew(r) ? h('span', { class: 'hg-tag new' }, 'New') : isEdited(r) ? h('span', { class: 'hg-tag edited' }, 'Edited') : null,
        r.error ? h('div', { class: 'hg-err', role: 'alert' }, icon('alert-circle', 12), r.error)
          : r.usageCount ? h('small', null, `Linked to ${plural(r.usageCount, 'record')}`) : null),
      FEATURES.groupingSelection && h('div', { class: 'hg-switch', 'data-perm': 'edit' }, switchToggle(r.isActive ? 'Active' : 'Inactive', { checked: r.isActive, title: 'Inactive names cannot be chosen in the dropdowns',
        onChange: (on) => { r.isActive = on; paint(r); chrome(); } })));
  }

  function editor(r) {
    const inp = h('input', { class: 'input sm', value: r.groupingName, maxlength: 150, 'aria-label': 'Grouping Name' });
    r.typeInput = h('select', { class: 'native sm', 'aria-label': 'Type' }, TYPES.map((t) => h('option', { value: t }, t)));
    r.typeInput.value = r.groupingType;
    const err = h('div', { class: 'hg-err', role: 'alert', hidden: !r.error }, icon('alert-circle', 12), h('span', null, r.error));
    r.commit = () => {
      if (applyEdit(r, inp.value.trim(), r.typeInput.value)) return true;
      err.hidden = false; err.lastChild.textContent = r.error; r.el.classList.add('has-err'); inp.focus();
      return false;
    };
    const cancel = () => { r.error = null; stopEdit(r); };
    const keys = (e) => { if (e.key === 'Enter') { e.preventDefault(); r.commit(); } else if (e.key === 'Escape') { e.preventDefault(); cancel(); } };
    inp.addEventListener('keydown', keys); r.typeInput.addEventListener('keydown', keys);
    return h('div', { class: 'hg-edit' }, inp, iconButton('check', { title: 'Apply', tone: 'primary', size: 'sm', onClick: () => r.commit() }), iconButton('x', { title: 'Cancel', size: 'sm', onClick: cancel }), err);
  }

  function reveal(r, cls = 'hg-flash') {
    if (!r.el || !r.el.isConnected) return;
    r.el.scrollIntoView({ block: 'nearest', behavior: calm.matches ? 'auto' : 'smooth' });
    r.el.classList.remove(cls); void r.el.offsetWidth; r.el.classList.add(cls);
  }

  function chrome() {
    const c = changes();
    for (const t of TYPES) { tallies[t].textContent = String(lists[t].length); tallyEls[t].hidden = !visible(t); }
    const pills = [c.added && h('span', { class: 'amg-pill new' }, `${c.added} to add`), c.edited && h('span', { class: 'amg-pill mod' }, `${c.edited} edited`),
      c.deleted && h('span', { class: 'amg-pill del' }, `${c.deleted} to delete`)].filter(Boolean);
    status.replaceChildren(...(c.any ? [h('span', { class: 'amg-dot' }), h('span', null, 'Not saved yet'), ...pills] : loaded ? [icon('check-circle', 15), h('span', null, 'All changes saved')] : []));
    gridCard.classList.toggle('is-dirty', c.any);
    undoBtn.hidden = !deleted.length;
    updateBtn.disabled = saving || (!c.any && !editing);
  }

  // ================================================================ guards
  function confirmLoss(title) {
    return confirmDialog({ tone: 'warning', title, message: 'Changes that have not been saved with Update will be lost.', confirmText: 'Discard changes', cancelText: 'Keep working' });
  }
  if (shell.setLeaveGuard) shell.setLeaveGuard(async () => {
    if (!changes().any) return true;
    if (!(await confirmLoss('Leave this screen?'))) return false;
    load().catch(() => {});                        // the screen stays in memory: show the stored records when it is opened again
    return true;
  });
  const onUnload = (e) => { if (changes().any) { e.preventDefault(); e.returnValue = ''; } };
  window.addEventListener('beforeunload', onUnload);

  renderHead(); chrome();
  load().catch(toast.fromError);
  // a new name was entered in Hierarchy Master or Create Attribute: show it, unless there is unsaved work here
  const stopListening = groupingsChanged.on(() => { if (loaded && !saving && !editing && !changes().any) load().catch(() => {}); });
  const dispose = () => { stopListening(); typeSel.close(); window.removeEventListener('beforeunload', onUnload); if (shell.setLeaveGuard) shell.setLeaveGuard(null); };
  /** console host (Scripts/rp-grouping.js, same as the Attribute screen): what would be lost when the screen is left ('' when nothing is pending) */
  dispose.pending = () => {
    const c = changes();
    if (!c.any) return '';
    const parts = [c.added && `${c.added} to add`, c.edited && `${c.edited} edited`, c.deleted && `${c.deleted} to delete`].filter(Boolean);
    return `These grouping changes are not saved yet: ${parts.join(', ')}. Leaving this page discards them.`;
  };
  return dispose;
}
