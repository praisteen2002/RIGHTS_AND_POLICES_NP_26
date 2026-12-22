// Attribute form shared by the Create Attribute screen and the Edit popup.
//   Create: Basic information = Group Name, Corporate (several); every configuration row = Attribute Name (autocomplete + duplicate
//           check) + Attribute Grouping Name (optional) + Attribute Type + its configuration, saved as an attribute of its own.
//   Edit:   Basic information = Group Name, Attribute Name, Attribute Grouping Name; configuration rows = Corporate(s) + Attribute Type + ...
// Console differences from the source: no "ALL" group (a group is always chosen) and no Active / Inactive switch.
import { h, icon } from '../../core/dom.js?v=1';
import { lookups } from '../../core/api.js?v=2';
import { FEATURES } from '../../core/modules.js?v=1';
import { toast, button, field, input, iconButton, confirmDialog } from '../../core/ui.js?v=1';
import { Select } from '../../components/select.js?v=1';
import { NameField } from './nameField.js?v=4';
import { TYPE_HINT, TYPE_ICON, typeOf, cleanText, validateAttribute } from './rules.js?v=2';

const numOrNull = (v) => (v === '' || v == null || Number.isNaN(+v) ? null : +v);

/**
 * ctx: { meta, groups, groupings }  (loaded once by the page)
 * mode: 'create' | 'edit'
 *
 * Create: Basic Information holds Group Name, Corporate (several, shared by every configuration) and Attribute Grouping Name; each
 *   configuration has its own Attribute Name and Attribute Type, and Create saves every configuration as an attribute of its own
 *   (payload.attributes, one submission). Error keys: corporateIds, mappings[i].attributeName, mappings[i].attributeType, ...
 * Edit: one attribute: Attribute Name in Basic Information, each configuration row maps its own corporates to a type.
 */
/** The corporate id of a whole group's attribute (stored with no corporate); the server uses the same value. */
export const WHOLE_GROUP = '*GROUP';
// Create, Group-wise: "All groups" creates the attribute as each group's own attribute, for every group (the server expands it).
export const ALL_GROUPS = '*ALL';
const WHOLE_GROUP_OPTION = { value: WHOLE_GROUP, label: 'Whole group (all corporates)', sub: 'Default for every corporate without its own' };

