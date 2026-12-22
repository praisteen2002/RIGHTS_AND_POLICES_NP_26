// Dynamic Attribute Management — client-side rules. They mirror the server (Services/AttributeCatalog.cs and
// AttributesController.Validate) so users get instant feedback; the server always re-validates everything.

export const ALL = 'ALL'; // Group / Corporate = ALL

/** Fallback used until /api/attributes/meta has loaded (same content as the server catalogue). */
export const DEFAULT_META = {
  types: [
    { id: 1, name: 'Text Box', usesDataType: true, usesLength: true, usesValues: false, minValues: 0 },
    { id: 2, name: 'Dropdown', usesValues: true, minValues: 1 },
    { id: 3, name: 'Radio', usesValues: true, minValues: 2 },
    { id: 4, name: 'Check Box', usesValues: true, minValues: 1 },
    { id: 5, name: 'Dropdown with Others', usesValues: true, hasOthersOption: true, minValues: 1 },
    { id: 6, name: 'Calendar', minValues: 0 },
    // hasValueRules = every value carries its own textbox format / length rules
    { id: 7, name: 'Dropdown with Predefined Values', usesValues: true, hasValueRules: true, minValues: 1 },
    // hasValueHeader = every value also has an attribute header (picked from the attribute names); header and format are required
    { id: 8, name: 'Dropdown with TextBox Header', usesValues: true, hasValueRules: true, hasValueHeader: true, minValues: 1 },
  ],
  dataTypes: ['Numeric', 'AlphaNumeric', 'Alphabet', 'Email', 'No Restriction', 'Numeric With Special Character',
    'AlphaNumeric With Special Character', 'Alphabet With Special Character'],
  limits: { maxNameLength: 150, maxValueLength: 200, maxHeaderLength: 150, maxValues: 100, maxRows: 50, maxTextLength: 4000 },
  othersLabel: 'Others',
};

export const TYPE_ICON = {
  'Text Box': 'edit', Dropdown: 'chev-down', Radio: 'check-circle', 'Check Box': 'check', 'Dropdown with Others': 'plus',
  Calendar: 'clock', 'Dropdown with Predefined Values': 'list', 'Dropdown with TextBox Header': 'layers',
};

export const TYPE_HINT = {
  'Text Box': 'Free text, restricted by data type and length.',
  Dropdown: 'Users pick one of the values you configure.',
  Radio: 'Users choose exactly one option (at least 2 options).',
  'Check Box': 'Users may tick several options.',
  'Dropdown with Others': 'Your values plus an “Others” option that opens a textbox.',
  Calendar: 'Users pick a date with a date picker. Nothing else to configure.',
  'Dropdown with Predefined Values': 'Users pick one of the predefined values you add here.',
  'Dropdown with TextBox Header': 'Each option opens its own textbox with a format and length rules.',
};

export const typeOf = (meta, name) => (meta.types || []).find((t) => t.name === name) || null;

export const cleanText = (s) => (s == null ? '' : String(s).replace(/\s+/g, ' ').trim());

