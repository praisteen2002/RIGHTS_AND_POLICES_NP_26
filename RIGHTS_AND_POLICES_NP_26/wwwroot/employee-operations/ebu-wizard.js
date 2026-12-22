/*! Employee Bulk Upload — upload wizard (/EmployeeOperations/BulkUpload, and the preview / results of Update and Transfer Employee).
 *  Ported from ProfileCreationRBT wwwroot/js/employee-bulk-upload.js. Differences from the source:
 *   - no Bootstrap: own toasts, a native <dialog> for the confirmation, scoped CSS (employee-operations.css);
 *   - strict CSP: settings come from #ebuConfig[data-config], the anti-forgery token from the page's hidden input
 *     (sent as header RequestVerificationToken on every POST), no inline handlers or style attributes;
 *   - the upload always goes through the server's batch endpoints (StartUpload / SubmitBatch / CancelUpload / GetUploadResults);
 *     the source's browser-side mock simulation, mock history and CSV exports are not ported;
 *   - Undo, Revalidate, jump-to-error and the error report are visible in the preview toolbar (hidden in the source).
 *  All values from Excel / the server are rendered with textContent (never innerHTML).
 */
(() => {
    'use strict';

    const root = document.getElementById('ebuRoot');
    const configEl = document.getElementById('ebuConfig');
    if (!root || !configEl) return;

    const config = JSON.parse(configEl.dataset.config || '{}');
    const tokenInput = root.querySelector('input[name="__RequestVerificationToken"]');
    const csrf = () => (tokenInput ? tokenInput.value : '');
    const base = '/EmployeeOperations/';
    const $ = (sel, scope = root) => scope.querySelector(sel);
    const $$ = (sel, scope = root) => [...scope.querySelectorAll(sel)];
    const bulk = !!$('#corporateCombo');     // Employee Bulk Upload page (its own Configure & Upload step)

    // ---------------------------------------------------------------- utilities
    function el(tag, props = {}, ...children) {
        const node = document.createElement(tag);
        for (const [k, v] of Object.entries(props)) {
            if (v === undefined || v === null || v === false) continue;
            if (k === 'class') node.className = v;
            else if (k === 'text') node.textContent = v;
            else if (k.startsWith('on')) node.addEventListener(k.slice(2), v);
            else node.setAttribute(k, v === true ? '' : v);
        }
        for (const c of children.flat()) if (c !== null && c !== undefined && c !== false) node.append(c instanceof Node ? c : document.createTextNode(String(c)));
        return node;
    }
    function icon(name, cls = '') {
        const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
        svg.setAttribute('class', `ic ${cls}`.trim());
        svg.setAttribute('aria-hidden', 'true');
        const use = document.createElementNS('http://www.w3.org/2000/svg', 'use');
        use.setAttribute('href', `#i-${name}`);
        svg.append(use);
        return svg;
    }
    const debounce = (fn, ms) => { let t; return (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms); }; };
    const fmtBytes = b => b < 1024 ? `${b} B` : b < 1048576 ? `${(b / 1024).toFixed(1)} KB` : `${(b / 1048576).toFixed(2)} MB`;
    const fmtNum = n => Number(n ?? 0).toLocaleString();
    const fmtSecs = s => s < 60 ? `${Math.round(s)}s` : `${Math.floor(s / 60)}m ${Math.round(s % 60)}s`;
    const sevIcon = s => s === 2 ? 'error' : s === 1 ? 'alert' : 'info';

    // Toasts (the source used Bootstrap toasts).
    function toast(message, kind = 'info') {
        const host = $('#toastHost');
        if (!host) return;
        const close = el('button', { type: 'button', class: 'ebu-close', 'aria-label': 'Close' }, icon('x'));
        const t = el('div', { class: `ebu-toast ebu-toast-${kind}`, role: kind === 'error' ? 'alert' : 'status' },
            icon(kind === 'error' ? 'error' : kind === 'success' ? 'check' : 'info', kind === 'error' ? 'text-danger' : kind === 'success' ? 'text-success' : 'text-primary'),
            el('span', { class: 'ebu-toast-text', text: message }), close);
        let timer = 0;
        const dismiss = () => { clearTimeout(timer); t.classList.add('is-leaving'); setTimeout(() => t.remove(), 200); };
        close.addEventListener('click', dismiss);
        t.addEventListener('mouseenter', () => clearTimeout(timer));
        t.addEventListener('mouseleave', () => { timer = setTimeout(dismiss, 2500); });
        host.append(t);
        while (host.children.length > 4) host.firstElementChild.remove();
        timer = setTimeout(dismiss, kind === 'error' ? 7000 : 4500);
    }

    function showAlert(message, kind = 'err', extra = null) {
        const box = $('#globalAlert');
        if (!box) { toast(message, 'error'); return; }
        box.replaceChildren(icon(kind === 'err' ? 'error' : 'info'), el('div', {}, message, extra));
        box.className = `ebu-alert ebu-alert-${kind}`;
        if (!box.closest('[hidden]')) box.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
        else toast(message, 'error');
    }
    const hideAlert = () => $('#globalAlert')?.classList.add('d-none');

    class ApiError extends Error { constructor(msg, code, status, ref) { super(msg); this.code = code; this.status = status; this.ref = ref; } }

    async function api(action, { method = 'GET', query, body, signal } = {}) {
        const qs = query ? '?' + new URLSearchParams(Object.entries(query).filter(([, v]) => v !== undefined && v !== null && v !== '')) : '';
        const headers = { 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest' };
        if (method !== 'GET') headers['RequestVerificationToken'] = csrf();
        if (body) headers['Content-Type'] = 'application/json';
        let res;
        try {
            res = await fetch(base + action + qs, { method, signal, credentials: 'same-origin', headers, body: body ? JSON.stringify(body) : undefined });
        } catch (e) {
            if (e.name === 'AbortError') throw e;
            throw new ApiError('The server could not be reached. Check your connection and try again.', 'NETWORK', 0);
        }
        return handleEnvelope(res.status, await res.json().catch(() => null));
    }

    // Response envelope: { success, data, error: { code, message, correlationId } }.
    function handleEnvelope(status, json) {
        if (status === 401) {
            showAlert('Your session has expired. ', 'err', el('a', { href: '/Session', text: 'Sign in again' }));
            throw new ApiError('Your session has expired. Please sign in again.', 'SESSION_EXPIRED', 401);
        }
        if (!json) throw new ApiError(status === 429 ? 'Too many requests. Please wait a moment.'
            : status === 400 ? 'The request was rejected. Reload the page and try again.'
            : status === 403 ? 'You do not have access to this action.' : 'Unexpected server response.', 'BAD_RESPONSE', status);
        if (!json.success) {
            const err = json.error ?? {};
            const ref = err.correlationId ?? null;
            throw new ApiError((err.message ?? 'The request failed.') + (ref && status >= 500 ? ` (Reference: ${ref})` : ''), err.code, status, ref);
        }
        return json.data;
    }

    // File download (sample workbook, error report): fetched as a blob and only saved when the server returns a real .xlsx.
    const XLSX_MIME = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    async function download(action, query, fallbackName) {
        let res;
        try {
            res = await fetch(base + action + '?' + new URLSearchParams(Object.entries(query).filter(([, v]) => v !== undefined && v !== null && v !== '')),
                { credentials: 'same-origin', headers: { 'Accept': `${XLSX_MIME}, application/json`, 'X-Requested-With': 'XMLHttpRequest' } });
        } catch { throw new ApiError('The server could not be reached. Check your connection and try again.', 'NETWORK', 0); }
        const type = res.headers.get('Content-Type') ?? '';
        if (!res.ok || res.redirected || !type.includes(XLSX_MIME)) {
            if (type.includes('application/json')) handleEnvelope(res.status, await res.json().catch(() => null));
            if (res.status === 401 || res.redirected) handleEnvelope(401, null);
            throw new ApiError('The file could not be downloaded. Please try again.', 'DOWNLOAD_FAILED', res.status);
        }
        const blob = await res.blob();
        if (!blob.size) throw new ApiError('The file could not be downloaded. Please try again.', 'DOWNLOAD_FAILED', res.status);
        const cd = res.headers.get('Content-Disposition') ?? '';
        const m = /filename\*=UTF-8''([^;]+)/i.exec(cd) ?? /filename="?([^";]+)"?/i.exec(cd);
        let name = fallbackName;
        if (m) { try { name = decodeURIComponent(m[1]); } catch { name = m[1]; } }
        const href = URL.createObjectURL(blob);
        const a = el('a', { href, download: name, class: 'd-none' });
        root.append(a); a.click(); a.remove();
        setTimeout(() => URL.revokeObjectURL(href), 1000);
    }

    // ---------------------------------------------------------------- state
    const state = {
        step: 2, group: null, corporate: null, details: null, category: 'EH',
        file: null, upload: null, submitted: false, submitting: false,
        preview: { page: 1, pageSize: 25, filter: 'all', search: '', sort: null, desc: false },
        hiddenCols: new Set(), selectedRow: null, lastRows: [], counts: {}, edits: 0,
        results: null, resultsPage: 1, origin: null
    };
    const categoryInfo = code => config.categories.find(c => c.code === code)
        ?? { code, title: code, description: '', sheet: '', identifier: '', instructions: [], resetsApprovers: false };

    // ---------------------------------------------------------------- stepper
    // Internal steps 2, 4, 5 are shown as 1–3 (Configure & Upload, Validate & Preview, Results).
    const stepNames = ['', 'Configure & Upload', 'Configure & Upload', 'Validate & Preview', 'Results'];
    const stepDisplay = { 2: 1, 3: 1, 4: 2, 5: 3 };
    function maxReachable() {
        if (state.submitted) return 5;
        if (state.upload && state.upload.summary.total > 0 && state.upload.header?.isValid !== false && state.upload.state !== 'Failed') return 4;
        return 2;
    }
    function goTo(step) {
        if (state.submitting && step !== 5) { toast('Navigation is disabled while the upload is running.'); return; }
        // Update / Transfer Employee: "Configure & Upload" is the module's own card.
        if (step === 2 && state.origin) { closeOperation(); return; }
        if (step > maxReachable()) return;
        if (state.submitted && step < 5 && !state.resultsDone) return;
        state.step = step;
        $$('.ebu-stage').forEach(s => s.classList.toggle('d-none', Number(s.dataset.stage) !== step));
        renderStepper();
        hideAlert();
        if (step === 2) renderCategory();
        if (step === 4) loadPreview();
        window.scrollTo({ top: 0, behavior: 'smooth' });
    }
    function renderStepper() {
        const reach = maxReachable();
        $$('#stepper li').forEach(li => {
            const n = Number(li.dataset.step);
            li.classList.toggle('is-active', n === state.step);
            li.classList.toggle('is-done', !!(n < state.step || (n === 5 && state.resultsDone)));
            const btn = $('button', li);
            btn.disabled = n > reach || (state.submitting && n !== 5) || (state.submitted && n < 5);
            if (n === state.step) btn.setAttribute('aria-current', 'step'); else btn.removeAttribute('aria-current');
        });
        const c = $('#stepperCompact');
        if (!c) return;
        const bar = el('span');
        c.replaceChildren(el('span', { class: 'txt', text: `Step ${stepDisplay[state.step]} of 3` }), el('div', { class: 'bar' }, bar), el('span', { class: 'txt', text: stepNames[state.step - 1] }));
        bar.style.width = `${Math.round(stepDisplay[state.step] * 100 / 3)}%`;
    }
    $$('#stepper li').forEach(li => $('button', li).addEventListener('click', () => goTo(Number(li.dataset.step))));
    root.addEventListener('click', e => {
        const next = e.target.closest('[data-next]');
        const prev = e.target.closest('[data-prev]');
        if (next && !next.disabled) goTo(Number(next.dataset.next));
        if (prev) goTo(Number(prev.dataset.prev));
    });

    // ---------------------------------------------------------------- combobox
    class Combobox {
        // search (optional): async term → items. Then nothing is listed up front; each term of 2+ characters is asked for (server search).
        constructor(host, { id, placeholder, onSelect, search }) {
            this.root = host; this.items = []; this.filtered = []; this.value = null; this.active = -1; this.onSelect = onSelect; this.error = null; this.term = '';
            this.search = search; this.selectedItem = null; this.seq = 0; this.ctrl = null;
            this.input = el('input', { type: 'text', id, autocomplete: 'off', role: 'combobox', 'aria-expanded': 'false', 'aria-autocomplete': 'list', 'aria-controls': `${id}List`, placeholder, spellcheck: 'false' });
            this.spinner = el('span', { class: 'spinner-border spinner-border-sm d-none', role: 'status', 'aria-label': 'Loading' });
            this.clearBtn = el('button', { type: 'button', class: 'd-none', title: 'Clear selection', 'aria-label': 'Clear selection' }, icon('x'));
            const toggle = el('button', { type: 'button', tabindex: '-1', 'aria-label': 'Show options' }, icon('chevron-down'));
            this.list = el('ul', { class: 'ebu-combo-list', role: 'listbox', id: `${id}List` });
            host.replaceChildren(el('div', { class: 'ebu-combo-field' }, icon('search'), this.input, el('div', { class: 'ebu-combo-actions' }, this.spinner, this.clearBtn, toggle)), this.list);

            this.input.addEventListener('focus', () => this.open());
            if (this.search) {
                const run = debounce(() => this.remote(this.input.value.trim()), 300);
                this.input.addEventListener('input', () => {
                    this.ctrl?.abort(); this.seq++; this.spinner.classList.add('d-none');
                    if (this.value !== null) {   // typing again drops the chosen corporate
                        this.value = null; this.selectedItem = null; this.clearBtn.classList.add('d-none'); this.onSelect(null);
                    }
                    const t = this.input.value.trim();
                    this.items = []; this.filtered = []; this.active = -1; this.term = t.toLowerCase();
                    if (t.length < 2) { this.renderMessage('Type at least 2 characters of the corporate name.'); this.open(); return; }
                    run();
                });
            } else this.input.addEventListener('input', debounce(() => { this.filter(this.input.value); this.open(); }, 80));
            this.input.addEventListener('keydown', e => this.key(e));
            this.input.addEventListener('blur', () => setTimeout(() => this.close(true), 120));
            toggle.addEventListener('click', () => { this.input.focus(); this.root.classList.contains('open') ? this.close() : this.open(); });
            this.clearBtn.addEventListener('click', () => { this.select(null); this.input.focus(); });
            this.list.addEventListener('mousedown', e => e.preventDefault());
            this.list.addEventListener('click', e => { const li = e.target.closest('li[data-value]'); if (li) this.select(li.dataset.value); });
        }
        setItems(items) { this.items = items; this.error = null; this.filter(''); }
        async remote(term) {
            if (term.length < 2 || term !== this.input.value.trim()) return;
            this.ctrl = new AbortController();
            const mine = ++this.seq;
            this.spinner.classList.remove('d-none'); this.renderMessage('Searching…'); this.open();
            try {
                const items = await this.search(term, this.ctrl.signal);
                if (mine !== this.seq) return;
                this.items = items; this.error = null; this.filter(term);
                if (!items.length) this.renderMessage(`No corporates match "${term}".`);
            } catch (e) { if (e.name !== 'AbortError' && mine === this.seq) this.renderMessage(e.message || 'Corporates could not be searched right now.'); }
            finally { if (mine === this.seq) this.spinner.classList.add('d-none'); }
        }
        setLoading(on) { this.spinner.classList.toggle('d-none', !on); if (on) this.renderMessage('Loading…'); }
        setDisabled(on, placeholder) { this.input.disabled = on; if (placeholder) this.input.placeholder = placeholder; }
        setError(msg) { this.error = msg; if (msg) this.renderMessage(msg); }
        filter(text) {
            const t = text.trim().toLowerCase();
            this.term = t;
            this.filtered = t ? this.items.filter(i => i.label.toLowerCase().includes(t) || (i.sub ?? '').toLowerCase().includes(t)) : this.items;
            this.active = this.filtered.length ? 0 : -1;
            this.render();
        }
        renderMessage(msg) { this.list.replaceChildren(el('li', { class: 'ebu-combo-empty', text: msg })); }
        render() {
            if (this.error) return this.renderMessage(this.error);
            if (!this.filtered.length) return this.renderMessage(this.items.length ? 'No matches found' : 'No options available');
            this.list.replaceChildren(...this.filtered.map((item, i) => el('li', { role: 'option', id: `${this.input.id}-opt-${i}`, 'data-value': item.value, 'aria-selected': String(item.value === this.value), class: i === this.active ? 'active' : '' },
                el('span', {}, this.highlight(item.label), item.sub ? el('div', { class: 'sub', text: item.sub }) : null),
                item.badge ? el('span', { class: 'ebu-badge mock', text: item.badge }) : null)));
            if (this.active >= 0) this.input.setAttribute('aria-activedescendant', `${this.input.id}-opt-${this.active}`);
            else this.input.removeAttribute('aria-activedescendant');
        }
        highlight(label) {
            if (!this.term) return label;
            const i = label.toLowerCase().indexOf(this.term);
            if (i < 0) return label;
            const frag = document.createDocumentFragment();
            frag.append(label.slice(0, i), el('mark', { text: label.slice(i, i + this.term.length) }), label.slice(i + this.term.length));
            return frag;
        }
        key(e) {
            const n = this.filtered.length;
            if (e.key === 'ArrowDown') { e.preventDefault(); this.open(); this.active = n ? (this.active + 1) % n : -1; this.render(); this.scrollActive(); }
            else if (e.key === 'ArrowUp') { e.preventDefault(); this.open(); this.active = n ? (this.active - 1 + n) % n : -1; this.render(); this.scrollActive(); }
            else if (e.key === 'Enter') { if (this.root.classList.contains('open') && this.active >= 0) { e.preventDefault(); this.select(this.filtered[this.active].value); } }
            else if (e.key === 'Escape') { this.close(true); }
        }
        scrollActive() { this.list.children[this.active]?.scrollIntoView({ block: 'nearest' }); }
        open() {
            if (this.input.disabled) return;
            if (this.search && !this.items.length && !this.list.querySelector('.ebu-combo-empty')) this.renderMessage('Type at least 2 characters of the corporate name.');
            this.root.classList.add('open'); this.input.setAttribute('aria-expanded', 'true');
        }
        close(restore) {
            this.root.classList.remove('open'); this.input.setAttribute('aria-expanded', 'false');
            if (restore && this.search) { this.input.value = this.selectedItem ? this.selectedItem.label : this.input.value; return; }   // typed text stays until a choice
            if (restore) { const sel = this.items.find(i => i.value === this.value); this.input.value = sel ? sel.label : ''; this.filter(''); }
        }
        select(value, silent = false) {
            const changed = value !== this.value;
            this.value = value;
            const sel = this.items.find(i => i.value === value) ?? (this.selectedItem?.value === value ? this.selectedItem : undefined);
            this.selectedItem = sel ?? null;
            this.input.value = sel ? sel.label : '';
            this.clearBtn.classList.toggle('d-none', !sel);
            this.close(); this.filter('');
            if (changed && !silent) this.onSelect(sel ?? null);
        }
    }

    // ---------------------------------------------------------------- Employee Bulk Upload, step 1: organization, category, file
    let corpCombo = null, drop = null, fileInput = null, uploadXhr = null;
    let corpAbort = null, detailAbort = null;
    const orgFields = { corporate: ['#corporateCombo', 'Please select a corporate.'] };

    // Inline required-field validation for Corporate (the Group is taken from the chosen corporate, not asked).
    function setFieldError(key, on) {
        const [sel, msg] = orgFields[key], combo = $(sel), input = combo.querySelector('input');
        combo.classList.toggle('is-invalid', on);
        input?.setAttribute('aria-invalid', on ? 'true' : 'false');
        let err = combo.nextElementSibling?.classList.contains('ebu-field-error') ? combo.nextElementSibling : null;
        if (on && !err) { err = el('div', { class: 'ebu-field-error', id: `${key}Error`, role: 'alert' }, icon('alert'), el('span', { text: msg })); combo.after(err); input?.setAttribute('aria-describedby', err.id); }
        if (!on && err) { err.remove(); input?.removeAttribute('aria-describedby'); }
    }
    function requireOrg() {
        const missing = ['corporate'].filter(k => !state[k]);
        missing.forEach(k => setFieldError(k, true));
        if (!missing.length) return true;
        const combo = $(orgFields[missing[0]][0]);
        combo.scrollIntoView({ behavior: 'smooth', block: 'center' });
        combo.querySelector('input:not(:disabled)')?.focus({ preventScroll: true });
        return false;
    }

    // Corporate search: nothing is loaded up front; each search of 2+ characters reads CBT (SearchCorporates → usp_RP_EbuCorporates @Search).
    // Each result carries its own group (used for the table entry, not shown as a field).
    async function searchCorporates(term, signal) {
        const list = await api('SearchCorporates', { query: { q: term }, signal });
        return list.map(c => ({ value: c.clientCode, label: c.clientName, sub: [c.clientCode, c.groupName, c.branchName].filter(Boolean).join(' · '), badge: c.isMock ? 'MOCK' : null, raw: c }));
    }

    async function onCorporateSelected(item) {
        state.corporate = item?.raw ?? null; state.details = null;
        // The group is not asked: it comes from the corporate (the server also reads it from the corporate record).
        state.group = state.corporate ? { groupId: state.corporate.groupId, groupName: state.corporate.groupName } : null;
        if (item) setFieldError('corporate', false);
        clearUpload(true);
        renderOrgInfo();
        detailAbort?.abort();
        if (!item) return;
        detailAbort = new AbortController();
        const requested = item.value;
        $('#corpLoading').classList.remove('d-none');
        try {
            const details = await api('GetCorporateDetails', { query: { clientCode: requested }, signal: detailAbort.signal });
            if (state.corporate?.clientCode !== requested) return; // stale response
            state.details = details;
            renderOrgInfo();
        } catch (e) { if (e.name !== 'AbortError' && e.code !== 'SESSION_EXPIRED') showAlert(e.message); }
        finally { $('#corpLoading').classList.add('d-none'); }
    }

    function dlRow(dl, label, value) { if (value) dl.append(el('dt', { text: label }), el('dd', { text: value })); }
    function renderOrgInfo() {
        if (!bulk) return;
        const g = state.group, c = state.corporate, d = state.details;
        $('#groupInfoCol').classList.toggle('d-none', !g);
        $('#corporateInfoCol').classList.toggle('d-none', !c);
        renderCategory();
        const gi = $('#groupInfo'); gi.replaceChildren();
        if (g) { dlRow(gi, 'Group', g.groupName); dlRow(gi, 'Group ID', g.groupId); }
        const ci = $('#corporateInfo'); ci.replaceChildren();
        const ri = $('#referenceInfo'); ri.replaceChildren();
        if (!c) return;
        dlRow(ci, 'Corporate', c.clientName); dlRow(ci, 'Client code', c.clientCode);
        dlRow(ci, 'Internal code', c.internalCode); dlRow(ci, 'Customer ID', c.customerId);
        dlRow(ci, 'Branch', c.branchName ? `${c.branchName}${c.branchId ? ` (${c.branchId})` : ''}` : null); dlRow(ci, 'City code', c.branchCityCode);
        if (!d) return;
        if (d.referenceAvailable) {
            const chips = el('div', { class: 'ebu-chips' },
                ...(d.hierarchyLevels ?? []).map(l => el('span', { class: 'ebu-chip', title: (l.sampleItems ?? []).map(s => `${s.code} – ${s.name}`).join('\n') }, icon('sitemap'), `${l.name} · ${l.itemCount} codes`)),
                el('span', { class: 'ebu-chip' }, icon('user'), `${fmtNum(d.existingEmployeeCount)} existing employees`),
                ...(d.emailDomains ?? []).map(x => el('span', { class: 'ebu-chip' }, '@' + x)));
            const m = d.masterCodes;
            if (m) {
                chips.append(...[['Org units', m.orgUnits], ['Grades', m.grades], ['Products', m.products]].map(([k, n]) => el('span', { class: 'ebu-chip' }, `${k} · ${n}`)));
                // Org units / grades matter only when employees are created (E, EH); products for every type except H.
                const createsEmployees = state.category === 'E' || state.category === 'EH';
                if (((!m.orgUnits || !m.grades) && createsEmployees) || (!m.products && state.category !== 'H' && state.category !== 'HM'))
                    ri.append(el('div', { class: 'ebu-alert ebu-alert-warn mb-2' }, icon('alert'), el('span', { text: d.referenceMessage ?? 'Some employee master codes of this corporate are missing.' })));
            }
            ri.append(chips);
        } else {
            ri.append(el('div', { class: 'ebu-alert ebu-alert-warn mb-0' }, icon('alert'), el('span', { text: d.referenceMessage ?? 'Reference information is unavailable.' })));
        }
        if (d.isMock) ri.append(el('div', { class: 'ebu-hint', text: 'Synthetic mock corporate — not real corporate data.' }));
    }

    const fieldLabels = {
        EmailId: 'Email ID', Title: 'Title', FirstName: 'First Name', LastName: 'Last Name', MobileNo: 'Mobile No.',
        EmployeeCode: 'Employee Code', BookingType: 'Booking Type', PassengerType: 'Passenger Type', LevelCode: 'Level Code',
        'PW1.Products': 'Product Wise 1st', Hierarchy: 'Hierarchy', Name: 'Name', Code: 'Code'
    };
    // Hierarchy Master (HM) is not migrated: never group-wide.
    const hmGroupWide = () => false;
    function selectCategory(code) {
        if (code !== state.category) clearUpload(true);
        state.category = code;
        renderOrgInfo();     // also re-renders the categories; the master-code warning depends on the type
    }
    function renderCategory() {
        if (!bulk) return;
        const grid = $('#categoryGrid');
        $$('.ebu-category', grid).forEach(c => {
            const on = c.dataset.category === state.category;
            c.setAttribute('aria-checked', String(on)); c.tabIndex = on ? 0 : -1;
        });
        const info = categoryInfo(state.category);
        $('#categoryInstructions').replaceChildren(...info.instructions.map(t => el('li', { text: t })));
        const req = [...((config.mandatoryFields ?? {})[info.code] ?? [])];
        if (info.code === 'EH' || info.code === 'H') req.push('Hierarchy levels');
        $('#categoryMandatory').replaceChildren(...(req.length ? req.map(f => el('span', { class: 'ebu-chip req', text: fieldLabels[f] ?? f })) : [el('span', { class: 'ebu-muted small', text: 'No mandatory fields configured.' })]));
        $('#categorySheet').textContent = info.sheet;
        $('#categoryIdentifier').textContent = info.identifier;
        $('#sampleCorpName').textContent = state.corporate?.clientName ?? 'the selected corporate';
        $('#downloadSample').href = state.corporate ? `${base}DownloadSampleFormat?clientCode=${encodeURIComponent(state.corporate.clientCode)}&category=${encodeURIComponent(state.category)}` : '#';
    }

    function initBulk() {
        corpCombo = new Combobox($('#corporateCombo'), { id: 'corporateInput', placeholder: 'Type a corporate name to search…', onSelect: onCorporateSelected, search: searchCorporates });

        const grid = $('#categoryGrid');
        grid.addEventListener('click', e => { const b = e.target.closest('.ebu-category'); if (b) selectCategory(b.dataset.category); });
        grid.addEventListener('keydown', e => {
            if (!['ArrowRight', 'ArrowDown', 'ArrowLeft', 'ArrowUp'].includes(e.key)) return;
            e.preventDefault();
            const cards = $$('.ebu-category', grid);
            const i = cards.findIndex(c => c.dataset.category === state.category);
            const next = cards[(i + (e.key === 'ArrowRight' || e.key === 'ArrowDown' ? 1 : -1) + cards.length) % cards.length];
            selectCategory(next.dataset.category); next.focus();
        });

        // Sample download: validated, fetched as a blob and only saved when the server returns a real .xlsx.
        let sampleBusy = false;
        $('#downloadSample').addEventListener('click', async e => {
            e.preventDefault();
            if (!requireOrg()) return;
            if (!state.category) { toast('Please select an Upload Type before downloading the sample format.', 'error'); return; }
            if (sampleBusy) return;
            sampleBusy = true;
            const link = e.currentTarget;
            link.classList.add('disabled'); link.setAttribute('aria-disabled', 'true');
            try {
                await download('DownloadSampleFormat', { clientCode: state.corporate.clientCode, category: state.category },
                    `EmployeeBulkUpload_${state.corporate.clientCode}_${state.category}.xlsx`);
            } catch (err) {
                if (err.code !== 'SESSION_EXPIRED') toast(err.code === 'DOWNLOAD_FAILED' ? 'The sample format could not be downloaded. Please try again.' : err.message, 'error');
            } finally {
                sampleBusy = false;
                link.classList.remove('disabled'); link.removeAttribute('aria-disabled');
            }
        });

        drop = $('#dropZone'); fileInput = $('#fileInput');
        drop.addEventListener('click', () => { if (requireOrg()) fileInput.click(); });
        drop.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); if (requireOrg()) fileInput.click(); } });
        ['dragenter', 'dragover'].forEach(ev => drop.addEventListener(ev, e => { e.preventDefault(); drop.classList.add('dragover'); }));
        ['dragleave', 'drop'].forEach(ev => drop.addEventListener(ev, e => { e.preventDefault(); drop.classList.remove('dragover'); }));
        drop.addEventListener('drop', e => { const files = e.dataTransfer.files; if (files.length > 1) toast('Please drop one workbook at a time.'); if (files[0]) handleFile(files[0]); });
        fileInput.addEventListener('change', () => { if (fileInput.files[0]) handleFile(fileInput.files[0]); fileInput.value = ''; });
        $('#replaceFile').addEventListener('click', () => fileInput.click());
        $('#removeFile').addEventListener('click', () => clearUpload(false));
    }

    function handleFile(file) {
        const ext = file.name.split('.').pop().toLowerCase();
        if (!['xls', 'xlsx'].includes(ext)) { toast('Only .xls and .xlsx workbooks are supported.', 'error'); return; }
        if (file.size === 0) { toast('The selected file is empty.', 'error'); return; }
        if (file.size > config.maxUploadSizeMB * 1048576) { toast(`The file is larger than ${config.maxUploadSizeMB} MB.`, 'error'); return; }
        if (!requireOrg()) return;
        clearUpload(true);
        state.file = file;
        drop.classList.add('d-none');
        $('#fileCard').classList.remove('d-none');
        $('#fileName').textContent = file.name;
        $('#fileMeta').textContent = `${fmtBytes(file.size)} · ${ext.toUpperCase()} workbook · ${categoryInfo(state.category).title}`;
        setFileProgress(0, 'Uploading…');
        uploadFile(file);
    }

    function setFileProgress(pct, status, kind) {
        $('#fileProgress').style.width = `${pct}%`;
        const wrap = $('#fileProgressWrap');
        wrap.setAttribute('aria-valuenow', String(pct));
        wrap.classList.toggle('ok', kind === 'ok'); wrap.classList.toggle('err', kind === 'err');
        const st = $('#fileStatus');
        st.className = `small mt-1 ${kind === 'err' ? 'text-danger' : kind === 'ok' ? 'text-success' : 'ebu-muted'}`;
        st.textContent = status;
    }

    function uploadFile(file) {
        const fd = new FormData();
        fd.append('file', file);
        fd.append('clientCode', state.corporate.clientCode);
        fd.append('category', state.category);
        const xhr = uploadXhr = new XMLHttpRequest();
        xhr.open('POST', base + 'UploadExcel');
        xhr.setRequestHeader('RequestVerificationToken', csrf());
        xhr.setRequestHeader('X-Requested-With', 'XMLHttpRequest');
        xhr.setRequestHeader('Accept', 'application/json');
        xhr.upload.onprogress = e => { if (e.lengthComputable) setFileProgress(Math.round(e.loaded / e.total * 70), `Uploading… ${Math.round(e.loaded / e.total * 100)}%`); };
        xhr.upload.onload = () => setFileProgress(80, 'Reading and validating records…');
        xhr.onerror = () => { if (xhr === uploadXhr) setFileProgress(100, 'The server could not be reached.', 'err'); };
        xhr.onload = () => {
            if (xhr !== uploadXhr) return;
            let json = null; try { json = JSON.parse(xhr.responseText); } catch { /* not JSON */ }
            try { onUploaded(handleEnvelope(xhr.status, json)); }
            catch (e) { setFileProgress(100, e.message, 'err'); }
        };
        xhr.send(fd);
    }

    function onUploaded(session) {
        state.upload = session;
        state.preview = { ...state.preview, page: 1, filter: 'all', search: '', sort: null, desc: false };
        state.edits = 0; state.selectedRow = null;
        $('#previewSearch').value = '';
        setFilterUi('all');
        renderFileIssues(session);
        renderHeaderReport(session.header);
        const ok = session.state === 'Ready';
        const s = session.summary;
        setFileProgress(100, ok
            ? `${fmtNum(s.total)} records read · ${fmtNum(s.invalid)} with errors · ${fmtNum(s.warnings)} with warnings`
            : (session.stateMessage ?? 'The workbook could not be processed.'), ok ? 'ok' : 'err');
        $('#toPreview').disabled = !ok;
        renderStepper();
        if (ok) { toast('Workbook validated. Opening the preview…', 'success'); setTimeout(() => { if (state.upload === session && state.step === 2) goTo(4); }, 650); }
    }

    function issueNode(i, actions) {
        return el('div', { class: `ebu-issue sev-${i.severity}` }, icon(sevIcon(i.severity)),
            el('div', {},
                i.columnName || i.columnLetter ? el('div', { class: 'ebu-issue-col', text: [i.columnLetter, i.columnName].filter(Boolean).join(' · ') }) : null,
                el('div', { text: i.message }),
                i.suggestion ? el('div', { class: 'ebu-issue-sugg', text: i.suggestion }) : null,
                actions));
    }

    function renderFileIssues(session) {
        $('#fileIssues').replaceChildren(...(session.fileIssues ?? []).map(i => issueNode(i)));
    }

    function renderHeaderReport(h) {
        const host = $('#headerReport');
        host.replaceChildren();
        host.classList.toggle('d-none', !h);
        if (!h) return;
        const problems = (h.columns ?? []).filter(c => c.status !== 'Match' && c.status !== 'BlankExpected');
        host.append(el('div', { class: `ebu-alert ${h.isValid ? 'ebu-alert-ok' : 'ebu-alert-err'}` }, icon(h.isValid ? 'check' : 'error'),
            el('div', {}, el('strong', { text: h.isValid ? 'Column headers match the sample format.' : 'Column headers do not match the sample format.' }),
                el('div', { class: 'small', text: `Worksheet read: "${h.actualSheet ?? '–'}" (expected "${h.expectedSheet}"). ${problems.length} column difference(s).` }))));
        if (h.suggestedOffset !== null && h.suggestedOffset !== undefined) {
            const btn = el('button', { type: 'button', class: 'btn btn-primary btn-sm' }, icon('wand'), 'Read with this correction');
            btn.addEventListener('click', async () => {
                btn.disabled = true;
                try { onUploaded(await api('ApplyHeaderCorrection', { method: 'POST', body: { uploadId: state.upload.uploadId } })); }
                catch (e) { toast(e.message, 'error'); btn.disabled = false; }
            });
            host.append(el('div', { class: 'ebu-alert ebu-alert-info' }, icon('wand'), el('div', {}, el('div', { text: h.suggestedOffsetDescription }), el('div', { class: 'mt-2' }, btn))));
        }
        if (problems.length) {
            const statusBadge = s => el('span', { class: `ebu-badge ${s === 'FormatDifference' ? 'info' : s === 'Unexpected' ? 'warn' : 'err'}`, text: s.replace(/([a-z])([A-Z])/g, '$1 $2') });
            host.append(el('details', { class: 'ebu-help-block', open: !h.isValid }, el('summary', { text: 'Expected vs. actual headers' }),
                el('div', { class: 'ebu-header-scroll' }, el('table', { class: 'ebu-header-table' },
                    el('thead', {}, el('tr', {}, el('th', { text: 'Col' }), el('th', { text: 'Expected' }), el('th', { text: 'Found in your file' }), el('th', { text: 'Status' }), el('th', { text: 'Note' }))),
                    el('tbody', {}, ...problems.map(c => el('tr', {}, el('td', { text: c.letter }), el('td', { text: c.expected }), el('td', { text: c.actual ?? '(empty)' }), el('td', {}, statusBadge(c.status)), el('td', { text: c.note ?? '' }))))))));
        }
    }

    function resetServerUpload(upload) {
        if (upload) api('ResetUpload', { method: 'POST', body: { uploadId: upload.uploadId } }).catch(() => { });
    }

    function clearUpload(silent) {
        uploadXhr?.abort(); uploadXhr = null;
        if (state.upload && !state.submitted) resetServerUpload(state.upload);
        state.file = null; state.upload = null; state.edits = 0; state.selectedRow = null; state.submitted = false; state.results = null; state.resultsDone = false;
        if (bulk) {
            $('#fileCard').classList.add('d-none');
            drop.classList.remove('d-none');
            $('#fileIssues').replaceChildren();
            $('#headerReport').replaceChildren(); $('#headerReport').classList.add('d-none');
            $('#toPreview').disabled = true;
        }
        if (!silent) toast('Workbook removed.');
        renderStepper();
    }

    // ---------------------------------------------------------------- step 2: Validate & Preview
    let previewAbort = null;
    const idKey = () => ({ HWA: 'LevelCode', HM: 'Code' })[state.upload?.category ?? state.category] ?? 'EmailId';
    const previewQuery = () => {
        const p = state.preview;
        return { uploadId: state.upload.uploadId, page: p.page, pageSize: p.pageSize, filter: p.filter, search: p.search, sortColumn: p.sort ?? undefined, sortDesc: p.desc };
    };

    async function loadPreview(focusRow) {
        if (!state.upload) return;
        previewAbort?.abort();
        previewAbort = new AbortController();
        $('#previewLoading').classList.remove('d-none');
        try {
            const data = await api('GetPreview', { signal: previewAbort.signal, query: previewQuery() });
            state.preview.page = data.page;
            state.lastRows = data.rows; state.counts = data.filterCounts;
            renderSummary(); renderTable(data); renderPager(data);
            if (focusRow) {
                const tr = $(`#previewBody tr[data-row="${focusRow}"]`);
                if (tr) { tr.scrollIntoView({ block: 'center' }); selectRow(focusRow); }
            }
        } catch (e) { if (e.name !== 'AbortError') showAlert(e.message); }
        finally { $('#previewLoading').classList.add('d-none'); }
    }

    function renderSummary() {
        const c = state.counts, u = state.upload;
        const set = (k, v) => { const n = $(`[data-sum="${k}"]`); if (n) n.textContent = fmtNum(v); };
        set('total', c.all); set('valid', c.valid); set('invalid', c.errors); set('warnings', c.warnings);
        $$('[data-count]').forEach(n => { n.textContent = fmtNum(c[n.dataset.count] ?? 0); });
        $('#errorNavLabel').textContent = `${fmtNum(c.errors)} error${c.errors === 1 ? '' : 's'}`;
        $('#prevError').disabled = $('#nextError').disabled = $('#firstError').disabled = !c.errors;
        $('#previewContext').textContent = `${u.clientName} · ${categoryInfo(u.category).title} · ${u.fileName} · sheet "${u.sheetName}"`;
        $('#previewTiming').textContent = u.parseMs != null ? `Read ${Math.round(u.parseMs)} ms · validated ${Math.round(u.validationMs ?? 0)} ms` : '';
        const blocked = c.errors > 0 ? `Resolve ${fmtNum(c.errors)} error${c.errors === 1 ? '' : 's'} to continue.` : c.all === 0 ? 'There are no records to submit.' : '';
        $('#submitBlocked').textContent = blocked;
        $('#openConfirm').disabled = !!blocked || state.submitting;
        $('#undoEdit').disabled = state.edits === 0;
        $('#previewIssues').replaceChildren(...(u.fileIssues ?? []).filter(i => i.severity >= 1 || i.errorCode === 'REFERENCE_UNAVAILABLE').map(i => issueNode(i)));
    }

    function visibleColumns() { return state.upload.columns.filter(c => !state.hiddenCols.has(c.index)); }

    function renderTable(data) {
        const cols = visibleColumns();
        const idCol = state.upload.columns.find(c => c.fieldKey === idKey());
        const others = cols.filter(c => c !== idCol);
        const head = $('#previewHead');
        head.replaceChildren();

        // Group header row (First/Second/Third Approver, Product Wise groups, Hierarchy, Identity Proof).
        // Ungrouped columns span both header rows, so there is no blank header space.
        if (others.some(c => c.group)) {
            const span2 = th => { th.rowSpan = 2; th.classList.add('col-head'); return th; };
            const gr = el('tr', { class: 'ebu-group-row' }, span2(el('th', { class: 'sticky-1', scope: 'col', text: 'Row' })), span2(headerCell(idCol, 'sticky-2')));
            const hr = el('tr', {});
            let i = 0;
            while (i < others.length) {
                const g = others[i].group; let span = 1;
                while (i + span < others.length && others[i + span].group === g) span++;
                if (g) { gr.append(el('th', { colspan: String(span), scope: 'colgroup', text: g })); hr.append(...others.slice(i, i + span).map(c => headerCell(c))); }
                else gr.append(...others.slice(i, i + span).map(c => span2(headerCell(c))));
                i += span;
            }
            head.append(gr, hr);
        } else {
            head.append(el('tr', {}, el('th', { class: 'sticky-1', scope: 'col', text: 'Row' }), headerCell(idCol, 'sticky-2'), ...others.map(c => headerCell(c))));
        }

        $('#previewBody').replaceChildren(...data.rows.map(r => rowNode(r, idCol, others)));
        $('#previewEmpty').classList.toggle('d-none', data.rows.length > 0);
    }

    function headerCell(c, extra = '') {
        if (!c) return el('th', { class: extra });
        const sorted = state.preview.sort === c.index;
        return el('th', { scope: 'col', 'data-kind': c.kind ?? null, class: `sortable ${extra} ${sorted ? 'sorted' : ''}`.trim(), tabindex: c.sensitive ? null : '0', 'data-col': String(c.index), title: c.sensitive ? 'Masked identity information' : 'Sort by this column', 'aria-sort': sorted ? (state.preview.desc ? 'descending' : 'ascending') : 'none' },
            el('span', { class: 'col-letter', text: c.letter }), c.header.trim(),
            c.sensitive ? null : icon(sorted && state.preview.desc ? 'chevron-down' : 'chevron-up', 'sort'));
    }

    function rowNode(r, idCol, others) {
        const tr = el('tr', { 'data-row': String(r.rowNumber), class: `row-${r.status} ${state.selectedRow === r.rowNumber ? 'selected' : ''}`.trim() });
        const statusLabel = r.status === 'error' ? 'Has errors' : r.status === 'warning' ? 'Has warnings' : 'Valid';
        const expand = el('button', { type: 'button', class: 'ebu-expand', 'aria-label': `Show details for row ${r.rowNumber}`, 'aria-expanded': 'false' }, icon('chevron-right'));
        tr.append(el('td', { class: 'sticky-1' }, el('span', { class: 'ebu-rowno' }, expand,
            el('span', { class: `ebu-status ${r.status}`, title: statusLabel, 'aria-label': statusLabel }, icon(r.status === 'error' ? 'error' : r.status === 'warning' ? 'alert' : 'check')), String(r.rowNumber))));
        const byIndex = new Map(r.cells.map(c => [c.i, c]));
        tr.append(cellNode(r, idCol, byIndex.get(idCol?.index), 'sticky-2'));
        for (const c of others) tr.append(cellNode(r, c, byIndex.get(c.index)));
        return tr;
    }

    function cellNode(r, col, cell, extra = '') {
        if (!col) return el('td', { class: extra });
        const issues = r.issues.filter(i => i.columnIndex === col.index);
        const cls = [extra, cell?.sev >= 1 ? `cell-sev-${cell.sev}` : '', cell?.edited ? 'cell-edited' : '', col.editable ? 'editable' : '', col.sensitive ? 'masked' : ''].filter(Boolean).join(' ');
        const title = issues.length ? issues.map(i => `• ${i.message}`).join('\n') : col.editable ? 'Click or press Enter to edit' : col.sensitive ? 'Masked for privacy' : null;
        // Invalid cell: subtle marker + corner icon; the messages show in a styled tooltip (hover / focus).
        const errs = issues.filter(i => i.severity >= 2);
        if (errs.length) {
            const value = cell?.v ?? '';
            return el('td', { class: `${cls} cell-err`, 'data-col': String(col.index), tabindex: '0', 'data-tip': errs.map(i => i.message).join('\n'), 'aria-label': `${col.header.trim()}: ${value || 'empty'}. ${errs.map(i => i.message).join(' ')}` },
                el('span', { class: 'cell-val', text: value }), el('span', { class: 'cell-err-ic', 'aria-hidden': 'true' }, icon('error')));
        }
        return el('td', { class: cls, 'data-col': String(col.index), tabindex: col.editable ? '0' : null, title, text: cell?.v ?? '' });
    }

    function renderPager(data) {
        const ul = $('#pager'); ul.replaceChildren();
        const p = data.page, n = data.totalPages;
        const item = (label, page, disabled, active, aria) => el('li', { class: `page-item ${disabled ? 'disabled' : ''} ${active ? 'active' : ''}`.trim() },
            el('button', { type: 'button', class: 'page-link', 'data-page': String(page), 'aria-label': aria ?? `Page ${page}`, 'aria-current': active ? 'page' : null, disabled: disabled || null, text: label }));
        ul.append(item('‹', p - 1, p <= 1, false, 'Previous page'));
        const pages = new Set([1, n, p - 1, p, p + 1].filter(x => x >= 1 && x <= n));
        let last = 0;
        for (const x of [...pages].sort((a, b) => a - b)) {
            if (x - last > 1) ul.append(el('li', { class: 'page-item disabled' }, el('span', { class: 'page-link', text: '…' })));
            ul.append(item(String(x), x, false, x === p)); last = x;
        }
        ul.append(item('›', p + 1, p >= n, false, 'Next page'));
        const from = data.totalRows ? (p - 1) * data.pageSize + 1 : 0;
        $('#pagerInfo').textContent = `Showing ${fmtNum(from)}–${fmtNum(Math.min(p * data.pageSize, data.totalRows))} of ${fmtNum(data.totalRows)} records`;
    }
    $('#pager').addEventListener('click', e => { const b = e.target.closest('[data-page]'); if (b && !b.disabled) { state.preview.page = Number(b.dataset.page); loadPreview(); $('#tableWrap').scrollTop = 0; } });

    // filters / search / sort / page size
    $('#filterBar').addEventListener('click', e => {
        const b = e.target.closest('.ebu-filter'); if (!b) return;
        setFilterUi(b.dataset.filter);
        state.preview.filter = b.dataset.filter; state.preview.page = 1; loadPreview();
    });
    function setFilterUi(f) { $$('.ebu-filter').forEach(x => { x.classList.toggle('active', x.dataset.filter === f); x.setAttribute('aria-selected', String(x.dataset.filter === f)); }); }
    $('#previewSearch').addEventListener('input', debounce(e => { state.preview.search = e.target.value.trim(); state.preview.page = 1; loadPreview(); }, 300));
    $('#pageSize').addEventListener('change', e => { state.preview.pageSize = Number(e.target.value); state.preview.page = 1; loadPreview(); });
    $('#previewHead').addEventListener('click', e => sortBy(e.target.closest('th.sortable')));
    $('#previewHead').addEventListener('keydown', e => { if (e.key === 'Enter') sortBy(e.target.closest('th.sortable')); });
    function sortBy(th) {
        if (!th || !th.dataset.col) return;
        const col = Number(th.dataset.col);
        const c = state.upload.columns.find(x => x.index === col);
        if (c?.sensitive) return;
        const p = state.preview;
        if (p.sort === col) { if (p.desc) { p.sort = null; p.desc = false; } else p.desc = true; } else { p.sort = col; p.desc = false; }
        loadPreview();
    }

    // row selection / expansion / editing
    const body = $('#previewBody');
    body.addEventListener('click', e => {
        const tr = e.target.closest('tr[data-row]'); if (!tr) return;
        const row = Number(tr.dataset.row);
        if (e.target.closest('.ebu-expand')) { toggleDetails(tr, row); return; }
        selectRow(row);
        const editTd = e.target.closest('td.editable'); // single-click editing for any editable cell
        if (editTd && !editTd.querySelector('input')) { hideTip(); startEdit(editTd); }
    });

    // Styled validation tooltip for invalid cells (one floating element, positioned on hover / focus).
    const tip = el('div', { class: 'ebu-tip', role: 'tooltip' }); root.append(tip);
    function showTip(td) {
        if (!td?.dataset.tip || td.querySelector('input')) return;
        tip.textContent = td.dataset.tip; tip.classList.add('show');
        const r = td.getBoundingClientRect(), t = tip.getBoundingClientRect();
        tip.style.left = `${Math.max(8, Math.min(r.left, window.innerWidth - t.width - 8))}px`;
        tip.style.top = `${r.bottom + t.height + 8 > window.innerHeight ? r.top - t.height - 6 : r.bottom + 6}px`;
    }
    function hideTip() { tip.classList.remove('show'); }
    body.addEventListener('mouseover', e => showTip(e.target.closest('td.cell-err')));
    body.addEventListener('mouseout', e => { if (e.target.closest('td.cell-err')) hideTip(); });
    body.addEventListener('focusin', e => showTip(e.target.closest('td.cell-err')));
    body.addEventListener('focusout', hideTip);
    $('#tableWrap').addEventListener('scroll', hideTip, { passive: true });
    body.addEventListener('dblclick', e => { const td = e.target.closest('td.editable'); if (td && !td.querySelector('input')) startEdit(td); });
    body.addEventListener('keydown', e => {
        const td = e.target.closest('td.editable');
        if (td && e.key === 'Enter' && !td.querySelector('input')) { e.preventDefault(); startEdit(td); }
    });

    function selectRow(row) {
        state.selectedRow = row;
        $$('#previewBody tr[data-row]').forEach(t => t.classList.toggle('selected', Number(t.dataset.row) === row));
    }

    function toggleDetails(tr, row) {
        const next = tr.nextElementSibling;
        if (next?.classList.contains('ebu-detail-row')) { next.remove(); tr.classList.remove('expanded'); $('.ebu-expand', tr).setAttribute('aria-expanded', 'false'); return; }
        const r = state.lastRows.find(x => x.rowNumber === row);
        if (!r) return;
        const inner = el('div', { class: 'ebu-detail-inner' },
            r.issues.length ? r.issues.map(i => issueNode(i, suggestionButton(r, i))) : el('div', { class: 'ebu-muted', text: 'No issues found for this record.' }),
            r.duplicateRows?.length ? el('div', { class: 'small mt-1' }, 'Possible duplicate of row(s): ', ...r.duplicateRows.map(n => dupLink(n))) : null);
        tr.after(el('tr', { class: 'ebu-detail-row' }, el('td', { colspan: String(tr.children.length) }, inner)));
        tr.classList.add('expanded'); $('.ebu-expand', tr).setAttribute('aria-expanded', 'true');
    }

    function dupLink(n) {
        const b = el('button', { type: 'button', class: 'btn btn-link btn-sm p-0 mx-1', text: `#${n}` });
        b.addEventListener('click', () => { state.preview.search = String(n); $('#previewSearch').value = String(n); state.preview.filter = 'all'; setFilterUi('all'); state.preview.page = 1; loadPreview(n); });
        return b;
    }

    function suggestionButton(r, i) {
        if (i.suggestedValue == null || i.columnIndex == null) return null;
        const col = state.upload.columns.find(c => c.index === i.columnIndex);
        if (!col?.editable) return null;
        const b = el('button', { type: 'button', class: 'btn btn-outline-primary btn-sm' }, icon('wand'), `Apply "${i.suggestedValue}"`);
        b.addEventListener('click', () => saveCell(r.rowNumber, i.columnIndex, i.suggestedValue));
        return b;
    }

    function startEdit(td) {
        if (state.submitting || state.submitted) return;
        const tr = td.closest('tr'); const row = Number(tr.dataset.row); const col = Number(td.dataset.col);
        const r = state.lastRows.find(x => x.rowNumber === row);
        if (!r) return;
        const current = r.cells.find(c => c.i === col)?.v ?? '';
        // Excel-style: overlay the input inside the cell; the cell keeps its content, width and height (no layout shift).
        td.style.width = td.style.minWidth = td.style.maxWidth = `${td.offsetWidth}px`;
        td.classList.add('editing');
        const input = el('input', { class: 'ebu-cell-input', type: 'text', maxlength: '500', 'aria-label': 'Edit value' });
        input.value = current;
        td.append(input); input.focus({ preventScroll: true }); input.select();
        let done = false;
        const close = () => { input.remove(); td.classList.remove('editing'); td.style.width = td.style.minWidth = td.style.maxWidth = ''; };
        const finish = (save, refocus) => {
            if (done) return; done = true;
            const value = input.value;
            close();
            if (save && value.trim() !== current) {
                const v = $('.cell-val', td);
                if (v) v.textContent = value.trim();
                else if (td.firstChild) td.firstChild.textContent = value.trim();
                else td.append(value.trim());
                saveCell(row, col, value);
            }
            if (refocus) td.focus({ preventScroll: true });
        };
        input.addEventListener('keydown', e => {
            if (e.key === 'Enter') { e.preventDefault(); e.stopPropagation(); finish(true, true); }
            else if (e.key === 'Tab') finish(true, false); // native Tab moves to the next cell
            else if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); finish(false, true); }
        });
        input.addEventListener('blur', () => finish(true, false));
    }

    // Quiet refresh after an edit: no loading overlay, no full re-render; only changed cells / rows are patched.
    async function refreshPreviewQuietly() {
        const p = state.preview, wrap = $('#tableWrap'), sl = wrap.scrollLeft, st = wrap.scrollTop;
        const data = await api('GetPreview', { query: previewQuery() });
        p.page = data.page; state.lastRows = data.rows; state.counts = data.filterCounts;
        renderSummary(); renderPager(data);
        const oldRows = $$('#previewBody tr[data-row]');
        const same = oldRows.length === data.rows.length && oldRows.every((t, i) => Number(t.dataset.row) === data.rows[i].rowNumber);
        if (!same) { renderTable(data); wrap.scrollLeft = sl; wrap.scrollTop = st; return; }
        const cols = visibleColumns(), idCol = state.upload.columns.find(c => c.fieldKey === idKey()), others = cols.filter(c => c !== idCol);
        data.rows.forEach((r, i) => {
            const oldTr = oldRows[i], fresh = rowNode(r, idCol, others);
            oldTr.className = fresh.className + (oldTr.classList.contains('expanded') ? ' expanded' : '');
            [...fresh.children].forEach((ntd, j) => {
                const otd = oldTr.children[j];
                if (!otd || otd.classList.contains('editing') || otd.outerHTML === ntd.outerHTML) return;
                if (j === 0 && oldTr.classList.contains('expanded')) return;   // keep the open expander's state
                const hadFocus = document.activeElement === otd;
                otd.replaceWith(ntd);
                if (hadFocus) ntd.focus({ preventScroll: true });
            });
        });
    }

    async function saveCell(row, col, value) {
        try {
            await api('UpdatePreviewRecord', { method: 'POST', body: { uploadId: state.upload.uploadId, rowNumber: row, columnIndex: col, value } });
            state.edits++;
            // Re-run the full validation so dependent and cross-record checks (e.g. duplicates) refresh too.
            state.upload = await api('Revalidate', { method: 'POST', body: { uploadId: state.upload.uploadId } });
            await refreshPreviewQuietly();
            toast(`Row ${row} updated and revalidated.`, 'success');
        } catch (e) { toast(e.message, 'error'); loadPreview(); }
    }

    $('#undoEdit').addEventListener('click', async () => {
        const b = $('#undoEdit'); b.disabled = true;
        try {
            const r = await api('UndoEdit', { method: 'POST', body: { uploadId: state.upload.uploadId } });
            state.edits = Math.max(0, state.edits - 1);
            try { state.upload = await api('Revalidate', { method: 'POST', body: { uploadId: state.upload.uploadId } }); } catch { /* the preview below still shows the restored value */ }
            await loadPreview(); selectRow(r.rowNumber);
            toast(`Last edit on row ${r.rowNumber} undone.`);
        } catch (e) { state.edits = 0; toast(e.message, 'error'); }
        finally { if (state.upload && state.counts) renderSummary(); }
    });

    $('#revalidate').addEventListener('click', async () => {
        const b = $('#revalidate'); b.disabled = true;
        try { state.upload = await api('Revalidate', { method: 'POST', body: { uploadId: state.upload.uploadId } }); await loadPreview(); toast('All records were validated again.', 'success'); }
        catch (e) { toast(e.message, 'error'); }
        finally { b.disabled = false; }
    });

    async function navigateError(forward, first = false) {
        try {
            const cur = first ? 0 : (state.selectedRow ?? (forward ? 0 : Number.MAX_SAFE_INTEGER));
            const r = await api('LocateError', { query: { uploadId: state.upload.uploadId, currentRow: first ? 0 : cur, forward: first ? true : forward, pageSize: state.preview.pageSize } });
            if (!r.found) { toast('There are no records with errors.', 'success'); return; }
            Object.assign(state.preview, { filter: 'errors', search: '', sort: null, desc: false, page: r.page });
            $('#previewSearch').value = ''; setFilterUi('errors');
            await loadPreview(r.rowNumber);
            $('#errorNavLabel').textContent = `Error ${r.position} of ${r.total}`;
        } catch (e) { toast(e.message, 'error'); }
    }
    $('#nextError').addEventListener('click', () => navigateError(true));
    $('#prevError').addEventListener('click', () => navigateError(false));
    $('#firstError').addEventListener('click', () => navigateError(true, true));

    // Error report (Excel): the current validation issues of the upload.
    let reportBusy = false;
    root.addEventListener('click', async e => {
        const d = e.target.closest('[data-download]'); if (!d) return;
        e.preventDefault();
        if (d.dataset.download !== 'validation' || !state.upload || reportBusy) return;
        reportBusy = true; d.classList.add('disabled'); d.setAttribute('aria-disabled', 'true');
        try { await download('DownloadErrorReport', { uploadId: state.upload.uploadId }, 'EmployeeBulkUpload_ErrorReport.xlsx'); }
        catch (err) { if (err.code !== 'SESSION_EXPIRED') toast(err.code === 'DOWNLOAD_FAILED' ? 'The error report could not be downloaded. Please try again.' : err.message, 'error'); }
        finally { reportBusy = false; d.classList.remove('disabled'); d.removeAttribute('aria-disabled'); }
    });

    // ---------------------------------------------------------------- confirmation (native <dialog>)
    const confirmDialog = $('#confirmModal');
    const confirmModal = {
        show() { if (typeof confirmDialog.showModal === 'function') confirmDialog.showModal(); else confirmDialog.setAttribute('open', ''); },
        hide() { if (typeof confirmDialog.close === 'function') confirmDialog.close(); else confirmDialog.removeAttribute('open'); }
    };
    $$('[data-dialog-close]', confirmDialog).forEach(b => b.addEventListener('click', () => confirmModal.hide()));
    confirmDialog.addEventListener('click', e => { if (e.target === confirmDialog) confirmModal.hide(); });   // click on the backdrop

    $('#openConfirm').addEventListener('click', () => {
        const u = state.upload, c = state.counts, info = categoryInfo(u.category);
        const cell = (k, v, cls = '') => el('div', { class: `cf-cell ${cls}`.trim() }, el('span', { class: 'cf-k', text: k }), el('span', { class: 'cf-v', text: v }));
        const parties = el('div', { class: 'cf-parties' }, cell('Group', u.groupName), cell('Corporate', u.clientName));
        if (u.destinationClientCode) parties.append(cell('Transfer to', `${u.destinationClientName} (${u.destinationClientCode})`, 'cf-wide'));
        const file = el('div', { class: 'cf-file' }, el('span', { class: 'cf-file-ic' }, icon('file')),
            el('div', { class: 'cf-file-txt' }, el('span', { class: 'cf-v', text: u.fileName, title: u.fileName }), el('span', { class: 'cf-k', text: `${info.title} (${info.code})` })));
        const stats = el('div', { class: 'cf-stats' }, ...[['Total Records', c.all, ''], ['Eligible', (c.valid ?? 0) + (c.warnings ?? 0), 'ok'], ['Invalid', c.errors, 'err'], ['Warnings', c.warnings, 'warn']]
            .map(([k, v, t]) => el('div', { class: `cf-stat ${t}`.trim() }, el('span', { class: 'cf-k', text: k }), el('span', { class: 'cf-n', text: fmtNum(v) }))));
        $('#confirmDetails').replaceChildren(parties, file, stats);
        $('#confirmWarning').replaceChildren(icon('alert'), el('span', {
            text: info.code === 'UES'
                ? 'Only the employee status and login access of the employees above are changed. Passwords, usernames, roles, MFA and other employee details are not changed. No employee is created.'
                : info.code === 'UE' || info.code === 'UEH'
                ? 'Existing employees of the corporate above are updated: only filled cells are changed, blank cells keep the saved value. No employee is created. Approvers are replaced only for the products of rows with an approver filled.'
                : info.code === 'TE' || info.code === 'TEH' || info.code === 'TH'
                ? `Employees are moved from ${u.clientName} to ${u.destinationClientName}. Their approver rows of the source corporate are set inactive; login, bookings and documents are not changed.`
                : info.resetsApprovers
                ? 'Employee or approver information may be created or updated. Existing approver assignments may be reset according to the existing backend rules.'
                : 'Hierarchy information of existing employees may be updated.'
        }));
        $('#confirmCheck').checked = false; $('#confirmSubmit').disabled = true;
        confirmModal.show();
    });
    $('#confirmCheck').addEventListener('change', e => { $('#confirmSubmit').disabled = !e.target.checked; });
    let confirmPending = false;
    $('#confirmSubmit').addEventListener('mousedown', e => { if (e.detail > 1) e.preventDefault(); }); // no text selection on double-click
    $('#confirmSubmit').addEventListener('click', () => {
        if (state.submitting || confirmPending) return;   // repeated-click protection
        confirmPending = true;
        $('#confirmSubmit').disabled = true; $('#openConfirm').disabled = true;
        confirmModal.hide(); window.getSelection()?.removeAllRanges();
        confirmPending = false;
        startUpload(false);
    });

    // ---------------------------------------------------------------- submission: one request per batch, outcomes reported by CBT
    async function startUpload(retry) {
        state.submitting = true; state.submitted = true; state.resultsDone = false; state.cancel = false;
        goTo(5);
        $('#progressCard').classList.remove('d-none', 'failed'); $('#resultsCard').classList.add('d-none');
        $('#cancelUpload').disabled = false;
        resetProgress();
        setProgressState('Preparing', 'info');
        $('#progressMessage').textContent = 'Preparing records…';
        const uploadId = state.upload.uploadId;
        const results = retry && state.results ? state.results : { started: Date.now(), rows: [], attempt: 0 };
        results.attempt++;
        const byRow = new Map(results.rows.map(x => [x.row, x]));
        const merge = r => {
            const item = { row: r.rowNumber, id: r.identifier ?? '', name: r.name, status: r.status, reason: r.reason };
            const existing = byRow.get(item.row);
            if (existing) Object.assign(existing, item); else { results.rows.push(item); byRow.set(item.row, item); }
        };
        const t0 = Date.now();
        let s;
        try { s = await api('StartUpload', { method: 'POST', body: { uploadId, confirmed: true, retry, hierarchyGroupWide: hmGroupWide() } }); }
        catch (e) {
            state.submitting = false; $('#cancelUpload').disabled = true;
            if (retry && state.results) {
                // The retry did not start: back to the previous results (nothing was sent).
                state.resultsDone = true; toast(e.message, 'error'); showResults();
                return;
            }
            $('#progressCard').classList.add('failed');
            setProgressState('Failed', 'err'); $('#progressMessage').textContent = e.message;
            state.submitted = false; renderSummary();
            renderStepper();
            return;
        }
        setProgressState('Uploading', 'info');
        $('#progressMessage').textContent = `Sending ${fmtNum(s.total)} records in ${s.totalBatches} batch(es) of up to ${fmtNum(config.bulkBatchSize)}.`;
        try {
            while (s.nextBatch) {
                if (state.cancel) { s = await api('CancelUpload', { method: 'POST', body: { uploadId } }); break; }
                updateProgress(s.nextBatch, s.totalBatches, s.processed, s.total, s.succeeded, s.failed, t0);
                s = await api('SubmitBatch', { method: 'POST', body: { uploadId, batchNumber: s.nextBatch } });
                (s.rows ?? []).forEach(merge);
                updateProgress(s.currentBatch, s.totalBatches, s.processed, s.total, s.succeeded, s.failed, t0);
            }
            if (s.state !== 'Completed') // records the server did not send (cancelled or stopped) are listed as not submitted
                for (let page = 1; ; page++) {
                    const d = await api('GetUploadResults', { query: { uploadId, page, pageSize: 250, outcome: 'NotSubmitted' } });
                    d.rows.forEach(r => merge({ ...r, reason: r.reason ?? (s.state === 'Cancelled' ? 'Cancelled before this batch was sent.' : 'Not sent.') }));
                    if (page * d.pageSize >= d.totalRows) break;
                }
            if (s.message) toast(s.message, s.state === 'Cancelled' ? 'info' : 'error');
        } catch (e) { toast(e.message, 'error'); }
        state.cancel = s.state === 'Cancelled';
        results.rows.sort((a, b) => a.row - b.row);
        results.duration = s.elapsedSeconds ?? (Date.now() - t0) / 1000;
        $('#cancelUpload').disabled = true;
        setProgressState(state.cancel ? 'Cancelled' : 'Completed', state.cancel ? 'warn' : 'ok');
        state.results = results; state.submitting = false; state.resultsDone = true;
        showResults();
    }

    function resetProgress() {
        const bar = $('#progressBar');
        bar.classList.add('no-anim'); bar.style.width = '0%'; void bar.offsetWidth; bar.classList.remove('no-anim'); // start from 0 without animating back
        $('#progressBarWrap').setAttribute('aria-valuenow', '0');
        $('#progressPct').textContent = '0%'; $('#progressBatch').textContent = '';
        $$('[data-prog]').forEach(e => { e.textContent = e.dataset.prog === 'eta' ? '–' : '0'; });
    }
    function setProgressState(text, kind) { const b = $('#progressState'); b.textContent = text; b.className = `ebu-badge ${kind}`; }
    function updateProgress(batch, batches, processed, total, ok, failed, t0) {
        const pct = total ? Math.round(processed / total * 100) : 100;
        $('#progressBar').style.width = `${pct}%`;
        $('#progressBarWrap').setAttribute('aria-valuenow', String(pct));
        $('#progressPct').textContent = `${pct}%`;
        $('#progressBatch').textContent = `Batch ${batch} of ${batches}`;
        const elapsed = (Date.now() - t0) / 1000;
        const set = (k, v) => { $(`[data-prog="${k}"]`).textContent = v; };
        set('processed', fmtNum(processed)); set('remaining', fmtNum(total - processed)); set('succeeded', fmtNum(ok)); set('failed', fmtNum(failed));
        set('elapsed', fmtSecs(elapsed));
        set('eta', processed > 0 && processed < total ? fmtSecs(elapsed / processed * (total - processed)) : '–');
    }
    $('#cancelUpload').addEventListener('click', () => {
        state.cancel = true; $('#cancelUpload').disabled = true;
        $('#progressMessage').textContent = 'Cancelling… the current batch will finish; no further batches will be sent.';
        toast('Cancelling… the current batch will finish; no further batches will be sent.');
    });
    window.addEventListener('beforeunload', e => { if (state.submitting) { e.preventDefault(); e.returnValue = ''; } });

    // ---------------------------------------------------------------- results
    function showResults() {
        const r = state.results, rows = r.rows;
        const count = s => rows.filter(x => x.status === s).length;
        const ok = count('Success'), failed = count('Failed'), unknown = count('Unknown'), notSent = count('NotSubmitted');
        const submitted = ok + failed + unknown;
        const finalState = state.cancel ? 'Cancelled' : failed === 0 && unknown === 0 && notSent === 0 ? 'Completed' : ok > 0 ? 'Partially completed' : 'Failed';
        $('#progressCard').classList.add('d-none'); $('#resultsCard').classList.remove('d-none');
        const badge = $('#resultsState'); badge.textContent = finalState;
        badge.className = `ebu-badge ${finalState === 'Completed' ? 'ok' : finalState === 'Failed' ? 'err' : 'warn'}`;
        $('#resultsContext').textContent = `${state.upload.clientName} · ${categoryInfo(state.upload.category).title} · ${state.upload.fileName}`;
        const set = (k, v) => { $(`[data-res="${k}"]`).textContent = v; };
        set('total', fmtNum(submitted)); set('succeeded', fmtNum(ok)); set('failed', fmtNum(failed)); set('unknown', fmtNum(unknown)); set('duration', fmtSecs(r.duration ?? 0));
        const donut = $('#resultsDonut');
        const okPct = submitted ? ok / submitted * 100 : 0, failPct = submitted ? failed / submitted * 100 : 0;
        donut.style.setProperty('--ebu-ok', okPct.toFixed(1)); donut.style.setProperty('--ebu-fail', failPct.toFixed(1));
        donut.classList.toggle('empty', !submitted);
        $('#resultsDonutLabel').textContent = `${Math.round(okPct)}%`;
        const notice = $('#resultsNotice'); notice.replaceChildren();
        if (notSent) notice.append(el('div', { class: 'ebu-alert ebu-alert-info' }, icon('info'), el('span', {
            text: state.cancel
                ? `${fmtNum(notSent)} record(s) were not submitted because the upload was cancelled. Records already processed are not undone.`
                : `${fmtNum(notSent)} record(s) were not submitted. Use Retry to send them.`
        })));
        const eligible = failed + notSent;
        const retry = $('#retryFailed');
        retry.disabled = eligible === 0 || unknown > 0;
        retry.title = unknown > 0 ? 'Retry is unavailable while any outcome is uncertain.' : `Retry ${eligible} record(s) with a known failure or not yet submitted.`;
        retry.replaceChildren(icon('refresh'), ` Retry eligible failed records${eligible ? ` (${eligible})` : ''}`);
        state.resultsPage = 1;
        renderResultsTable();
        renderStepper();
        // Update Employee: how many saved rows had nothing to change ("No changes" reported by the procedure).
        if (state.origin && /^U/.test(state.upload.category)) noteUnchanged(state.upload.uploadId);
    }

    async function noteUnchanged(uploadId) {
        try {
            const data = await api('GetUploadResults', { query: { uploadId, page: 1, pageSize: 10, outcome: 'Success', search: 'No changes' } });
            const notice = $('#resultsNotice');
            if (state.upload?.uploadId !== uploadId || !data.totalRows || notice.querySelector('[data-eop-unchanged]')) return;
            notice.append(el('div', { class: 'ebu-alert ebu-alert-info', 'data-eop-unchanged': '' }, icon('info'),
                el('span', { text: `Unchanged: ${fmtNum(data.totalRows)} of the ${fmtNum(data.succeeded)} successful record(s) already had these values, so nothing was changed for them.` })));
        } catch { /* the counts above stay correct without this note */ }
    }

    const nextAction = s => s === 'Success' ? 'No action needed.' : s === 'Failed' ? 'Correct the data and retry.' : s === 'Unknown' ? 'Verify in the system before retrying.' : 'Retry to submit.';
    function filteredResults() {
        const q = $('#resultsSearch').value.trim().toLowerCase(), f = $('#resultsFilter').value;
        return state.results.rows.filter(r => (!f || r.status === f) && (!q || String(r.row) === q || (r.id ?? '').toLowerCase().includes(q) || (r.name ?? '').toLowerCase().includes(q) || (r.reason ?? '').toLowerCase().includes(q)));
    }
    function renderResultsTable() {
        const rows = filteredResults(), size = 25, pages = Math.max(1, Math.ceil(rows.length / size));
        state.resultsPage = Math.min(state.resultsPage, pages);
        const p = state.resultsPage, slice = rows.slice((p - 1) * size, p * size);
        const label = { Success: ['ok', 'Successful'], Failed: ['err', 'Failed'], Unknown: ['warn', 'Uncertain'], NotSubmitted: ['info', 'Not submitted'] };
        $('#resultsBody').replaceChildren(...(slice.length ? slice.map(r => el('tr', {},
            el('td', { text: String(r.row) }), el('td', { text: r.id ?? '' }), el('td', { text: r.name ?? '–' }), el('td', { text: state.upload.category }),
            el('td', {}, el('span', { class: `ebu-badge ${(label[r.status] ?? ['info'])[0]}`, text: (label[r.status] ?? [null, r.status])[1] })),
            el('td', { text: r.reason ?? '' }), el('td', { text: nextAction(r.status) })))
            : [el('tr', {}, el('td', { colspan: '7', class: 'ebu-empty', text: 'No results match.' }))]));
        $('#resultsPagerInfo').textContent = `${fmtNum(rows.length)} result(s) · page ${p} of ${pages}`;
        const ul = $('#resultsPager'); ul.replaceChildren();
        const btn = (t, n, dis, aria) => el('li', { class: `page-item ${dis ? 'disabled' : ''}`.trim() }, el('button', { type: 'button', class: 'page-link', 'data-rpage': String(n), 'aria-label': aria, disabled: dis || null, text: t }));
        ul.append(btn('‹', p - 1, p <= 1, 'Previous page'), el('li', { class: 'page-item active' }, el('span', { class: 'page-link', text: String(p) })), btn('›', p + 1, p >= pages, 'Next page'));
    }
    $('#resultsPager').addEventListener('click', e => { const b = e.target.closest('[data-rpage]'); if (b && !b.disabled) { state.resultsPage = Number(b.dataset.rpage); renderResultsTable(); } });
    $('#resultsSearch').addEventListener('input', debounce(() => { state.resultsPage = 1; renderResultsTable(); }, 250));
    $('#resultsFilter').addEventListener('change', () => { state.resultsPage = 1; renderResultsTable(); });

    $('#retryFailed').addEventListener('click', () => {
        const eligible = state.results.rows.filter(r => r.status === 'Failed' || r.status === 'NotSubmitted').length;
        if (!eligible) return;
        toast(`Retrying ${eligible} eligible record(s). Successful and uncertain records are never resubmitted.`);
        state.cancel = false;
        startUpload(true);
    });

    $('#newUpload').addEventListener('click', resetAll);

    // ---------------------------------------------------------------- reset
    function resetAll() {
        if (state.submitting) return;
        if (state.origin) { closeOperation(true); return; }
        state.submitted = false; state.results = null; state.resultsDone = false;
        clearUpload(true);
        state.category = 'EH'; state.hiddenCols.clear();
        if (bulk) {
            corpCombo.select(null, true);
            state.group = null; state.corporate = null; state.details = null;
            renderOrgInfo();
        }
        goTo(2);
        toast('Ready for a new upload.');
    }

    // ---------------------------------------------------------------- Update / Transfer Employee
    // Their module card validates the workbook on the server, then reuses this wizard's Validate & Preview and Results steps.
    // The wizard's own state is kept aside meanwhile and restored when the user goes back (Back / Start new upload).
    const SAVED_KEYS = ['step', 'category', 'file', 'upload', 'submitted', 'results', 'resultsDone', 'preview', 'selectedRow', 'lastRows', 'counts', 'edits', 'resultsPage', 'cancel'];
    let saved = null;
    const wizardPanel = document.getElementById('panel-bulk');
    function openOperation(session, origin) {
        if (state.submitting) { toast('An upload is running. Wait until it finishes.', 'error'); return false; }
        if (!(session.summary?.total > 0) || session.header?.isValid === false) {
            toast(session.stateMessage ?? 'The workbook has no records to preview.', 'error');
            resetServerUpload(session);
            return false;
        }
        if (!saved) saved = Object.fromEntries(SAVED_KEYS.map(k => [k, state[k]]));
        else if (state.upload && state.upload.uploadId !== session.uploadId && !state.submitted) resetServerUpload(state.upload);
        if (state.origin && state.origin.panel !== origin.panel) state.origin.panel.hidden = false;
        state.origin = origin;
        Object.assign(state, {
            category: session.category, file: null, upload: session, submitted: false, results: null, resultsDone: false, cancel: false,
            preview: { ...state.preview, page: 1, filter: 'all', search: '', sort: null, desc: false }, selectedRow: null, edits: 0, resultsPage: 1
        });
        $('#previewSearch').value = '';
        setFilterUi('all');
        origin.panel.hidden = true;
        wizardPanel.hidden = false;
        goTo(4);
        return true;
    }
    function closeOperation(clearFile) {
        const origin = state.origin;
        if (!origin) return;
        if (state.upload && !state.submitted) resetServerUpload(state.upload);
        state.origin = null;
        Object.assign(state, saved); saved = null;
        $$('.ebu-stage').forEach(s => s.classList.toggle('d-none', Number(s.dataset.stage) !== state.step));
        $('#previewSearch').value = state.preview.search ?? '';
        if (state.step === 4) loadPreview();
        if (state.step === 5 && state.results) showResults();
        renderStepper();
        hideAlert();
        // On Update / Transfer the wizard has no step 1 of its own: it is hidden until the next validated workbook.
        if (!bulk) wizardPanel.hidden = true;
        origin.panel.hidden = false;
        origin.onReturn?.(!!clearFile);
        window.scrollTo({ top: 0, behavior: 'smooth' });
    }

    window.EbuWizard = {
        open: openOperation,
        /** Leaves an Update / Transfer upload. False while it is being submitted. */
        leave() {
            if (!state.origin) return true;
            if (state.submitting) { toast('Navigation is disabled while the upload is running.'); return false; }
            closeOperation(false);
            return true;
        },
        toast,
        download,
        api,
        config
    };

    // ---------------------------------------------------------------- init
    if (bulk) { initBulk(); renderCategory(); }
    renderStepper();
})();
