/* Invite Employee (/EmployeeOperations/Invite): Single Invite, Multiple Invite (email chips) and Invitation History.
   Port of ProfileCreationRBT invite-employee.js for the Rights & Policies app: no Bootstrap (native <dialog> for the history slide-over),
   strict CSP (no inline script/style). The corporate is searched by name (js/corp-search.js → /EmployeeOperations/SearchCorporates); both invite modes post
   to /EmployeeOperations/Invite/Send, which validates again and saves one batch through CBT; CBT's mail worker sends the e-mails. */
(() => {
    'use strict';
    const root = document.querySelector('[data-iv]');
    if (!root) return;
    const iv = name => root.querySelector(`[data-iv="${name}"]`);
    const base = root.dataset.urlBase;
    const csrf = () => root.querySelector('input[name="__RequestVerificationToken"]')?.value ?? '';
    const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text !== undefined && text !== null) e.textContent = text; return e; };
    const EMAIL = /^[^@\s,;<>()]+@[^@\s,;<>()]+\.[^@\s,;<>()]{2,}$/;
    const MAX = 1000, MOBILE_MAX = 10;
    // One request id per send (a repeated click saves once). crypto.randomUUID exists only on https / localhost.
    const newRequestId = () => {
        if (typeof crypto.randomUUID === 'function') return crypto.randomUUID();
        const b = crypto.getRandomValues(new Uint8Array(16));
        b[6] = (b[6] & 0x0f) | 0x40; b[8] = (b[8] & 0x3f) | 0x80;
        const h = [...b].map(x => x.toString(16).padStart(2, '0')).join('');
        return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
    };

    async function request(url, body) {
        let res;
        try {
            res = await fetch(url, {
                method: body ? 'POST' : 'GET', credentials: 'same-origin',
                headers: { 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest', ...(body ? { 'Content-Type': 'application/json', 'RequestVerificationToken': csrf() } : {}) },
                body: body ? JSON.stringify(body) : undefined
            });
        } catch { throw new Error('The server could not be reached. Check your connection and try again.'); }
        const json = await res.json().catch(() => null);
        if (json?.success) return json.data;
        throw new Error(json?.error?.message ?? (res.status === 401 ? 'Your session has expired. Please sign in again.'
            : res.status === 429 ? 'Too many requests. Please wait a minute and try again.'
            : res.status === 400 ? 'The request was refused. Reload the page and try again.'
            : 'The invitation service is not available right now.'));
    }
    const call = (action, { query, body } = {}) => {
        const qs = query ? '?' + new URLSearchParams(Object.entries(query).filter(([, v]) => v !== null && v !== undefined && v !== '')) : '';
        return request(`${base}/${action}${qs}`, body);
    };

    // ------------------------------------------------------------ toasts
    function toast(text, tone) {
        const t = el('div', `iv-toast${tone === 'error' ? ' is-err' : ''}`, text);
        t.setAttribute('role', tone === 'error' ? 'alert' : 'status');
        iv('toasts').append(t);
        setTimeout(() => { t.classList.add('is-leaving'); setTimeout(() => t.remove(), 250); }, tone === 'error' ? 6000 : 3500);
    }

    // ------------------------------------------------------------ corporate (search box: no Group field; each search reads CBT)
    let corporate = null;
    function setProblem(box, text) { box.hidden = !text; box.replaceChildren(); if (text) box.append(el('span', null, text)); }
    function setCorporate(c) {
        if ((c?.code ?? null) === (corporate?.code ?? null)) return;
        corporate = c;
        iv('open-history').disabled = !corporate;
        showResult(null);
        refreshSingle(); refreshMulti();
    }
    window.CorpSearch(iv('corporate'), { id: 'ivCorporate', url: root.dataset.urlCorpSearch, onSelect: c => setCorporate(c ? { code: c.code, name: c.name } : null) });

    // ------------------------------------------------------------ Book type (T / D / C), sent with every invitation of this page
    const bookType = () => root.querySelector('input[name="ivBookType"]:checked')?.value ?? null;
    iv('book').addEventListener('change', () => { refreshSingle(); refreshMulti(); });

    // ------------------------------------------------------------ mode switch (segmented control)
    const modes = [...root.querySelectorAll('.iv-mode')];
    function setMode(btn, focus) {
        modes.forEach(b => { const on = b === btn; b.classList.toggle('is-active', on); b.setAttribute('aria-checked', String(on)); b.tabIndex = on ? 0 : -1; });
        iv('single').hidden = btn.dataset.mode !== 'single';
        iv('multiple').hidden = btn.dataset.mode !== 'multiple';
        showResult(null);
        if (focus) btn.focus();
    }
    modes.forEach(b => b.addEventListener('click', () => setMode(b)));
    iv('modes').addEventListener('keydown', e => {
        if (!['ArrowLeft', 'ArrowRight'].includes(e.key)) return;
        e.preventDefault();
        setMode(modes[(modes.findIndex(b => b.classList.contains('is-active')) + 1) % modes.length], true);
    });

    // ------------------------------------------------------------ result (inline, no popup)
    function showResult(data, error) {
        const box = iv('result');
        box.hidden = !data && !error;
        box.replaceChildren();
        if (error) { const p = el('div', 'iv-problem'); p.append(el('span', null, error)); box.append(p); return; }
        if (!data) return;
        const head = el('div', 'iv-result-head');
        head.append(el('span', `iv-badge ${data.saved ? 'is-ok' : 'is-warn'}`, `${data.saved} of ${data.total} invited`));
        if (data.skipped) head.append(el('span', 'iv-badge is-warn', `${data.skipped} skipped`));
        if (data.invalid) head.append(el('span', 'iv-badge is-err', `${data.invalid} not valid`));
        if (data.saved) head.append(el('span', 'app-muted iv-small', 'Emails are sent in the background; follow them in Invitation History.'));
        box.append(head);
        const notSaved = data.rows.filter(r => r.status !== 'Saved');
        if (data.total > 1 || notSaved.length) {
            const list = el('ul', 'iv-result-list');
            (data.total > 1 ? data.rows : notSaved).slice(0, 200).forEach(r => {
                const li = el('li', `is-${String(r.status).toLowerCase()}`);
                li.append(el('span', 'iv-r-email', r.email || '(empty)'), el('span', 'iv-r-msg', r.message ?? 'Invitation saved; the email is being sent.'));
                list.append(li);
            });
            if ((data.total > 1 ? data.rows : notSaved).length > 200) list.append(el('li', 'iv-r-more', 'Only the first 200 rows are listed.'));
            box.append(list);
        }
    }
    function busy(btn, on) { btn.disabled = on; btn.querySelector('.iv-spin').hidden = !on; btn.setAttribute('aria-busy', String(on)); }

    // ------------------------------------------------------------ Single Invite
    const email = iv('email'), mobile = iv('mobile'), country = iv('country'), singleSend = iv('single-send');
    function singleErrors() {
        const v = email.value.trim(), m = mobile.value.trim();
        return {
            email: !v ? 'Email address is required.' : !EMAIL.test(v) || v.length > 150 ? 'Enter a valid email address.' : null,
            mobile: !m ? null : !/^\d{4,10}$/.test(m) ? 'Mobile number must have 4 to 10 digits.' : null
        };
    }
    function showField(input, errorEl, msg, touched) {
        const show = touched && msg;
        input.closest('.iv-field').classList.toggle('is-invalid', !!show);
        input.setAttribute('aria-invalid', String(!!show));
        errorEl.textContent = show ? msg : '';
    }
    let touched = { email: false, mobile: false };
    function refreshSingle() {
        const e = singleErrors();
        showField(email, iv('email-error'), e.email, touched.email);
        showField(mobile, iv('mobile-error'), e.mobile, touched.mobile);
        singleSend.disabled = !corporate || !bookType() || !!e.email || !!e.mobile;
        iv('single-hint').textContent = !corporate ? 'Select a corporate to send an invitation.' : !bookType() ? 'Select a book type to send an invitation.' : '';
    }
    email.addEventListener('input', () => { if (touched.email) refreshSingle(); else { const e = singleErrors(); singleSend.disabled = !corporate || !bookType() || !!e.email || !!e.mobile; } });
    email.addEventListener('blur', () => { touched.email = email.value.trim() !== '' || touched.email; refreshSingle(); });
    // Mobile number: digits only, at most 10 (the country code is separate). Typed non-digits are blocked; pasted text keeps its digits.
    mobile.addEventListener('beforeinput', e => { if (e.data && /\D/.test(e.data) && !e.inputType.startsWith('insertFromPaste')) e.preventDefault(); });
    mobile.addEventListener('paste', e => {
        e.preventDefault();
        let text = (e.clipboardData?.getData('text') ?? '').trim();
        if (text.startsWith(country.value)) text = text.slice(country.value.length);   // "+91 98765 43210": the code stays in the dropdown
        const digits = text.replace(/\D/g, '');
        const start = mobile.selectionStart ?? mobile.value.length, end = mobile.selectionEnd ?? start;
        const room = MOBILE_MAX - (mobile.value.length - (end - start));
        const insert = digits.slice(0, Math.max(0, room));
        mobile.value = mobile.value.slice(0, start) + insert + mobile.value.slice(end);
        mobile.setSelectionRange(start + insert.length, start + insert.length);
        mobile.dispatchEvent(new Event('input', { bubbles: true }));
    });
    mobile.addEventListener('input', () => {
        const clean = mobile.value.replace(/\D/g, '').slice(0, MOBILE_MAX);
        if (clean !== mobile.value) mobile.value = clean;
        touched.mobile = true; refreshSingle();
    });
    country.addEventListener('change', refreshSingle);
    iv('single-clear').addEventListener('click', () => {
        email.value = ''; mobile.value = ''; country.selectedIndex = 0; touched = { email: false, mobile: false };
        showResult(null); refreshSingle(); email.focus();
    });
    iv('single').addEventListener('submit', async e => {
        e.preventDefault();
        touched = { email: true, mobile: true }; refreshSingle();
        if (singleSend.disabled) return;
        busy(singleSend, true);
        try {
            const data = await call('Send', { body: { clientCode: corporate.code, requestId: newRequestId(), bookingType: bookType(),
                invitations: [{ email: email.value.trim(), countryCode: mobile.value.trim() ? country.value : null, mobileNo: mobile.value.trim() || null }] } });
            showResult(data);
            if (data.saved) { email.value = ''; mobile.value = ''; touched = { email: false, mobile: false }; }
        } catch (err) { showResult(null, err.message); }
        finally { busy(singleSend, false); refreshSingle(); }
    });

    // ------------------------------------------------------------ Multiple Invite (chips)
    const chipBox = iv('chips'), chipInput = iv('chip-input'), multiSend = iv('multi-send');
    let chips = [], nextId = 1;
    const norm = v => v.trim().toLowerCase();
    function addEmails(text) {
        const parts = text.split(/[\s,;]+/).map(p => p.trim().replace(/^<|>$/g, '')).filter(Boolean);
        for (const p of parts) { if (chips.length >= MAX) { toast(`At most ${MAX} emails at a time.`, 'error'); break; } chips.push({ id: nextId++, value: p }); }
        renderChips();
    }
    function classify() {
        const seen = new Set();
        return chips.map(c => {
            const valid = EMAIL.test(c.value) && c.value.length <= 150;
            const dup = valid && seen.has(norm(c.value));
            if (valid) seen.add(norm(c.value));
            return { ...c, valid, dup };
        });
    }
    function renderChips() {
        const list = classify();
        chipBox.querySelectorAll('.iv-chip').forEach(c => c.remove());
        list.forEach(c => {
            const chip = el('span', `iv-chip${c.valid ? '' : ' is-invalid'}${c.dup ? ' is-dup' : ''}`);
            chip.title = !c.valid ? 'Not a valid email address. Click to edit.' : c.dup ? 'Duplicate. Click to edit.' : 'Click to edit';
            const text = el('button', 'iv-chip-text', c.value); text.type = 'button';
            text.addEventListener('click', () => { chips = chips.filter(x => x.id !== c.id); chipInput.value = c.value; renderChips(); chipInput.focus(); chipInput.select(); });
            const x = el('button', 'iv-chip-x', '\u00d7'); x.type = 'button'; x.setAttribute('aria-label', `Remove ${c.value}`);
            x.addEventListener('click', () => { chips = chips.filter(y => y.id !== c.id); renderChips(); chipInput.focus(); });
            chip.append(text, x);
            chipBox.insertBefore(chip, chipInput);
        });
        const valid = list.filter(c => c.valid && !c.dup).length, invalid = list.filter(c => !c.valid).length, dup = list.filter(c => c.dup).length;
        iv('c-total').textContent = list.length; iv('c-valid').textContent = valid; iv('c-invalid').textContent = invalid; iv('c-dup').textContent = dup;
        iv('remove-dup').disabled = !dup; iv('remove-invalid').disabled = !invalid; iv('clear-all').disabled = !list.length;
        refreshMulti();
    }
    function refreshMulti() {
        const list = classify();
        const valid = list.filter(c => c.valid && !c.dup).length, invalid = list.some(c => !c.valid);
        multiSend.disabled = !corporate || !bookType() || !valid || invalid;
        iv('multi-hint').textContent = !corporate ? 'Select a corporate to send invitations.'
            : !bookType() ? 'Select a book type to send invitations.'
            : invalid ? 'Correct or remove the invalid emails first.' : list.some(c => c.dup) ? 'Duplicates are sent once.' : '';
    }
    chipInput.addEventListener('keydown', e => {
        if ((e.key === 'Enter' || e.key === ',' || e.key === ';' || (e.key === 'Tab' && !e.shiftKey)) && chipInput.value.trim()) {
            e.preventDefault(); addEmails(chipInput.value); chipInput.value = '';
        } else if (e.key === 'Enter') e.preventDefault();
        else if (e.key === 'Backspace' && !chipInput.value && chips.length) { chips.pop(); renderChips(); }
    });
    chipInput.addEventListener('paste', e => {
        const text = e.clipboardData?.getData('text') ?? '';
        if (!/[\s,;]/.test(text.trim())) return;   // a single address is typed into the field as usual
        e.preventDefault(); addEmails(chipInput.value + ' ' + text); chipInput.value = '';
    });
    chipInput.addEventListener('blur', () => { if (chipInput.value.trim()) { addEmails(chipInput.value); chipInput.value = ''; } });
    chipBox.addEventListener('click', e => { if (e.target === chipBox) chipInput.focus(); });
    iv('remove-dup').addEventListener('click', () => { const keep = new Set(classify().filter(c => !c.dup).map(c => c.id)); chips = chips.filter(c => keep.has(c.id)); renderChips(); });
    iv('remove-invalid').addEventListener('click', () => { const keep = new Set(classify().filter(c => c.valid).map(c => c.id)); chips = chips.filter(c => keep.has(c.id)); renderChips(); });
    iv('clear-all').addEventListener('click', () => { chips = []; renderChips(); showResult(null); chipInput.focus(); });
    multiSend.addEventListener('click', async () => {
        const list = classify().filter(c => c.valid && !c.dup);
        if (!list.length || multiSend.disabled) return;
        busy(multiSend, true);
        try {
            const data = await call('Send', { body: { clientCode: corporate.code, requestId: newRequestId(), bookingType: bookType(), invitations: list.map(c => ({ email: c.value })) } });
            showResult(data);
            const saved = new Set(data.rows.filter(r => r.status === 'Saved').map(r => norm(r.email)));
            chips = chips.filter(c => !saved.has(norm(c.value)));   // what was not invited stays for review
            renderChips();
        } catch (err) { showResult(null, err.message); }
        finally { busy(multiSend, false); refreshMulti(); }
    });

    // ------------------------------------------------------------ Invitation History (slide-over)
    const history = document.getElementById('ivHistory');
    let page = 1, searchTimer, loadSeq = 0;
    const when = v => {
        if (!v) return '\u2013';
        const d = new Date(/Z|[+-]\d\d:\d\d$/.test(v) ? v : v + 'Z');
        return isNaN(d) ? v : d.toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' });
    };
    const tone = { PENDING: 'is-info', SENT: 'is-ok', REGISTERED: 'is-ok', EXPIRED: 'is-warn', UNCERTAIN: 'is-warn', FAILED: 'is-err', REVOKED: 'is-muted' };
    const label = { PENDING: 'Pending email', SENT: 'Sent', REGISTERED: 'Registered', EXPIRED: 'Expired', UNCERTAIN: 'Uncertain', FAILED: 'Failed', REVOKED: 'Revoked' };
    const revocable = new Set(['PENDING', 'SENT', 'FAILED', 'UNCERTAIN', 'EXPIRED']);

    iv('open-history').addEventListener('click', () => {
        if (!corporate) return;
        page = 1;
        iv('h-corp').textContent = corporate.name;
        if (!history.open) history.showModal();
        loadHistory();
    });
    iv('h-close').addEventListener('click', () => history.close());
    history.addEventListener('click', e => { if (e.target === history) history.close(); });   // click on the backdrop

    function stat(text, value, cls) { const s = el('span', `iv-stat ${cls ?? ''}`); s.append(el('b', null, String(value ?? 0)), el('span', null, text)); return s; }
    async function loadHistory() {
        if (!corporate) return;
        const seq = ++loadSeq, body = iv('h-rows');
        body.classList.add('is-loading');
        try {
            const size = parseInt(iv('h-size').value, 10) || 25;
            const [sum, list] = await Promise.all([
                call('Summary', { query: { clientCode: corporate.code } }),
                call('List', { query: { clientCode: corporate.code, state: iv('h-state').value, search: iv('h-search').value.trim(), page, pageSize: size } })]);
            if (seq !== loadSeq) return;
            iv('h-stats').replaceChildren(stat('Total', sum.total), stat('Sent', sum.sent, 'is-ok'), stat('Pending', sum.pending, 'is-info'),
                stat('Registered', sum.registered, 'is-ok'), stat('Failed', sum.failed, 'is-err'), stat('Uncertain', sum.uncertain, 'is-warn'),
                stat('Expired', sum.expired, 'is-warn'), stat('Revoked', sum.revoked, 'is-muted'));
            const problem = !sum.workerEnabled && sum.pending ? `${sum.pending} email(s) are waiting: the invitation mail sender is switched off.`
                : sum.mailProblem && sum.pending ? `${sum.pending} email(s) are waiting: ${sum.mailProblem}` : null;
            setProblem(iv('h-problem'), problem);
            const rows = list.rows ?? [];
            body.replaceChildren(...(rows.length ? rows.map(row) : [emptyRow('No invitations found.')]));
            const pages = Math.max(1, Math.ceil((list.total || 0) / (list.pageSize || size)));
            iv('h-page').textContent = `Page ${list.page} of ${pages} \u00b7 ${list.total} invitation(s)`;
            iv('h-prev').disabled = list.page <= 1; iv('h-next').disabled = list.page >= pages;
            iv('h-report').href = `${base}/Report?` + new URLSearchParams({ clientCode: corporate.code, state: iv('h-state').value, search: iv('h-search').value.trim() });
        } catch (e) { if (seq === loadSeq) body.replaceChildren(emptyRow(e.message, 'iv-text-err')); }
        finally { if (seq === loadSeq) body.classList.remove('is-loading'); }
    }
    function emptyRow(text, cls = 'app-muted') { const tr = el('tr'); const td = el('td', `iv-empty ${cls}`, text); td.colSpan = 8; tr.append(td); return tr; }
    function cell(labelText, text, cls) { const td = el('td', cls ?? '', text); td.dataset.label = labelText; return td; }
    function row(x) {
        const tr = el('tr');
        const status = cell('Status', null);
        status.append(el('span', `iv-badge ${tone[x.status] ?? 'is-info'}`, label[x.status] ?? x.status ?? '\u2013'));
        if (x.lastError && x.status !== 'REGISTERED') status.append(el('div', 'iv-reason', x.lastError));
        if (x.resendCount) status.append(el('div', 'app-muted iv-small', `Resent ${x.resendCount}\u00d7`));
        const act = cell('Action', null, 'iv-td-actions');
        const tools = el('span', 'iv-row-tools');
        if (x.canResend) {
            const b = el('button', 'app-btn app-btn-sm', 'Resend'); b.type = 'button';
            b.addEventListener('click', async () => {
                b.disabled = true;
                try {
                    const r = (await call('Resend', { body: { clientCode: corporate.code, invitationIds: [x.invitationId] } }))?.[0];
                    toast(r?.message ?? (r?.success === false ? 'The invitation was not resent.' : 'The invitation will be sent again.'), r?.success === false ? 'error' : 'info');
                    await loadHistory();
                } catch (e) { toast(e.message, 'error'); b.disabled = false; }
            });
            tools.append(b);
        } else if (x.status === 'SENT' || x.status === 'PENDING') {
            const b = el('button', 'app-btn app-btn-sm', 'Resend'); b.type = 'button'; b.disabled = true;
            b.title = x.status === 'PENDING' ? 'The email has not been sent yet.' : 'Resend is available after the cooldown.';
            tools.append(b);
        }
        if (revocable.has(x.status)) {
            const r = el('button', 'app-btn app-btn-sm app-btn-ghost iv-text-err', 'Revoke'); r.type = 'button';
            r.addEventListener('click', () => revoke(x, r));
            tools.append(r);
        }
        act.append(tools);
        tr.append(cell('Email ID', x.email ?? '', 'iv-break'), cell('Mobile Number', x.mobileNo ?? '\u2013', 'iv-nowrap'), cell('Corporate', corporate.name),
            cell('Booking Type', x.bookingType ?? '\u2013'), cell('Invited', when(x.createdAt), 'iv-nowrap'), cell('Expiry', when(x.expiresAt), 'iv-nowrap'), status, act);
        return tr;
    }

    const confirmDlg = document.getElementById('ivConfirm');
    function confirmRevoke(emailText) {
        return new Promise(resolve => {
            iv('confirm-text').textContent = `The link sent to ${emailText} stops working at once. You can invite this email again later.`;
            confirmDlg.returnValue = '';
            const done = () => { confirmDlg.removeEventListener('close', done); resolve(confirmDlg.returnValue === 'ok'); };
            confirmDlg.addEventListener('close', done);
            confirmDlg.showModal();
        });
    }
    async function revoke(x, btn) {
        if (!(await confirmRevoke(x.email ?? 'this employee'))) return;
        btn.disabled = true;
        try {
            await call('Revoke', { body: { clientCode: corporate.code, invitationId: x.invitationId } });
            toast('Invitation revoked.');
            await loadHistory();
        } catch (e) { toast(e.message, 'error'); btn.disabled = false; }
    }

    iv('h-state').addEventListener('change', () => { page = 1; loadHistory(); });
    iv('h-size').addEventListener('change', () => { page = 1; loadHistory(); });
    iv('h-search').addEventListener('input', () => { clearTimeout(searchTimer); searchTimer = setTimeout(() => { page = 1; loadHistory(); }, 300); });
    iv('h-refresh').addEventListener('click', loadHistory);
    iv('h-prev').addEventListener('click', () => { if (page > 1) { page--; loadHistory(); } });
    iv('h-next').addEventListener('click', () => { page++; loadHistory(); });
    iv('h-report').addEventListener('click', e => { if (!corporate) e.preventDefault(); });

    refreshSingle(); renderChips();
})();
