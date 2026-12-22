// Attribute Mapping tab — every mapping of one corporate, edited as pending changes and saved together.
//   • Get loads all mappings of the corporate. Each row is Existing, Modified, New or Pending delete.
//   • A row's own Save only keeps the edit on the screen; Delete only marks the row (Undo takes it back).
//   • Save Changes sends the added, edited and deleted rows in one request (POST /changes), which the server applies in one
//     transaction: everything is saved or nothing is. Pending changes are cleared only after it succeeded.
//   Rows are plain state objects. Only the rows of the current page exist in the DOM, so large lists stay fast, and an
//   open editor keeps its draft while the user pages, searches or filters.
import { h, icon, debounce } from '../../core/dom.js?v=1';
import { api, lookups, invalidate } from '../../core/api.js?v=2';
import { toast, button, iconButton, confirmDialog, errorState, searchInput } from '../../core/ui.js?v=1';
import { Select } from '../../components/select.js?v=1';
import { rowActions } from '../../core/rowActions.js?v=1';
import { getButton, clearButton } from '../../core/getClear.js?v=1';

const ALL = 'ALL';

const COLS = [
  { key: 'attributeId', label: 'Attribute Name', req: true },
  { key: 'appType', label: 'App Type', req: true },
  { key: 'bookingType', label: 'Booking Type', req: true },
  { key: 'products', label: 'Product', req: true },
  { key: 'airportType', label: 'Airport Type', req: true },
  { key: 'mandatory', label: 'Mandatory', flag: true, tip: 'A value must be provided' },
  { key: 'nonCompliance', label: 'Non-Compliance', flag: true, tip: 'Capture for non-compliant bookings' },
  { key: 'outsidePolicy', label: 'Outside Policy', flag: true, tip: 'Capture for bookings outside travel policy' },
  { key: 'billable', label: 'Billable', flag: true, tip: 'Billable (can be selected with Non Billable)' },
  { key: 'nonBillable', label: 'Non Billable', flag: true, tip: 'Non Billable (can be selected with Billable)' },
  { key: 'pnrWise', label: 'PNR Wise', flag: true, tip: 'Captured once per PNR (can be selected with Pax Wise)' },
  { key: 'paxWise', label: 'Pax Wise', flag: true, tip: 'Captured per passenger (can be selected with PNR Wise)' },
  { key: 'rmElement', label: 'RM Element', flag: true, tip: 'Written to the PNR as a remark (RM) element' },
  { key: 'customInfo', label: 'Custom Info' },
];
const SCOPE_KEYS = ['appType', 'bookingType', 'products', 'airportType'];
/** How the capture rules are grouped while editing. */
const RULES = [
  { title: 'Entry', keys: ['mandatory'] },
  { title: 'Policy', keys: ['nonCompliance', 'outsidePolicy'] },
  { title: 'Billing', keys: ['billable', 'nonBillable'] },
  { title: 'Level', keys: ['pnrWise', 'paxWise'] },
  { title: 'Output', keys: ['rmElement'] },
];
const FLAG_KEYS = COLS.filter((c) => c.flag).map((c) => c.key);
const COL = Object.fromEntries(COLS.map((c) => [c.key, c]));
const LABEL = Object.fromEntries(COLS.map((c) => [c.key, c.label]));
const EXCLUSIVE = {};   // flags that cannot be combined (none now: Billing and Level are both multi-select)
// Billing and Level are either-or groups: a mapping has Billable / Non Billable, or PNR Wise / Pax Wise, never both.
const BILLING_KEYS = ['billable', 'nonBillable'];
const LEVEL_KEYS = ['pnrWise', 'paxWise'];
const BILLING_LEVEL = 'Billing and Level cannot be combined: choose Billable / Non Billable, or PNR Wise / Pax Wise.';
const NEW_ROW = { attributeId: null, appType: ALL, bookingType: [ALL], products: [ALL], airportType: ALL, customInfo: null, groupingId: null };
const STATUS = {
  existing: { label: 'Existing', cls: '' },
  modified: { label: 'Modified', cls: 'mod' },
  new: { label: 'New', cls: 'new' },
  deleted: { label: 'Pending delete', cls: 'del' },
};
const PAGE_SIZES = [25, 50, 100];

const DEFAULT_META = {
  appTypes: ['ALL', 'CBT', 'INDESK'],
  bookingTypes: ['ALL', 'Accounting', 'Ticketing', 'Trip', 'Manualticket', 'Cancellation', 'Reschedule', 'Booking/XXNL', 'Booking/Reissue', 'Book/XXNL/Reissue'],
  products: ['ALL', 'AIRLINE', 'BUS', 'CAR', 'TRAIN', 'HOTEL', 'INSURANCE', 'ANCILLARY', 'VISA'],
  airportTypes: ['ALL', 'Domestic', 'International'],
  customInfo: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
};

/** Editable values of a row in a fixed shape (copied, so editing never changes the source). */
function editable(src) {
  const s = { ...NEW_ROW };
  for (const k of Object.keys(NEW_ROW)) if (src[k] !== undefined) s[k] = src[k];
  for (const k of FLAG_KEYS) s[k] = !!src[k];
  s.products = Array.isArray(s.products) && s.products.length ? s.products.slice() : [ALL];
  // Booking Type: one or more (ALL alone means every type); an older single value arrives as text
  s.bookingType = Array.isArray(s.bookingType) ? s.bookingType.slice() : String(s.bookingType || '').split(',').map((x) => x.trim()).filter(Boolean);
  if (!s.bookingType.length) s.bookingType = [ALL];
  if (s.attributeId != null) s.attributeId = String(s.attributeId);   // ids are strings in the console (rows and attribute lists alike)
  return s;
}
const sameValue = (a, b) => (Array.isArray(a) ? a.join() === b.join() : a === b);
const changedKeys = (a, b) => Object.keys(a).filter((k) => !sameValue(a[k], b[k]));
const DUPLICATE = 'This attribute is already mapped. Please select a different attribute.';
const plural = (n, w) => `${n} ${w}${n === 1 ? '' : 's'}`;

