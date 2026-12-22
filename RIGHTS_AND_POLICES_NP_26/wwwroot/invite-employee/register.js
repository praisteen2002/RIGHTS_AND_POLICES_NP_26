/* Public employee registration (/Invite/Register). Behaves like the Employee Creation form (employee-profile/ep.js) for the fields a
   self-registering employee fills: completion indicator, section tabs and status, inline validation with the same rules, digits-only phone
   fields, state list per country. Corporate and e-mail are locked (from the invitation). Posts JSON to /Invite/Register/Submit with the
   anti-forgery header; the server sends it to CBT. Strict CSP: no inline script or style. */
(() => {
    'use strict';
    const doc = document.documentElement;
    const THEME_KEY = 'rp-theme';   // same setting as the console and the Employee Management pages (js/site.js)

    // ------------------------------------------------------------ theme toggle (site.js only wires the app shell's button)
    const themeBtn = document.querySelector('[data-ir-theme]');
    const syncTheme = () => themeBtn?.setAttribute('aria-pressed', doc.getAttribute('data-theme') === 'dark' ? 'true' : 'false');
    syncTheme();
    themeBtn?.addEventListener('click', () => {
        const dark = doc.getAttribute('data-theme') !== 'dark';
        doc.setAttribute('data-theme', dark ? 'dark' : 'light');
        try { localStorage.setItem(THEME_KEY, dark ? 'dark' : 'light'); } catch { /* private mode: not remembered */ }
        syncTheme();
    });

    const root = document.getElementById('ir');
    const form = document.getElementById('irForm');
    if (!root || !form) return;

    const $$ = (sel, ctx = form) => [...ctx.querySelectorAll(sel)];
    const byId = id => document.getElementById(id);
    const wrap = c => c.closest('.ep-f');
    const labelOf = c => {
        if (c.dataset.label) return c.dataset.label;
        const l = c.id && form.querySelector(`label[for="${c.id}"]`);
        return l ? l.textContent.replace('*', '').trim() : (c.name || 'This field');
    };
    const active = c => !c.disabled && !c.hidden && c.type !== 'hidden' && !c.hasAttribute('data-novalidate') && !c.readOnly;

    // ------------------------------------------------------------ small behaviours of the Employee Creation form
    // Names: first letter of each word upper-case on leaving the field.
    $$('[data-name-case]').forEach(c => c.addEventListener('blur', () => {
        c.value = c.value.trim().replace(/\s+/g, ' ').replace(/(^|[\s\-'.])([a-z])/g, (m, p, ch) => p + ch.toUpperCase());
    }));
    // Phone fields: digits only.
    $$('input[type="tel"]').forEach(c => c.addEventListener('input', () => {
        const clean = c.value.replace(/\D/g, '').slice(0, parseInt(c.maxLength, 10) > 0 ? c.maxLength : 15);
        if (clean !== c.value) c.value = clean;
    }));
    // Seat priority follows its checkbox.
    $$('[data-enable-if]').forEach(s => {
        const box = byId(s.dataset.enableIf);
        const sync = () => { s.disabled = !box.checked; if (!box.checked) s.value = ''; };
        box.addEventListener('change', sync); sync();
    });

    // State: a list for countries in states.json, free text for the rest. PIN rule follows the country.
    const address = byId('irAddress');
    let states = {};
    try { states = JSON.parse(address?.dataset.states || '{}'); } catch { states = {}; }
    const countrySel = byId('AddressCountry'), stateSel = byId('AddressStateSelect'), stateText = byId('AddressStateText'), pin = byId('AddressPin');
    function syncCountry() {
        const list = states[countrySel.value];
        const keep = stateSel.disabled ? stateText.value : stateSel.value;
        if (list && list.length) {
            stateSel.replaceChildren(new Option('Select', ''), ...list.map(s => new Option(s, s)));
            stateSel.value = list.includes(keep) ? keep : '';
            stateSel.hidden = false; stateSel.disabled = false; stateText.hidden = true; stateText.disabled = true;
            stateSel.id = 'AddressStateSelect';
        } else {
            stateText.value = keep || '';
            stateText.hidden = false; stateText.disabled = false; stateSel.hidden = true; stateSel.disabled = true;
        }
        const label = form.querySelector('label[for="AddressStateSelect"], label[for="AddressStateText"]');
        if (label) label.htmlFor = stateSel.disabled ? 'AddressStateText' : 'AddressStateSelect';
        if (pin) {
            const india = countrySel.value === 'IN';
            pin.pattern = india ? pin.dataset.pinIn : pin.dataset.pinOther;
            pin.dataset.msgPattern = india ? 'Enter the 6-digit PIN code.' : 'Enter a valid postal code.';
            pin.inputMode = india ? 'numeric' : 'text';
            pin.maxLength = india ? 6 : 10;
        }
        if (touched.has(pin)) check(pin);
        progress();
    }

    // ------------------------------------------------------------ validation (the same rules and messages as Employee Creation)
    const EMAIL = /^[^@\s,;<>()]+@[^@\s,;<>()]+\.[^@\s,;<>()]{2,}$/;
    const touched = new Set();
    const today = () => { const d = new Date(); d.setHours(0, 0, 0, 0); return d; };

    function errorOf(c) {
        if (!active(c)) return null;
        const lab = labelOf(c);
        if (c.type === 'radio') {
            const group = form.querySelectorAll(`input[type="radio"][name="${c.name}"]`);
            return c.required && ![...group].some(r => r.checked) ? `${lab} is required.` : null;
        }
        const v = (c.value || '').trim();
        if (!v) return c.required ? `${lab} is required.` : null;
        if (c.pattern && !new RegExp(`^(?:${c.pattern})$`).test(v)) return c.dataset.msgPattern || `${lab} is not valid.`;
        if (c.type === 'email' && (!EMAIL.test(v) || v.length > 100)) return 'Enter a valid email address.';
        if (c.type === 'date') {
            const d = new Date(v + 'T00:00:00');
            if (isNaN(d) || (c.min && v < c.min)) return `Enter a valid ${lab.toLowerCase()}.`;
            if (c.dataset.date === 'past' && d > today()) return `${lab} cannot be in the future.`;
            if (c.id === 'DateOfBirth' && d >= today()) return 'Date of birth must be in the past.';
            if (c.dataset.after) { const other = byId(c.dataset.after); if (other?.value && v <= other.value) return c.dataset.msgAfter; }
        }
        if (c.dataset.notSame) {
            const o = byId(c.dataset.notSame);
            const dialOf = x => wrap(x)?.querySelector('.ep-phone select')?.value ?? '';
            if (o && o.value.trim() === v && dialOf(o) === dialOf(c)) return c.dataset.msgNotSame;
        }
        if (c.dataset.notSameText) {
            const o = byId(c.dataset.notSameText);
            if (o && o.value.trim().toLowerCase() === v.toLowerCase()) return c.dataset.msgNotSame;
        }
        if (c.maxLength > 0 && v.length > c.maxLength) return `${lab} can have at most ${c.maxLength} characters.`;
        return null;
    }
    function show(container, msg) {
        if (!container) return;
        container.classList.toggle('is-invalid', !!msg);
        let p = container.querySelector(':scope > .ep-err');
        if (msg) {
            if (!p) { p = document.createElement('p'); p.className = 'ep-err'; p.setAttribute('role', 'alert'); container.append(p); }
            p.textContent = msg;
        } else if (p) p.remove();
        container.querySelectorAll('input, select').forEach(x => { if (x.type !== 'hidden') x.setAttribute('aria-invalid', msg ? 'true' : 'false'); });
    }
    function check(c) { const msg = errorOf(c); show(wrap(c), msg); return !msg; }
    const fields = () => $$('input, select').filter(c => c.name || c.dataset.attr);

    form.addEventListener('focusout', e => { const c = e.target; if (c.matches?.('input, select')) { touched.add(c); check(c); sectionStatus(); } });
    form.addEventListener('change', e => {
        const c = e.target;
        if (c === countrySel) syncCountry();
        if (c.matches('input, select')) { touched.add(c); check(c); if (c.id === 'DateOfBirth' && byId('DateOfJoining').value) check(byId('DateOfJoining')); }
        if (c.id === 'MobileNumber' || c.id === 'MobileCountryCode') { const em = byId('EmergencyPhone'); if (em.value) check(em); }
        progress();
    });
    form.addEventListener('input', e => { const c = e.target; if (touched.has(c) && wrap(c)?.classList.contains('is-invalid')) check(c); progress(); });

    // ------------------------------------------------------------ completion indicator and section status
    function requiredGroups() {
        const seen = new Set(), list = [];
        fields().forEach(c => {
            if (!c.required || !active(c)) return;
            const key = c.type === 'radio' ? 'r:' + c.name : c;
            if (seen.has(key)) return;
            seen.add(key); list.push(c);
        });
        return list;
    }
    const filled = c => c.type === 'radio' ? [...form.querySelectorAll(`input[type="radio"][name="${c.name}"]`)].some(r => r.checked) : !!(c.value || '').trim();
    function progress() {
        const req = requiredGroups(), done = req.filter(c => filled(c) && !errorOf(c)).length;
        const pct = req.length ? Math.round(done * 100 / req.length) : 100;
        byId('irProgressPct').textContent = pct + '%';
        const fill = byId('irProgressFill');
        fill.classList.toggle('is-done', pct === 100);
        fill.style.width = pct + '%';   // CSSOM (allowed by the CSP; no style attribute in the markup), as ep.js does
        byId('irProgressText').textContent = `${done} of ${req.length} required fields completed`;
        sectionStatus();
    }
    function sectionStatus() {
        $$('details[data-sec]').forEach(sec => {
            const status = sec.querySelector('.ep-sec-status');
            if (!status) return;
            const req = requiredGroups().filter(c => sec.contains(c));
            const errors = $$('.ep-f.is-invalid', sec).length;
            if (errors) { status.dataset.state = 'error'; status.textContent = errors === 1 ? '1 error' : `${errors} errors`; return; }
            if (!req.length) { status.dataset.state = ''; status.textContent = sec.dataset.optionalText || 'Optional'; return; }
            const done = req.filter(c => filled(c) && !errorOf(c)).length;
            status.dataset.state = done === req.length ? 'done' : '';
            status.textContent = done === req.length ? 'Complete' : `${done} of ${req.length}`;
        });
    }

    // ------------------------------------------------------------ section tabs: scroll to a section, active tab follows scrolling
    const tabs = $$('.ep-tab');
    tabs.forEach(t => t.addEventListener('click', e => {
        const sec = byId(t.dataset.tab);
        if (!sec) return;
        e.preventDefault();
        sec.open = true;
        sec.scrollIntoView({ behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth', block: 'start' });
        sec.querySelector('summary')?.focus({ preventScroll: true });
    }));
    if ('IntersectionObserver' in window) {
        const io = new IntersectionObserver(entries => {
            entries.forEach(en => { if (en.isIntersecting) tabs.forEach(t => t.classList.toggle('is-active', t.dataset.tab === en.target.id)); });
        }, { rootMargin: '-40% 0px -55% 0px' });
        $$('details[data-sec]').forEach(s => io.observe(s));
    }

    // ------------------------------------------------------------ submit
    const saveBtn = byId('irSave'), errBox = byId('irError'), errText = byId('irErrorText'), status = byId('irStatus');
    const token = () => form.querySelector('input[name="__RequestVerificationToken"]')?.value ?? '';
    function banner(text) { errBox.hidden = !text; errText.textContent = text || ''; if (text) errBox.scrollIntoView({ block: 'center' }); }
    function focusFirstError() {
        const bad = form.querySelector('.ep-f.is-invalid');
        if (!bad) return;
        const sec = bad.closest('details'); if (sec) sec.open = true;
        bad.scrollIntoView({ block: 'center' });
        bad.querySelector('input:not([type="hidden"]):not([disabled]), select:not([disabled])')?.focus({ preventScroll: true });
    }
    function value(name) {
        const list = $$(`[name="${name}"]`).filter(c => !c.disabled);
        if (!list.length) return null;
        if (list[0].type === 'radio') return list.find(r => r.checked)?.value ?? null;
        if (list[0].type === 'checkbox') return list[0].checked;
        const v = list[0].value.trim();
        return v === '' ? null : v;
    }
    function payload() {
        const names = ['Title', 'FirstName', 'LastName', 'Gender', 'DateOfBirth', 'Nationality', 'PassengerType', 'EmployeeCode', 'DateOfJoining',
            'AlternateEmail', 'MobileCountryCode', 'MobileNumber', 'OfficeContactNumber', 'EmergencyName', 'EmergencyRelationship', 'EmergencyCountryCode',
            'EmergencyPhone', 'AddressLine1', 'AddressLandmark', 'AddressCity', 'AddressCountry', 'AddressState', 'AddressPin', 'AddressType',
            'NameConfirmationType', 'NcTitle', 'NcFirstName', 'NcLastName', 'MealPreference', 'Wheelchair', 'SeatWindow', 'SeatWindowPriority',
            'SeatMiddle', 'SeatMiddlePriority', 'SeatAisle', 'SeatAislePriority'];
        const body = {};
        names.forEach(n => { body[n] = value(n); });
        ['Wheelchair', 'SeatWindow', 'SeatMiddle', 'SeatAisle'].forEach(n => { body[n] = body[n] === true; });
        if (!body.MobileNumber) body.MobileCountryCode = null;
        if (!body.EmergencyPhone) body.EmergencyCountryCode = null;
        body.Attributes = {};
        $$('[data-attr]').forEach(s => { if (s.value) body.Attributes[s.dataset.attr] = s.value; });
        return body;
    }
    function applyServerErrors(map) {
        const unmatched = [];
        Object.entries(map || {}).forEach(([name, msg]) => {
            let container = form.querySelector(`[data-field="${name}"]`);
            if (container && !container.classList.contains('ep-f')) container = container.querySelector('.ep-f') || null;
            if (!container) { const c = $$(`[name="${name}"]`).find(x => !x.disabled) || byId(name); container = c ? wrap(c) : null; }
            if (container) show(container, msg); else unmatched.push(msg);
        });
        return unmatched;
    }

    form.addEventListener('submit', async e => {
        e.preventDefault();
        if (saveBtn.disabled) return;
        banner(null);
        let ok = true;
        fields().forEach(c => { touched.add(c); if (!check(c)) ok = false; });
        progress();
        if (!ok) { status.textContent = 'Please correct the highlighted fields.'; focusFirstError(); return; }

        saveBtn.disabled = true; saveBtn.classList.add('is-busy'); status.textContent = 'Saving your registration…';
        let res, json = null;
        try {
            res = await fetch(root.dataset.urlSubmit, {
                method: 'POST', credentials: 'same-origin',
                headers: { 'Content-Type': 'application/json', 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest', 'RequestVerificationToken': token() },
                body: JSON.stringify(payload())
            });
            json = await res.json().catch(() => null);
        } catch {
            banner('The server could not be reached. Check your connection and try again.');
        }
        saveBtn.classList.remove('is-busy');
        status.textContent = '';

        if (json?.ok) {
            form.hidden = true;
            const title = root.querySelector('.app-title'), sub = root.querySelector('.app-sub');
            if (title) title.textContent = 'You are registered';
            if (sub) sub.textContent = 'Your employee profile has been created.';
            const done = root.querySelector('[data-ir-done]');
            done.hidden = false;
            window.scrollTo({ top: 0 });
            done.focus();
            return;
        }
        saveBtn.disabled = false;
        if (!res) return;
        if (res.status === 429) { banner('Too many attempts. Please wait a minute and try again.'); return; }
        if (!json) { banner(res.status === 400 ? 'The page has expired. Reload it and try again.' : 'Your registration could not be saved right now. Please try again.'); return; }
        const unmatched = applyServerErrors(json.fields);
        sectionStatus();
        banner([json.message, ...unmatched].filter(Boolean).join(' '));
        if (json.reason) {
            // The invitation can no longer be used (expired, used, revoked): reloading shows the right screen.
            saveBtn.disabled = true;
            status.textContent = 'This invitation can no longer be used. Reload the page for details.';
        } else focusFirstError();
    });

    syncCountry();
    progress();
})();
