// Dynamic Attribute Management — Create Attribute + Attribute Mapping tabs.
//   Create Attribute: dynamic form (attribute/attributeForm.js), Create / Get / Clear, the attribute listing with
//   server-side paging, filters and export, the Edit popup, the View popup and the dependency-aware Delete.
//   Attribute Mapping: attribute/mappingTab.js (lazy-mounted on first open).
import { h, icon, fmtDateTime } from '../core/dom.js?v=1';
import { api, lookups, invalidate, groupingsChanged } from '../core/api.js?v=2';
import { toast, button, iconButton, modal, badge, tabs, withLoading, openMenu, errorState, emptyState } from '../core/ui.js?v=1';
import { Select } from '../components/select.js?v=1';
import { DataTable } from '../components/datatable.js?v=1';
import { rowAction, rowActions } from '../core/rowActions.js?v=1';
import { getButton, clearButton } from '../core/getClear.js?v=1';
import { AttributeForm } from './attribute/attributeForm.js?v=16';
import { MappingTab } from './attribute/mappingTab.js?v=13';
import { DEFAULT_META, TYPE_ICON, describeText } from './attribute/rules.js?v=2';

const HEADS = {
  view: { leaf: 'View', title: 'View Attributes', sub: 'Browse, filter, edit and delete the saved attributes.', icon: 'list' },
  mapping:{ leaf: 'Mapping', title: 'Attribute Mapping', sub: 'Manage and configure attribute mappings for corporate groups.', icon: 'link' },
  create: { leaf: 'Create', title: 'Create Attribute', sub: 'Create configurable attributes, their control types and validation rules, and map them to groups and corporates.', icon: 'sliders' },
};

export default function mount(root, shell = {}) {
  const disposers = [];
  const createPane = h('div', { class: 'am-pane', hidden: true });
  const viewPane = h('div', { class: 'am-pane', hidden: true });
  const mappingPane = h('div', { class: 'am-pane', hidden: true });
  let createApi = null;       // set when the Create / View pages are first opened (they share one form + one table)
  let page = null;

  // header follows the active tab (breadcrumb · title · subtitle)
  const headIc = h('div', { class: 'am-head-ic' });
  const leaf = h('b', { 'aria-current': 'page' });
  const titleEl = h('h1');
  const subEl = h('p');
  const sep = () => h('span', { class: 'am-crumb-sep', 'aria-hidden': 'true' }, '/');
  const crumbs = h('nav', { class: 'am-crumbs', 'aria-label': 'Section' }, h('span', null, 'Configuration'), sep(), h('span', null, 'Attribute Management'), sep(), leaf);

  // page header: Create | Mapping as before. The Create tab covers the form and the records (the View / Create button in the card header switches between those two).
  const t = tabs([{ key: 'create', label: 'Create', icon: 'plus' }, { key: 'mapping', label: 'Mapping', icon: 'link' }], { active: 'create', onChange: (k) => show(k) });
  // no Back button, breadcrumb or page heading (the console's header names the screen): only the Create | Mapping tabs, on the right.
  // headIc / crumbs / titleEl / subEl are still filled by show() but not shown.
  void crumbs;
  root.append(h('div', { class: 'page-head am-head', style: 'justify-content:flex-end' }, t), createPane, viewPane, mappingPane);

  const mapping = MappingTab(mappingPane, { setLeaveGuard: shell.setLeaveGuard, onOpenCreate: () => show('create') });
  disposers.push(() => mapping.dispose());

  function show(k) {
    const hd = HEADS[k];
    headIc.replaceChildren(icon(hd.icon, 22));
    leaf.textContent = hd.leaf; titleEl.textContent = hd.title; subEl.textContent = hd.sub;
    const prev = page; page = k;
    createPane.hidden = k !== 'create';
    viewPane.hidden = k !== 'view';
    mappingPane.hidden = k !== 'mapping';
    t.set(k === 'mapping' ? 'mapping' : 'create');
    if (k !== 'mapping' && !createApi) createApi = CreateTab(createPane, viewPane, disposers, () => mapping.refreshLookups(), { showView: () => show('view'), showCreate: () => show('create') });  // lazy: first open only
    else if (k === 'view' && prev !== 'view') createApi.reload().catch(() => {});          // the records are shown fresh each time
    if (k === 'mapping') mapping.refresh();
  }
  show('create');
  const dispose = () => disposers.forEach((d) => d());
  // console host (Scripts/rp-attribute.js): text of the mapping changes that are not saved yet, '' when there are none
  dispose.pending = () => mapping.pendingText();
  return dispose;
}