export function MappingTab(root, { setLeaveGuard, onOpenCreate } = {}) {
  let meta = DEFAULT_META;
  let corporateOpts = [];
  let view = null;           // { corporate, info } of the last Get
  let rows = [];             // all rows: the saved ones in their saved order, then the new ones
  let shown = [];            // rows matching search + status filter
  let page = 1, pageSize = PAGE_SIZES[0];
  let filter = 'all';
  let seq = 0;
  let getCtl = null;         // AbortController of the running Get
  let saving = false;
  let groupAuto = false;     // the Group Name filter was filled from the chosen corporate (not chosen by the user)
  let attrStale = false;
  const disposers = [];

  // ================================================================ filter card
  const groupSel = Select({ placeholder: 'Select group', searchPlaceholder: 'Search groups…', panelWidth: 300, onChange: (v) => onGroup(v) });
  const corpSel = Select({ placeholder: 'Select a group first', disabled: true, searchPlaceholder: 'Search corporates…', panelWidth: 360, onChange: (v) => onCorporate(v) });
  const fieldEl = (label, sel, required, message) => h('div', { class: 'amg-field' }, h('label', null, label, h('span', { class: 'req', hidden: !required }, '*')), sel.el,
    h('div', { class: 'err' }, icon('alert-circle', 13), h('span', null, message)));
  const groupField = fieldEl('Group Name', groupSel, false, 'Select a Group.');
  const corpField = fieldEl('Corporate', corpSel, true, 'Select a Corporate.');
  const groupAutoBadge = h('span', { class: 'badge badge-success amg-auto', hidden: true }, 'Auto-mapped');
  groupField.querySelector('label').append(groupAutoBadge);
  // Mapping For: a whole group (every corporate of it inherits the mapping) or one corporate (its own mapping overrides the group's)
  let scope = 'GROUP';   // Group is the default; for a corporate the group is chosen first
  const scopeBtns = [['GROUP', 'Group', 'users'], ['CORPORATE', 'Corporate', 'building']].map(([k, label, ic]) =>
    h('button', { type: 'button', class: 'seg-btn', role: 'radio', dataset: { scope: k }, onClick: () => setScope(k) }, icon(ic, 15), label));
  const scopeField = h('div', { class: 'amg-field amg-scope' }, h('label', null, 'Mapping For'),
    h('div', { class: 'seg', role: 'radiogroup', 'aria-label': 'Mapping For' }, scopeBtns));
  const linkMark = h('span', { class: 'amg-link-mark', 'aria-hidden': 'true' }, icon('chev-right', 16));
  const selectFields = h('div', { class: 'amg-select-fields amg-has-scope' }, scopeField, groupField, linkMark, corpField);
  const getBtn = getButton({ onClick: () => get() });
  const clearBtn = clearButton({ onClick: () => clearAll() });
  const selectCard = h('section', { class: 'amg-select', 'aria-label': 'Choose whose mappings to show' },
    h('div', { class: 'hg-form-head amg-select-head' }, h('div', { class: 'hg-mark' }, icon('link', 20)),
      h('div', null, h('h2', null, 'Attribute Mapping'), h('p', null, 'Choose the group (and, to override, a corporate), then click Get to see and change its mappings.'))),
    selectFields,
    h('div', { class: 'amg-select-actions' }, getBtn, clearBtn));
  const isGroup = () => scope === 'GROUP';

  /** Paints the Mapping For choice: Group needs a group and hides Corporate; Corporate needs a corporate and fills its group. */
  function paintScope() {
    scopeBtns.forEach((b) => { const on = b.dataset.scope === scope; b.classList.toggle('on', on); b.setAttribute('aria-checked', String(on)); });
    selectFields.classList.toggle('is-group', isGroup());
    corpField.hidden = linkMark.hidden = isGroup();
    groupField.querySelector('.req').hidden = false;   // the group is required for both
    groupAutoBadge.hidden = isGroup() || !groupAuto || groupSel.getValue() == null;
  }

  async function setScope(k) {
    if (k === scope || saving) return;
    if (pending().length && !(await confirmPending('Switch Mapping For?'))) { paintScope(); return; }
    if (getCtl) { getCtl.abort(); getCtl = null; getBtn.setLoading(false); }
    scope = k;
    setFilterError(false);
    if (isGroup() && groupAuto) { groupSel.setValue(null, false); groupAuto = false; }
    view = null;
    setRows([]);
    showIntro();
    updateChrome();
    paintScope();
  }

  // ================================================================ grid card
  const ctxTitle = h('h2', null);
  const ctxSub = h('div', { class: 'sub' });
  const countBadge = h('span', { class: 'amg-count', hidden: true });
  const addTopBtn = button('Add New', { variant: 'primary', size: 'sm', iconName: 'plus', perm: 'create', onClick: () => addRow() });
  const issues = h('div', { class: 'amg-issues', hidden: true, role: 'alert' });
  const body = h('div', { class: 'amg-body' });
  const statusText = h('div', { class: 'amg-status', 'aria-live': 'polite' });
  const saveBtn = button('Save Changes', { variant: 'primary', iconName: 'save', onClick: () => saveAll() });
  const progress = h('div', { class: 'amg-progress', hidden: true, role: 'progressbar', 'aria-label': 'Saving changes' });
  const saveBar = h('div', { class: 'amg-savebar', hidden: true }, progress, statusText, h('div', { class: 'spacer' }),
    h('span', { class: 'amg-kbd', title: 'Keyboard shortcut for Save Changes' }, 'Ctrl + S'), saveBtn);
  const gridCard = h('section', { class: 'card amg-card' },
    h('div', { class: 'card-head amg-head' },
      h('div', { class: 'card-icon am-card-ic' }, icon('building', 20)),
      h('div', { class: 'amg-head-text' }, ctxTitle, ctxSub), countBadge, h('div', { class: 'spacer' }), addTopBtn),
    issues, body, h('div', { class: 'amg-inherited', hidden: true }), saveBar);
  const inheritedEl = gridCard.querySelector('.amg-inherited');

  const searchBox = searchInput({ placeholder: 'Search mappings…', onSearch: debounce(() => { page = 1; applyFilter(); if (view && rows.length) renderPage(); }, 150) });
  searchBox.input.setAttribute('aria-label', 'Search mappings');
  const filterBtns = [['all', 'All'], ...Object.entries(STATUS).map(([k, s]) => [k, s.label])].map(([k, label]) =>
    h('button', { type: 'button', class: 'seg-btn', dataset: { filter: k }, onClick: () => { filter = k; page = 1; applyFilter(); renderPage(); } }, label));
  const toolbar = h('div', { class: 'amg-toolbar' }, searchBox, h('div', { class: 'seg', role: 'group', 'aria-label': 'Show by status' }, filterBtns));

  const listHead = h('div', { class: 'amg-cols', 'aria-hidden': 'true' }, ['', 'Attribute', 'Status', ...SCOPE_KEYS.map((k) => LABEL[k]), 'Capture rules', ''].map((x) => h('span', null, x)));
  const listEl = h('div', { class: 'amg-list', role: 'list', 'aria-label': 'Attribute mappings' });
  const addBottomBtn = h('button', { type: 'button', class: 'amg-add-row', 'data-perm': 'create', onClick: () => addRow() }, icon('plus', 16), h('span', null, 'Add New mapping'));
  const pageInfo = h('span');
  const sizeSel = h('select', { class: 'amg-size', 'aria-label': 'Rows per page', onChange: () => { pageSize = Number(sizeSel.value); page = 1; renderPage(); } }, PAGE_SIZES.map((n) => h('option', { value: n }, String(n))));
  const pager = h('div', { class: 'pager' });
  const pageBar = h('div', { class: 'dt-footer amg-pagebar' }, pageInfo, h('div', { class: 'spacer' }), h('span', null, 'Rows'), sizeSel, pager);
  const gridView = h('div', { class: 'amg-grid' }, toolbar, listHead, listEl, addBottomBtn, pageBar);

  root.append(selectCard, gridCard);
  showIntro();
  updateChrome();
  paintScope();

  // ================================================================ reference data
  const ready = Promise.all([lookups.attributeMappingMeta(), lookups.mappingCorporates(), lookups.mappingGroups()])
    .then(([m, corporates, groups]) => {
      meta = { ...DEFAULT_META, ...m };
      corporateOpts = corporates.map((c) => ({ value: c.id, label: c.name, sub: `${c.code} · ${c.groupName}`, groupId: c.groupId }));
      groupSel.setOptions(groups.map((g) => ({ value: g.id, label: g.name })));
      paintCorporates();
    })
    .catch((e) => {
      body.replaceChildren(errorState({ title: 'Could not load corporates and mapping options', text: e.message, onRetry: () => location.reload() }));
      throw e;
    });

  /** The attributes the corporate may map: by id, and as dropdown options. */
  function shapeInfo(attributes) {
    return { byId: new Map(attributes.map((a) => [String(a.id), a])), opts: attributes.map((a) => ({ value: String(a.id), label: a.name, sub: attrSub(a) })) };
  }
  /** The attributes row r may use: those no other row of this corporate maps, whether saved, kept as pending or open in an editor.
   *  A row marked for deletion gives its attribute back. */
  function attributesFor(r) {
    const taken = new Set();
    for (const o of rows) {
      if (o === r || o.removed) continue;
      if (o.applied) taken.add(o.st.attributeId);
      if (o.draft) taken.add(o.draft.attributeId);
    }
    return view.info.opts.filter((a) => !taken.has(a.value));
  }
  /** Keeps the Attribute Name lists of the open editors in step with the rows. */
  function refreshAttributes() { rows.forEach((r) => { if (r.attrSel) r.attrSel.setOptions(attributesFor(r)); }); }

  /** Option subtitle: type and, for dropdown types, the predefined values configured in Attribute Creation. */
  function attrSub(a) {
    const vs = a.values || [];
    return a.attributeType + (vs.length ? ' · ' + vs.slice(0, 4).join(', ') + (vs.length > 4 ? ` +${vs.length - 4} more` : '') : '');
  }

  // ================================================================ filters
  function setFilterError(on) {
    corpField.classList.toggle('invalid', on && !isGroup());
    groupField.classList.toggle('invalid', on && isGroup());
  }

  /** The Corporate list holds only the chosen group's corporates; it stays locked until a group is chosen. */
  function paintCorporates() {
    const g = groupSel.getValue();
    corpSel.setOptions(corporatesOf(g));
    corpSel.setDisabled(g == null);
    corpSel.setPlaceholder(g == null ? 'Select a group first' : 'Select corporate');
  }
  function corporatesOf(groupId) { return groupId == null ? [] : corporateOpts.filter((c) => String(c.groupId) === String(groupId)); }

  /** Group chosen: only its corporates are offered; a corporate of another group is cleared. */
  function onGroup(v) {
    groupAuto = false;
    setFilterError(false);
    const opts = corporatesOf(v);
    paintCorporates();
    const c = corpSel.getValue();
    if (c != null && !opts.some((o) => o.value === c)) corpSel.setValue(null, false);
    paintScope();
  }

  /** Corporate chosen (always one of the chosen group). */
  function onCorporate() {
    setFilterError(false);
    paintScope();
  }

  // ================================================================ Get / Clear
  async function get() {
    const group = isGroup();
    const c = group ? null : corpSel.getValue();
    const groupId = groupSel.getValue();
    if (group && groupId == null) { setFilterError(true); toast.warning('Select a Group, then click Get.', { title: 'Nothing to load' }); return; }
    if (!group && groupId == null) { groupField.classList.add('invalid'); toast.warning('Select the Group first, then its Corporate.', { title: 'Nothing to load' }); return; }
    if (!group && c == null) { setFilterError(true); toast.warning('Select a Corporate, then click Get.', { title: 'Nothing to load' }); return; }
    if (getCtl || saving) return;                             // a Get or a save is already running
    if (pending().length && !(await confirmPending('Load other records?'))) return;
    await ready.catch(() => null);
    if (getCtl) return;
    getCtl = new AbortController();
    const ctl = getCtl;
    getBtn.setLoading(true);
    view = null;
    setRows([]);
    showSkeleton();
    updateChrome();
    try {
      const params = group ? { scope: 'GROUP', groupId } : { corporateId: c, groupId };
      const data = await api.get('/api/attribute-mapping-rules', params, { signal: ctl.signal });
      view = { corporate: data.corporate, group, inherited: data.inherited || [], groupMappings: data.groupMappings || [], info: shapeInfo(data.attributes || []) };
      attrStale = false;
      searchBox.input.value = ''; filter = 'all'; page = 1;
      setRows(data.rows);
      render();
      if (data.rows.length) toast.success(`${plural(data.rows.length, 'mapping')} loaded for ${data.corporate.name}.`, { title: 'Records loaded' });
      if (data.truncated) toast.warning(`Only the first ${data.maxRows} mappings are shown.`, { title: 'Large result' });
    } catch (e) {
      if (e.name === 'AbortError') return;
      if (e.status === 422 && e.errors && e.errors.filter) setFilterError(true);
      body.replaceChildren(errorState({ title: 'Could not load attribute mappings', text: e.message, onRetry: () => get() }));
      updateChrome();
    } finally {
      if (getCtl === ctl) { getCtl = null; getBtn.setLoading(false); }
    }
  }

  async function clearAll() {
    if (saving || (pending().length && !(await confirmPending('Clear the screen?')))) return;
    if (getCtl) { getCtl.abort(); getCtl = null; getBtn.setLoading(false); }
    groupSel.setValue(null, false); corpSel.setValue(null, false);
    scope = 'GROUP';
    paintCorporates();
    groupAuto = false;
    setFilterError(false);
    view = null;
    setRows([]);
    showIntro();
    updateChrome();
    paintScope();
  }

  /** For a corporate's row (saved or new): the type the group maps this attribute name as, which this corporate's own mapping overrides. */
  function overrideOf(r) {
    if (!view || view.group || !view.groupMappings.length) return null;
    const name = (attributeOf(r, r.st).name || '').trim().toUpperCase();
    const g = view.groupMappings.find((m) => (m.attributeName || '').trim().toUpperCase() === name);
    return g ? g.attributeType : null;
  }

  /** A corporate's view: the group's mappings it inherits (read only). Hidden once the corporate maps the same attribute itself. */
  function renderInherited() {
    let list = [];
    if (view && !view.group) {
      const own = new Set(rows.filter((r) => (r.saved || r.applied) && !r.removed).map((r) => (attributeOf(r, r.st).name || '').trim().toUpperCase()));
      list = view.inherited.filter((m) => !own.has((m.attributeName || '').trim().toUpperCase()));
    }
    inheritedEl.hidden = !list.length;
    if (!list.length) { inheritedEl.replaceChildren(); return; }
    const text = (v) => (Array.isArray(v) ? v.join(', ') : v);
    inheritedEl.replaceChildren(
      h('div', { class: 'amg-inh-head' }, icon('users', 16), h('b', null, `From group ${view.corporate.groupName}`),
        h('span', null, `${plural(list.length, 'mapping')} every corporate of the group gets. Add the same attribute above to override it for ${view.corporate.name}.`)),
      h('div', { class: 'amg-list', role: 'list', 'aria-label': 'Mappings inherited from the group' }, list.map((m, i) => {
        const s = editable(m);
        const rules = rulesOf(s);
        return h('div', { role: 'listitem', class: 'amg-row is-existing is-inherited' },
          h('span', { class: 'amg-no' }, String(i + 1)),
          h('div', { class: 'amg-what' }, h('div', { class: 'amg-attr' }, h('span', { class: 'amg-name', title: m.attributeName }, m.attributeName)),
            h('small', m.groupAttributeType ? { title: `The group maps it as ${m.groupAttributeType}; ${view.corporate.name} has its own ${m.attributeType} attribute of this name, which is used.` } : null,
              m.attributeType, m.groupAttributeType ? ` · own attribute (group: ${m.groupAttributeType})` : '')),
          h('div', { class: 'amg-state' }, h('span', { class: 'amg-pill amg-pill-group' }, 'Group')),
          ...SCOPE_KEYS.map((k) => h('div', { class: `amg-cell c-${k}`, 'data-label': LABEL[k] }, h('span', { class: 'amg-ro-text' }, text(s[k])))),
          h('div', { class: 'amg-cell amg-rules', 'data-label': 'Capture rules' }, rules.length
            ? h('ul', null, rules.map((x) => h('li', { class: 'amg-rule' + (x === LABEL.mandatory ? ' key' : '') }, x)))
            : h('span', { class: 'amg-ro-text muted' }, 'None')),
          h('div', { class: 'amg-actions' }, h('span', { class: 'amg-inh-note', title: 'Change it with Mapping For: Group' }, 'Inherited')));
      })));
  }

  // ================================================================ row state
  // saved: the database record (null = new) · st: current values · draft: values in the open editor (null = closed)
  // applied: false for a new row until its own Save is clicked · removed: marked for deletion
  function makeRow(saved) {
    return { key: 'r' + (++seq), saved, st: editable(saved || NEW_ROW), draft: null, applied: !!saved, removed: false, errors: null, el: null, attrSel: null, controls: [], slots: {}, notes: {} };
  }

  function setRows(records) {
    rows.forEach(unmount);
    rows = records.map(makeRow);
    issues.hidden = true;
    applyFilter();
  }

  function statusOf(r) {
    if (r.removed) return 'deleted';
    if (!r.saved) return 'new';
    return changedKeys(r.st, editable(r.saved)).length ? 'modified' : 'existing';
  }
  /** The open editor holds something that is not kept in the row yet (an untouched new row holds nothing). */
  function draftDirty(r) { return !!r.draft && changedKeys(r.draft, r.st).length > 0; }
  /** Rows that would lose something when the screen is left. */
  function pending() { return rows.filter((r) => draftDirty(r) || (r.applied && statusOf(r) !== 'existing')); }

  function counts() {
    const n = { saved: 0, new: 0, modified: 0, deleted: 0, open: 0 };
    for (const r of rows) {
      if (r.saved) n.saved++;
      if (draftDirty(r)) n.open++;
      const s = r.applied ? statusOf(r) : 'existing';
      if (s !== 'existing') n[s]++;
    }
    n.pending = n.new + n.modified + n.deleted;
    return n;
  }

  function confirmPending(title) {
    const n = counts();
    const parts = [n.new && `${n.new} new`, n.modified && `${n.modified} modified`, n.deleted && `${n.deleted} to delete`, n.open && `${n.open} still being edited`].filter(Boolean);
    return confirmDialog({ tone: 'warning', title, message: `These mappings are not saved yet: ${parts.join(', ')}. Those changes will be lost.`, confirmText: 'Discard and continue', cancelText: 'Keep editing' });
  }

  function attributeOf(r, s) {
    const a = view.info.byId.get(String(s.attributeId));
    if (r.saved && String(r.saved.attributeId) === String(s.attributeId)) return { name: r.saved.attributeName, type: r.saved.attributeType, applicable: r.saved.applicable !== false };
    return { name: a ? a.name : '', type: a ? a.attributeType : '', applicable: !!a };
  }
  function rulesOf(s) { return [...FLAG_KEYS.filter((k) => s[k]).map((k) => LABEL[k]), ...(s.customInfo != null ? [`${LABEL.customInfo} ${s.customInfo}`] : [])]; }

  // ================================================================ states
  function showIntro() {
    const stop = (ic, title, text) => h('li', null, h('span', { class: 'amg-stop' }, icon(ic, 20)), h('b', null, title), h('span', null, text));
    body.replaceChildren(h('div', { class: 'amg-intro' },
      h('ol', { class: 'amg-route' },
        isGroup()
          ? stop('users', 'Select a group', 'Its mappings apply to every corporate of the group.')
          : stop('building', 'Select the group, then a corporate', 'Only that group\'s corporates are listed. Its own mappings override the group\'s.'),
        stop('search', 'Click Get', 'See every attribute it captures today.'),
        stop('save', 'Change and save once', 'Add, edit and delete, then click Save Changes.'))));
  }

  function showSkeleton() {
    body.replaceChildren(h('div', { class: 'amg-skel', role: 'status', 'aria-label': 'Loading mappings' },
      [0, 1, 2, 3, 4].map((i) => h('div', { class: 'amg-skel-row', style: { opacity: String(1 - i * 0.15) } },
        h('div', { class: 'skeleton' }), h('div', { class: 'skeleton' }), h('div', { class: 'skeleton' })))));
  }

  function showEmpty() {
    const noAttrs = !view.info.opts.length;
    const createBtn = button('Create First Mapping', { variant: 'primary', iconName: 'plus', perm: 'create', onClick: () => addRow() });
    createBtn.disabled = noAttrs;
    body.replaceChildren(h('div', { class: 'amg-empty' },
      h('div', { class: 'amg-empty-ic' }, icon('inbox', 28)),
      h('h4', null, 'No attribute mappings found.'),
      h('p', null, noAttrs
        ? `No mappings configured yet, and no attributes are available for ${view.corporate.name}. Create an attribute for ${view.group ? 'a corporate of this group' : 'this corporate'} first.`
        : `No mappings configured yet for ${view.corporate.name}. Create the first mapping to start capturing attributes in bookings.`),
      h('div', { class: 'amg-empty-actions' }, createBtn,
        noAttrs && onOpenCreate ? button('Go to Create', { variant: 'secondary', iconName: 'arrow-right', onClick: onOpenCreate }) : null)));
  }

  // ================================================================ search, filter, page
  /** Recomputed when the search, the filter or the list changes, not when a row's status does: a row never vanishes while in use. */
  function applyFilter() {
    const q = searchBox.input.value.trim().toLowerCase();
    shown = rows.filter((r) => {
      if (filter !== 'all' && statusOf(r) !== filter) return false;
      if (!q) return true;
      const a = attributeOf(r, r.st);
      return [a.name, a.type, r.st.appType, r.st.bookingType.join(' '), r.st.products.join(' '), r.st.airportType, ...rulesOf(r.st)].join(' ').toLowerCase().includes(q);
    });
  }
  function resetFilter() { searchBox.input.value = ''; filter = 'all'; applyFilter(); }

  function render() {
    if (!rows.length) showEmpty();
    else { if (body.firstChild !== gridView) body.replaceChildren(gridView); renderPage(); }
    updateChrome();
  }

  function renderPage() {
    const pages = Math.max(1, Math.ceil(shown.length / pageSize));
    page = Math.min(Math.max(1, page), pages);
    const from = (page - 1) * pageSize;
    const visible = shown.slice(from, from + pageSize);
    const keep = new Set(visible);
    rows.forEach((r) => { if (r.el && !keep.has(r)) unmount(r); });
    visible.forEach(paint);
    listEl.replaceChildren(...(visible.length ? visible.map((r) => r.el) : [h('div', { class: 'amg-nomatch' }, h('span', null, 'No mappings match this search and status.'),
      button('Show all mappings', { variant: 'soft', size: 'sm', onClick: () => { resetFilter(); renderPage(); } }))]));
    filterBtns.forEach((b) => { const on = b.dataset.filter === filter; b.classList.toggle('on', on); b.setAttribute('aria-pressed', String(on)); });
    pageInfo.textContent = shown.length ? `Showing ${from + 1}–${from + visible.length} of ${shown.length}` : `Showing 0 of ${rows.length}`;
    const step = (name, to, label) => h('button', { type: 'button', 'aria-label': label, disabled: to < 1 || to > pages, onClick: () => goPage(to) }, icon(name, 15));
    const nums = [];
    for (let p = 1, prev = 0; p <= pages; p++) {
      if (p !== 1 && p !== pages && Math.abs(p - page) > 1) continue;
      if (p - prev > 1) nums.push(h('span', { class: 'gap' }, '…'));
      nums.push(h('button', { type: 'button', class: p === page ? 'on' : '', 'aria-current': p === page ? 'page' : null, onClick: () => goPage(p) }, String(p)));
      prev = p;
    }
    pager.replaceChildren(step('chev-left', page - 1, 'Previous page'), ...nums, step('chev-right', page + 1, 'Next page'));
  }
  function goPage(p) { page = p; renderPage(); gridCard.scrollIntoView({ block: 'start' }); }

  /** Brings a row on screen (other page or hidden by the filter) and focuses one of its fields. */
  function reveal(r, field) {
    if (!shown.includes(r)) { resetFilter(); page = 0; }
    const p = Math.floor(shown.indexOf(r) / pageSize) + 1;
    if (p !== page || !r.el) { page = p; renderPage(); }
    r.el.scrollIntoView({ block: 'center', behavior: 'smooth' });
    const box = r.slots[field] || r.slots.attributeId || r.el;
    const t = box.querySelector('.select-control, input, button');
    if (t) setTimeout(() => t.focus({ preventScroll: true }), 120);
  }

  // ================================================================ row actions (nothing here touches the database)
  function addRow() {
    if (!view || saving) return;
    if (!view.info.opts.length) { toast.warning(`No attributes are available for ${view.corporate.name} yet.`, { title: 'Nothing to map' }); return; }
    const r = makeRow(null);
    if (!attributesFor(r).length) { toast.warning(`Every attribute available for ${view.corporate.name} is already mapped.`, { title: 'Nothing to map' }); return; }
    r.draft = editable(NEW_ROW);
    rows.push(r);
    resetFilter();
    page = Infinity;                                          // new rows are at the end
    render();
    r.el.classList.add('amg-enter');
    reveal(r, 'attributeId');
  }

  function removeRow(r) {
    unmount(r);
    rows = rows.filter((x) => x !== r);
    applyFilter();
    render();
    refreshIssues();
  }

  function startEdit(r, field) {
    if (saving || r.removed) return;
    if (!r.draft) r.draft = editable(r.st);
    rowChanged(r);
    reveal(r, field || 'attributeId');
  }

  /** The editor's values become the row's pending values, when they are valid. */
  function keepDraft(r) {
    r.errors = validate(r, r.draft);
    if (!r.errors) { r.st = r.draft; r.draft = null; r.applied = true; }
    if (r.el) paint(r);
    return !r.errors;
  }

  /** The row's own Save. */
  function saveRow(r) {
    const ok = keepDraft(r);
    updateChrome();
    refreshIssues();
    if (!ok) reveal(r, Object.keys(r.errors)[0]);
    return ok;
  }

  function cancelEdit(r) {
    if (!r.applied) { removeRow(r); return; }                 // a new row that was never kept
    r.draft = null;
    r.errors = null;
    rowChanged(r);
    refreshIssues();
  }

  async function deleteRow(r) {
    if (saving) return;
    const n = rows.indexOf(r) + 1, name = attributeOf(r, r.st).name;
    const ok = await confirmDialog(r.saved
      ? { title: 'Delete this mapping?', confirmText: 'Delete', message: `Row ${n} (${name}) will be marked for deletion. It is deleted from the database when you click Save Changes; until then you can undo it.` }
      : { tone: 'warning', title: 'Remove this new mapping?', confirmText: 'Remove', message: `Row ${n} (${name}) has not been saved to the database. What you entered in it will be lost.` });
    if (!ok || saving || !rows.includes(r)) return;
    if (!r.saved) { removeRow(r); return; }
    r.removed = true;
    r.draft = null;
    r.errors = null;
    rowChanged(r);
    refreshIssues();
  }

  function undoDelete(r) { r.removed = false; r.errors = null; rowChanged(r); refreshIssues(); }
  function undoEdit(r) { r.st = editable(r.saved); r.errors = null; rowChanged(r); refreshIssues(); }

  function rowChanged(r) { if (r.el) paint(r); updateChrome(); }

  // ================================================================ validation (the server repeats it)
  function validate(r, s) {
    const e = {};
    if (s.attributeId == null) e.attributeId = 'Attribute Name is required.';
    else if (rows.some((o) => o !== r && o.applied && !o.removed && o.st.attributeId === s.attributeId)) e.attributeId = DUPLICATE;
    for (const k of SCOPE_KEYS) if (!s[k] || !s[k].length) e[k] = k === 'products' ? 'Select at least one product.' : k === 'bookingType' ? 'Select at least one booking type.' : `${LABEL[k]} is required.`;
    if (BILLING_KEYS.some((k) => s[k]) && LEVEL_KEYS.some((k) => s[k])) for (const k of LEVEL_KEYS) if (s[k]) e[k] = BILLING_LEVEL;
    return Object.keys(e).length ? e : null;
  }

  /** Undoing a delete or an edit can bring back an attribute another row took over: checked once more over all rows before saving. */
  function flagDuplicates() {
    const live = rows.filter((r) => r.applied && !r.removed);
    const seen = new Set(live.filter((r) => statusOf(r) === 'existing').map((r) => r.st.attributeId));
    for (const r of live.filter((x) => statusOf(x) !== 'existing')) {
      if (seen.has(r.st.attributeId)) r.errors = { attributeId: DUPLICATE };
      else seen.add(r.st.attributeId);
    }
  }

  /** The list of problems above the grid, always in step with the rows. */
  function refreshIssues(headline) {
    const list = rows.flatMap((r, i) => Object.entries(r.errors || {}).map(([f, m]) => ({ r, i, f, m })));
    issues.hidden = !list.length && !headline;
    if (issues.hidden) return list;
    issues.replaceChildren(
      h('div', { class: 'amg-issues-head' }, icon('alert-circle', 16), h('b', null, headline || `${plural(list.length, 'issue')} to fix`),
        h('button', { type: 'button', class: 'icon-btn sm', 'aria-label': 'Hide', onClick: () => { issues.hidden = true; } }, icon('x', 14))));
    if (list.length) issues.append(h('ul', null,
      list.slice(0, 6).map((x) => h('li', null, h('button', { type: 'button', class: 'amg-link', onClick: () => (x.r.removed || !COL[x.f] ? reveal(x.r) : startEdit(x.r, x.f)) },
        h('b', null, `Row ${x.i + 1}${LABEL[x.f] ? ' · ' + LABEL[x.f] : ''}`), ' — ', x.m))),
      list.length > 6 ? h('li', { class: 'muted' }, `…and ${list.length - 6} more`) : null));
    return list;
  }

  // ================================================================ Save Changes
  async function saveAll() {
    if (saving || !view) return;
    rows.forEach((r) => { r.errors = null; });                // errors of an earlier attempt are checked again
    // editors still open count too; when an untouched new row is all there is, it shows what is missing
    rows.filter(pending().length ? draftDirty : (r) => !r.applied).forEach(keepDraft);
    if (!rows.some((r) => r.errors)) flagDuplicates();
    rows.forEach((r) => { if (r.el) showErrors(r); });
    updateChrome();
    const problems = refreshIssues();
    if (problems.length) {
      toast.error(`Nothing was saved. Please correct ${plural(new Set(problems.map((x) => x.r)).size, 'row')} first.`, { title: 'Validation failed' });
      reveal(problems[0].r, problems[0].f);
      return;
    }

    const send = view.group
      ? { scope: 'GROUP', groupId: view.corporate.groupId, inserts: [], updates: [], deletes: [] }
      : { corporateId: view.corporate.id, inserts: [], updates: [], deletes: [] };
    for (const r of rows) {
      if (!r.applied) continue;                               // an untouched new row
      const s = statusOf(r);
      if (s === 'new') send.inserts.push({ key: r.key, ...r.st });
      else if (s === 'modified') send.updates.push({ key: r.key, id: r.saved.id, version: r.saved.version, ...r.st });
      else if (s === 'deleted') send.deletes.push({ key: r.key, id: r.saved.id, version: r.saved.version });
    }
    if (!send.inserts.length && !send.updates.length && !send.deletes.length) { toast.info('There are no changes to save.', { title: 'Nothing to save' }); return; }

    setSaving(true);
    try {
      const res = await api.post('/api/attribute-mapping-rules/changes', send);
      filter = 'all';
      setRows(res.rows);                                      // the list as it is in the database now; nothing is pending any more
      render();
      invalidate('attributes');
      const done = [res.created && `${res.created} added`, res.updated && `${res.updated} updated`, res.deleted && `${res.deleted} deleted`].filter(Boolean).join(', ');
      toast.success(`${done || 'The records were already up to date'}. ${view.corporate.name} now has ${plural(res.total, 'mapping')}.`, { title: 'Changes saved' });
    } catch (e) {
      // every pending change stays on the screen
      const byKey = new Map(rows.map((r) => [r.key, r]));
      for (const [k, m] of Object.entries(e.errors || {})) {
        const mm = /^rows\.([^.]+)\.(\w+)$/.exec(k);
        const r = mm && byKey.get(mm[1]);
        if (r) { r.errors = { ...r.errors, [mm[2]]: m }; if (r.el) showErrors(r); }
      }
      refreshIssues(e.status === 422 && e.errors ? null : e.message);
      toast.fromError(e);
    } finally {
      setSaving(false);
    }
  }

  function setSaving(on) {
    saving = on;
    selectCard.inert = on; body.inert = on; addTopBtn.disabled = on;
    progress.hidden = !on;
    saveBtn.setLoading(on);
    updateChrome();
  }

  // ================================================================ chrome
  function updateChrome() {
    const on = !!view;
    addTopBtn.hidden = !on || !rows.length;
    countBadge.hidden = saveBar.hidden = !on;
    ctxTitle.textContent = on ? view.corporate.name : 'Attribute Mappings';
    ctxSub.textContent = on ? (view.group ? 'Group mapping · applies to every corporate of the group' : `${view.corporate.groupName} · ${view.corporate.code}`)
      : isGroup() ? 'Choose a group to see the attributes all its corporates capture.' : 'Choose a corporate to see which attributes its bookings capture.';
    renderInherited();
    if (!on) return;
    refreshAttributes();
    const n = counts();
    countBadge.textContent = plural(n.saved, 'mapping');
    const stat = (value, label, cls) => h('span', { class: 'amg-stat' + (value ? ' ' + cls : '') }, h('b', null, String(value)), ' ' + label);
    statusText.replaceChildren(
      stat(n.saved, 'existing', ''), stat(n.new, 'new', 'new'), stat(n.modified, 'modified', 'mod'), stat(n.deleted, 'to delete', 'del'),
      h('span', { class: 'amg-total' }, saving ? `Saving ${plural(n.pending, 'change')}…` : n.pending ? plural(n.pending, 'pending change') : 'No pending changes',
        !saving && n.open ? ` · ${plural(n.open, 'row')} being edited` : ''));
    saveBar.classList.toggle('dirty', n.pending + n.open > 0);
    saveBtn.disabled = saving || !(n.pending + n.open || rows.some((r) => !r.applied));
  }

  // ================================================================ one row on screen
  function unmount(r) {
    r.controls.forEach((s) => s.close());
    r.controls = []; r.slots = {}; r.notes = {}; r.attrSel = null;
    if (r.el) { r.el.remove(); r.el = null; }
  }

  function paint(r) {
    r.controls.forEach((s) => s.close());
    r.controls = []; r.slots = {}; r.notes = {}; r.attrSel = null;
    if (!r.el) r.el = h('div', { role: 'listitem', 'data-key': r.key });
    const s = statusOf(r);
    r.el.className = `amg-row is-${s}${r.draft ? ' is-open' : ''}`;
    r.el.replaceChildren(...(r.draft ? editLayout(r) : readLayout(r, s)));
    showErrors(r);
  }

  function orderNo(r) { return h('span', { class: 'amg-no' }, String(rows.indexOf(r) + 1)); }

  /** A mapping as one line: attribute, status, where it applies and the capture rules that are on. Edited values are marked. */
  function readLayout(r, s) {
    const was = r.saved ? editable(r.saved) : null;
    const diff = s === 'modified' ? changedKeys(r.st, was) : [];
    const mark = (keys, text) => (diff.some((k) => keys.includes(k)) ? { cls: ' is-changed', title: 'Was: ' + text() } : { cls: '', title: null });
    const a = attributeOf(r, r.st);
    const ma = mark(['attributeId'], () => r.saved.attributeName);
    const mr = mark([...FLAG_KEYS, 'customInfo'], () => rulesOf(was).join(', ') || 'None');
    const rules = rulesOf(r.st);
    const text = (v) => (Array.isArray(v) ? v.join(', ') : v);
    return [
      orderNo(r),
      h('div', { class: 'amg-what' },
        h('div', { class: 'amg-attr' }, h('span', { class: 'amg-name' + ma.cls, title: ma.title || a.name }, a.name),
          a.applicable ? null : h('span', { class: 'amg-warn', 'data-tip': 'Inactive or no longer configured for this corporate' }, icon('alert', 14))),
        h('small', null, a.type,
          overrideOf(r) ? h('span', { class: 'amg-override', title: `The group maps this attribute as ${overrideOf(r)}; this corporate uses its own mapping instead.` }, `Overrides group (${overrideOf(r)})`) : null)),
      h('div', { class: 'amg-state' }, h('span', { class: 'amg-pill ' + STATUS[s].cls }, STATUS[s].label)),
      ...SCOPE_KEYS.map((k) => {
        const m = mark([k], () => text(was[k]));
        return h('div', { class: `amg-cell c-${k}`, 'data-label': LABEL[k] }, h('span', { class: 'amg-ro-text' + m.cls, title: m.title }, text(r.st[k])));
      }),
      h('div', { class: 'amg-cell amg-rules', 'data-label': 'Capture rules' }, rules.length
        ? h('ul', { class: mr.cls.trim(), title: mr.title }, rules.map((x) => h('li', { class: 'amg-rule' + (x === LABEL.mandatory ? ' key' : '') }, x)))
        : h('span', { class: 'amg-ro-text muted' + mr.cls, title: mr.title }, 'None')),
      h('div', { class: 'amg-actions' }, s === 'deleted'
        ? button('Undo', { variant: 'secondary', size: 'xs', iconName: 'undo', title: 'Keep this mapping', onClick: () => undoDelete(r) })
        : [
          s === 'modified' ? iconButton('undo', { title: 'Undo changes', size: 'sm', onClick: () => undoEdit(r) }) : null,
          rowActions({ title: 'Edit', perm: r.saved ? 'edit' : 'create', onClick: () => startEdit(r) },   // the app-wide Edit / Delete icons
            { title: 'Delete', perm: r.saved ? 'delete' : 'create', onClick: () => deleteRow(r) }),
        ]),
      h('div', { class: 'amg-row-err', hidden: true }),
    ];
  }

  /** The open editor: attribute → applies to → capture rules. */
  function editLayout(r) {
    const ed = editors(r);
    const note = (k) => (r.notes[k] = h('div', { class: 'amg-note', role: 'alert', hidden: true }));
    const box = (k, node, cls = '') => (r.slots[k] = h('div', { class: 'amg-box ' + cls }, h('label', null, LABEL[k], COL[k].req ? h('span', { class: 'req' }, '*') : null), node, note(k)));
    const part = (n, title, text, ...kids) => h('section', { class: 'amg-part' }, h('header', null, h('span', { class: 'amg-step' }, n), h('div', null, h('h4', null, title), h('p', null, text))), h('div', { class: 'amg-part-body' }, ...kids));
    return [
      h('div', { class: 'amg-edit-head' }, orderNo(r), h('b', null, r.saved ? 'Edit mapping' : 'New mapping'), h('span', { class: 'amg-hint' }, 'Goes to the database with Save Changes'),
        h('div', { class: 'spacer' }),
        h('div', { class: 'amg-actions' },
          r.applied ? null : button('Save and add another', { variant: 'soft', size: 'sm', iconName: 'plus', onClick: () => { if (saveRow(r)) addRow(); } }),
          button('Save', { variant: 'primary', size: 'sm', iconName: 'check', onClick: () => saveRow(r) }),
          button('Cancel', { variant: 'secondary', size: 'sm', onClick: () => cancelEdit(r) }))),
      part(1, 'Attribute', 'What to capture', box('attributeId', ed.attributeId)),
      part(2, 'Applies to', 'Which bookings', h('div', { class: 'amg-boxes' }, SCOPE_KEYS.map((k) => box(k, ed[k])))),
      part(3, 'Capture rules', 'How it is captured', h('div', { class: 'amg-groups' },
        RULES.map((g) => h('fieldset', { class: 'amg-group' }, h('legend', null, g.title, g.either ? h('small', null, 'one at most') : null),
          h('div', { class: 'amg-toggles' }, g.keys.map((k) => (r.slots[k] = ed[k]))), g.keys.map(note))),
        box('customInfo', ed.customInfo, 'amg-custom'))),
    ];
  }

  function editors(r) {
    const st = r.draft;
    const sel = (o) => { const s = Select(o); r.controls.push(s); return s; };
    const listOpts = (xs) => xs.map((x) => ({ value: x, label: String(x) }));
    const set = (k, v) => { st[k] = v; fieldChanged(r, k); };
    const e = {};
    r.attrSel = sel({ placeholder: 'Select attribute', searchPlaceholder: 'Search attributes…', options: attributesFor(r), emptyText: 'No unmapped attributes found', panelWidth: 380, value: st.attributeId, onChange: (v) => set('attributeId', v) });
    if (st.attributeId != null) r.attrSel.rememberLabel(st.attributeId, attributeOf(r, st).name || '#' + st.attributeId);
    e.attributeId = r.attrSel.el;
    e.appType = sel({ options: listOpts(meta.appTypes), value: st.appType, searchable: false, clearable: false, placeholder: 'App type', onChange: (v) => set('appType', v) }).el;
    // Booking Type: several can be picked, as for Product. ALL stands for every type, so it is never combined with others.
    const book = sel({ options: listOpts(meta.bookingTypes), value: st.bookingType, multiple: true, maxTags: 1, clearable: false, placeholder: 'Booking type', searchPlaceholder: 'Search…', panelWidth: 220,
      onChange: (v) => {
        const before = st.bookingType;
        let next = v;
        if (next.includes(ALL) && !before.includes(ALL)) next = [ALL];                       // picking ALL replaces the list
        else if (next.includes(ALL) && next.length > 1) next = next.filter((x) => x !== ALL); // picking a type drops ALL
        next = meta.bookingTypes.filter((p) => next.includes(p));                           // list order
        if (next.join() !== v.join()) book.setValue(next);
        set('bookingType', next);
      } });
    e.bookingType = book.el;
    const prod = sel({ options: listOpts(meta.products), value: st.products, multiple: true, maxTags: 1, clearable: false, placeholder: 'Product', searchPlaceholder: 'Search products…', panelWidth: 220,
      onChange: (v) => {
        const before = st.products;
        let next = v;
        if (next.includes(ALL) && !before.includes(ALL)) next = [ALL];                       // picking ALL replaces the list
        else if (next.includes(ALL) && next.length > 1) next = next.filter((x) => x !== ALL); // picking a product drops ALL
        next = meta.products.filter((p) => next.includes(p));                               // catalogue order
        if (next.join() !== v.join()) prod.setValue(next);
        set('products', next);
      } });
    e.products = prod.el;
    e.airportType = sel({ options: listOpts(meta.airportTypes), value: st.airportType, searchable: false, clearable: false, placeholder: 'Airport type', onChange: (v) => set('airportType', v) }).el;
    e.customInfo = sel({ options: listOpts(meta.customInfo), value: st.customInfo, searchable: false, placeholder: '—', panelWidth: 110, onChange: (v) => set('customInfo', v == null ? null : Number(v)) }).el;
    const boxes = {};
    for (const k of FLAG_KEYS) {
      const inp = boxes[k] = h('input', { type: 'checkbox', checked: st[k], 'aria-label': LABEL[k] });
      inp.addEventListener('change', () => {
        const other = EXCLUSIVE[k];
        if (inp.checked && other && st[other]) { st[other] = false; boxes[other].checked = false; }
        set(k, inp.checked);
        lockGroups();
      });
      e[k] = h('label', { class: 'amg-toggle', 'data-tip': COL[k].tip }, inp, icon('check', 13), h('span', null, LABEL[k]));
    }
    // Billing and Level are either-or: while a Billing choice is on, Level cannot be picked, and the other way round.
    function lockGroups() {
      for (const [mine, other] of [[BILLING_KEYS, LEVEL_KEYS], [LEVEL_KEYS, BILLING_KEYS]]) {
        const locked = other.some((k) => st[k]);
        for (const k of mine) {
          const off = locked && !st[k];   // a choice already on stays clickable, so an older mapping with both can be fixed
          boxes[k].disabled = off;
          e[k].classList.toggle('amg-locked', off);
          e[k].setAttribute('data-tip', off ? (mine === LEVEL_KEYS ? 'Not with Billing: clear Billable / Non Billable first' : 'Not with Level: clear PNR Wise / Pax Wise first') : COL[k].tip);
        }
      }
    }
    lockGroups();
    return e;
  }

  function fieldChanged(r, k) {
    if (r.errors) {
      delete r.errors[k];
      if (EXCLUSIVE[k]) delete r.errors[EXCLUSIVE[k]];
      if (BILLING_KEYS.includes(k) || LEVEL_KEYS.includes(k)) for (const x of LEVEL_KEYS) delete r.errors[x];
      if (!Object.keys(r.errors).length) r.errors = null;
      showErrors(r);
      refreshIssues();
    }
    updateChrome();
  }

  function showErrors(r) {
    const errs = r.errors || {};
    r.el.classList.toggle('has-err', !!r.errors);
    for (const k of Object.keys(r.slots)) {
      r.slots[k].classList.toggle('amg-invalid', !!errs[k]);
      r.notes[k].hidden = !errs[k];
      r.notes[k].textContent = errs[k] || '';
    }
    const line = r.el.querySelector('.amg-row-err');
    if (line) { line.hidden = !r.errors; line.textContent = Object.values(errs).join(' '); }
  }

  // ================================================================ guards + shortcuts
  const guard = async () => !pending().length || confirmPending('Leave this screen?');
  if (setLeaveGuard) setLeaveGuard(guard);
  const onUnload = (e) => { if (pending().length) { e.preventDefault(); e.returnValue = ''; } };
  window.addEventListener('beforeunload', onUnload);
  const onKey = (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 's' && root.offsetParent !== null && !document.querySelector('.modal-backdrop')) {
      e.preventDefault();
      if (!saveBar.hidden && !saveBtn.disabled) saveAll();
    }
  };
  document.addEventListener('keydown', onKey);
  disposers.push(() => { window.removeEventListener('beforeunload', onUnload); document.removeEventListener('keydown', onKey); if (setLeaveGuard) setLeaveGuard(null); });

  return {
    isDirty: () => pending().length > 0,
    /** console host: what would be lost when the screen is left ('' when nothing is pending) */
    pendingText() {
      if (!pending().length) return '';
      const n = counts();
      const parts = [n.new && `${n.new} new`, n.modified && `${n.modified} modified`, n.deleted && `${n.deleted} to delete`, n.open && `${n.open} still being edited`].filter(Boolean);
      return `These mappings are not saved yet: ${parts.join(', ')}. Leaving this page discards them.`;
    },
    confirmDiscard: confirmPending,
    /** called when the tab is shown again: attributes created / changed in the Create tab become available */
    async refresh() {
      if (!attrStale || !view) return;
      attrStale = false;
      const of = view;
      try {
        const d = await api.get('/api/attribute-mapping-rules/corporate-options',
          of.group ? { scope: 'GROUP', groupId: of.corporate.groupId } : { corporateId: of.corporate.id });
        if (view !== of) return;
        view.info = shapeInfo(d.attributes || []);
        refreshAttributes();
        if (!rows.length) showEmpty();
      } catch { attrStale = true; /* keep the current list; tried again next time */ }
    },
    refreshLookups() { attrStale = true; },
    dispose() { disposers.forEach((d) => d()); rows.forEach(unmount); },
  };
}