export function AttributeForm(ctx, { mode = 'create', attributeId = null, onOpenExisting } = {}) {
  const { meta } = ctx;
  const L = meta.limits;
  const createMode = mode === 'create';
  const rows = [];
  let baseCorporates = [];       // corporates of the selected group: [{value,label,sub}]
  let groupValue = null;         // groupId | null
  let corpLoading = false;

  // ---------------------------------------------------------------- basic information
  // Attribute For (create): Group = one attribute of the whole group, every corporate gets it unless it has its own attribute of
  // that name (the corporate's wins); Corporate = an attribute of each selected corporate. Edit: "Whole group" is one of a row's corporates.
  let scope = 'GROUP';   // Group is the default; for corporates the group is chosen first
  const forGroup = () => createMode && scope === 'GROUP';
  const allGroups = () => forGroup() && groupValue === ALL_GROUPS;
  const corporateIdsInUse = () => (createMode
    ? (forGroup() ? (groupValue != null ? [WHOLE_GROUP] : []) : corpMode === 'list' ? sharedCorp.getValue() : [])
    : [...new Set(rows.flatMap((r) => r.corporates()))]);
  // create: a configuration passes its own grouping name
  const nameScope = (grouping) => ({ allGroups: allGroups(), groupId: allGroups() ? null : groupValue, groupingName: grouping !== undefined ? grouping : (groupingSel.getValue() || null), corporateIds: corporateIdsInUse() });
  // edit: the attribute's one name; create: every configuration has its own name (ConfigRow)
  const nameField = createMode ? null : NameField({
    maxLength: L.maxNameLength, excludeId: attributeId, onOpenExisting, getScope: nameScope,
    onChange: () => f.attributeName.setError(null),
  });
  const recheckNames = () => { if (nameField) nameField.recheck(); rows.forEach((r) => r.recheckName()); };

  // create: the corporates every configuration (attribute) is created for
  let corpMode = 'none';
  const sharedCorp = createMode ? Select({ multiple: true, placeholder: 'Select a group first', maxTags: 4, disabled: true,
    onChange: () => { f.corporateIds.setError(null); recheckNames(); } }) : null;

  const groupOptions = ctx.groups.map((g) => ({ value: g.id, label: g.name, sub: g.corporateCount == null ? null : `${g.corporateCount} corporate${g.corporateCount === 1 ? '' : 's'}` }));
  const allGroupsOption = { value: ALL_GROUPS, label: 'All groups', sub: `Creates the attribute for all ${groupOptions.length} groups` };
  const groupOptionsFor = () => (createMode && meta.allGroupsSupported && forGroup() && groupOptions.length > 1 ? [allGroupsOption, ...groupOptions] : groupOptions);
  const groupSel = Select({ placeholder: 'Select group', options: groupOptionsFor(), clearable: false, onChange: (v) => onGroupChange(v) });
  // Grouping Name: an existing grouping or a new name (saved as a grouping together with the attribute). The options are
  // keyed by name, which is unique per type, so a typed name can never be mistaken for a grouping id.
  let groupings = ctx.groupings;
  const groupingOpts = (list) => list.map((g) => { const off = FEATURES.groupingSelection && !g.isActive; return { value: g.name, label: g.name, disabled: off, sub: off ? 'Inactive' : null }; });
  const groupingSel = Select({ placeholder: '--Select--', searchPlaceholder: 'Search or type a new name', options: groupingOpts(groupings),
    creatable: true, maxCreateLength: 150, createLabel: (q) => `Add “${q}” as a new grouping name`, onChange: () => { if (f.groupingId) f.groupingId.setError(null); recheckNames(); } });
  const groupingOf = (name) => (name == null ? null : groupings.find((g) => g.name.toLowerCase() === name.toLowerCase()) || null);

  const f = {
    attributeName: createMode ? null : field('Attribute Name', nameField, { required: true }),
    corporateIds: createMode ? field('Corporate', sharedCorp, { required: true }) : null,
    groupId: field('Group Name', groupSel, { required: true }),
    // create: every configuration has its own grouping name (ConfigRow)
    groupingId: createMode ? null : field('Attribute Grouping Name', groupingSel, { hint: 'Optional. Select an existing name or type a new one.' }),
  };

  const scopeBtns = createMode ? [['GROUP', 'Group', 'users'], ['CORPORATE', 'Corporate', 'building']].map(([k, label, ic]) =>
    h('button', { type: 'button', class: 'seg-btn', role: 'radio', dataset: { scope: k }, onClick: () => setScope(k) }, icon(ic, 15), label)) : [];
  const scopeField = createMode ? field('Attribute For', h('div', { class: 'seg am-scope-seg', role: 'radiogroup', 'aria-label': 'Attribute For' }, scopeBtns)) : null;
  function paintScope() {
    if (!createMode) return;
    scopeBtns.forEach((b) => { const on = b.dataset.scope === scope; b.classList.toggle('on', on); b.setAttribute('aria-checked', String(on)); });
    f.corporateIds.el.hidden = forGroup();
    basicGrid.classList.toggle('is-group', forGroup());
  }
  function setScope(k) {
    if (k === scope) return;
    scope = k;
    f.corporateIds.setError(null);
    groupSel.setOptions(groupOptionsFor());   // All groups only while Group is chosen: corporates need one group
    if (!forGroup() && groupValue === ALL_GROUPS) { groupSel.setValue(null); onGroupChange(null); }
    paintScope();
    recheckNames();
  }

  const rowsEl = h('div', { class: 'am-rows' });
  const rowsErr = h('div', { class: 'am-form-err', hidden: true }, icon('alert-circle', 14), h('span'));
  const addRowBtn = button('Add Configuration', { variant: 'soft', size: 'sm', iconName: 'plus', onClick: () => { const r = addRow(); r.focus(); } });
  // one hint for the screen: what the type of the configuration being worked on does
  const typeInfo = h('div', { class: 'am-values-help am-type-info', hidden: true, role: 'status' }, icon('info', 14), h('span'));
  let activeRow = null;
  function showTypeInfo() {
    if (!rows.includes(activeRow) || !activeRow.typeInfo()) activeRow = rows.find((x) => x.typeInfo()) || null;
    const t = activeRow && activeRow.typeInfo();
    typeInfo.hidden = !t;
    if (!t) return;
    typeInfo.lastChild.replaceChildren(...[
      rows.length > 1 ? h('b', null, `Configuration ${rows.indexOf(activeRow) + 1} · `) : null,
      h('b', null, `${t.name}: `), t.hint,
      t.others ? h('b', null, ` “${meta.othersLabel}” is appended automatically.`) : null,
    ].filter((x) => x != null));
  }

  const basicGrid = createMode ? h('div', { class: 'am-basic-grid am-two am-has-scope' }, scopeField.el, f.groupId.el, f.corporateIds.el)
    : h('div', { class: 'am-basic-grid' }, f.groupId.el, f.attributeName.el, f.groupingId.el);
  const el = h('div', { class: 'am-form' },
    h('section', { class: 'am-section' },
      h('div', { class: 'am-section-head' }, h('span', { class: 'am-step' }, '1'), h('div', null, h('h4', null, 'Basic Information'),
        h('p', null, createMode ? 'Choose the group, then Group (every corporate of it gets the attribute) or the corporates the attributes apply to. A corporate\'s own attribute of the same name overrides the group\'s.'
          : 'Name the attribute and choose where it applies. "Whole group" is the default for every corporate without its own row.'))),
      basicGrid),
    h('section', { class: 'am-section' },
      h('div', { class: 'am-section-head' }, h('span', { class: 'am-step' }, '2'),
        h('div', null, h('h4', null, 'Attribute Configuration'),
          h('p', null, createMode ? 'Each configuration creates an attribute: its name, grouping name, type and rules. Add Configuration for another attribute.'
            : 'Each row maps corporates to an attribute type and its rules.')),
        h('div', { class: 'spacer' }), addRowBtn),
      typeInfo, rowsEl, rowsErr));

  // ---------------------------------------------------------------- group → corporates
  async function onGroupChange(v, { fromLoad = false, mapped = [] } = {}) {
    groupValue = v ?? null;
    f.groupId.setError(null);
    if (v === ALL_GROUPS) baseCorporates = [];   // every group's own attribute: no corporates to pick
    else if (v != null) {
      corpLoading = true;
      refreshCorporates();
      try {
        const cs = await lookups.corporates(v);
        if (groupValue !== v) return; // changed again meanwhile
        baseCorporates = cs.map((c) => ({ value: String(c.id), label: c.name, sub: c.code }));   // ids are strings in the console
        if (!createMode) baseCorporates.unshift(WHOLE_GROUP_OPTION);                           // edit: a row may be the group's default
        // editing: corporates already mapped but no longer active stay selectable instead of being dropped silently
        for (const m of mapped) {
          if (String(m.groupId) === String(v) && !baseCorporates.some((c) => String(c.value) === String(m.corporateId))) baseCorporates.push({ value: String(m.corporateId), label: m.corporateName, sub: 'Inactive' });
        }
      } catch (e) { baseCorporates = []; toast.fromError(e); }
      finally { corpLoading = false; }
    } else baseCorporates = [];
    // incompatible corporates (another group) are dropped
    const allowed = new Set(baseCorporates.map((c) => c.value));
    if (createMode) sharedCorp.setValue(sharedCorp.getValue().filter((c) => allowed.has(c)));
    else rows.forEach((r) => r.keepCorporates(allowed));
    refreshCorporates();
    updateChrome();
    recheckNames();
  }

  /** Create: the shared Corporate list. Edit: each row gets the group's corporates; ones already used by another row are shown disabled. */
  function refreshCorporates() {
    const mode = groupValue == null ? 'none' : corpLoading ? 'loading' : 'list';
    if (createMode) {
      corpMode = mode;
      if (mode === 'list') {
        const keep = sharedCorp.getValue();
        sharedCorp.setOptions(baseCorporates); sharedCorp.setValue(keep);
        sharedCorp.setPlaceholder(baseCorporates.length ? 'Select corporates' : 'No corporates in this group');
        sharedCorp.setDisabled(!baseCorporates.length);
      } else {
        sharedCorp.setPlaceholder(mode === 'loading' ? 'Loading corporates…' : 'Select a group first'); sharedCorp.setDisabled(true);
      }
      return;
    }
    rows.forEach((r, i) => {
      if (mode !== 'list') { r.setCorporateMode(mode); return; }
      const usedElsewhere = new Map();
      rows.forEach((o, j) => { if (j !== i) o.corporates().forEach((c) => usedElsewhere.set(c, j)); });
      r.setCorporateMode('list', baseCorporates.map((c) => usedElsewhere.has(c.value)
        ? { ...c, disabled: true, sub: `Used in configuration ${usedElsewhere.get(c.value) + 1}` } : c));
    });
  }

  function updateChrome() {
    addRowBtn.disabled = rows.length >= L.maxRows;
    rows.forEach((r, i) => r.setIndex(i, rows.length > 1));
    showTypeInfo();
  }

  // ---------------------------------------------------------------- rows
  function addRow(init) {
    const r = ConfigRow(ctx, {
      onRemove: () => {
        if (rows.length === 1) { toast.warning('At least one configuration row is required.', { title: 'Action blocked' }); return; }
        rows.splice(rows.indexOf(r), 1); r.destroy(); refreshCorporates(); updateChrome(); recheckNames();
      },
      onCorporatesChange: () => { refreshCorporates(); recheckNames(); },
      onActive: () => { activeRow = r; showTypeInfo(); },
      getName: () => (nameField ? nameField.getValue() : r.nameValue()),
      // create: the configuration's own Attribute Name and Attribute Grouping Name
      ...(createMode ? { withName: true, nameScope, onOpenExisting, groupingOptions: () => groupingOpts(groupings) } : {}),
    }, init);
    rows.push(r);
    rowsEl.append(r.el);
    refreshCorporates();
    updateChrome();
    return r;
  }

  // ---------------------------------------------------------------- payload / validation
  function getPayload() {
    const grouping = groupingOf(groupingSel.getValue());
    const common = {
      groupId: allGroups() ? null : groupValue,
      allGroups: allGroups(),
      groupingId: grouping ? grouping.id : null,
      groupingName: grouping ? null : groupingSel.getValue(),   // a new name
      isActive: true,
    };
    if (!createMode) return { attributeName: nameField.getValue(), ...common, mappings: rows.map((r) => r.getPayload(false)) };
    // create: one attribute per configuration (its name and grouping name), all for the corporates chosen at the top
    const corporateIds = corporateIdsInUse();
    const attributes = rows.map((r) => {
      const g = groupingOf(r.groupingValue());
      return { attributeName: r.nameValue(), groupingId: g ? g.id : null, groupingName: g ? null : r.groupingValue(),
        mappings: [{ ...r.getPayload(false), corporateIds }] };
    });
    return { attributeName: attributes[0].attributeName, ...common, mappings: attributes[0].mappings, attributes };
  }

  /** Create: the key of an error of configuration i, checked as a one-row attribute (the server answers with the same keys). */
  function itemKey(i, key) {
    if (key === 'attributeName' || key === 'groupingId') return `mappings[${i}].${key}`;
    if (key.startsWith('mappings[0].corporateIds')) return 'corporateIds';
    if (key.startsWith('mappings[0].')) return `mappings[${i}].` + key.slice('mappings[0].'.length);
    return key;
  }

  function showErrors(errs = {}) {
    if (createMode) {
      // a plain attributeName / groupingId error (one-attribute answer) belongs to the first configuration
      for (const k of ['attributeName', 'groupingId']) if (errs[k] && !errs[`mappings[0].${k}`]) errs = { ...errs, [`mappings[0].${k}`]: errs[k] };
      f.corporateIds.setError(errs.corporateIds || null);
    } else {
      f.attributeName.setError(errs.attributeName || null);
      f.groupingId.setError(errs.groupingId || null);
    }
    f.groupId.setError(errs.groupId || null);
    rowsErr.hidden = !errs.mappings;
    rowsErr.lastChild.textContent = errs.mappings || '';
    rows.forEach((r, i) => r.showErrors(errs, i));
    const first = el.querySelector('.field.invalid .input, .field.invalid .select-control, .am-form-err:not([hidden])');
    if (first) { first.scrollIntoView({ behavior: 'smooth', block: 'center' }); if (first.focus) first.focus({ preventScroll: true }); }
    return Object.keys(errs).length > 0;
  }

  /** Client-side validation (mirrors the server). Returns the payload, or null when invalid. */
  function validate() {
    const p = getPayload();
    let errs;
    if (!createMode) {
      errs = validateAttribute(p, meta);
      if (!errs.attributeName && nameField.isDuplicate()) errs.attributeName = 'This attribute name already exists for the selected group and corporate.';
    } else {
      errs = {};
      const seen = new Set();
      p.attributes.forEach((a, i) => {
        const e = validateAttribute({ ...p, attributeName: a.attributeName, mappings: a.mappings }, meta);
        for (const [k, msg] of Object.entries(e)) { const key = itemKey(i, k); if (!(key in errs)) errs[key] = msg; }
        // the same name may be used again under another grouping name
        const n = cleanText(a.attributeName).toLowerCase();
        const same = n + '|' + cleanText(rows[i].groupingValue()).toLowerCase();
        const k = `mappings[${i}].attributeName`;
        if (n && !errs[k]) {
          if (seen.has(same)) errs[k] = 'This name is entered more than once for the same grouping name.';
          else if (rows[i].isDuplicateName()) errs[k] = 'This attribute name already exists for the selected group and corporate.';
        }
        if (n) seen.add(same);
      });
    }
    if (showErrors(errs)) {
      toast.error('Please correct the highlighted fields.', { title: 'Validation failed' });
      return null;
    }
    return p;
  }

  /** Edit popup only: loads the attribute. */
  async function setData(d) {
    if (nameField) nameField.setValue(d.attributeName);
    const gv = d.groupId ?? null;
    if (d.groupId != null) groupSel.rememberLabel(d.groupId, d.groupName);
    groupSel.setValue(gv);
    groupValue = gv;
    if (d.groupingId != null && !groupings.some((g) => String(g.id) === String(d.groupingId))) groupings = [...groupings, { id: d.groupingId, name: d.groupingName, isActive: true }];
    groupingSel.setValue(d.groupingName || null);
    rows.splice(0).forEach((r) => r.destroy());
    const rules = d.rules && d.rules.length ? d.rules : [{}];
    rules.forEach((rule) => addRow(rule));
    await onGroupChange(gv, { fromLoad: true, mapped: d.mappings || [] });
    showErrors({});
  }

  function reset() {
    if (nameField) nameField.setValue('');
    groupSel.setValue(null); groupValue = null;
    groupingSel.setValue(null);
    if (sharedCorp) sharedCorp.setValue([]);
    rows.splice(0).forEach((r) => r.destroy());
    baseCorporates = [];
    addRow();
    showErrors({});
  }

  addRow();
  paintScope();

  return {
    el, getPayload, validate, showErrors, setData, reset,
    nameValue: () => (nameField ? nameField.getValue() : rows[0].nameValue()),
    groupValue: () => groupValue,
    focus: () => (nameField ? nameField.focus() : rows[0].focus()),
    setGroupings(list) {
      // a chosen grouping follows a rename; a deleted grouping is cleared; a new (typed) name stays
      const follow = (name) => {
        const old = groupingOf(name);
        if (!old) return name;
        const now = list.find((g) => String(g.id) === String(old.id));
        return now ? now.name : null;
      };
      const keep = groupingSel.getValue();
      const rowKeep = rows.map((r) => follow(r.groupingValue()));
      const top = follow(keep);
      groupings = list;
      groupingSel.setOptions(groupingOpts(list));
      groupingSel.setValue(top);
      rows.forEach((r, i) => r.setGroupingOptions(groupingOpts(list), rowKeep[i]));
    },
    dispose() { if (nameField) nameField.close(); if (sharedCorp) sharedCorp.close(); groupSel.close(); groupingSel.close(); rows.forEach((r) => r.destroy()); },
  };
}