const NAME_RX = /^[\p{L}\p{N}][\p{L}\p{N} _\-.&()/']*$/u;
const EMAIL_RX = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const DATA_RX = {
  Numeric: [/^\d+$/, 'digits only'],
  AlphaNumeric: [/^[\p{L}\p{N} ]+$/u, 'letters and digits only'],
  Alphabet: [/^[\p{L} ]+$/u, 'letters only'],
  Email: [EMAIL_RX, 'a valid email address'],
  'Numeric With Special Character': [/^[^\p{L}]+$/u, 'digits and special characters only (no letters)'],
  'Alphabet With Special Character': [/^[^\p{N}]+$/u, 'letters and special characters only (no digits)'],
};

/** Validates a value typed by an end user. Returns an error message or null. */
export function validateText(value, { dataType, minLength, maxLength, required } = {}) {
  const s = value == null ? '' : String(value);
  if (!s.trim()) return required ? 'This field is required.' : null;
  if (minLength != null && s.length < minLength) return `Enter at least ${minLength} character${minLength === 1 ? '' : 's'}.`;
  if (maxLength != null && s.length > maxLength) return `Enter at most ${maxLength} character${maxLength === 1 ? '' : 's'}.`;
  const rule = DATA_RX[dataType];
  if (rule && !rule[0].test(s)) return `Must be ${rule[1]}.`;
  return null;
}

/** Placeholder text describing what a textbox accepts. */
export function describeText({ dataType, minLength, maxLength }) {
  const parts = [dataType || 'No Restriction'];
  if (minLength != null && maxLength != null) parts.push(`${minLength}–${maxLength} chars`);
  else if (minLength != null) parts.push(`min ${minLength} chars`);
  else if (maxLength != null) parts.push(`max ${maxLength} chars`);
  return parts.join(' · ');
}

const num = (v) => (v === '' || v == null || Number.isNaN(+v) ? null : +v);

function lengthErrors(errs, p, min, max, limit) {
  if (min != null && (!Number.isInteger(min) || min < 0 || min > limit)) errs[p + 'minLength'] = `0 – ${limit}`;
  if (max != null && (!Number.isInteger(max) || max < 1 || max > limit)) errs[p + 'maxLength'] = `1 – ${limit}`;
  if (min != null && max != null && !errs[p + 'minLength'] && !errs[p + 'maxLength'] && min > max) errs[p + 'maxLength'] = 'Must be ≥ Minimum Length.';
}

/**
 * Validates a create/update payload. Error keys match the server's:
 * attributeName, groupId, mappings, mappings[i].corporateIds, mappings[i].values[j].value, …
 */
export function validateAttribute(p, meta) {
  const errs = {};
  const L = meta.limits || DEFAULT_META.limits;
  const name = cleanText(p.attributeName);
  if (!name) errs.attributeName = 'Attribute Name is required.';
  else if (name.length > L.maxNameLength) errs.attributeName = `Attribute Name must not exceed ${L.maxNameLength} characters.`;
  else if (!NAME_RX.test(name)) errs.attributeName = "Start with a letter or digit; use letters, digits, spaces and _ - . & ( ) / ' only.";
  if (!p.groupId && !p.allGroups) errs.groupId = 'Group Name is required.';   // All groups: the server creates it for every group
  if (!p.mappings.length) errs.mappings = 'Add at least one configuration row.';

  const usedBy = new Map();
  const pool = new Map();
  p.mappings.forEach((m, i) => {
    const k = `mappings[${i}].`;
    if (!m.corporateIds.length) errs[k + 'corporateIds'] = 'Select at least one corporate.';
    for (const c of m.corporateIds) {
      if (usedBy.has(c)) { errs[k + 'corporateIds'] = `A corporate can appear in only one row (already in row ${usedBy.get(c) + 1}).`; break; }
      usedBy.set(c, i);
    }
    const t = typeOf(meta, m.attributeType);
    if (!m.attributeType) { errs[k + 'attributeType'] = 'Attribute Type is required.'; return; }
    if (!t) { errs[k + 'attributeType'] = 'Unknown attribute type.'; return; }
    if (t.usesDataType && !m.dataType) errs[k + 'dataType'] = 'Data Type is required.';
    if (t.usesLength) lengthErrors(errs, k, num(m.minLength), num(m.maxLength), L.maxTextLength);
    if (!t.usesValues) return;

    const vals = m.values || [];
    if (m.numberOfValues != null && m.numberOfValues !== vals.length) errs[k + 'numberOfValues'] = 'Click “Add Row” to generate the value fields.';
    else if (vals.length < (t.minValues || 1)) errs[k + 'numberOfValues'] = `${t.name} needs at least ${t.minValues || 1} value${(t.minValues || 1) === 1 ? '' : 's'}.`;
    else if (vals.length > L.maxValues) errs[k + 'numberOfValues'] = `A maximum of ${L.maxValues} values is allowed.`;
    const seen = new Set();
    vals.forEach((v, j) => {
      const vk = `${k}values[${j}].`;
      const text = cleanText(v.value);
      if (!text) errs[vk + 'value'] = 'Required.';
      else if (text.length > L.maxValueLength) errs[vk + 'value'] = `Max ${L.maxValueLength} characters.`;
      else if (seen.has(text.toLowerCase())) errs[vk + 'value'] = 'Duplicate value.';
      else if (t.hasOthersOption && text.toLowerCase() === (meta.othersLabel || 'Others').toLowerCase()) errs[vk + 'value'] = '“Others” is added automatically.';
      seen.add(text.toLowerCase());
      if (t.hasValueRules) {
        if (t.hasValueHeader && !cleanText(v.header)) errs[vk + 'header'] = 'Required.';
        if (t.hasValueHeader && !v.format) errs[vk + 'format'] = 'Required.';
        lengthErrors(errs, vk, num(v.minLength), num(v.maxLength), L.maxTextLength);
      }
      if (text) {
        const key = [t.hasValueHeader ? cleanText(v.header).toLowerCase() : null, ...(t.hasValueRules ? [v.format, num(v.minLength), num(v.maxLength)] : [null, null, null])].join('|');
        const known = pool.get(text.toLowerCase());
        if (known != null && known !== key) errs[k + 'values'] = `Value “${text}” is configured differently in another row.`;
        else pool.set(text.toLowerCase(), key);
      }
    });
  });
  return errs;
}