/** Reference data shared by the create form and every edit popup (cached by core/api.js). */
function loadContext() {
  return Promise.all([lookups.attributeMeta(), lookups.groups(), lookups.groupings('Attribute')])
    .then(([meta, groups, groupings]) => ({ meta: { ...DEFAULT_META, ...meta }, groups, groupings }));
}

// =====================================================================
// Create Attribute tab
// =====================================================================
function CreateTab(root, viewRoot, disposers, onAttributesChanged, nav) {
  let ctxPromise = loadContext();
  let form = null;
  const filters = {};

  // ---------------------------------------------------------------- form card
  const formHost = h('div', { class: 'card-body' }, formSkeleton());
  const createBtn = button('Create', { variant: 'primary', iconName: 'plus', onClick: create, perm: 'create' });
  const clearBtn = clearButton({ onClick: () => form && form.reset() });
  [createBtn, clearBtn].forEach((b) => { b.disabled = true; });
  const formCard = h('div', { class: 'card am-card' },
    h('div', { class: 'card-head' }, h('div', { class: 'card-icon am-card-ic' }, icon('tag', 20)),
      h('div', null, h('h2', null, 'Create Attribute'), h('div', { class: 'sub' }, 'Fill in the basic information, then configure the attribute type for each set of corporates.')),
      h('div', { class: 'spacer' }), button('View', { variant: 'secondary', iconName: 'list', onClick: () => nav.showView() })),   // View page: the saved records
    formHost,
    h('div', { class: 'form-actions' }, createBtn, clearBtn, h('div', { class: 'spacer' }),
      h('span', { class: 'am-req-note' }, h('span', { class: 'req' }, '*'), ' Required fields')));

  function formSkeleton() {
    return h('div', { class: 'am-skel', role: 'status', 'aria-label': 'Loading form' },
      h('div', { class: 'am-skel-row' }, [1, 2, 3].map(() => h('div', { class: 'skeleton am-skel-field' }))),
      h('div', { class: 'skeleton am-skel-block' }));
  }

  function mountForm() {
    ctxPromise.then((ctx) => {
      form = AttributeForm(ctx, { mode: 'create', onOpenExisting: (id) => openEdit(id) });
      formHost.replaceChildren(form.el);
      [createBtn, clearBtn].forEach((b) => { b.disabled = false; });
      fillFilterOptions(ctx);
    }).catch((e) => {
      formHost.replaceChildren(errorState({ title: 'Could not load groups and attribute types', text: e.message, onRetry: () => {
        invalidate('groups'); invalidate('groupings'); invalidate('attributeMeta');
        ctxPromise = loadContext(); formHost.replaceChildren(formSkeleton()); mountForm();
      } }));
    });
  }

  // ---------------------------------------------------------------- listing filters
  const fGroup = Select({ placeholder: 'All groups', onChange: (v) => onFilterGroup(v) });
  const fCorp = Select({ placeholder: 'Select a group first', disabled: true, onChange: (v) => { setFilter('corporateId', v); } });
  const fType = Select({ placeholder: 'All attribute types', searchable: false, onChange: (v) => setFilter('attributeType', v) });
  const getFiltersBtn = getButton({ onClick: () => getRecords() });
  const resetFiltersBtn = clearButton({ onClick: resetFilters });
  const refreshBtn = iconButton('refresh', { title: 'Refresh', onClick: () => withLoading(refreshBtn, () => table.reload()).catch(toast.fromError) });
  refreshBtn.setLoading = (on) => { refreshBtn.classList.toggle('spin', !!on); refreshBtn.disabled = !!on; };
  const exportBtn = button('Export', { variant: 'secondary', size: 'sm', iconName: 'download', perm: 'download', onClick: () => openMenu(exportBtn, [
    { label: 'Export current filters' },
    { text: 'Excel workbook', hint: '.xlsx', icon: 'file-sheet', onClick: () => exportAs('xlsx') },
    { text: 'CSV file', hint: '.csv', icon: 'file', onClick: () => exportAs('csv') },
  ]) });
  const countBadge = h('span', { class: 'am-count-badge' }, '0');

  function fillFilterOptions(ctx) {
    fGroup.setOptions(ctx.groups.map((g) => ({ value: g.id, label: g.name })));
    fType.setOptions(ctx.meta.types.map((x) => ({ value: x.name, label: x.name })));
  }

  async function onFilterGroup(v, { reload = true } = {}) {
    fCorp.setValue(null);
    delete filters.corporateId;
    if (v == null) { fCorp.setOptions([]); fCorp.setDisabled(true); fCorp.setPlaceholder('Select a group first'); }
    else {
      fCorp.setPlaceholder('Loading…'); fCorp.setDisabled(true);
      try {
        const cs = await lookups.corporates(v);
        fCorp.setOptions(cs.map((c) => ({ value: c.id, label: c.name, sub: c.code })));
        fCorp.setDisabled(false); fCorp.setPlaceholder('All corporates');
      } catch (e) { toast.fromError(e); }
    }
    if (reload) setFilter('groupId', v);
  }

  /** Keeps a filter's value; Get loads the records with the filters chosen. */
  function setFilter(key, v) {
    if (v == null || v === '') delete filters[key]; else filters[key] = v;
  }

  /** Get: the saved attributes of the chosen Group / Corporate / Attribute Type. */
  async function getRecords() {
    try {
      const res = await withLoading(getFiltersBtn, () => table.setParams({ ...filters }));
      if (res) toast.success(` attribute(s) found.`, { title: 'Records loaded' });
    } catch (e) { toast.fromError(e); }
  }

  function resetFilters() {
    Object.keys(filters).forEach((k) => delete filters[k]);
    fGroup.setValue(null); fType.setValue(null); onFilterGroup(null, { reload: false });
    table.resetView({ sortBy: 'createdAt', sortDir: 'desc' }).catch(toast.fromError);
  }

  async function exportAs(format) {
    const s = table.getState();
    try {
      const name = await withLoading(exportBtn, () => api.download('/api/attributes/export', { ...filters, search: s.search, sortBy: s.sortBy, sortDir: s.sortDir, format }));
      toast.success(`Exported ${name}.`, { title: 'Export ready' });
    } catch (e) { toast.fromError(e); }
  }

  // ---------------------------------------------------------------- listing
  const table = DataTable({
    columns: [
      { key: 'id', title: 'Attribute ID', sortable: true, width: '118px', render: (r) => h('span', { class: 'am-id' }, '#' + r.id) },
      { key: 'attributeName', title: 'Attribute Name', sortable: true, render: (r) => h('div', { class: 'am-name-cell' },
        h('button', { type: 'button', class: 'am-link strong', title: 'View configuration', onClick: () => openView(r.id) }, r.attributeName),
        h('div', { class: 'am-name-tags' })) },
      { key: 'groupName', title: 'Group Name', sortable: true, render: (r) => r.groupName },
      { key: 'corporates', title: 'Corporate Name', className: 'cell-wrap', render: corpCell },
      { key: 'groupingName', title: 'Attribute Grouping Name', sortable: true, render: (r) => (r.groupingName ? h('span', { class: 'chip' }, r.groupingName) : h('span', { class: 'muted' }, '—')) },
      { key: 'attributeType', title: 'Attribute Type', sortable: true, className: 'cell-wrap', render: (r) => h('div', { class: 'am-types' },
        (r.attributeTypes || [r.attributeType]).map((x) => h('span', { class: 'am-type-chip' }, icon(TYPE_ICON[x] || 'tag', 12), x))) },
      { key: 'createdBy', title: 'Created By', sortable: true },
      { key: 'createdAt', title: 'Created Date', sortable: true, render: (r) => h('span', { class: 'nowrap' }, fmtDateTime(r.createdAt)) },
      { key: 'updatedBy', title: 'Updated By', sortable: true },
      { key: 'updatedAt', title: 'Updated Date', sortable: true, render: (r) => h('span', { class: 'nowrap' }, fmtDateTime(r.updatedAt)) },
      { key: 'actions', title: 'Actions', width: '96px', align: 'rp-act-cell',   /* align: the class of both the header and the cells */ render: (r) => {   // Edit, then Delete, on the right
        const del = rowAction('del', { title: 'Delete ' + r.attributeName, perm: 'delete' });
        del.addEventListener('click', () => remove(r, del));
        return rowActions({ title: 'Edit ' + r.attributeName, perm: 'edit', onClick: () => openEdit(r.id) }, del);
      } },
    ],
    loader: (p, signal) => api.get('/api/attributes', p, { signal }),
    sortBy: 'createdAt', sortDir: 'desc',
    maxHeight: 'max(360px, calc(100vh - 400px))',   // the records scroll inside the card: both scroll bars stay in view, the header row stays on top
    searchPlaceholder: 'Search by attribute name…',
    emptyIcon: 'tag', emptyTitle: 'No attributes yet', emptyText: 'Create your first attribute with the form above.',
    toolbarLeft: h('div', { class: 'am-list-title' }, h('h3', null, 'Attribute Records'), countBadge),
    toolbarRight: h('div', { class: 'actions-bar' }, refreshBtn, exportBtn),
    onLoaded: (res) => { countBadge.textContent = res.total.toLocaleString(); },
  });

  const filterBar = h('div', { class: 'am-filters' },
    h('div', { class: 'am-filter' }, h('label', null, 'Group'), fGroup.el),
    h('div', { class: 'am-filter' }, h('label', null, 'Corporate'), fCorp.el),
    h('div', { class: 'am-filter' }, h('label', null, 'Attribute Type'), fType.el),
    h('div', { class: 'am-filter am-filter-btn' }, getFiltersBtn, resetFiltersBtn));

  function corpCell(r) {
    if (!r.corporates || !r.corporates.length) return h('span', { class: 'muted' }, 'Not mapped');
    const shown = r.corporates.slice(0, 2).map((c) => h('span', { class: 'chip am-corp-chip', title: c }, c));
    return h('div', { class: 'am-corps', title: r.corporates.join(', ') }, shown, r.corporates.length > 2 ? badge('+' + (r.corporates.length - 2), 'blue') : null);
  }

  // ---------------------------------------------------------------- actions
  async function create() {
    if (!form) return;
    const p = form.validate();
    if (!p) return;
    try {
      // every configuration is an attribute of its own: { created: [attribute, ...], count } (one attribute: the attribute itself)
      const res = await withLoading(createBtn, () => api.post('/api/attributes', p));
      const list = Array.isArray(res && res.created) ? res.created : [res];
      const row = list[0];
      const sent = (p.attributes || []).length;
      if (sent > 1 && list.length < sent) {
        // an older server build saves only the first configuration and ignores the others: say so, and keep the form
        const saved = new Set(list.map((r) => String(r.attributeName).toLowerCase()));
        const missing = p.attributes.map((a) => a.attributeName).filter((n) => !saved.has(String(n).trim().toLowerCase()));
        toast.warning(`Only “${row.attributeName}” was created. Not saved: ${missing.map((n) => `“${n}”`).join(', ')}. The server is running an older version of the application: restart it, then remove the saved configuration and click Create again.`,
          { title: 'Not all attributes were created' });
        changed();
        await table.reload().catch(() => {});
        return;
      }
      if (p.allGroups && res && res.allGroups) {
        const names = list.map((r) => `\u201C${r.attributeName}\u201D`);
        toast.success(`${names.join(', ')} created for all groups (Group = ALL).`, { title: list.length === 1 ? 'Attribute created' : 'Attributes created' });
      } else if (list.length > 1) {
        const names = list.map((r) => `“${r.attributeName}”`);
        toast.success(`${list.length} attributes were created: ${names.slice(0, 5).join(', ')}${names.length > 5 ? ` and ${names.length - 5} more` : ''}.`, { title: 'Attributes created' });
      } else toast.success(`Attribute “${row.attributeName}” was created${row.mappings ? ` for ${row.mappings.length} corporate(s)` : ''}.`, { title: 'Attribute created' });
      changed();
      if (p.groupingName || (p.attributes || []).some((a) => a.groupingName)) groupingsChanged.notify();   // a new grouping was saved with it
      form.reset();
      Object.keys(filters).forEach((k) => delete filters[k]);
      fGroup.setValue(null); fType.setValue(null); onFilterGroup(null, { reload: false });
      await table.resetView({ sortBy: 'createdAt', sortDir: 'desc' });
      table.flash(row.id);
    } catch (e) { if (e.errors && !e.errors.dependencies) form.showErrors(e.errors); toast.fromError(e); }
  }

  function changed() { invalidate('attributes'); onAttributesChanged(); }

  async function openEdit(id) {
    let ctx, d;
    try { [ctx, d] = await Promise.all([ctxPromise, api.get('/api/attributes/' + id)]); }
    catch (e) { toast.fromError(e); return; }
    const editForm = AttributeForm(ctx, { mode: 'edit', attributeId: id, onOpenExisting: (other) => { if (String(other) !== String(id)) { m.close(); openEdit(other); } } });
    const saveBtn = button('Save Changes', { variant: 'primary', iconName: 'save', perm: 'edit', onClick: save });
    const audit = h('div', { class: 'am-audit' }, icon('clock', 13),
      `Created ${fmtDateTime(d.createdAt)} by ${d.createdBy}`, d.updatedAt ? ` · Updated ${fmtDateTime(d.updatedAt)} by ${d.updatedBy}` : '');
    const m = modal({ title: 'Edit Attribute', subtitle: `#${d.id} · ${d.attributeName}`, iconName: 'edit', size: 'xl am-modal',
      body: editForm.el, footer: [audit, h('div', { class: 'spacer' }), button('Cancel', { variant: 'secondary', onClick: () => m.close() }), saveBtn],
      onClose: () => editForm.dispose() });
    await editForm.setData(d);

    async function save() {
      const p = editForm.validate();
      if (!p) return;
      try {
        const row = await withLoading(saveBtn, () => api.put('/api/attributes/' + id, p));
        toast.success(`Attribute “${row.attributeName}” was updated.`, { title: 'Changes saved' });
        m.close();
        changed();
        if (p.groupingName) groupingsChanged.notify();
        await table.reload();
        table.flash(id);
      } catch (e) { if (e.errors && !e.errors.dependencies) editForm.showErrors(e.errors); toast.fromError(e); }
    }
  }

  async function openView(id) {
    let d;
    try { d = await api.get('/api/attributes/' + id); } catch (e) { toast.fromError(e); return; }
    const meta = (await ctxPromise.catch(() => ({ meta: DEFAULT_META }))).meta;
    const corpNames = new Map((d.mappings || []).map((x) => [String(x.corporateId), x.corporateName]));
    const body = h('div', { class: 'stack' },
      h('dl', { class: 'kv' },
        h('dt', null, 'Group Name'), h('dd', null, d.groupName || '—'),
        h('dt', null, 'Attribute Grouping Name'), h('dd', null, d.groupingName || '—'),
        h('dt', null, 'Created'), h('dd', null, `${fmtDateTime(d.createdAt)} by ${d.createdBy}`),
        h('dt', null, 'Updated'), h('dd', null, d.updatedAt ? `${fmtDateTime(d.updatedAt)} by ${d.updatedBy}` : '—')),
      d.rules.map((rule, i) => h('div', { class: 'am-view-rule' },
        h('div', { class: 'am-view-head' }, h('span', { class: 'am-row-no' }, i + 1), h('span', { class: 'am-type-chip' }, icon(TYPE_ICON[rule.attributeType] || 'tag', 12), rule.attributeType),
          h('span', { class: 'muted' }, rule.corporateIds.map((c) => corpNames.get(String(c)) || c).join(', '))),
        h('div', { class: 'am-view-body' }, h('div', { class: 'am-view-cfg' }, ruleSummary(rule, meta))))));
    const m = modal({ title: d.attributeName, subtitle: `Attribute #${d.id}`, iconName: 'tag', size: 'lg', body,
      footer: [button('Close', { variant: 'secondary', onClick: () => m.close() }), button('Edit', { variant: 'primary', iconName: 'edit', perm: 'edit', onClick: () => { m.close(); openEdit(d.id); } })] });
  }

  function ruleSummary(rule, meta) {
    const withRules = !!(meta.types || []).find((t) => t.name === rule.attributeType && t.hasValueRules);
    if (rule.attributeType === 'Text Box') return h('dl', { class: 'kv' }, h('dt', null, 'Data Type'), h('dd', null, rule.dataType || '—'),
      h('dt', null, 'Length'), h('dd', null, rule.minLength == null && rule.maxLength == null ? 'No limit' : `${rule.minLength ?? 0} – ${rule.maxLength ?? '∞'}`));
    if (rule.attributeType === 'Calendar') return h('p', { class: 'muted', style: { margin: 0 } }, 'Date picker — no further configuration.');
    if (!rule.values.length) return emptyState({ iconName: 'list', title: 'No values' });
    return h('ol', { class: 'am-view-values' }, rule.values.map((v) => h('li', null, h('b', null, v.value),
      withRules && (v.format || v.minLength != null || v.maxLength != null) ? h('span', { class: 'muted' }, ` → ${v.header ? v.header + ' · ' : ''}textbox: ${describeText({ dataType: v.format, minLength: v.minLength, maxLength: v.maxLength })}`) : null)));
  }

  async function remove(r, btn) {
    let dep;
    try {
      btn.disabled = true;
      dep = await api.get(`/api/attributes/${r.id}/dependencies`);
    } catch (e) { toast.fromError(e); return; }
    finally { btn.disabled = false; }
    if (dep.referenced) { showDependencies(r, dep.dependencies); return; }

    const yes = button('Yes, Delete', { variant: 'danger', iconName: 'trash' });
    const m = modal({ title: 'Delete attribute', iconName: 'trash', iconClass: 'danger',
      body: h('div', null,
        h('p', { class: 'am-confirm-q' }, 'Are you sure you want to delete this attribute?'),
        h('div', { class: 'am-confirm-box' }, h('b', null, r.attributeName), h('span', { class: 'muted' }, ` · ${r.groupName || ''}`),
          h('div', { class: 'muted' }, `Its ${dep.valueCount ?? 0} value(s) and ${dep.mappingCount ?? 0} corporate configuration(s) will also be removed. This cannot be undone.`))),
      footer: [button('Cancel', { variant: 'secondary', onClick: () => m.close() }), yes] });
    setTimeout(() => yes.focus(), 80);
    yes.addEventListener('click', async () => {
      try {
        await withLoading(yes, () => api.del('/api/attributes/' + r.id));
        m.close();
        toast.success(`Attribute “${r.attributeName}” was deleted.`, { title: 'Attribute deleted' });
        changed();
        table.reload();
      } catch (e) {
        m.close();
        if (e.status === 409 && e.errors && e.errors.dependencies) showDependencies(r, e.errors.dependencies);
        else toast.fromError(e);
      }
    });
  }

  /** Referenced attributes are never deleted silently: explain why. (The console has no Active / Inactive state, so there is no "Deactivate instead".) */
  function showDependencies(r, deps) {
    const m = modal({ title: 'Attribute is in use', subtitle: r.attributeName, iconName: 'alert', iconClass: 'warning',
      body: h('div', { class: 'stack' },
        h('p', { style: { margin: 0, color: 'var(--text-2)' } }, 'This attribute cannot be deleted because other records still reference it. Deleting it would remove business data.'),
        h('ul', { class: 'am-deps' }, (deps || []).map((x) => h('li', null, icon('database', 14), h('b', null, x.label || x.table), h('span', { class: 'muted' }, ` · ${Number(x.count || 0).toLocaleString()} record(s)`)))),
        h('p', { class: 'muted', style: { margin: 0 } }, 'Delete its mappings first, then delete the attribute.')),
      footer: [button('Close', { variant: 'secondary', onClick: () => m.close() })] });
  }

  mountForm();
  // Grouping Name lists the saved groupings of type Attribute; it follows every save of the Grouping screen
  disposers.push(groupingsChanged.on(() => {
    const next = loadContext();
    next.then((ctx) => { ctxPromise = next; if (form) form.setGroupings(ctx.groupings); table.reload().catch(() => {}); }).catch(() => {});
  }));
  root.append(formCard);
  viewRoot.append(h('div', { class: 'card am-card' },
    h('div', { class: 'card-head' }, h('div', { class: 'card-icon am-card-ic' }, icon('list', 20)),
      h('div', null, h('h2', null, 'Saved Attributes'), h('div', { class: 'sub' }, 'Filter, open, edit or delete the saved attributes.')),
      h('div', { class: 'spacer' }), button('Create', { variant: 'primary', iconName: 'plus', onClick: () => nav.showCreate() })),   // back to the form
    h('div', { class: 'am-list-head' }, filterBar), table.el));
  disposers.push(() => { if (form) form.dispose(); [fGroup, fCorp, fType].forEach((s) => s.close()); });
  return { reload: () => Promise.resolve(table.reload()) };
}