// =====================================================================================
// One configuration row
// =====================================================================================
function ConfigRow(ctx, hooks, init = {}) {
  const { meta } = ctx;
  const L = meta.limits;
  const st = {
    values: (init.values || []).map((v) => ({ value: v.value ?? v.text ?? '', header: v.header || null, format: v.format || null,
      minLength: v.minLength ?? '', maxLength: v.maxLength ?? '' })),
  };
  let mode = 'none';
  let valueFields = []; // [{value, format, minLength, maxLength}] field wrappers for errors

  // ---- corporate + type
  const corpSel = Select({ multiple: true, placeholder: 'Select a group first', maxTags: 3, disabled: true,
    onChange: () => { rf.corporateIds.setError(null); hooks.onCorporatesChange(); } });
  const typeSel = Select({ placeholder: 'Select attribute type', searchable: false, clearable: false,
    options: meta.types.map((t) => ({ value: t.name, label: t.name, sub: TYPE_HINT[t.name] })),
    onChange: () => { rf.attributeType.setError(null); renderDynamic(true); if (hooks.onActive) hooks.onActive(); } });

  // ---- text box configuration
  const dataSel = Select({ placeholder: 'Select data type', searchable: false, options: meta.dataTypes.map((d) => ({ value: d, label: d })), onChange: () => rf.dataType.setError(null) });
  const minIn = input({ type: 'number', placeholder: '0', min: 0, max: L.maxTextLength });
  const maxIn = input({ type: 'number', placeholder: 'e.g. 50', min: 1, max: L.maxTextLength });
  [minIn, maxIn].forEach((x) => x.addEventListener('input', () => { rf.minLength.setError(null); rf.maxLength.setError(null); }));

  // ---- values configuration
  // the value rows are generated by "Add Row" (or Enter in the field), never silently on blur
  const countIn = input({ type: 'number', placeholder: 'e.g. 3', min: 1, max: L.maxValues, onEnter: () => applyCount() });
  countIn.addEventListener('input', () => rf.numberOfValues.setError(null));
  const addValuesBtn = button('Add Row', { variant: 'navy', size: 'sm', iconName: 'plus', onClick: () => applyCount() });
  const valuesEl = h('div', { class: 'am-values' });
  const valuesErr = h('div', { class: 'am-form-err', hidden: true }, icon('alert-circle', 14), h('span'));

  // create: this configuration's own Attribute Name (autocomplete + duplicate check for the form's group, grouping and corporates)
  const nameField = hooks.withName ? NameField({ maxLength: L.maxNameLength, onOpenExisting: hooks.onOpenExisting,
    getScope: () => hooks.nameScope(groupingSel.getValue() || null),
    onChange: () => rf.attributeName.setError(null) }) : null;
  // create: this configuration's own Attribute Grouping Name (an existing grouping or a new name, optional)
  const groupingSel = hooks.withName ? Select({ placeholder: '--Select--', searchPlaceholder: 'Search or type a new name',
    options: hooks.groupingOptions(), creatable: true, maxCreateLength: 150, createLabel: (q) => `Add “${q}” as a new grouping name`,
    onChange: () => { rf.groupingId.setError(null); nameField.recheck(); } }) : null;

  const rf = {
    ...(nameField ? { attributeName: field('Attribute Name', nameField, { required: true }) } : {}),
    ...(groupingSel ? { groupingId: field('Attribute Grouping Name', groupingSel, { hint: 'Optional. Pick one or type a new name.' }) } : {}),
    corporateIds: field('Corporate', corpSel, { required: true }),
    attributeType: field('Attribute Type', typeSel, { required: true }),
    dataType: field('Data Type', dataSel, { required: true }),
    minLength: field('Minimum Length', minIn, { hint: 'Blank = no minimum' }),
    maxLength: field('Maximum Length', maxIn, { hint: 'Blank = no limit' }),
    numberOfValues: field('Number of Values', h('div', { class: 'am-count' }, countIn, addValuesBtn), { required: true }),
  };

  const indexBadge = h('span', { class: 'am-row-no' }, '1');
  const title = h('span', { class: 'am-row-title' }, 'Configuration');
  const typeChip = h('span', { class: 'am-type-chip', hidden: true });
  const removeBtn = iconButton('trash', { title: 'Remove configuration', tone: 'danger', onClick: () => hooks.onRemove() });
  const dyn = h('div', { class: 'am-dyn' });
  const el = h('div', { class: 'am-row' },
    h('div', { class: 'am-row-head' }, indexBadge, title, typeChip, h('div', { class: 'spacer' }), removeBtn),
    nameField ? h('div', { class: 'am-row-main am-three' }, rf.attributeName.el, rf.groupingId.el, rf.attributeType.el)
      : h('div', { class: 'am-row-main' }, rf.corporateIds.el, rf.attributeType.el),
    dyn);

  // ---------------------------------------------------------------- dynamic section
  function currentType() { return typeOf(meta, typeSel.getValue()); }

  function renderDynamic(animate) {
    const t = currentType();
    dyn.replaceChildren();
    typeChip.hidden = !t;
    if (t) typeChip.replaceChildren(icon(TYPE_ICON[t.name] || 'tag', 13), t.name);
    if (!t) return;   // nothing below the fields until a type is chosen
    let body;
    if (t.usesDataType || t.usesLength) {
      body = h('div', { class: 'am-grid-3' }, t.usesDataType ? rf.dataType.el : null, t.usesLength ? rf.minLength.el : null, t.usesLength ? rf.maxLength.el : null);
    } else if (t.usesValues) {
      countIn.value = st.values.length || countIn.value || '';
      body = h('div', null,
        // the type's help is shown once for the screen, at the top of Attribute Configuration (the form's type info)
        h('div', { class: 'am-values-bar' }, rf.numberOfValues.el),
        valuesErr, valuesEl);
      renderValues();
    } else {
      body = h('div', { class: 'am-calendar-note' }, h('div', { class: 'am-cal-ic' }, icon('clock', 20)),
        h('div', null, h('b', null, 'Calendar'), h('p', null, 'End users pick a date with a date picker. No data type, length or values are needed.')));
    }
    if (animate) body.classList.add('am-enter');
    dyn.append(body);
  }

  function renderValues() {
    const t = currentType();
    valuesEl.replaceChildren();
    valueFields = [];
    valuesEl.classList.toggle('with-header', !!t?.hasValueRules);
    if (!st.values.length) return;   // nothing shown until "Add Row" makes the value fields
    st.values.forEach((v, j) => valuesEl.append(t?.hasValueRules ? ruleValueRow(v, j, !!t.hasValueHeader) : simpleValueRow(v, j)));
    if (st.values.length < L.maxValues) {
      valuesEl.append(h('button', { type: 'button', class: 'am-add-one', onClick: () => { st.values.push(blankValue()); countIn.value = st.values.length; renderValues(); focusValue(st.values.length - 1); } },
        icon('plus', 14), 'Add one more value'));
    }
  }

  const blankValue = () => ({ value: '', header: null, format: null, minLength: '', maxLength: '' });

  function bindText(inp, v, key, fld) {
    inp.value = v[key] ?? '';
    inp.addEventListener('input', () => { v[key] = inp.value; fld.setError(null); valuesErr.hidden = true; });
    return inp;
  }

  function removeValue(j) {
    st.values.splice(j, 1);
    countIn.value = st.values.length || '';
    rf.numberOfValues.setError(null);
    renderValues();
  }

  function simpleValueRow(v, j) {
    const inp = input({ placeholder: `Value ${j + 1}`, maxLength: L.maxValueLength });
    inp.setAttribute('aria-label', `Value ${j + 1}`);
    const fld = field(null, inp);
    bindText(inp, v, 'value', fld);
    valueFields[j] = { value: fld };
    return h('div', { class: 'am-value' }, h('span', { class: 'am-value-no' }, j + 1), fld.el,
      iconButton('x', { title: `Remove value ${j + 1}`, size: 'sm', onClick: () => removeValue(j) }));
  }

  /** Attribute Header: dropdown of every active attribute name. A stored header that is no longer a name is still shown. */
  function attributeHeaderSelect(v, onPick) {
    const sel = Select({ placeholder: 'Loading attributes…', searchPlaceholder: 'Search attributes…', value: v.header, onChange: (x) => { v.header = x; onPick(); } });
    lookups.attributes().then((list) => {
      const names = new Map();   // the same name can exist in several groups: list it once
      for (const a of list) if (a.isActive !== false && !names.has(a.name.toLowerCase())) names.set(a.name.toLowerCase(), a.name);
      sel.setOptions([...names.values()].map((n) => ({ value: n, label: n })));
      sel.setPlaceholder(names.size ? 'Select attribute' : 'No attributes available');
    }).catch(() => sel.setPlaceholder('Could not load attributes'));
    selectsToClose.push(sel);
    return sel;
  }

  /** Dropdown Value · Attribute Header (withHeader only) · Textbox Format · Minimum Length · Maximum Length. */
  function ruleValueRow(v, j, withHeader) {
    const valIn = input({ placeholder: `Value ${j + 1}`, maxLength: L.maxValueLength });
    const fmtSel = Select({ placeholder: 'Select', searchable: false, value: v.format, options: meta.dataTypes.map((d) => ({ value: d, label: d })),
      onChange: (x) => { v.format = x; fx.format.setError(null); } });
    const minV = input({ type: 'number', placeholder: '0', min: 0, max: L.maxTextLength });
    const maxV = input({ type: 'number', placeholder: 'e.g. 20', min: 1, max: L.maxTextLength });
    const fx = {
      value: field('Dropdown Value', valIn, { required: true }),
      ...(withHeader ? { header: field('Attribute Header', attributeHeaderSelect(v, () => { fx.header.setError(null); valuesErr.hidden = true; }), { required: true }) } : {}),
      format: field('Textbox Format', fmtSel, { required: withHeader }),
      minLength: field('Minimum Length', minV),
      maxLength: field('Maximum Length', maxV),
    };
    bindText(valIn, v, 'value', fx.value);
    bindText(minV, v, 'minLength', fx.minLength);
    bindText(maxV, v, 'maxLength', fx.maxLength);
    minV.addEventListener('input', () => fx.maxLength.setError(null));
    valueFields[j] = fx;
    selectsToClose.push(fmtSel);
    return h('div', { class: 'am-hvalue' },
      h('div', { class: 'am-hvalue-head' }, h('span', { class: 'am-value-no' }, j + 1), h('b', null, `Value ${j + 1}`), h('div', { class: 'spacer' }),
        iconButton('x', { title: `Remove value ${j + 1}`, size: 'sm', onClick: () => removeValue(j) })),
      h('div', { class: 'am-hvalue-grid' + (withHeader ? ' has-header' : '') }, fx.value.el, withHeader ? fx.header.el : null, fx.format.el, fx.minLength.el, fx.maxLength.el));
  }
  const selectsToClose = [];

  function focusValue(j) {
    const box = valuesEl.querySelectorAll('.am-value, .am-hvalue')[j];
    const inp = box && box.querySelector('.select-control, input');
    if (inp) inp.focus();
  }

  /** Makes the number of value fields equal to Number of Values, keeping what was typed. */
  async function applyCount() {
    const raw = countIn.value.trim();
    const n = raw === '' ? NaN : Number(raw);
    if (!Number.isInteger(n) || n < 1 || n > L.maxValues) {
      rf.numberOfValues.setError(`Enter a whole number between 1 and ${L.maxValues}.`);
      return;
    }
    rf.numberOfValues.setError(null);
    if (n === st.values.length) return;
    if (n < st.values.length) {
      const dropped = st.values.slice(n).filter((v) => cleanText(v.value));
      if (dropped.length) {
        const ok = await confirmDialog({ tone: 'warning', title: 'Remove values?', confirmText: 'Remove',
          message: `Reducing to ${n} removes ${st.values.length - n} value field(s), including: ${dropped.slice(0, 5).map((v) => '“' + cleanText(v.value) + '”').join(', ')}${dropped.length > 5 ? '…' : ''}.` });
        if (!ok) { countIn.value = st.values.length; return; }
      }
      st.values.length = n;
      renderValues();
    } else {
      const from = st.values.length;
      while (st.values.length < n) st.values.push(blankValue());
      renderValues();
      focusValue(from);
    }
  }

  // ---------------------------------------------------------------- api
  function getPayload(all) {
    const t = currentType();
    const p = { corporateIds: all ? [] : corpSel.getValue(), attributeType: typeSel.getValue() };
    if (t?.usesDataType) p.dataType = dataSel.getValue();
    if (t?.usesLength) { p.minLength = numOrNull(minIn.value); p.maxLength = numOrNull(maxIn.value); }
    if (t?.usesValues) {
      p.numberOfValues = numOrNull(countIn.value);
      p.values = st.values.map((v) => (t.hasValueRules
        ? { value: cleanText(v.value), ...(t.hasValueHeader ? { header: v.header } : {}), format: v.format, minLength: numOrNull(v.minLength), maxLength: numOrNull(v.maxLength) }
        : { value: cleanText(v.value) }));
    } else p.values = [];
    return p;
  }

  function showErrors(errs, i) {
    const k = `mappings[${i}].`;
    for (const [key, fl] of Object.entries(rf)) fl.setError(errs[k + key] || null);
    valuesErr.hidden = !errs[k + 'values'];
    valuesErr.lastChild.textContent = errs[k + 'values'] || '';
    valueFields.forEach((fx, j) => { if (fx) for (const [key, fl] of Object.entries(fx)) fl.setError(errs[`${k}values[${j}].${key}`] || null); });
  }

  // init values
  if (init.attributeType) typeSel.setValue(init.attributeType);
  if (init.dataType) dataSel.setValue(init.dataType);
  if (init.minLength != null) minIn.value = init.minLength;
  if (init.maxLength != null) maxIn.value = init.maxLength;
  if (init.corporateIds?.length) corpSel.setValue(init.corporateIds.map(String));
  if (st.values.length) countIn.value = st.values.length;
  renderDynamic(false);
  // working in this configuration makes the screen's type hint describe its type
  el.addEventListener('focusin', () => { if (hooks.onActive) hooks.onActive(); });

  return {
    el,
    corporates: () => (mode === 'list' ? corpSel.getValue() : []),
    setCorporateMode(m, options) {
      mode = m;
      if (m === 'list') {
        const keep = corpSel.getValue();
        corpSel.setOptions(options || []); corpSel.setValue(keep); corpSel.setPlaceholder(options && options.length ? 'Select corporates' : 'No corporates in this group');
        corpSel.setDisabled(!(options && options.length));
      } else {
        corpSel.setPlaceholder(m === 'loading' ? 'Loading corporates…' : 'Select a group first'); corpSel.setDisabled(true);
      }
    },
    keepCorporates(allowed) { corpSel.setValue(corpSel.getValue().filter((v) => allowed.has(v))); },
    setIndex(i, removable) { indexBadge.textContent = i + 1; title.textContent = `Configuration ${i + 1}`; removeBtn.style.visibility = removable ? '' : 'hidden'; },
    getPayload, showErrors,
    nameValue: () => (nameField ? nameField.getValue() : ''),
    recheckName: () => { if (nameField) nameField.recheck(); },
    isDuplicateName: () => !!(nameField && nameField.isDuplicate()),
    /** the chosen type and its help, for the screen's one type hint (null = no type yet) */
    typeInfo: () => { const t = currentType(); return t ? { name: t.name, hint: TYPE_HINT[t.name] || '', others: !!t.hasOthersOption } : null; },
    groupingValue: () => (groupingSel ? groupingSel.getValue() || null : null),
    setGroupingOptions(options, value) { if (!groupingSel) return; groupingSel.setOptions(options); groupingSel.setValue(value); },
    focus: () => { el.scrollIntoView({ behavior: 'smooth', block: 'nearest' }); (nameField || corpSel).focus(); },
    destroy() { if (nameField) nameField.close(); if (groupingSel) groupingSel.close(); [corpSel, typeSel, dataSel, ...selectsToClose].forEach((s) => s.close()); el.remove(); },
  };
}
