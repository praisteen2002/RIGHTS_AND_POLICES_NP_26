// Attribute Name: free-text input with a searchable suggestion list of existing attribute names (debounced,
// server-side, top matches only) and a live duplicate check for the selected group and corporates.
import { h, icon, debounce, placeFloating, overlayRoot } from '../../core/dom.js?v=1';
import { api } from '../../core/api.js?v=2';
import { cleanText } from './rules.js?v=1';

/**
 * getScope() → { groupId: number|null, allGroups: bool, corporateIds: number[] }   (the group and corporates currently selected in the form)
 * excludeId  → attribute being edited (ignored by the duplicate check)
 * onOpenExisting(id) → "Edit existing" link of a duplicate
 */
export function NameField({ maxLength = 150, getScope, excludeId = null, onOpenExisting, onChange } = {}) {
  const inp = h('input', { class: 'input', type: 'text', maxlength: maxLength, placeholder: 'Type a new name or pick an existing one',
    autocomplete: 'off', spellcheck: 'false', role: 'combobox', 'aria-autocomplete': 'list', 'aria-expanded': 'false' });
  const spinner = h('span', { class: 'am-name-spin', hidden: true });
  const wrap = h('div', { class: 'am-name' }, icon('search', 16, 'am-name-ic'), inp, spinner);
  const status = h('div', { class: 'am-name-status', 'aria-live': 'polite' });
  const list = h('div', { class: 'select-panel am-suggest', role: 'listbox' });
  const el = h('div', { class: 'am-name-field' }, wrap, status);

  let items = [], active = -1, open = false, reqId = 0, checkId = 0, typed = false;
  let state = { available: null, conflicts: [], scopeKnown: false };

  // ---------------------------------------------------------------- suggestions
  // suggestions only for what is chosen: the group (Attribute For: Group) or the selected corporates (Attribute For: Corporate)
  let waitFor = null;
  const suggest = debounce(async () => {
    const q = cleanText(inp.value);
    const my = ++reqId;
    const scope = getScope ? getScope() : {};
    const corps = scope.corporateIds || [];
    waitFor = scope.groupId == null ? 'Select a Group Name first to see its attribute names.'
      : !corps.length ? 'Select the Corporate first to see its attribute names.' : null;
    if (waitFor) { items = []; render(); return; }
    spinner.hidden = false;
    try {
      const res = await api.get('/api/attributes/names', { search: q || null, take: 12, groupId: scope.groupId, corporateIds: corps.join(',') });
      if (my !== reqId) return;
      items = res.filter((r) => excludeId == null || String(r.id) !== String(excludeId));
      active = -1;
      render();
    } catch { if (my === reqId) { items = []; render(); } }
    finally { if (my === reqId) spinner.hidden = true; }
  }, 250);

  function render() {
    // a late (debounced) response must not open the list after focus has moved on
    if (document.activeElement !== inp) { close(); return; }
    list.replaceChildren();
    const q = cleanText(inp.value);
    if (waitFor) {
      list.append(h('div', { class: 'select-empty' }, icon('info', 14), ' ' + waitFor));
      list._names = [];
      openPanel();
      return;
    }
    if (!items.length) {
      // the "new name" hint only makes sense while the user is typing a name
      if (!q || !typed) { close(); return; }
      list.append(h('div', { class: 'select-empty' }, icon('plus', 14), ` “${q}” is a new attribute name`));
    }
    // one row per name (a name may exist in several groups)
    const byName = new Map();
    for (const it of items) { const k = it.name.toLowerCase(); if (!byName.has(k)) byName.set(k, []); byName.get(k).push(it); }
    [...byName.values()].forEach((group, i) => {
      const first = group[0];
      const row = h('div', { class: 'select-option' + (i === active ? ' active' : ''), role: 'option' },
        h('div', { class: 'opt-main' }, highlight(first.name, q),
          h('small', null, group.map((g) => {
            const where = g.corporates && g.corporates.length ? g.corporates.slice(0, 3).join(', ') + (g.corporates.length > 3 ? ` +${g.corporates.length - 3} more` : '') : g.groupName;
            return `${where} · ${g.attributeType}${g.isActive === false ? ' (inactive)' : ''}`;
          }).join('  |  '))),
        icon('arrow-right', 14));
      row.addEventListener('mousedown', (e) => { e.preventDefault(); choose(first.name); });
      list.append(row);
    });
    list._names = [...byName.values()].map((g) => g[0].name);
    openPanel();
  }

  function highlight(text, q) {
    if (!q) return text;
    const i = text.toLowerCase().indexOf(q.toLowerCase());
    if (i < 0) return text;
    return h('span', null, text.slice(0, i), h('mark', null, text.slice(i, i + q.length)), text.slice(i + q.length));
  }

  function choose(name) {
    inp.value = name;
    close();
    changed();
  }

  function openPanel() {
    if (!open) { overlayRoot().append(list); open = true; inp.setAttribute('aria-expanded', 'true'); document.addEventListener('mousedown', onDoc, true); window.addEventListener('scroll', reposition, true); }
    reposition();
  }
  function reposition() { if (open) placeFloating(list, inp, { width: Math.max(inp.offsetWidth, 260) }); }
  function close() {
    if (!open) return;
    open = false; list.remove(); inp.setAttribute('aria-expanded', 'false');
    document.removeEventListener('mousedown', onDoc, true); window.removeEventListener('scroll', reposition, true);
  }
  const onDoc = (e) => { if (!list.contains(e.target) && e.target !== inp) close(); };

  inp.addEventListener('focus', () => suggest());
  inp.addEventListener('input', () => { typed = true; suggest(); changed(); });
  // option rows use mousedown+preventDefault, so focus stays put while picking one
  inp.addEventListener('blur', () => { close(); const c = cleanText(inp.value); if (c !== inp.value) { inp.value = c; changed(); } });
  inp.addEventListener('keydown', (e) => {
    const names = list._names || [];
    if (e.key === 'ArrowDown' && open) { e.preventDefault(); active = Math.min(names.length - 1, active + 1); paintActive(); }
    else if (e.key === 'ArrowUp' && open) { e.preventDefault(); active = Math.max(0, active - 1); paintActive(); }
    else if (e.key === 'Enter' && open && active >= 0 && names[active]) { e.preventDefault(); choose(names[active]); }
    else if (e.key === 'Escape' && open) { e.stopPropagation(); close(); }
    else if (e.key === 'Tab') close();
  });
  function paintActive() { [...list.querySelectorAll('.select-option')].forEach((o, i) => { o.classList.toggle('active', i === active); if (i === active) o.scrollIntoView({ block: 'nearest' }); }); }

  // ---------------------------------------------------------------- duplicate check
  const runCheck = debounce(async () => {
    const name = cleanText(inp.value);
    const my = ++checkId;
    if (!name) { state = { available: null, conflicts: [], scopeKnown: false }; paintStatus(); return; }
    const scope = getScope ? getScope() : {};
    const scopeKnown = !!(scope.allGroups || (scope.groupId && scope.corporateIds.length));
    paintStatus('checking');
    try {
      const res = await api.get('/api/attributes/check-name', { name, groupId: scope.allGroups ? 'ALL' : scope.groupId,
        corporateIds: scope.allGroups ? null : scope.corporateIds.join(','), excludeId, groupingName: scope.groupingName });   // the console also compares the grouping
      if (my !== checkId) return;
      state = { available: res.available, conflicts: res.conflicts || [], scopeKnown, message: res.message };
      paintStatus();
    } catch { if (my === checkId) { state = { available: null, conflicts: [], scopeKnown }; paintStatus(); } }
  }, 400);

  function paintStatus(mode) {
    status.className = 'am-name-status';
    status.replaceChildren();
    if (mode === 'checking') { status.classList.add('muted'); status.append(h('span', { class: 'am-dot-spin' }), 'Checking availability…'); return; }
    if (state.available == null) return;
    if (state.available) {
      status.classList.add('ok');
      status.append(icon('check-circle', 14), state.scopeKnown ? 'Name is available for this group and corporate.' : 'New attribute name.');
      return;
    }
    const used = [...new Set(state.conflicts.map((c) => (c.groupId == null ? 'ALL groups' : [c.groupName, ...(c.corporates || [])].join(' · '))))].join(', ');
    if (!state.scopeKnown) {
      status.classList.add('info');
      status.append(icon('info', 14), `Already used in: ${used}. Choose a different group or corporate to reuse the name.`);
    } else {
      status.classList.add('bad');
      const existing = state.conflicts[0] && state.conflicts[0].attributeName;
      const same = existing && existing !== cleanText(inp.value) ? ` as “${existing}”` : '';   // names match without their spaces
      status.append(icon('alert-circle', 14), `Duplicate — already exists${same} for ${used}.`);
    }
    if (onOpenExisting && state.conflicts[0]) {
      status.append(h('button', { type: 'button', class: 'am-link', onClick: () => onOpenExisting(state.conflicts[0].id) }, 'Edit existing'));
    }
  }

  function changed() { runCheck(); if (onChange) onChange(inp.value); }

  return {
    el, input: inp,
    getValue: () => cleanText(inp.value),
    setValue(v, { check = false } = {}) { inp.value = v || ''; typed = false; close(); state = { available: null, conflicts: [], scopeKnown: false }; paintStatus(); if (check) runCheck(); },
    /** re-run the duplicate check after the group or corporates changed (the previous result no longer applies) */
    recheck: () => { if (cleanText(inp.value)) { checkId++; state = { available: null, conflicts: [], scopeKnown: false }; paintStatus(); runCheck(); } },
    /** true when the last completed check found a duplicate in the selected scope */
    isDuplicate: () => state.available === false && state.scopeKnown,
    focus: () => inp.focus(),
    close,
  };
}
