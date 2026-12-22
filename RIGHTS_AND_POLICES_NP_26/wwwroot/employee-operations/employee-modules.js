/*! Update / Transfer Employee — shared Configure & Upload behaviour (/EmployeeOperations/Update, /EmployeeOperations/Transfer).
 *  Ported from ProfileCreationRBT wwwroot/js/employee-operations.js. The workbook is validated on the server (UploadExcel); the
 *  preview and results reuse the upload wizard through window.EbuWizard (ebu-wizard.js, loaded first). The source's module tabs are
 *  gone (each module is its own page); its "UES confirm text" and "Unchanged" results note now live in ebu-wizard.js.
 */
(() => {
    'use strict';
    const wizard = window.EbuWizard;
    if (!wizard) return;

    const $ = (sel, scope = document) => scope.querySelector(sel);
    const $$ = (sel, scope = document) => [...scope.querySelectorAll(sel)];
    const fmtBytes = b => b < 1024 ? `${b} B` : b < 1048576 ? `${(b / 1024).toFixed(1)} KB` : `${(b / 1048576).toFixed(2)} MB`;
    const maxMB = Number(wizard.config.maxUploadSizeMB) || 20;
    const toast = wizard.toast;
    const csrf = () => document.querySelector('#ebuRoot input[name="__RequestVerificationToken"]')?.value ?? '';

    // Groups / corporates: the same authorized endpoints as Employee Bulk Upload (read-only, cached server-side). Groups are loaded only
    // by a page that still shows a Group field (Transfer); Update searches the corporate by name instead.
    let groupsPromise = null;
    const loadGroups = () => groupsPromise ??= wizard.api('GetGroups').then(gs => gs.map(g => ({ id: g.groupId, name: g.groupName })), () => null);

    function fillSelect(select, items, placeholder) {
        select.replaceChildren(new Option(placeholder, ''), ...items.map(i => new Option(i.label, i.value)));
    }

    /** Code / tenant line under the corporate field. */
    function showCorpInfo(info, selected) {
        info.classList.toggle('d-none', !selected);
        if (!selected) return;
        info.replaceChildren(...[['Code', selected.code], ['Group', selected.groupName || '—'], ['Tenant', selected.tenant ?? '—']]
            .map(([k, v]) => { const s = document.createElement('span'); const b = document.createElement('b'); b.textContent = v; s.append(`${k} `, b); return s; }));
    }

    /** Corporate search box (no Group field; each search reads CBT). Returns a getter for the selected corporate ({code, name, tenant}). */
    function corpSearch(host, info, onChange) {
        let selected = null;
        window.CorpSearch(host, {
            id: host.dataset.inputId || 'corpSearch', url: host.dataset.url,
            onSelect: c => { selected = c; showCorpInfo(info, selected); onChange(); }
        });
        return () => selected;
    }

    /** Group → corporate cascade. Returns a getter for the selected corporate ({code, name, tenant}). */
    function cascade(groupSel, corpSel, spinner, info, onChange) {
        fillSelect(groupSel, [], 'Loading…');
        loadGroups().then(groups => {
            if (!groups) { fillSelect(groupSel, [], 'Groups could not be loaded'); return; }
            fillSelect(groupSel, groups.map(g => ({ value: g.id, label: g.name })), groups.length ? 'Select group' : 'No groups available');
        });
        let selected = null, corporates = [];
        const showInfo = () => showCorpInfo(info, selected);
        groupSel.addEventListener('change', async () => {
            selected = null; showInfo();
            corpSel.disabled = true;
            fillSelect(corpSel, [], groupSel.value ? 'Loading…' : 'Select a group first');
            onChange();
            if (!groupSel.value) return;
            spinner.classList.remove('d-none');
            const group = groupSel.value;
            try {
                const list = await wizard.api('GetCorporates', { query: { groupId: group } });
                if (groupSel.value !== group) return; // a newer selection is loading
                corporates = list.map(c => ({ code: c.clientCode, name: c.clientName, tenant: c.tenantId, groupName: c.groupName }));
                fillSelect(corpSel, corporates.map(c => ({ value: c.code, label: c.name })), corporates.length ? 'Select corporate' : 'No corporates in this group');
                corpSel.disabled = false;
            } catch (e) { if (groupSel.value === group) fillSelect(corpSel, [], e.message); }
            finally { spinner.classList.add('d-none'); }
        });
        corpSel.addEventListener('change', () => {
            selected = corporates.find(c => c.code === corpSel.value) ?? null;
            showInfo(); onChange();
        });
        return () => selected;
    }

    /**
     * Shared Configure & Upload behaviour for one module root.
     * opts: { types: {code: {sheet, required[], hierarchy, category}}, defaultType, label, ready(state) → hint|null,
     *         extra() → extra state, params(state) → extra request parameters, init(root, refresh, cascade) }
     */
    function createModule(root, opts) {
        const q = role => $(`[data-eop="${role}"]`, root);
        const state = { type: opts.defaultType, file: null, corporate: null };
        let busy = false;
        const refresh = () => {
            Object.assign(state, opts.extra ? opts.extra() : {});
            state.corporate = getCorp();
            renderRequired();
            const notReady = opts.ready?.(state) ?? null;
            const hint = !state.corporate ? 'Select a corporate to continue.' : notReady ?? (!state.file ? 'Upload the Excel file to continue.' : null);
            q('sample').disabled = !state.corporate || notReady !== null;
            q('validate').disabled = busy || hint !== null;
            q('ready-hint').textContent = hint ?? 'Ready to validate.';
        };
        const getCorp = q('corp-search') ? corpSearch(q('corp-search'), q('corp-info'), refresh)
            : cascade(q('group'), q('corporate'), q('corp-loading'), q('corp-info'), refresh);
        opts.init?.(root, refresh, cascade);

        // ---------- type radios
        const typeButtons = $$('[data-type]', q('types'));
        const selectType = (btn, focus) => {
            typeButtons.forEach(b => { const on = b === btn; b.setAttribute('aria-checked', String(on)); b.tabIndex = on ? 0 : -1; });
            if (focus) btn.focus();
            state.type = btn.dataset.type; refresh();
        };
        typeButtons.forEach(b => b.addEventListener('click', () => selectType(b)));
        q('types').addEventListener('keydown', e => {
            const i = typeButtons.indexOf(document.activeElement);
            if (i < 0) return;
            const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
            if (!step) return;
            e.preventDefault();
            selectType(typeButtons[(i + step + typeButtons.length) % typeButtons.length], true);
        });

        // ---------- required fields
        const chip = (text, cls) => { const s = document.createElement('span'); s.className = `ebu-chip ${cls}`; s.textContent = text; return s; };
        function renderRequired() {
            const t = opts.types[state.type];
            const chips = t.required.map(f => chip(f, 'req'));
            if (t.hierarchy) (state.corporate?.levels ?? ['Hierarchy levels']).forEach(l => chips.push(chip(l, 'req eop-chip-hier')));
            q('required').replaceChildren(...chips);
            q('sheet').textContent = t.sheet;
        }

        // ---------- server parameters: upload category and corporates
        const typeTitle = () => q('types').querySelector('[aria-checked="true"] .ebu-category-title').textContent;
        const params = () => ({
            clientCode: state.corporate.code,
            category: opts.types[state.type].category,
            ...(opts.params ? opts.params(state) : {})
        });

        // ---------- sample
        q('sample').addEventListener('click', async () => {
            if (!state.corporate) return;
            const p = params();
            if (!p.category) { toast(`${typeTitle()} is not available yet.`); return; }
            const btn = q('sample'); btn.disabled = true;
            try { await wizard.download('DownloadSampleFormat', p, `${p.category}_sample.xlsx`); }
            catch (e) { if (e.code !== 'SESSION_EXPIRED') toast(e.code === 'DOWNLOAD_FAILED' ? 'The sample format could not be downloaded.' : e.message, 'error'); }
            finally { refresh(); }
        });

        // ---------- file
        const drop = q('drop'), input = q('file'), err = q('file-error');
        const showError = msg => { err.classList.toggle('d-none', !msg); $('span', err).textContent = msg ?? ''; };
        const setFile = f => {
            showError(null);
            if (f) {
                if (!/\.xlsx?$/i.test(f.name)) { showError('Only Excel workbooks (.xls or .xlsx) can be uploaded.'); return; }
                if (f.size === 0) { showError('The selected file is empty.'); return; }
                if (f.size > maxMB * 1048576) { showError(`The file is larger than ${maxMB} MB.`); return; }
            }
            state.file = f ?? null;
            drop.classList.toggle('d-none', !!f);
            q('file-card').classList.toggle('d-none', !f);
            if (f) {
                q('file-name').textContent = f.name;
                q('file-meta').textContent = `${fmtBytes(f.size)} · selected ${new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}`;
            }
            input.value = '';
            refresh();
        };
        drop.addEventListener('click', () => input.click());
        drop.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); input.click(); } });
        ['dragenter', 'dragover'].forEach(ev => drop.addEventListener(ev, e => { e.preventDefault(); drop.classList.add('dragover'); }));
        ['dragleave', 'drop'].forEach(ev => drop.addEventListener(ev, e => { e.preventDefault(); drop.classList.remove('dragover'); }));
        drop.addEventListener('drop', e => { const f = e.dataTransfer?.files?.[0]; if (f) setFile(f); });
        input.addEventListener('change', () => { if (input.files[0]) setFile(input.files[0]); });
        q('replace').addEventListener('click', () => input.click());
        q('remove').addEventListener('click', () => { setFile(null); drop.focus(); });

        // ---------- validate: the server reads and checks the workbook, then the shared wizard shows the preview and results
        q('validate').addEventListener('click', async () => {
            if (busy || !state.file || !state.corporate) return;
            const p = params();
            if (!p.category) { toast(`${typeTitle()} is not available yet.`); return; }
            const btn = q('validate'); const spin = $('.spinner-border', btn);
            busy = true; btn.disabled = true; spin.classList.remove('d-none');
            try {
                const fd = new FormData();
                fd.append('file', state.file);
                Object.entries(p).forEach(([k, v]) => { if (v) fd.append(k, v); });
                let res;
                try {
                    res = await fetch('/EmployeeOperations/UploadExcel', {
                        method: 'POST', body: fd, credentials: 'same-origin',
                        headers: { 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest', 'RequestVerificationToken': csrf() }
                    });
                } catch { throw new Error('The server could not be reached. Check your connection and try again.'); }
                const json = await res.json().catch(() => null);
                if (res.status === 401) throw new Error('Your session has expired. Please sign in again.');
                if (!json?.success) {
                    const ref = json?.error?.correlationId && res.status >= 500 ? ` (Reference: ${json.error.correlationId})` : '';
                    throw new Error((json?.error?.message ?? (res.status === 429 ? 'Too many requests. Please wait a moment.' : 'The workbook could not be validated.')) + ref);
                }
                const session = json.data;
                if (session.state !== 'Ready') {
                    const header = session.header && !session.header.isValid
                        ? ` Worksheet read: "${session.header.actualSheet ?? '–'}" (expected "${session.header.expectedSheet}").` : '';
                    const firstHeaderError = session.header?.issues?.find(i => i.severity === 'Error' || i.severity === 2)?.message;
                    throw new Error((session.stateMessage ?? session.fileIssues?.[0]?.message ?? 'The workbook could not be processed.') + header
                        + (firstHeaderError ? ` ${firstHeaderError}` : ''));
                }
                wizard.open(session, { panel: root.closest('[data-eop-panel]'), onReturn: clear => { if (clear) setFile(null); } });
            } catch (e) { toast(e.message, 'error'); }
            finally { busy = false; spin.classList.add('d-none'); refresh(); }
        });

        refresh();
        return state;
    }

    window.EmployeeOps = { createModule, cascade, toast };
})();
