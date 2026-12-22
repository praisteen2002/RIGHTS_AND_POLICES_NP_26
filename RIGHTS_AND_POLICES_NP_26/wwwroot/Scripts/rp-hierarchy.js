/* =====================================================================
   Hierarchy Master and Hierarchy Creation (migrated from HIERARCHY_CONFIG_NP6, without the Approver logic)
   Routes:  #/hierarchy-master   #/hierarchy-creation
   Uses the shell of Scripts/rp-app.js (window.RP) and its look (Content/rp.css + Content/rp-hierarchy.css).
   Server: Data/HierarchyMasters, SaveHierarchyMaster(s), HierarchyResolve, HierarchyLevels, SaveHierarchyLevels ...
   ===================================================================== */
(function () {
    'use strict';

    var RP = window.RP;
    if (!RP) return;
    var api = RP.api, esc = RP.esc, svg = RP.svg, icon = RP.icon, toast = RP.toast, fmt = RP.fmt, plural = RP.plural;
    var VIEW = RP.view, LAYER = RP.layer, S = RP.state;

    // ------------------------------------------------------------------ icons used here
    var P = RP.icons;
    P.sitemap = '<rect x="9" y="2" width="6" height="5" rx="1"/><rect x="2" y="17" width="6" height="5" rx="1"/><rect x="16" y="17" width="6" height="5" rx="1"/><path d="M12 7v5M5 17v-3h14v3"/>';
    P.mail = '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m3 7 9 6 9-6"/>';
    P.wallet = '<path d="M3 7a2 2 0 0 1 2-2h13v4"/><rect x="3" y="7" width="18" height="13" rx="2"/><path d="M16 13.5h.01"/>';
    P.filter = '<path d="M3 4h18l-7 8.5V19l-4 2v-8.5z"/>';
    P.power = '<path d="M12 2v10"/><path d="M18.4 6.6a9 9 0 1 1-12.8 0"/>';
    P.save = '<path d="M5 3h11l5 5v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2z"/><path d="M7 3v5h8V3M7 21v-7h10v7"/>';
    P.list = '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>';
    P.link = '<path d="M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7"/><path d="M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7"/>';
    P.upload = '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="M17 8l-5-5-5 5"/><path d="M12 3v12"/>';
    P.download = '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="M7 10l5 5 5-5"/><path d="M12 15V3"/>';
    P.sheet = '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><path d="M14 2v6h6"/><path d="M8 13h8M8 17h8M10 9H8"/>';

    var CODE_RX = /^[A-Za-z0-9_\-./]+$/;
    var EMAIL_RX = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
    var NAME_MAX = 75, GROUPING_MAX = 50, LEVEL_NAME_MAX = 100, CODE_MAX = 3;
    var SEC_ICON = { location: 'pin', department: 'users', 'job band': 'briefcase', 'cost center': 'wallet', 'business unit': 'building', region: 'globe', division: 'group' };

    // ------------------------------------------------------------------ helpers

    function clean(s) { return String(s == null ? '' : s).trim().replace(/\s+/g, ' '); }
    function same(a, b) { return String(a || '').toLowerCase() === String(b || '').toLowerCase(); }
    function secIcon(name) { return SEC_ICON[String(name || '').toLowerCase()] || 'layers'; }
    function when(iso) {
        if (!iso) return '';
        var d = new Date(iso);
        if (isNaN(d.getTime())) return '';
        return d.toLocaleDateString('en-IN', { day: '2-digit', month: 'short', year: 'numeric' }) + ', ' + d.toLocaleTimeString('en-IN', { hour: '2-digit', minute: '2-digit' });
    }
    function stamp(at, by) {
        if (!at) return '<span class="muted">—</span>';
        return '<div class="small">' + esc(when(at)) + '</div>' + (by ? '<div class="cell-sub mono">' + esc(by) + '</div>' : '');
    }

    /** "a@x.com, b@y.com; c@z.com" → { value: 'a@x.com; b@y.com; c@z.com' } | { error } (the server applies the same rules). */
    function parseEmails(raw) {
        var seen = {}, list = [];
        String(raw || '').split(/[\s,;]+/).forEach(function (p) { if (p && !seen[p.toLowerCase()]) { seen[p.toLowerCase()] = 1; list.push(p); } });
        if (!list.length) return { value: null };
        var bad = list.filter(function (p) { return p.length > 254 || !EMAIL_RX.test(p); })[0];
        if (bad) return { error: '\'' + (bad.length > 60 ? bad.slice(0, 60) + '…' : bad) + '\' is not a valid email address.' };
        if (list.length > 20) return { error: 'Enter at most 20 email addresses.' };
        var value = list.join('; ');
        if (value.length > 1000) return { error: 'Email ID must not exceed 1000 characters.' };
        return { value: value };
    }

    /** Level Name / Level Code / Email ID rules shared by Add, Save and inline edit. */
    function checkLevel(v) {
        var e = {};
        if (!v.levelName) e.levelName = 'Level Name is required.';
        else if (v.levelName.length > LEVEL_NAME_MAX) e.levelName = 'Level Name must not exceed ' + LEVEL_NAME_MAX + ' characters.';
        if (!v.levelCode) e.levelCode = 'Level Code is required.';
        else if (v.levelCode.length > CODE_MAX) e.levelCode = 'Level Code must not exceed ' + CODE_MAX + ' characters.';
        else if (!CODE_RX.test(v.levelCode)) e.levelCode = 'Use letters, digits and - _ . / only.';
        var m = parseEmails(v.emailId);
        if (m.error) e.emailId = m.error;
        return e;
    }

    function emailChips(value) {
        if (!value) return '<span class="muted">—</span>';
        var list = String(value).split(/;\s*/).filter(Boolean), shown = list.slice(0, 2);
        return '<div class="hx-mails" title="' + esc(list.join('\n')) + '">' + shown.map(function (m) { return '<span class="hx-mail">' + icon('mail') + esc(m) + '</span>'; }).join('') +
            (list.length > shown.length ? '<span class="hx-mail more">+' + (list.length - shown.length) + '</span>' : '') + '</div>';
    }

    /** A labelled field; its error shows under it (see showErrors). */
    function fld(key, label, control, o) {
        o = o || {};
        return '<div class="field' + (o.cls ? ' ' + o.cls : '') + '" data-f="' + key + '">' +
            '<div class="hx-label-row"><label class="field-label"' + (o.forId ? ' for="' + o.forId + '"' : '') + '>' + esc(label) + (o.req ? ' <span class="hx-req">*</span>' : '') + '</label>' + (o.extra || '') + '</div>' +
            control + (o.hint ? '<div class="field-hint">' + esc(o.hint) + '</div>' : '') + '<div class="field-error" hidden></div></div>';
    }

    /** Marks the fields of root that have an error (keys as data-f); clears the others. Returns the number of errors. */
    function showErrors(root, errs) {
        errs = errs || {};
        if (!root) return 0;
        root.querySelectorAll('.field[data-f]').forEach(function (f) {
            var msg = errs[f.getAttribute('data-f')];
            f.classList.toggle('invalid', !!msg);
            var e = f.querySelector('.field-error');
            if (e) { e.hidden = !msg; e.textContent = msg || ''; }
        });
        return Object.keys(errs).length;
    }

    function pager(d, attr, sizeAttr) {
        if (!d || !d.total) return '';
        var from = (d.page - 1) * d.pageSize + 1, to = from + d.items.length - 1;
        return '<div class="pager"><span class="small muted">Showing <b>' + fmt(from) + '–' + fmt(to) + '</b> of <b>' + fmt(d.total) + '</b></span>' +
            '<div class="row"><select class="select" ' + sizeAttr + ' style="width:auto;height:32px">' + [10, 25, 50, 100].map(function (n) {
                return '<option value="' + n + '"' + (n === d.pageSize ? ' selected' : '') + '>' + n + ' / page</option>';
            }).join('') + '</select>' +
            '<button class="btn btn-sm" type="button" ' + attr + ' data-v="' + (d.page - 1) + '"' + (d.page <= 1 ? ' disabled' : '') + ' aria-label="Previous page">' + icon('chevronLeft') + '</button>' +
            '<span class="small mono">' + d.page + ' / ' + d.pages + '</span>' +
            '<button class="btn btn-sm" type="button" ' + attr + ' data-v="' + (d.page + 1) + '"' + (d.page >= d.pages ? ' disabled' : '') + ' aria-label="Next page">' + icon('chevronRight') + '</button></div></div>';
    }

    function sortTh(label, key, st, attr, extra) {
        var on = st.sortBy === key;
        return '<th' + (extra || '') + '><button type="button" class="hx-sort' + (on ? ' on' : '') + '" ' + attr + ' data-k="' + key + '">' + esc(label) +
            '<span class="hx-sort-ico">' + svg(on ? (st.sortDir === 'asc' ? 'chevronUp' : 'chevronDown') : 'chevronDown') + '</span></button></th>';
    }

    /** A modal in the app's style (overlay + .modal); returns { el, close }. */
    function openModal(html, cls) {
        var ov = document.createElement('div');
        ov.className = 'overlay top';
        var m = document.createElement('div');
        m.className = 'modal hx-modal ' + (cls || '');
        m.setAttribute('data-top', '1');
        m.setAttribute('role', 'dialog');
        m.innerHTML = html;
        LAYER.appendChild(ov);
        LAYER.appendChild(m);
        function key(e) { if (e.key === 'Escape' && !LAYER.querySelector('.modal:not(.hx-modal)')) { e.stopPropagation(); close(); } }
        function close() { ov.remove(); m.remove(); document.removeEventListener('keydown', key, true); }
        document.addEventListener('keydown', key, true);
        return { el: m, close: close, overlay: ov };
    }

    function errorsOf(e) { return (e && e.data && e.data.errors) || null; }
    function routeIs(name) { return S.route && S.route.name === name; }

    // ================================================================== HIERARCHY MASTER
    // One row per hierarchy (T_M_HIERARCHY_MASTER). Add one, add many, edit the grouping. The name is locked once created and
    // records are never deleted (levels are linked to them).

    var HM = { q: '', grouping: '', page: 1, pageSize: 10, sortBy: 'createdAt', sortDir: 'desc', data: null, edit: null, seq: 0 };

    function renderMaster() {
        RP.setCrumbs([{ label: 'Hierarchy & Attribute Config', href: '#/hierarchy-config' }, { label: 'Hierarchy Master' }]);
        bindMaster();
        VIEW.innerHTML =
            // no Back button or page heading (the console's header names the screen); Add multiple stays, on the right
            '<div class="page-head" style="justify-content:flex-end">' +
            '<div class="row"><button class="btn" type="button" data-hm="bulk">' + icon('list') + 'Add multiple</button></div></div>' +
            '<section class="card hx-card" id="hm-form"></section>' +
            '<section class="card hx-card">' +
            '<div class="card-head hx-list-head"><div><h3 class="card-title">Hierarchies</h3><p class="card-sub" id="hm-meta">Loading…</p></div>' +
            '<div class="row hx-filters"><div class="input-icon hx-search">' + icon('search') + '<input class="input" id="hm-q" type="search" placeholder="Search hierarchy or grouping…" autocomplete="off" value="' + esc(HM.q) + '"/></div>' +
            '<select class="select" id="hm-grouping" aria-label="Filter by grouping" style="width:200px"><option value="">All groupings</option></select></div></div>' +
            '<div id="hm-list"><div class="loading-screen" style="min-height:160px"><div class="spinner"></div></div></div></section>';
        drawMasterForm();
        loadMasters();
    }

    /** The Grouping dropdown: --Select-- (no grouping), then the Hierarchy groupings of the Hierarchy and Attribute Grouping screen
     *  (plus the current value when it is not one of them, so an edit keeps it). */
    function grpOptions() {
        var d = HM.data || {};
        return (d.hierarchyGroupings && d.hierarchyGroupings.length ? d.hierarchyGroupings : (d.groupingOptions || d.groupings || [])).slice();
    }
    function grpSelect(attrs, current) {
        var list = grpOptions(), cur = current || '';
        if (cur && !list.some(function (g) { return same(g, cur); })) list.push(cur);
        return '<select class="select" ' + attrs + '><option value="">--Select--</option>' +
            list.map(function (g) { return '<option value="' + esc(g) + '"' + (same(g, cur) ? ' selected' : '') + '>' + esc(g) + '</option>'; }).join('') + '</select>';
    }

    function drawMasterForm() {
        var el = document.getElementById('hm-form');
        if (!el) return;
        var ed = HM.edit;
        el.innerHTML =
            '<div class="card-head"><div class="row"><span class="hx-mark">' + svg(ed ? 'edit' : 'layers') + '</span><div><h3 class="card-title hx-mark-title">' + (ed ? 'Edit hierarchy' : 'Add Hierarchy') + '</h3>' +
            '<p class="card-sub">' + (ed ? 'The name is locked once created; you can change its grouping.' : 'Hierarchy Name must be unique. Grouping is optional.') + '</p></div></div>' +
            (ed ? '<span class="badge badge-warn">' + icon('edit') + 'Editing: ' + esc(ed.name) + '</span>' : '') + '</div>' +
            '<div class="card-pad"><div class="hx-form-row">' +
            fld('name', 'Hierarchy Name', '<input class="input" id="hm-name" maxlength="' + NAME_MAX + '" autocomplete="off" placeholder="e.g. Location" value="' + esc(ed ? ed.name : '') + '"' + (ed ? ' disabled title="The name cannot be changed once created"' : '') + '/>', { req: true, forId: 'hm-name' }) +
            fld('groupingName', 'Grouping', grpSelect('id="hm-grp"', ed ? ed.groupingName : ''), { forId: 'hm-grp' }) +
            '<div class="hx-form-actions">' + '<button class="btn btn-primary" type="button" data-hm="save">' + icon(ed ? 'save' : 'plus') + (ed ? 'Update' : 'Add') + '</button>' +
            (ed ? '<button class="btn btn-ghost" type="button" data-hm="cancel">' + icon('x') + 'Cancel</button>' : RP.clearButton('data-hm="clear"')) + '</div></div>' +
            '</div>';
    }

    function loadMasters() {
        var my = ++HM.seq;
        return api('HierarchyMasters?' + RP.qs({ search: HM.q, grouping: HM.grouping, page: HM.page, pageSize: HM.pageSize, sortBy: HM.sortBy, sortDir: HM.sortDir })).then(function (d) {
            if (my !== HM.seq || !routeIs('hierarchy-master')) return;
            HM.data = d; HM.page = d.page;
            drawMasterList();
        }).catch(function (e) {
            if (my !== HM.seq) return;
            var el = document.getElementById('hm-list');
            if (el) el.innerHTML = RP.emptyState('alert', 'Could not load Hierarchy Master', e.message);
        });
    }

    function drawMasterList() {
        var d = HM.data, el = document.getElementById('hm-list');
        if (!el || !d) return;
        var meta = document.getElementById('hm-meta');
        if (meta) meta.textContent = plural(d.total, 'hierarchy') + (HM.q || HM.grouping ? (d.total === 1 ? ' matches' : ' match') + ' the filters' : '');
        var sel = document.getElementById('hm-grouping');
        if (sel) sel.innerHTML = '<option value="">All groupings</option><option value="(none)"' + (HM.grouping === '(none)' ? ' selected' : '') + '>No grouping</option>' +
            d.groupings.map(function (g) { return '<option' + (same(g, HM.grouping) ? ' selected' : '') + '>' + esc(g) + '</option>'; }).join('');
        var dl = document.getElementById('hm-grp');
        if (dl) { var keep = dl.value; dl.outerHTML = grpSelect('id="hm-grp"', keep); }
        if (!d.items.length) {
            el.innerHTML = HM.q || HM.grouping
                ? RP.emptyState('search', 'No hierarchy matches', 'Change the search or the grouping filter.')
                : RP.emptyState('sitemap', 'No hierarchies yet', 'Add the first hierarchy above, or several at once with Add multiple.');
            return;
        }
        var a = 'data-hm="sort"';
        el.innerHTML = '<div class="table-wrap"><table class="tbl hx-tbl"><thead><tr><th style="width:64px">S.No</th>' +
            sortTh('Hierarchy Name', 'name', HM, a) + sortTh('Grouping', 'groupingName', HM, a) + '<th class="hide-sm">Levels</th>' +
            sortTh('Created', 'createdAt', HM, a, ' class="hide-sm"') + sortTh('Updated', 'updatedAt', HM, a, ' class="hide-sm"') + '<th class="rp-act-cell">Action</th></tr></thead><tbody>' +
            d.items.map(function (r, i) {
                var on = HM.edit && HM.edit.id === r.id;
                return '<tr class="' + (on ? 'sel' : '') + '" data-id="' + esc(r.id) + '"><td class="mono muted">' + fmt((d.page - 1) * d.pageSize + i + 1) + '</td>' +
                    '<td><div class="row" style="gap:10px"><span class="hx-sec-ico sm">' + svg(secIcon(r.name)) + '</span><div style="min-width:0"><div class="cell-main ellipsis">' + esc(r.name) + '</div>' +
                    '<div class="cell-sub mono">' + esc(r.id) + '</div></div>' + (r.isActive ? '' : '<span class="badge badge-danger">Inactive</span>') +
                    '</div></td>' +
                    '<td>' + (r.groupingName ? '<span class="badge badge-primary">' + esc(r.groupingName) + '</span>' : '<span class="muted">—</span>') + '</td>' +
                    '<td class="hide-sm mono">' + (r.usageCount ? fmt(r.usageCount) : '<span class="muted">0</span>') + '</td>' +
                    '<td class="hide-sm">' + stamp(r.createdAt, r.createdBy) + '</td><td class="hide-sm">' + stamp(r.updatedAt, r.updatedBy) + '</td>' +
                    '<td class="rp-act-cell">' + RP.rowActions('data-hm="edit" data-id="' + esc(r.id) + '"', 'data-hm="del" data-id="' + esc(r.id) + '"',
                        { editTitle: 'Edit ' + r.name, delTitle: r.usageCount ? 'Mapped: has levels, cannot be deleted' : 'Delete ' + r.name }) + '</td></tr>';
            }).join('') + '</tbody></table></div>' + pager(d, 'data-hm="pg"', 'data-hm-size="1"');
    }

    function masterForm() {
        var n = document.getElementById('hm-name'), g = document.getElementById('hm-grp');
        return { name: clean(n ? n.value : ''), grouping: clean(g ? g.value : '') };
    }

    function saveMaster(btn) {
        var f = masterForm(), ed = HM.edit, errs = {};
        var name = ed ? ed.name : f.name;
        if (!name) errs.name = 'Hierarchy Name is required.';
        else if (name.length > NAME_MAX) errs.name = 'Hierarchy Name must not exceed ' + NAME_MAX + ' characters.';
        if (f.grouping.length > GROUPING_MAX) errs.groupingName = 'Grouping must not exceed ' + GROUPING_MAX + ' characters.';
        var form = document.getElementById('hm-form');
        if (showErrors(form, errs)) { toast('Please correct the highlighted fields.', 'err'); return; }
        btn.disabled = true;
        api('SaveHierarchyMaster', { id: ed ? ed.id : null, hierarchyName: name, groupingName: f.grouping || null }).then(function (row) {
            toast(ed ? '\'' + row.name + '\' updated.' : '\'' + row.name + '\' added to Hierarchy Master.');
            HM.edit = null;
            if (!ed) { HM.page = 1; HM.sortBy = 'createdAt'; HM.sortDir = 'desc'; }
            drawMasterForm();
            loadMasters().then(function () {
                var tr = document.querySelector('#hm-list tr[data-id="' + row.id + '"]');
                if (tr) tr.classList.add('hx-flash');
            });
            var nm = document.getElementById(ed ? 'hm-grp' : 'hm-name');
            if (nm && !ed) nm.focus();
        }).catch(function (e) {
            btn.disabled = false;
            showErrors(form, errorsOf(e));
            toast(e.message, 'err');
        });
    }

    function startMasterEdit(id) {
        var r = HM.data && HM.data.items.filter(function (x) { return x.id === id; })[0];
        if (!r) return;
        HM.edit = r;
        drawMasterForm();
        drawMasterList();
        var form = document.getElementById('hm-form');
        if (form) form.scrollIntoView({ behavior: 'smooth', block: 'start' });
        var g = document.getElementById('hm-grp');
        if (g) setTimeout(function () { g.focus(); g.select(); }, 250);
    }

    // ---------------- Add multiple

    function openBulk() {
        var rows = [];
        for (var i = 0; i < 5; i++) rows.push({ name: '', grouping: '', err: null });
        var groupings = (HM.data && (HM.data.groupingOptions || HM.data.groupings)) || [];
        var md = openModal(
            '<div class="hx-modal-head"><div class="row"><span class="hx-title-ico">' + svg('list') + '</span><div><h3>Add multiple hierarchies</h3>' +
            '<p class="small muted" style="margin:2px 0 0">Fill one row per hierarchy. Empty rows are skipped; nothing is saved if a row has an error.</p></div></div>' +
            '<button class="icon-btn" type="button" data-b="close" aria-label="Close">' + svg('x') + '</button></div>' +
            '<div class="hx-modal-body"><div class="hx-bulk-all"><label class="field-label" for="hb-all">Set grouping for all rows</label><div class="row">' +
            grpSelect('id="hb-all" style="min-width:220px"', '') + '<button class="btn" type="button" data-b="apply">Apply</button></div></div>' +
            '<div class="hx-bulk-scroll"><table class="tbl hx-tbl"><thead><tr><th style="width:44px">#</th><th>Hierarchy Name <span class="hx-req">*</span></th><th>Grouping</th><th style="width:48px"></th></tr></thead><tbody id="hb-rows"></tbody></table></div>' +
            '<button class="btn btn-sm btn-ghost" type="button" data-b="add" style="margin-top:10px">' + icon('plus') + 'Add row</button></div>' +
            '<div class="modal-foot"><span class="grow small muted" id="hb-count"></span><button class="btn" type="button" data-b="close">Cancel</button>' +
            '<button class="btn btn-primary" type="button" data-b="save">' + icon('save') + 'Save all</button></div>', 'xwide');
        var body = md.el.querySelector('#hb-rows');

        function draw() {
            body.innerHTML = rows.map(function (r, i) {
                return '<tr' + (r.err ? ' class="hx-row-err"' : '') + '><td class="mono muted">' + (i + 1) + '</td>' +
                    '<td><input class="input' + (r.err && r.err.hierarchyName ? ' invalid' : '') + '" data-i="' + i + '" data-k="name" maxlength="' + NAME_MAX + '" value="' + esc(r.name) + '" autocomplete="off"/>' +
                    (r.err && r.err.hierarchyName ? '<div class="field-error">' + esc(r.err.hierarchyName) + '</div>' : '') + '</td>' +
                    '<td>' + grpSelect('class="select' + (r.err && r.err.groupingName ? ' invalid' : '') + '" data-i="' + i + '" data-k="grouping"', r.grouping) +
                    (r.err && r.err.groupingName ? '<div class="field-error">' + esc(r.err.groupingName) + '</div>' : '') + '</td>' +
                    '<td><button class="icon-btn" type="button" data-b="del" data-i="' + i + '" aria-label="Remove row"' + (rows.length <= 1 ? ' disabled' : '') + '>' + svg('trash') + '</button></td></tr>';
            }).join('');
            count();
        }
        function count() {
            var n = rows.filter(function (r) { return clean(r.name); }).length;
            md.el.querySelector('#hb-count').textContent = n ? plural(n, 'row') + ' to save' : '';
        }
        md.el.addEventListener('input', function (e) {
            var i = e.target.getAttribute('data-i');
            if (i == null) return;
            rows[+i][e.target.getAttribute('data-k')] = e.target.value;
            count();
        });
        md.el.addEventListener('click', function (e) {
            var b = e.target.closest('[data-b]');
            if (!b || b.disabled) return;
            var a = b.getAttribute('data-b');
            if (a === 'close') { md.close(); return; }
            if (a === 'add') {
                if (rows.length >= 500) { toast('At most 500 rows at a time.', 'err'); return; }
                rows.push({ name: '', grouping: '', err: null }); draw();
                var last = body.querySelector('tr:last-child input'); if (last) last.focus();
                return;
            }
            if (a === 'del') { rows.splice(+b.getAttribute('data-i'), 1); draw(); return; }
            if (a === 'apply') {
                var g = clean(md.el.querySelector('#hb-all').value);
                rows.forEach(function (r) { r.grouping = g; }); draw();
                return;
            }
            if (a === 'save') save(b);
        });
        function save(btn) {
            var send = [], at = [], bad = 0, seen = {};
            rows.forEach(function (r, i) {
                r.err = null;
                var n = clean(r.name), g = clean(r.grouping);
                if (!n) return;   // a row without a name is empty (a grouping set for all rows does not make it a record)
                var e = {};
                if (n.length > NAME_MAX) e.hierarchyName = 'Must not exceed ' + NAME_MAX + ' characters.';
                else if (seen[n.toLowerCase()] != null) e.hierarchyName = 'Duplicate of row ' + (seen[n.toLowerCase()] + 1) + '.';
                else seen[n.toLowerCase()] = i;
                if (g.length > GROUPING_MAX) e.groupingName = 'Must not exceed ' + GROUPING_MAX + ' characters.';
                if (Object.keys(e).length) { r.err = e; bad++; }
                send.push({ hierarchyName: n, groupingName: g || null });
                at.push(i);
            });
            if (!send.length) { toast('Enter at least one hierarchy name.', 'err'); return; }
            if (bad) { draw(); toast(plural(bad, 'row') + ' need attention.', 'err'); return; }
            btn.disabled = true;
            api('SaveHierarchyMasters', { items: send }).then(function (res) {
                md.close();
                toast(plural(res.insertedCount, 'hierarchy') + ' added to Hierarchy Master.');
                HM.page = 1; HM.sortBy = 'createdAt'; HM.sortDir = 'desc';
                loadMasters();
            }).catch(function (e) {
                btn.disabled = false;
                var errs = errorsOf(e) || {};
                Object.keys(errs).forEach(function (k) {
                    var m = /^items\[(\d+)\]\.(\w+)$/.exec(k);
                    if (!m || at[+m[1]] == null) return;
                    var r = rows[at[+m[1]]];
                    r.err = r.err || {};
                    r.err[m[2]] = errs[k];
                });
                draw();
                toast(e.message, 'err');
            });
        }
        draw();
        var first = body.querySelector('input'); if (first) first.focus();
    }

    function bindMaster() {
        if (HM.bound) return;
        HM.bound = true;
        var search = RP.debounce(function () { HM.page = 1; loadMasters(); }, 300);
        VIEW.addEventListener('click', function (e) {
            if (!routeIs('hierarchy-master')) return;
            var b = e.target.closest('[data-hm]');
            if (!b || b.disabled) return;
            var a = b.getAttribute('data-hm');
            if (a === 'save') saveMaster(b);
            else if (a === 'clear') { drawMasterForm(); var n = document.getElementById('hm-name'); if (n) n.focus(); }
            else if (a === 'cancel') { HM.edit = null; drawMasterForm(); drawMasterList(); }
            else if (a === 'edit') startMasterEdit(b.getAttribute('data-id'));
            else if (a === 'del') deleteMaster(b.getAttribute('data-id'), b);
            else if (a === 'bulk') openBulk();
            else if (a === 'pg') { HM.page = +b.getAttribute('data-v'); loadMasters(); }
            else if (a === 'sort') {
                var k = b.getAttribute('data-k');
                if (HM.sortBy === k) HM.sortDir = HM.sortDir === 'asc' ? 'desc' : 'asc';
                else { HM.sortBy = k; HM.sortDir = k === 'name' || k === 'groupingName' ? 'asc' : 'desc'; }
                loadMasters();
            }
        });
        VIEW.addEventListener('input', function (e) {
            if (!routeIs('hierarchy-master')) return;
            if (e.target.id === 'hm-q') { HM.q = e.target.value.trim(); search(); }
            else if (e.target.id === 'hm-name' || e.target.id === 'hm-grp') {
                var f = e.target.closest('.field');
                if (f && f.classList.contains('invalid')) { f.classList.remove('invalid'); f.querySelector('.field-error').hidden = true; }
            }
        });
        VIEW.addEventListener('change', function (e) {
            if (!routeIs('hierarchy-master')) return;
            if (e.target.id === 'hm-grouping') { HM.grouping = e.target.value; HM.page = 1; loadMasters(); }
            else if (e.target.hasAttribute('data-hm-size')) { HM.pageSize = +e.target.value; HM.page = 1; loadMasters(); }
        });
        VIEW.addEventListener('keydown', function (e) {
            if (!routeIs('hierarchy-master') || e.key !== 'Enter') return;
            if (e.target.id === 'hm-name' || e.target.id === 'hm-grp') { e.preventDefault(); var b = VIEW.querySelector('[data-hm="save"]'); if (b) saveMaster(b); }
        });
    }

    /** Deletes a hierarchy after a confirm. One that is mapped (it has levels, or level mappings) is refused, here and by the service. */
    function deleteMaster(id, btn) {
        var r = HM.data && (HM.data.items || []).filter(function (x) { return x.id === id; })[0];
        if (!r) return;
        if (r.usageCount) { toast('This hierarchy level is already mapped and cannot be deleted.', 'err'); return; }
        RP.confirmBox({
            title: 'Delete hierarchy ' + r.name + '?', danger: true, ok: 'Delete',
            html: esc('It has no levels and no mappings. It is removed from Hierarchy Master and its name can be used again.')
        }).then(function (ok) {
            if (!ok) return;
            btn.disabled = true;
            api('DeleteHierarchyMaster', { id: r.id }).then(function () {
                toast('Hierarchy ' + r.name + ' deleted.');
                if (HM.edit && HM.edit.id === r.id) { HM.edit = null; drawMasterForm(); }
                loadMasters();
            }).catch(function (e) { btn.disabled = false; toast(e.message, 'err'); });
        });
    }

    // ================================================================== HIERARCHY CREATION
    // Hierarchy Type → Corporate (its group comes from the corporate-to-group mapping) or Group → Get.
    // Add Level: an existing hierarchy, or a new name (reused when it exists, created once when it does not) → Level Name /
    // Level Code / Email ID → Add to list (optional) → Save (all listed levels together, all or nothing).
    // Act as Cost Center (one hierarchy) · Set Report Filter (many) · hierarchies with their levels (inline edit, Active switch).

    var HC = {
        type: 'Group', corp: null, group: null,
        res: null, key: null, masters: [],
        pending: [], uid: 0, newMode: false,
        form: { hier: '', newName: '', levelName: '', levelCode: '', emailId: '' },
        open: {}, lv: {}, rf: null, saving: false
    };

    function hcKey() { return HC.type + ':' + (HC.corp ? HC.corp.id : '') + ':' + (HC.group ? HC.group.id : ''); }
    function hcGroupOfCorp() { return HC.corp && HC.corp.groupId ? HC.corp.groupId : null; }
    function hcScope() { return { type: HC.type, corporateId: HC.type === 'Corporate' && HC.corp ? HC.corp.id : null, groupId: HC.group ? HC.group.id : hcGroupOfCorp() }; }
    function hcLabel() {
        if (HC.type === 'Group') return HC.group ? HC.group.name : '';
        return HC.corp ? HC.corp.name + (groupName(HC.corp.groupId) ? ' · ' + groupName(HC.corp.groupId) : '') : '';
    }
    function groupName(gid) { var g = S.g && S.g[gid]; return g ? g.name || g.code : ''; }
    function sections() { return HC.res ? HC.res.sections : []; }
    function secById(id) { return sections().filter(function (s) { return s.id === id; })[0] || null; }
    function secByMaster(mid) { return sections().filter(function (s) { return s.hierarchyId === mid; })[0] || null; }
    function readOnly() { return !!(HC.res && HC.res.readOnly); }
    function loadedHere() { return HC.res && HC.key === hcKey(); }

    function renderCreation() {
        RP.setCrumbs([{ label: 'Hierarchy & Attribute Config', href: '#/hierarchy-config' }, { label: 'Hierarchy Creation' }]);
        bindCreation();
        VIEW.innerHTML =
            // no Back button or page heading: the console's header names the screen
            '<section class="card card-pad hx-card hc-scope" id="hc-scope"></section>' +
            '<div id="hc-stale"></div><div id="hc-result"></div>';
        drawScope();
        if (HC.res) { drawResult(); markStale(); } else drawIntro();
    }

    // ---------------- scope

    function drawScope() {
        var el = document.getElementById('hc-scope');
        if (!el) return;
        // the Group comes first for both types; for a corporate hierarchy the Corporate list then holds only that group's corporates
        var corp = HC.type === 'Corporate', noGroup = !HC.group;
        el.innerHTML = '<div class="hx-mark-head"><span class="hx-mark">' + svg('level') + '</span><div><h3 class="card-title hx-mark-title">Hierarchy Creation</h3>' +
            '<p class="card-sub">Choose the group (and, for a corporate hierarchy, its corporate), then click Get to add levels.</p></div>' +
            '<div class="hc-view-switch" id="hc-view-switch">' + viewSwitchHtml() + '</div></div>' +
            '<div class="hc-scope-grid">' +
            fld('type', 'Hierarchy Type', '<div class="seg" role="radiogroup" aria-label="Hierarchy Type">' +
                ['Group', 'Corporate'].map(function (t) {
                    return '<button type="button" role="radio" aria-checked="' + (HC.type === t) + '" class="' + (HC.type === t ? 'on' : '') + '" data-hx="type" data-v="' + t + '">' + icon(t === 'Group' ? 'group' : 'building') + t + '</button>';
                }).join('') + '</div>', { req: true }) +
            fld('groupId', 'Group', '<div class="combo"><div class="input-icon">' + icon('group') + '<input class="input" id="hc-gq" type="text" autocomplete="off" spellcheck="false" role="combobox" aria-expanded="false" aria-controls="hc-glist" placeholder="Search group by name or code…" value="' + esc(HC.group ? HC.group.name : '') + '"/></div>' +
                '<div class="combo-list" id="hc-glist" role="listbox" hidden></div></div>', { req: true, forId: 'hc-gq' }) +
            (corp
                ? fld('corporateId', 'Corporate', '<div class="combo"><div class="input-icon">' + icon('building') + '<input class="input" id="hc-cq" type="text" autocomplete="off" spellcheck="false" role="combobox" aria-expanded="false" aria-controls="hc-clist"' +
                    (noGroup ? ' disabled placeholder="Select a group first"' : ' placeholder="Search corporate of ' + esc(HC.group.name) + ' by name or code…"') + ' value="' + esc(HC.corp ? HC.corp.name : '') + '"/></div>' +
                    '<div class="combo-list" id="hc-clist" role="listbox" hidden></div></div>', { req: true, forId: 'hc-cq' })
                : '') +
            '<div class="hc-scope-actions">' + RP.getButton('data-hx="get"') + RP.clearButton('data-hx="clear"') +
            '<button class="btn" type="button" data-hx="upload" title="Add levels from an Excel or CSV file">' + icon('upload') + 'Upload</button>' +
            '<button class="btn" type="button" data-hx="download" title="Download the levels or the upload template">' + icon('download') + 'Download' + icon('chevronDown') + '</button>' +
            '</div></div>';
        RP.dirCombo({
            input: el.querySelector('#hc-gq'), list: el.querySelector('#hc-glist'),
            fetch: function (q, next) { return RP.dirPage('DirGroups', { q: q, top: 50 }, next); },
            row: function (x, q) {
                return '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + RP.markMatch(x.name || x.code || '', q) + '</div>' +
                    '<div class="small muted ellipsis mono">' + RP.markMatch(x.code || '', q) + '</div></div><span class="tree-meta">' + plural(x.corporateCount || 0, 'corporate') + '</span>';
            },
            label: function () { return HC.group ? HC.group.name : ''; },
            pick: function (x) {
                var changed = !HC.group || HC.group.id !== x.id;
                HC.group = { id: x.id, name: x.name || x.code, code: x.code };
                if (changed && HC.corp && HC.corp.groupId !== x.id) HC.corp = null;   // a corporate of another group is not kept
                showErrors(el, {});
                if (corp) { drawScope(); var ci = document.getElementById('hc-cq'); if (ci && !HC.corp) ci.focus(); }
                else el.querySelector('#hc-gq').value = HC.group.name;
                markStale();
            }
        });
        if (corp && !noGroup) {
            RP.dirCombo({
                input: el.querySelector('#hc-cq'), list: el.querySelector('#hc-clist'),
                fetch: function (q, next) { return RP.dirPage('DirCorporates', { groupId: HC.group.id, q: q, top: 50 }, next); },
                row: function (x, q) {
                    return '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + RP.markMatch(x.name || '', q) + '</div>' +
                        '<div class="small muted ellipsis"><span class="mono">' + RP.markMatch(x.code || '', q) + '</span></div></div>';
                },
                label: function () { return HC.corp ? HC.corp.name : ''; },
                pick: function (x) {
                    HC.corp = { id: x.id, name: x.name || x.code, code: x.code, groupId: x.groupId || HC.group.id };
                    el.querySelector('#hc-cq').value = HC.corp.name;
                    showErrors(el, {});
                    markStale();
                }
            });
        }
    }

    function drawAutoGroup() {
        var el = document.getElementById('hc-auto');
        if (!el) return;
        var c = HC.corp;
        el.innerHTML = !c ? '<span class="muted small">Assigned from the corporate</span>'
            : c.groupId ? '<span class="hc-auto-val">' + icon('link') + '<b class="ellipsis">' + esc(groupName(c.groupId) || ('Group ' + c.groupId)) + '</b><span class="badge badge-success">Auto-mapped</span></span>'
                : '<span class="hc-auto-val warn">' + icon('alert') + 'No group is mapped to this corporate</span>';
    }

    function drawIntro(text) {
        var el = document.getElementById('hc-result');
        if (el) el.innerHTML = '<section class="card hx-card">' + RP.emptyState('sitemap', 'Select a corporate or a group',
            text || 'Select the group. For a corporate hierarchy choose Corporate, then pick one of that group\'s corporates. Then click Get.') + '</section>';
    }

    function markStale() {
        var el = document.getElementById('hc-stale');
        if (!el) return;
        if (!HC.res) { el.innerHTML = ''; return; }
        var stale = HC.key !== hcKey();
        if (stale && !HC.pending.length) { resetResult(); drawIntro('Selection changed. Click Get to load the hierarchies of the new selection.'); el.innerHTML = ''; return; }
        el.innerHTML = stale ? '<div class="warn-note hx-note">' + icon('alert') + '<span>Selection changed. Click Get to load it. ' +
            plural(HC.pending.length, 'listed level') + ' of the previous selection are kept until then.</span></div>' : '';
    }

    function resetResult() {
        HC.res = null; HC.key = null; HC.pending = []; HC.open = {}; HC.lv = {}; HC.rf = null; HC.newMode = false;
        HC.form = { hier: '', newName: '', levelName: '', levelCode: '', emailId: '' };
    }

    function checkScope() {
        var errs = {};
        if (!HC.group) errs.groupId = 'Group is required.';
        if (HC.type === 'Corporate' && !HC.corp) errs.corporateId = HC.group ? 'Corporate is required.' : 'Select a group first, then the corporate.';
        if (showErrors(document.getElementById('hc-scope'), errs)) { toast(Object.keys(errs).map(function (k) { return errs[k]; }).join(' '), 'err'); return false; }
        return true;
    }

    /** Loads (again) what the selection has. announce: a toast with what was found. */
    function get(announce) {
        if (!checkScope()) return Promise.resolve(null);
        var sameScope = loadedHere();
        var go = function () {
            if (!sameScope) {
                resetResult();
                var el = document.getElementById('hc-result');
                if (el) el.innerHTML = '<section class="card hx-card"><div class="loading-screen" style="min-height:160px"><div class="spinner"></div></div></section>';
            }
            var sc = hcScope();
            return api('HierarchyResolve?' + RP.qs(sc)).then(function (res) {
                if (!routeIs('hierarchy-creation')) return res;
                HC.res = res; HC.key = hcKey(); HC.masters = res.masters; HC.rf = null;
                // levels are read again for the hierarchies that are open; the others when opened
                Object.keys(HC.lv).forEach(function (id) { if (!secById(+id)) delete HC.lv[id]; else HC.lv[id].data = null; });
                if (!sameScope) res.sections.forEach(function (s, i) { HC.open[s.id] = res.sections.length <= 2 || i === 0; });
                markStale();
                drawResult();
                if (announce) {
                    var n = res.sections.length;
                    toast(n ? plural(n, 'hierarchy') + ' loaded for ' + hcLabel() + (res.mode === 'inherited' ? ' (group hierarchy, view only).' : '.')
                        : hcLabel() + ' has no ' + HC.type.toLowerCase() + ' hierarchy yet — add a level to create one.');
                }
                return res;
            }).catch(function (e) {
                showErrors(document.getElementById('hc-scope'), errorsOf(e));
                if (!sameScope) { var el2 = document.getElementById('hc-result'); if (el2) el2.innerHTML = '<section class="card hx-card">' + RP.emptyState('alert', 'Could not load the hierarchies', e.message) + '</section>'; }
                toast(e.message, 'err');
                return null;
            });
        };
        if (!sameScope && HC.pending.length) {
            return RP.confirmBox({ title: 'Discard listed records?', html: esc(plural(HC.pending.length, 'listed level') + ' of the previous selection have not been saved. Loading another selection discards them.'), ok: 'Discard and load', danger: true })
                .then(function (ok) { return ok ? go() : null; });
        }
        return go();
    }

    // ---------------- result layout

    function drawResult() {
        var el = document.getElementById('hc-result');
        if (!el || !HC.res) return;
        var inh = HC.res.mode === 'inherited';
        el.innerHTML = (inh ? '<div class="info-note hx-note">' + icon('link') + '<span class="grow">' + esc(HC.corp ? HC.corp.name : 'This corporate') +
            ' has no corporate hierarchy yet and uses the hierarchy of its group ' + esc(groupName(hcGroupOfCorp())) + ' (shown below, view only). ' +
            'Saving a level creates its own corporate hierarchy, or copy the group hierarchy first.</span>' +
            '<button class="btn btn-sm btn-primary" type="button" data-hx="copy">' + icon('copy') + 'Copy group hierarchy</button></div>' : '') +
            '<div class="hc-work" id="hc-work"><section class="card hx-card hc-entry" id="hc-entry"></section><section class="card hx-card hc-settings" id="hc-settings"></section></div>' +
            '<section class="card hx-card" id="hc-list"><div class="card-head"><div class="row"><span class="hx-title-ico">' + svg('layers') + '</span><div><h3 class="card-title">Hierarchies</h3><p class="card-sub" id="hc-list-meta"></p></div></div>' +
            '<div class="row"><button class="btn btn-sm btn-ghost" type="button" data-hx="expand">' + icon('chevronDown') + 'Expand all</button>' +
            '<button class="btn btn-sm btn-ghost" type="button" data-hx="collapse">' + icon('chevronUp') + 'Collapse all</button></div></div>' +
            '<div id="hc-sections"></div></section>';
        drawEntry();
        drawSettings();
        drawSections();
        applyView();
    }

    // ---------------- View (the Hierarchies list) / Add Level (the form and the cost center card), like Create Attribute's View / Create
    function viewSwitchHtml() {
        return HC.view === 'list'
            ? '<button class="btn" type="button" data-hx="view-form" title="Back to Add Level and the cost center settings">' + icon('plus') + 'Add Level</button>'
            : '<button class="btn" type="button" data-hx="view-list" title="Show the hierarchies and their levels">' + icon('list') + 'View</button>';
    }
    function applyView() {
        var list = HC.view === 'list', w = document.getElementById('hc-work'), l = document.getElementById('hc-list'), sw = document.getElementById('hc-view-switch');
        if (w) w.hidden = list;
        if (l) l.hidden = !list;
        if (sw) sw.innerHTML = viewSwitchHtml();
    }
    function setView(v) {
        if (v === 'list' && !HC.res) { toast('Choose the group' + (HC.type === 'Corporate' ? ' and corporate' : '') + ' and click Get first.', 'err'); return; }
        HC.view = v; applyView();
    }

    // ---------------- Add Level

    /** The hierarchy of the form: { hierarchyId, name, sectionId, isNew } or null. */
    function current() {
        if (HC.newMode) {
            var name = clean(HC.form.newName);
            if (!name) return null;
            var m = HC.masters.filter(function (x) { return same(x.name, name); })[0];
            if (m) { var s = secByMaster(m.id); return { hierarchyId: m.id, name: m.name, sectionId: s && !readOnly() ? s.id : null, isNew: false }; }
            return { hierarchyId: null, name: name, sectionId: null, isNew: true };
        }
        var hid = HC.form.hier;
        if (!hid) return null;
        var mm = HC.masters.filter(function (x) { return x.id === hid; })[0];
        var sec = secByMaster(hid);
        return { hierarchyId: hid, name: mm ? mm.name : hid, sectionId: sec && !readOnly() ? sec.id : null, isNew: false };
    }

    function drawEntry() {
        var el = document.getElementById('hc-entry');
        if (!el) return;
        var f = HC.form, inScope = {}, opts = '';
        var own = readOnly() ? [] : sections();
        own.forEach(function (s) { inScope[s.hierarchyId] = 1; });
        // One plain list of Hierarchy Master names: those already in this selection first (an inactive one greyed out), then the rest.
        opts += own.map(function (s) {
            var usable = s.masterActive !== false;
            return '<option value="' + esc(s.hierarchyId) + '"' + (f.hier === s.hierarchyId ? ' selected' : '') + (usable ? '' : ' disabled') + '>' + esc(s.hierarchyName) + '</option>';
        }).join('');
        var rest = HC.masters.filter(function (m) { return !inScope[m.id] && m.isActive; });
        opts += rest.map(function (m) {
            return '<option value="' + esc(m.id) + '"' + (f.hier === m.id ? ' selected' : '') + '>' + esc(m.name) + '</option>';
        }).join('');
        var toggle = '';   // hierarchies are created in Hierarchy Master only (no + New hierarchy here)
        var hierCtl = HC.newMode
            ? '<input class="input" id="hc-new" maxlength="' + NAME_MAX + '" autocomplete="off" placeholder="New hierarchy name, e.g. Business Unit" value="' + esc(f.newName) + '"/><div class="hc-new-hint" id="hc-new-hint"></div>'
            : '<select class="select" id="hc-hier"><option value="">Select a hierarchy</option>' + opts + '</select>';
        el.innerHTML =
            '<div class="card-head"><div class="row"><span class="hx-title-ico primary">' + svg('plus') + '</span><div><h3 class="card-title">Add Level</h3>' +
            '<p class="card-sub">Pick a hierarchy, then enter the level. New hierarchies are added in Hierarchy Master.</p></div></div></div>' +
            '<div class="card-pad"><div class="hc-entry-grid">' +
            fld('hierarchy', 'Hierarchy', hierCtl, { req: true, cls: 'hc-full' }) +
            fld('levelName', 'Level Name', '<input class="input" id="hc-lname" maxlength="' + LEVEL_NAME_MAX + '" autocomplete="off" placeholder="e.g. Hyderabad" value="' + esc(f.levelName) + '"/>', { req: true, forId: 'hc-lname' }) +
            fld('levelCode', 'Level Code', '<input class="input" id="hc-lcode" maxlength="' + CODE_MAX + '" autocomplete="off" placeholder="e.g. HYD" value="' + esc(f.levelCode) + '"/>', { req: true, forId: 'hc-lcode' }) +
            fld('emailId', 'Email ID', '<input class="input" id="hc-lmail" maxlength="1000" autocomplete="off" placeholder="name@company.com, other@company.com" value="' + esc(f.emailId) + '"/>', { cls: 'hc-full', forId: 'hc-lmail', hint: 'Optional. Separate multiple emails with commas.' }) +
            '</div><div class="hc-existing" id="hc-existing" hidden></div>' +
            '<div class="hc-entry-actions"><span class="small muted row" style="gap:6px">' + icon('info') + 'Add to list lets you save several levels together.</span><span class="grow"></span>' +
            '<button class="btn" type="button" data-hx="add">' + icon('plus') + 'Add to list</button>' +
            '<button class="btn btn-primary" type="button" data-hx="save">' + icon('save') + 'Save</button></div>' +
            '<div id="hc-pending"></div></div>';
        newHint();
        drawExisting();
        drawPending();
    }

    /** A typed name that already exists is never created again: the existing hierarchy is used. */
    function newHint(commit) {
        var el = document.getElementById('hc-new-hint');
        if (!el || !HC.newMode) return;
        var name = clean(HC.form.newName);
        var m = name && HC.masters.filter(function (x) { return same(x.name, name); })[0];
        el.className = 'hc-new-hint';
        if (!name) { el.textContent = ''; return; }
        if (m && !m.isActive) { el.className += ' warn'; el.textContent = '\'' + m.name + '\' exists in Hierarchy Master but is inactive.'; return; }
        if (m) {
            el.className += ' info';
            el.textContent = '\'' + m.name + '\' already exists — the existing hierarchy is used, no duplicate is created.';
            if (commit) {
                HC.newMode = false; HC.form.hier = m.id; HC.form.newName = '';
                var keep = { n: HC.form.levelName, c: HC.form.levelCode, e: HC.form.emailId };
                drawEntry();
                HC.form.levelName = keep.n; HC.form.levelCode = keep.c; HC.form.emailId = keep.e;
                toast('\'' + m.name + '\' already exists. The level is added under the existing hierarchy.');
            }
            return;
        }
        el.className += ' ok';
        el.textContent = 'New hierarchy \'' + name + '\' will be created when you save.';
    }

    var existingSeq = 0;
    function drawExisting() {
        var el = document.getElementById('hc-existing');
        if (!el) return;
        var cur = current(), my = ++existingSeq;
        if (!cur) { el.hidden = true; return; }
        el.hidden = false;
        if (!cur.sectionId) {
            el.innerHTML = icon('info') + '<span>' + esc(cur.isNew ? '\'' + cur.name + '\' is a new hierarchy. It is created together with its first level when you save.'
                : '\'' + cur.name + '\' is not part of this ' + HC.type.toLowerCase() + ' hierarchy yet. It is added when you save its first level.') + '</span>';
            return;
        }
        el.innerHTML = '<span class="muted small">Loading existing levels…</span>';
        api('HierarchyLevels?' + RP.qs(Object.assign(hcScope(), { sectionId: cur.sectionId, pageSize: 12, sortBy: 'createdAt', sortDir: 'desc' }))).then(function (d) {
            if (my !== existingSeq) return;
            el.innerHTML = '<b>' + esc(cur.name) + ' · ' + plural(d.total, 'existing level') + '</b>' +
                (d.total ? '<div class="hc-chips">' + d.items.map(function (l) {
                    return '<span class="hc-lv-chip' + (l.isActive ? '' : ' off') + '" title="' + esc(l.levelCode) + '">' + esc(l.levelName) + '</span>';
                }).join('') + (d.total > d.items.length ? '<span class="hc-lv-chip more">+' + fmt(d.total - d.items.length) + ' more</span>' : '') + '</div>'
                    : '<span class="muted small">No levels yet — this will be the first one.</span>');
        }).catch(function (e) { if (my === existingSeq) el.innerHTML = '<span class="muted small">' + esc(e.message) + '</span>'; });
    }

    function hierKey(x) { return x.hierarchyId ? '#' + x.hierarchyId : 'n:' + String(x.name).toLowerCase(); }

    function readForm() {
        return { cur: current(), levelName: clean(HC.form.levelName), levelCode: HC.form.levelCode.trim(), emailId: HC.form.emailId.trim() };
    }
    function formEmpty() { return !HC.form.levelName.trim() && !HC.form.levelCode.trim() && !HC.form.emailId.trim(); }

    function checkForm(v) {
        var errs = checkLevel(v);
        if (!v.cur) errs.hierarchy = HC.newMode ? 'Enter the new hierarchy name.' : 'Select a hierarchy.';
        else if (v.cur.name.length > NAME_MAX) errs.hierarchy = 'Hierarchy Name must not exceed ' + NAME_MAX + ' characters.';
        else if (HC.newMode) { var m = HC.masters.filter(function (x) { return same(x.name, v.cur.name); })[0]; if (m && !m.isActive) errs.hierarchy = '\'' + m.name + '\' is inactive in Hierarchy Master.'; }
        if (v.cur && !errs.levelCode && !errs.levelName) {
            var k = hierKey(v.cur);
            for (var i = 0; i < HC.pending.length; i++) {
                var p = HC.pending[i];
                if (hierKey(p) !== k) continue;
                if (same(p.levelCode, v.levelCode)) { errs.levelCode = 'Level code \'' + v.levelCode + '\' is already in the list for ' + v.cur.name + '.'; break; }
                if (same(p.levelName, v.levelName)) { errs.levelName = 'Level name \'' + v.levelName + '\' is already in the list for ' + v.cur.name + '.'; break; }
            }
        }
        return errs;
    }

    function toItem(v) {
        return { uid: ++HC.uid, hierarchyId: v.cur.hierarchyId, name: v.cur.name, isNew: v.cur.isNew, levelName: v.levelName, levelCode: v.levelCode, emailId: parseEmails(v.emailId).value || '', errors: null };
    }

    function resetLevelFields() {
        HC.form.levelName = ''; HC.form.levelCode = ''; HC.form.emailId = '';
        ['hc-lname', 'hc-lcode', 'hc-lmail'].forEach(function (id) { var i = document.getElementById(id); if (i) i.value = ''; });
        var en = document.getElementById('hc-entry');
        if (en) en.querySelectorAll('[data-f="levelName"],[data-f="levelCode"],[data-f="emailId"]').forEach(function (f) { f.classList.remove('invalid'); f.querySelector('.field-error').hidden = true; });
    }

    function addToList() {
        if (!loadedHere()) { toast('Click Get to load the current selection first.', 'err'); return; }
        var v = readForm(), errs = checkForm(v);
        if (showErrors(document.getElementById('hc-entry'), errs)) { toast('Please correct the highlighted fields.', 'err'); return; }
        var it = toItem(v);
        HC.pending.push(it);
        resetLevelFields();
        drawPending();
        var n = document.getElementById('hc-lname'); if (n) n.focus();
        var tr = document.querySelector('#hc-pending tr[data-uid="' + it.uid + '"]'); if (tr) tr.classList.add('hx-flash');
    }

    function saveLevels(btn) {
        if (HC.saving) return;
        if (!loadedHere()) { toast('Click Get to load the current selection before saving.', 'err'); return; }
        var items = HC.pending.slice(), formItem = null;
        var entry = document.getElementById('hc-entry');
        if (!formEmpty() || !items.length) {
            var v = readForm(), errs = checkForm(v);
            if (showErrors(entry, errs)) {
                toast(items.length ? 'Correct the form, or clear it to save only the listed levels.' : 'Please correct the highlighted fields.', 'err');
                return;
            }
            formItem = toItem(v);
            items.push(formItem);
        } else showErrors(entry, {});
        HC.pending.forEach(function (p) { p.errors = null; });
        drawPending();
        HC.saving = true;
        btn.disabled = true;
        var sc = hcScope();
        var newName = HC.newMode && formItem ? formItem.name : null;
        api('SaveHierarchyLevels', {
            type: sc.type, corporateId: sc.corporateId, groupId: sc.groupId,
            items: items.map(function (p) { return { hierarchyId: p.hierarchyId, hierarchyName: p.hierarchyId ? null : p.name, levelName: p.levelName, levelCode: p.levelCode, emailId: p.emailId || null }; })
        }).then(function (res) {
            HC.saving = false;
            HC.pending = HC.pending.filter(function (p) { return items.indexOf(p) < 0; });
            resetLevelFields();
            var parts = [plural(res.insertedCount, 'level') + ' saved to ' + res.saved.map(function (s) { return s.hierarchyName; }).join(', ') + '.'];
            if (res.createdHierarchies.length) parts.push('New hierarchy created: ' + res.createdHierarchies.join(', ') + '.');
            if (HC.res.mode !== 'corporate' && HC.res.mode !== 'group') parts.push(HC.type + ' hierarchy created for ' + hcLabel() + '.');
            toast(parts.join(' '));
            HC.res.mode = HC.type === 'Group' ? 'group' : 'corporate';
            HC.res.readOnly = false;
            HC.res.sections = res.sections;
            HC.masters = res.masters;
            HC.rf = null;
            res.saved.forEach(function (s) {
                HC.open[s.sectionId] = true;
                HC.lv[s.sectionId] = lvState(s.sectionId);
                HC.lv[s.sectionId].sortBy = 'createdAt'; HC.lv[s.sectionId].sortDir = 'desc'; HC.lv[s.sectionId].flash = res.ids;
            });
            if (newName) { var m = HC.masters.filter(function (x) { return same(x.name, newName); })[0]; HC.newMode = false; HC.form.newName = ''; if (m) HC.form.hier = m.id; }
            drawResult();
            var n = document.getElementById('hc-lname'); if (n) n.focus({ preventScroll: true });
        }).catch(function (e) {
            HC.saving = false;
            btn.disabled = false;
            var errs = errorsOf(e);
            if (e.status === 422 && errs) {
                var formErrs = {};
                Object.keys(errs).forEach(function (k) {
                    var m = /^items\[(\d+)\]\.(\w+)$/.exec(k);
                    if (!m) return;
                    var it = items[+m[1]];
                    if (!it) return;
                    if (it === formItem) formErrs[m[2]] = errs[k];
                    else { it.errors = it.errors || {}; it.errors[m[2]] = errs[k]; }
                });
                showErrors(entry, formErrs);
                drawPending();
            }
            toast(e.message, 'err');   // nothing was saved: the list and the form are kept
        });
    }

    function drawPending() {
        var el = document.getElementById('hc-pending');
        if (!el) return;
        if (!HC.pending.length) { el.innerHTML = ''; return; }
        var bad = HC.pending.filter(function (p) { return p.errors; }).length;
        el.innerHTML = '<div class="hc-pending"><div class="hc-pending-head"><div><b>Listed levels · ' + HC.pending.length + '</b>' +
            '<div class="small ' + (bad ? 'warn-text' : 'muted') + '">' + (bad ? plural(bad, 'record') + ' need attention. Nothing was saved.' : 'Not saved yet. Click Save to store them together.') + '</div></div>' +
            '<button class="btn btn-sm btn-ghost" type="button" data-hx="clear-list">' + icon('x') + 'Clear list</button></div>' +
            '<div class="table-wrap hc-pending-scroll"><table class="tbl hx-tbl"><thead><tr><th style="width:40px">#</th><th>Hierarchy</th><th>Level Name</th><th>Level Code</th><th>Email ID</th><th style="width:48px"></th></tr></thead><tbody>' +
            HC.pending.map(function (p, i) {
                return '<tr data-uid="' + p.uid + '"' + (p.errors ? ' class="hx-row-err"' : '') + '><td class="mono muted">' + (i + 1) + '</td>' +
                    '<td><span class="row" style="gap:6px"><span class="hx-sec-ico xs">' + svg(secIcon(p.name)) + '</span>' + esc(p.name) + (p.isNew ? '<span class="badge badge-primary">New</span>' : '') + '</span></td>' +
                    '<td class="strong">' + esc(p.levelName) + '</td><td><span class="hx-code">' + esc(p.levelCode) + '</span></td><td>' + emailChips(p.emailId) + '</td>' +
                    '<td><button class="icon-btn" type="button" data-hx="unlist" data-uid="' + p.uid + '" aria-label="Remove from list">' + svg('x') + '</button></td></tr>' +
                    (p.errors ? '<tr class="hx-row-err-msg"><td></td><td colspan="5">' + icon('alert') + esc(Object.keys(p.errors).map(function (k) { return p.errors[k]; }).join(' ')) + '</td></tr>' : '');
            }).join('') + '</tbody></table></div></div>';
    }

    // ---------------- Act as Cost Center / Set Report Filter

    function savedRf() { return sections().filter(function (s) { return s.setReportFilter; }).map(function (s) { return s.id; }); }
    function rfDraft() { return HC.rf || savedRf(); }
    function rfDirty() {
        var a = rfDraft(), b = savedRf();
        return a.length !== b.length || b.some(function (x) { return a.indexOf(x) < 0; });
    }

    function drawSettings() {
        var el = document.getElementById('hc-settings');
        if (!el) return;
        var list = sections(), ro = readOnly() || !list.length;
        var cc = list.filter(function (s) { return s.actAsCostCenter; })[0];
        var draft = rfDraft(), dirty = rfDirty();
        el.innerHTML =
            '<div class="card-head"><div class="row"><span class="hx-title-ico">' + svg('sliders') + '</span><div><h3 class="card-title">Cost center &amp; report filters</h3>' +
            '<p class="card-sub">' + (readOnly() ? 'View only: this corporate uses the group hierarchy.' : !list.length ? 'Available once at least one hierarchy has been saved.' : 'Applies to this ' + HC.type.toLowerCase() + ' hierarchy.') + '</p></div></div></div>' +
            '<div class="card-pad hc-set">' +
            '<div class="hc-set-block"><div class="hc-set-head"><span class="hc-set-ico cc">' + svg('wallet') + '</span><div><b>Act as Cost Center</b><div class="small muted">Only one hierarchy. Choosing another moves the assignment.</div></div></div>' +
            '<select class="select" id="hc-cc"' + (ro ? ' disabled' : '') + '><option value="">No cost center hierarchy</option>' + list.map(function (s) {
                return '<option value="' + s.id + '"' + (cc && cc.id === s.id ? ' selected' : '') + '>' + esc(s.hierarchyName) + ' · ' + plural(s.levelCount, 'level') + (s.isActive ? '' : ' · inactive') + '</option>';
            }).join('') + '</select>' +
            '<div class="hc-set-now">' + (cc ? '<span class="hc-tag cc">' + icon('wallet') + 'Current: <b>' + esc(cc.hierarchyName) + '</b></span>' : '<span class="muted small">No hierarchy is the cost center.</span>') + '</div></div>' +
            '<div class="hc-set-block"><div class="hc-set-head"><span class="hc-set-ico rf">' + svg('filter') + '</span><div><b>Set Report Filter</b><div class="small muted">Any number of hierarchies, independent of the cost center.</div></div></div>' +
            (list.length ? '<div class="chips hc-rf-chips">' + list.map(function (s) {
                var on = draft.indexOf(s.id) >= 0;
                return '<button type="button" class="chip' + (on ? ' on' : '') + '" data-hx="rf" data-id="' + s.id + '"' + (ro ? ' disabled' : '') + ' aria-pressed="' + on + '">' + (on ? icon('check') : '') + esc(s.hierarchyName) + '</button>';
            }).join('') + '</div>' : '<span class="muted small">No hierarchies yet.</span>') +
            (dirty && !ro ? '<div class="hc-rf-actions"><button class="btn btn-sm btn-ghost" type="button" data-hx="rf-undo">Undo</button>' +
                '<button class="btn btn-sm btn-primary" type="button" data-hx="rf-save">' + icon('save') + 'Save filters</button></div>' : '') +
            '</div></div>';
    }

    function setCostCenter(sectionId) {
        var list = sections(), cur = list.filter(function (s) { return s.actAsCostCenter; })[0];
        if ((cur ? cur.id : null) === sectionId) return;
        var target = sectionId ? secById(sectionId) : null;
        var ask = cur ? RP.confirmBox({
            title: target ? 'Change the cost center hierarchy?' : 'Remove the cost center hierarchy?',
            html: esc(target ? 'Only one hierarchy can act as cost center. \'' + cur.hierarchyName + '\' will no longer be the cost center and \'' + target.hierarchyName + '\' will be assigned.'
                : '\'' + cur.hierarchyName + '\' will no longer act as cost center.'),
            ok: target ? 'Change cost center' : 'Remove'
        }) : Promise.resolve(true);
        ask.then(function (ok) {
            if (!ok) { drawSettings(); return; }
            var sc = hcScope();
            api('HierarchyCostCenter', { type: sc.type, corporateId: sc.corporateId, groupId: sc.groupId, sectionId: sectionId }).then(function (res) {
                HC.res.sections = res.sections;
                sectionsChanged();
                toast(res.current ? '\'' + res.current + '\' now acts as cost center' + (res.previous ? ' (replaces \'' + res.previous + '\').' : '.') : '\'' + res.previous + '\' no longer acts as cost center.');
            }).catch(function (e) { toast(e.message, 'err'); drawSettings(); });
        });
    }

    function saveFilters(ids) {
        var sc = hcScope();
        return api('HierarchyReportFilters', { type: sc.type, corporateId: sc.corporateId, groupId: sc.groupId, sectionIds: ids }).then(function (res) {
            HC.res.sections = res.sections;
            HC.rf = null;
            sectionsChanged();
            toast(ids.length ? plural(ids.length, 'hierarchy') + (ids.length === 1 ? ' is' : ' are') + ' set as report filter.' : 'No hierarchy is a report filter now.');
        }).catch(function (e) { toast(e.message, 'err'); drawSettings(); });
    }

    /** Section flags changed (cost center, report filter, active): redraw what shows them. */
    function sectionsChanged() {
        drawSettings();
        drawSections();
        var sel = document.getElementById('hc-hier');
        if (sel) { var keep = HC.form.hier; drawEntry(); HC.form.hier = keep; }
    }

    // ---------------- hierarchies and their levels

    function lvState(id) {
        return HC.lv[id] || (HC.lv[id] = { q: '', active: '', page: 1, pageSize: 10, sortBy: '', sortDir: 'asc', data: null, edit: null, flash: null, seq: 0 });
    }

    function drawSections() {
        var el = document.getElementById('hc-sections');
        if (!el || !HC.res) return;
        var list = sections(), ro = readOnly();
        var cc = list.filter(function (s) { return s.actAsCostCenter; })[0];
        var levels = list.reduce(function (a, s) { return a + s.levelCount; }, 0);
        var meta = document.getElementById('hc-list-meta');
        if (meta) meta.textContent = plural(list.length, 'hierarchy') + ' · ' + plural(levels, 'level') + ' · ' + (HC.res.mode === 'inherited' ? 'Group' : HC.type) + ' · ' + hcLabel() +
            (cc ? ' · Cost center: ' + cc.hierarchyName : '') + (ro ? ' · view only' : '');
        if (!list.length) {
            el.innerHTML = RP.emptyState('layers', 'No ' + HC.type.toLowerCase() + ' hierarchy yet', 'Choose or create a hierarchy in Add Level and save its first level. It appears here at once.');
            return;
        }
        el.innerHTML = list.map(function (s) { return '<section class="hc-sec' + (HC.open[s.id] ? ' open' : '') + (s.isActive ? '' : ' inactive') + '" data-sec="' + s.id + '"></section>'; }).join('');
        list.forEach(function (s) { drawSection(s.id); });
    }

    function drawSection(id) {
        var el = document.querySelector('#hc-sections [data-sec="' + id + '"]'), s = secById(id);
        if (!el || !s) return;
        var ro = readOnly(), open = !!HC.open[id], type = HC.res.mode === 'inherited' ? 'Group' : HC.type;
        el.className = 'hc-sec' + (open ? ' open' : '') + (s.isActive ? '' : ' inactive');
        var st = lvState(id);
        el.innerHTML = '<div class="hc-sec-head"><button type="button" class="hc-sec-toggle" data-hx="sec-toggle" data-id="' + id + '" aria-expanded="' + open + '">' +
            '<span class="hc-chev">' + svg('chevronRight') + '</span><span class="hx-sec-ico">' + svg(secIcon(s.hierarchyName)) + '</span>' +
            '<span class="hc-sec-title"><b class="ellipsis">' + esc(s.hierarchyName) + '</b><span class="small muted">' + (s.groupingName ? esc(s.groupingName) + ' · ' : '') + fmt(s.activeLevelCount) + ' active of ' + fmt(s.levelCount) + '</span></span></button>' +
            '<div class="hc-sec-badges"><span class="badge ' + (type === 'Corporate' ? 'badge-success' : 'badge-primary') + '">' + type + '</span>' +
            (s.actAsCostCenter ? '<span class="hc-tag cc">' + icon('wallet') + 'Cost Center</span>' : '') +
            (s.setReportFilter ? '<span class="hc-tag rf">' + icon('filter') + 'Report Filter</span>' : '') +
            (s.isActive ? '' : '<span class="badge badge-danger">Inactive</span>') + (ro ? '<span class="badge badge-warn">View only</span>' : '') +
            '<span class="hc-count">' + plural(s.levelCount, 'level') + '</span></div>' +
            (ro ? '' : '<button class="icon-btn" type="button" data-hx="sec-menu" data-id="' + id + '" aria-label="Hierarchy actions" title="Hierarchy actions">' + svg('more') + '</button>') + '</div>' +
            (open ? '<div class="hc-sec-body"><div class="hc-lv-tools"><span class="row strong small" style="gap:6px">' + icon('list') + 'Levels</span><span class="grow"></span>' +
                '<div class="input-icon hx-search sm">' + icon('search') + '<input class="input" type="search" data-hx-q="' + id + '" placeholder="Search name, code or email…" autocomplete="off" value="' + esc(st.q) + '"/></div>' +
                '<select class="select" data-hx-active="' + id + '" style="width:150px" aria-label="Filter by status"><option value="">All statuses</option><option value="1"' + (st.active === '1' ? ' selected' : '') + '>Active</option><option value="0"' + (st.active === '0' ? ' selected' : '') + '>Inactive</option></select></div>' +
                '<div data-lv="' + id + '"><div class="loading-screen" style="min-height:120px"><div class="spinner"></div></div></div></div>' : '') ;
        if (open) { if (st.data) drawLevels(id); else loadLevels(id); }
    }

    function loadLevels(id) {
        var st = lvState(id), my = ++st.seq;
        return api('HierarchyLevels?' + RP.qs(Object.assign(hcScope(), { sectionId: id, search: st.q, active: st.active, page: st.page, pageSize: st.pageSize, sortBy: st.sortBy, sortDir: st.sortDir }))).then(function (d) {
            if (my !== st.seq) return;
            st.data = d; st.page = d.page;
            drawLevels(id);
        }).catch(function (e) {
            var el = document.querySelector('[data-lv="' + id + '"]');
            if (el) el.innerHTML = RP.emptyState('alert', 'Could not load the levels', e.message);
        });
    }

    function drawLevels(id) {
        var el = document.querySelector('[data-lv="' + id + '"]'), st = lvState(id), d = st.data, ro = readOnly();
        if (!el || !d) return;
        if (!d.items.length) {
            el.innerHTML = st.q || st.active ? RP.emptyState('search', 'No level matches', 'Change the search or the status filter.')
                : RP.emptyState('list', 'No levels yet', ro ? 'This hierarchy has no levels.' : 'Add a level in Add Level above and click Save.');
            return;
        }
        var a = 'data-hx="lv-sort" data-sec="' + id + '"', ed = st.edit;
        var cell = function (r, key, max, html) {
            if (!ed || ed.id !== r.id) return html;
            var err = ed.errors && ed.errors[key];
            return '<input class="input hx-cell-in' + (err ? ' invalid' : '') + '" data-hx-edit="' + key + '" data-sec="' + id + '" maxlength="' + max + '" value="' + esc(ed.draft[key] || '') + '" aria-label="' + key + '"/>' +
                (err ? '<div class="field-error">' + esc(err) + '</div>' : '');
        };
        el.innerHTML = '<div class="table-wrap"><table class="tbl hx-tbl"><thead><tr>' + sortTh('Active', 'isActive', st, a, ' style="width:110px"') +
            sortTh('Level Name', 'levelName', st, a) + sortTh('Level Code', 'levelCode', st, a, ' style="width:120px"') + sortTh('Email ID', 'emailId', st, a) +
            '<th class="rp-act-cell">Actions</th></tr></thead><tbody>' + d.items.map(function (r) {
                var editing = ed && ed.id === r.id;
                return '<tr data-id="' + esc(r.id) + '" class="' + (editing ? 'hx-editing' : r.isActive ? '' : 'hx-off') + ((st.flash || []).indexOf(r.id) >= 0 ? ' hx-flash' : '') + '">' +
                    '<td><div class="row" style="gap:8px"><label class="switch sm"><input type="checkbox" data-hx="lv-toggle" data-sec="' + id + '" data-id="' + esc(r.id) + '"' + (r.isActive ? ' checked' : '') + (ro || editing ? ' disabled' : '') +
                    ' aria-label="Active"/><span class="track"></span></label><span class="hx-status ' + (r.isActive ? 'on' : 'off') + '">' + (r.isActive ? 'ON' : 'OFF') + '</span></div></td>' +
                    '<td>' + cell(r, 'levelName', LEVEL_NAME_MAX, '<span class="strong">' + esc(r.levelName) + '</span>') + '</td>' +
                    '<td>' + cell(r, 'levelCode', CODE_MAX, '<span class="hx-code">' + esc(r.levelCode) + '</span>') + '</td>' +
                    '<td>' + cell(r, 'emailId', 1000, emailChips(r.emailId)) + '</td>' +
                    '<td class="rp-act-cell">' + (ro ? '<span class="muted small">View only</span>' : editing
                        ? '<div class="rp-row-actions"><button class="btn btn-sm btn-primary" type="button" data-hx="lv-update" data-sec="' + id + '">' + icon('save') + 'Update</button>' +
                          '<button class="btn btn-sm btn-ghost" type="button" data-hx="lv-cancel" data-sec="' + id + '">Cancel</button></div>'
                        : RP.rowActions('data-hx="lv-edit" data-sec="' + id + '" data-id="' + esc(r.id) + '"', 'data-hx="lv-delete" data-sec="' + id + '" data-id="' + esc(r.id) + '"',
                            { editTitle: 'Edit level ' + r.levelName, delTitle: 'Delete level ' + r.levelName })) + '</td></tr>';
            }).join('') + '</tbody></table></div>' + pager(d, 'data-hx="lv-pg" data-sec="' + id + '"', 'data-hx-size="' + id + '"');
        st.flash = null;
    }

    function startLevelEdit(id, levelId) {
        var st = lvState(id), r = st.data && st.data.items.filter(function (x) { return x.id === levelId; })[0];
        if (!r) return;
        st.edit = { id: r.id, errors: null, draft: { levelName: r.levelName, levelCode: r.levelCode, emailId: String(r.emailId || '').split(/;\s*/).filter(Boolean).join(', ') } };
        drawLevels(id);
        var i = document.querySelector('[data-lv="' + id + '"] input[data-hx-edit="levelName"]');
        if (i) { i.focus(); i.select(); }
    }

    function updateLevel(id, btn) {
        var st = lvState(id), ed = st.edit;
        if (!ed) return;
        var v = { levelName: clean(ed.draft.levelName), levelCode: String(ed.draft.levelCode || '').trim(), emailId: String(ed.draft.emailId || '').trim() };
        var errs = checkLevel(v);
        if (Object.keys(errs).length) { ed.errors = errs; drawLevels(id); toast('Please correct the highlighted fields.', 'err'); return; }
        if (btn) btn.disabled = true;
        api('UpdateHierarchyLevel', Object.assign(hcScope(), { id: ed.id, levelName: v.levelName, levelCode: v.levelCode, emailId: parseEmails(v.emailId).value })).then(function (row) {
            st.edit = null;
            st.data.items = st.data.items.map(function (x) { return x.id === row.id ? row : x; });
            st.flash = [row.id];
            drawLevels(id);
            drawExisting();
            toast(row.levelName + ' (' + row.levelCode + ') saved.');
        }).catch(function (e) {
            if (btn) btn.disabled = false;
            if (st.edit && st.edit.id === ed.id) { st.edit.errors = errorsOf(e); drawLevels(id); }
            toast(e.message, 'err');
        });
    }

    function toggleLevel(id, levelId, input) {
        var st = lvState(id), s = secById(id);
        input.disabled = true;
        api('ToggleHierarchyLevel', Object.assign(hcScope(), { id: levelId })).then(function (row) {
            st.data.items = st.data.items.map(function (x) { return x.id === row.id ? row : x; });
            if (s) s.activeLevelCount += row.isActive ? 1 : -1;
            if (st.active) { st.data = null; drawSection(id); } else { drawSection(id); }
            drawExisting();
            toast(row.levelName + ' is now ' + (row.isActive ? 'active' : 'inactive') + '.');
        }).catch(function (e) { input.checked = !input.checked; input.disabled = false; toast(e.message, 'err'); });
    }

    /** Deletes a level after a confirm; a hierarchy left with no level leaves the list. */
    function deleteLevel(id, levelId, btn) {
        var st = lvState(id), s = secById(id), r = st.data && st.data.items.filter(function (x) { return x.id === levelId; })[0];
        if (!r) return;
        RP.confirmBox({
            title: 'Delete level ' + r.levelName + '?', danger: true, ok: 'Delete',
            html: esc(r.levelName + ' (' + r.levelCode + ') will be deleted from ' + (s ? s.hierarchyName : 'this hierarchy') + ' for ' + hcLabel() +
                (HC.type === 'Group' ? ', in every corporate of the group' : '') + '. This cannot be undone here.')
        }).then(function (ok) {
            if (!ok) return;
            btn.disabled = true;
            api('DeleteHierarchyLevel', Object.assign(hcScope(), { id: levelId })).then(function (res) {
                toast('Level ' + r.levelName + ' (' + r.levelCode + ') deleted.');
                HC.res.sections = res.sections;
                if (secById(id)) { st.data = null; st.edit = null; } else { delete HC.lv[id]; delete HC.open[id]; }
                sectionsChanged();
            }).catch(function (e) { btn.disabled = false; toast(e.message, 'err'); });
        });
    }

    function sectionMenu(anchor, id) {
        var s = secById(id), list = sections(), idx = list.indexOf(s);
        if (!s) return;
        RP.openPop(anchor, [
            { value: 'add', icon: 'plus', label: 'Add level here' },
            { value: 'cc', icon: 'wallet', label: s.actAsCostCenter ? 'Remove as Cost Center' : 'Set as Cost Center' },
            { value: 'rf', icon: 'filter', label: s.setReportFilter ? 'Remove from Report Filter' : 'Add to Report Filter' },
            { sep: true },
            { value: 'up', icon: 'arrowUp', label: 'Move up', disabled: idx <= 0 },
            { value: 'down', icon: 'arrowDown', label: 'Move down', disabled: idx >= list.length - 1 },
            { value: 'active', icon: 'power', label: s.isActive ? 'Deactivate hierarchy' : 'Activate hierarchy' },
            { sep: true },
            { value: 'remove', icon: 'trash', label: 'Remove hierarchy', sub: 'Removes it and its levels from this ' + HC.type.toLowerCase(), danger: true }
        ], function (v) {
            if (v === 'add') {
                HC.newMode = false; HC.form.hier = s.hierarchyId; drawEntry();
                var en = document.getElementById('hc-entry'); if (en) en.scrollIntoView({ behavior: 'smooth', block: 'start' });
                setTimeout(function () { var n = document.getElementById('hc-lname'); if (n) n.focus({ preventScroll: true }); }, 300);
            } else if (v === 'cc') setCostCenter(s.actAsCostCenter ? null : s.id);
            else if (v === 'rf') {
                var ids = savedRf(), k = ids.indexOf(s.id);
                if (k >= 0) ids.splice(k, 1); else ids.push(s.id);
                saveFilters(ids);
            } else if (v === 'up' || v === 'down') {
                api('MoveHierarchySection', Object.assign(hcScope(), { sectionId: s.id, direction: v })).then(function (r) { if (r.moved) get(false); }).catch(function (e) { toast(e.message, 'err'); });
            } else if (v === 'active') {
                api('UpdateHierarchySection', Object.assign(hcScope(), { sectionId: s.id, isActive: !s.isActive })).then(function (row) {
                    HC.res.sections = HC.res.sections.map(function (x) { return x.id === row.id ? row : x; });
                    sectionsChanged();
                    toast(row.hierarchyName + (row.isActive ? ' activated.' : ' deactivated.'));
                }).catch(function (e) { toast(e.message, 'err'); });
            } else if (v === 'remove') {
                RP.confirmBox({
                    title: 'Remove ' + s.hierarchyName + '?', danger: true, ok: 'Remove',
                    html: esc(s.hierarchyName + ' and its ' + plural(s.levelCount, 'level') + ' will be removed from this ' + HC.type.toLowerCase() + ' hierarchy. Hierarchy Master is not affected.')
                }).then(function (ok) {
                    if (!ok) return;
                    api('RemoveHierarchySection', Object.assign(hcScope(), { sectionId: s.id })).then(function (r) {
                        toast('Removed ' + s.hierarchyName + ' and ' + plural(r.deletedLevels, 'level') + '.');
                        HC.pending = HC.pending.filter(function (p) { return p.hierarchyId !== s.hierarchyId; });
                        if (HC.form.hier === s.hierarchyId) HC.form.hier = '';
                        delete HC.lv[s.id]; delete HC.open[s.id];
                        get(false).then(function () { drawEntry(); });
                    }).catch(function (e) { toast(e.message, 'err'); });
                });
            }
        }, { search: false, alignRight: true, width: 260 });
    }

    function copyFromGroup(btn) {
        var list = sections(), levels = list.reduce(function (a, s) { return a + s.levelCount; }, 0);
        RP.confirmBox({
            title: 'Copy the group hierarchy?', ok: 'Copy group hierarchy', icon: 'copy',
            html: esc('All ' + plural(list.length, 'hierarchy') + ' and ' + plural(levels, 'level') + ' of the ' + groupName(hcGroupOfCorp()) + ' group hierarchy are copied into an independent corporate hierarchy for ' +
                (HC.corp ? HC.corp.name : 'this corporate') + '. The group hierarchy is not changed.')
        }).then(function (ok) {
            if (!ok) return;
            btn.disabled = true;
            api('HierarchyCopyFromGroup', { corporateId: HC.corp.id }).then(function (r) {
                toast('Corporate hierarchy created with ' + plural(r.copiedLevels, 'level') + ' from the group hierarchy.');
                HC.lv = {}; HC.open = {};
                HC.key = null;   // load it as a new selection
                get(false);
            }).catch(function (e) { btn.disabled = false; toast(e.message, 'err'); });
        });
    }

    // ---------------- Upload Hierarchy / Download (Data/HierarchyUploadPreview, HierarchyUploadImport, HierarchyDownload, HierarchyTemplate)
    // The file is read here, sent to this app as base64, checked against what the CBT service has for the selection, and its valid rows
    // are saved by the service in one call (all or nothing) — the same save as the Add Level form. Nothing is kept between the steps.

    var UPLOAD_MAX = 10 * 1024 * 1024, UPLOAD_SHOW = 300;

    function fileSize(n) { return n < 1024 ? n + ' B' : n < 1048576 ? (n / 1024).toFixed(1) + ' KB' : (n / 1048576).toFixed(1) + ' MB'; }

    /** Downloads a file from Data/ (GET); an error answer becomes a toast. */
    function downloadFile(path) {
        var base = document.getElementById('app').getAttribute('data-api');
        return fetch(base + path, { headers: { 'Accept': '*/*' } }).then(function (r) {
            if (r.status === 401) { window.location.href = base.replace(/Data\/?$/, 'Session'); throw new Error('Sign in to CBT first.'); }
            var type = r.headers.get('Content-Type') || '';
            if (!r.ok || type.indexOf('application/json') === 0) {
                return r.text().then(function (t) { var d; try { d = JSON.parse(t); } catch (e) { d = null; } throw new Error((d && d.error) || ('Download failed (' + r.status + ')')); });
            }
            var cd = r.headers.get('Content-Disposition') || '', m = /filename\*?=(?:UTF-8'')?"?([^";]+)"?/i.exec(cd);
            var name = m ? decodeURIComponent(m[1]) : 'download';
            return r.blob().then(function (b) {
                var url = URL.createObjectURL(b), a = document.createElement('a');
                a.href = url; a.download = name; document.body.appendChild(a); a.click(); a.remove();
                setTimeout(function () { URL.revokeObjectURL(url); }, 4000);
                return name;
            });
        }).catch(function (e) { toast(e.message, 'err'); });
    }

    function downloadMenu(anchor) {
        var loaded = loadedHere() && sections().length;
        RP.openPop(anchor, [
            { head: 'Levels of ' + (hcLabel() || 'the selection') },
            { value: 'xlsx', icon: 'sheet', label: 'Excel (.xlsx)', sub: loaded ? 'All levels, in the upload layout' : 'Select and Get a ' + HC.type.toLowerCase() + ' first', disabled: !loaded },
            { value: 'csv', icon: 'sheet', label: 'CSV (.csv)', sub: loaded ? 'All levels, in the upload layout' : 'Select and Get a ' + HC.type.toLowerCase() + ' first', disabled: !loaded },
            { sep: true },
            { head: 'Upload template' },
            { value: 't-xlsx', icon: 'download', label: 'Template (.xlsx)', sub: 'Columns and sample rows' },
            { value: 't-csv', icon: 'download', label: 'Template (.csv)', sub: 'Columns and sample rows' }
        ], function (v) {
            if (v === 'xlsx' || v === 'csv') downloadFile('HierarchyDownload?' + RP.qs(Object.assign(hcScope(), { format: v })));
            else downloadFile('HierarchyTemplate?format=' + v.slice(2));
        }, { search: false, alignRight: true, width: 280 });
    }

    /** "Upload Hierarchy": choose a file → check it (preview of every row) → import the valid rows. */
    function openUpload() {
        if (!checkScope()) return;
        var scope = hcScope(), label = hcLabel();
        var st = { file: null, content: null, res: null, tab: 'all', busy: false };
        var md = openModal(
            '<div class="hx-modal-head"><div class="row"><span class="hx-title-ico primary">' + svg('upload') + '</span><div><h3>Upload Hierarchy</h3>' +
            '<p class="small muted" style="margin:2px 0 0">' + esc(HC.type) + ' · <b>' + esc(label) + '</b></p></div></div>' +
            '<button class="icon-btn" type="button" data-u="close" aria-label="Close">' + svg('x') + '</button></div>' +
            '<div class="hx-modal-body" id="hu-body"></div>' +
            '<div class="modal-foot" id="hu-foot"></div>', 'xwide hu-modal');
        var body = md.el.querySelector('#hu-body'), foot = md.el.querySelector('#hu-foot');

        function drawPick() {
            st.res = null;
            body.innerHTML =
                '<label class="hu-drop' + (st.file ? ' has' : '') + '" id="hu-drop" tabindex="0">' +
                '<input type="file" id="hu-file" accept=".xlsx,.csv" hidden/>' +
                '<span class="hu-drop-ico">' + svg(st.file ? 'sheet' : 'upload') + '</span>' +
                (st.file
                    ? '<span class="strong ellipsis">' + esc(st.file.name) + '</span><span class="small muted">' + fileSize(st.file.size) + ' · click to choose another file</span>'
                    : '<span class="strong">Drop an Excel or CSV file here, or click to browse</span><span class="small muted">.xlsx or .csv · up to 10 MB · up to 2,000 rows</span>') +
                '</label>' +
                '<div class="hu-help"><div class="small strong">Columns</div>' +
                '<div class="hu-cols"><span class="hx-code">HierarchyName</span><span class="hx-req">*</span> <span class="hx-code">LevelName</span><span class="hx-req">*</span> ' +
                '<span class="hx-code">LevelCode</span><span class="hx-req">*</span> <span class="hx-code">EmailId</span> <span class="hx-code">IsActive</span></div>' +
                '<ul class="small muted"><li>A hierarchy that exists in Hierarchy Master is reused; a new name is added to Hierarchy Master on import.</li>' +
                '<li>Level Code: at most ' + CODE_MAX + ' characters (letters, digits and - _ . /), used once per corporate. Level Name: once per hierarchy.</li>' +
                '<li>EmailId: one or more addresses separated by ; or , &nbsp;·&nbsp; IsActive: Yes / No (empty = Yes).</li>' +
                '<li>Rows that already exist are skipped. ' + (HC.type === 'Group' ? 'Levels are added to every active corporate of the group.' : '') + '</li></ul>' +
                '<div class="row"><button class="btn btn-sm" type="button" data-u="tpl" data-v="xlsx">' + icon('download') + 'Template (.xlsx)</button>' +
                '<button class="btn btn-sm" type="button" data-u="tpl" data-v="csv">' + icon('download') + 'Template (.csv)</button></div></div>';
            foot.innerHTML = '<span class="grow"></span><button class="btn" type="button" data-u="close">Cancel</button>' +
                '<button class="btn btn-primary" type="button" data-u="check"' + (st.file ? '' : ' disabled') + '>' + icon('check') + 'Validate</button>';
            var drop = body.querySelector('#hu-drop'), input = body.querySelector('#hu-file');
            input.addEventListener('change', function () { if (input.files && input.files[0]) pick(input.files[0]); });
            drop.addEventListener('dragover', function (e) { e.preventDefault(); drop.classList.add('over'); });
            drop.addEventListener('dragleave', function () { drop.classList.remove('over'); });
            drop.addEventListener('drop', function (e) { e.preventDefault(); drop.classList.remove('over'); if (e.dataTransfer.files && e.dataTransfer.files[0]) pick(e.dataTransfer.files[0]); });
            drop.addEventListener('keydown', function (e) { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); input.click(); } });
        }

        function pick(f) {
            var ext = (f.name.split('.').pop() || '').toLowerCase();
            if (ext !== 'xlsx' && ext !== 'csv') { toast('Unsupported file type. Choose an .xlsx or .csv file.', 'err'); return; }
            if (f.size > UPLOAD_MAX) { toast('The file is too large. The maximum size is 10 MB.', 'err'); return; }
            if (!f.size) { toast('The file is empty.', 'err'); return; }
            var rd = new FileReader();
            rd.onload = function () { var s = String(rd.result || ''); st.content = s.slice(s.indexOf(',') + 1); st.file = f; drawPick(); };
            rd.onerror = function () { toast('The file could not be read.', 'err'); };
            rd.readAsDataURL(f);
        }

        function payload() { return Object.assign({}, scope, { fileName: st.file.name, content: st.content }); }

        function check(btn) {
            if (!st.file || st.busy) return;
            st.busy = true; if (btn) btn.disabled = true;
            api('HierarchyUploadPreview', payload()).then(function (res) {
                st.busy = false; st.res = res; st.tab = res.invalidRows ? 'invalid' : 'all';
                drawPreview();
            }).catch(function (e) { st.busy = false; if (btn) btn.disabled = false; toast(e.message, 'err'); });
        }

        function rowsOf(tab) { return st.res.rows.filter(function (r) { return tab === 'all' || r.status === tab; }); }

        function drawPreview() {
            var r = st.res, list = rowsOf(st.tab), shown = list.slice(0, UPLOAD_SHOW);
            var pill = function (n, lbl, cls) { return '<span class="stat-pill' + (cls ? ' ' + cls : '') + '"><b>' + fmt(n) + '</b>' + lbl + '</span>'; };
            var tab = function (k, lbl, n) { return '<button type="button" class="tab' + (st.tab === k ? ' on' : '') + '" data-u="tab" data-v="' + k + '">' + lbl + ' <span class="n">' + fmt(n) + '</span></button>'; };
            var badge = function (x) {
                return x.status === 'valid' ? '<span class="badge badge-success">To add</span>' : x.status === 'skipped' ? '<span class="badge badge-outline">Exists</span>' : '<span class="badge badge-danger">Invalid</span>';
            };
            body.innerHTML =
                '<div class="hu-file-line small">' + icon('sheet') + '<b class="ellipsis">' + esc(r.fileName) + '</b><span class="muted">' + plural(r.totalRows, 'row') +
                (HC.type === 'Group' ? ' · ' + plural(r.corporates, 'corporate') : '') + '</span>' +
                '<button class="link-btn" type="button" data-u="again">Choose another file</button></div>' +
                '<div class="hu-stats">' + pill(r.validRows, 'to add', 'ok') + pill(r.skippedRows, 'already exist') + pill(r.invalidRows, 'invalid', r.invalidRows ? 'bad' : '') +
                (r.inactiveRows ? pill(r.inactiveRows, 'added inactive') : '') + '</div>' +
                (r.newHierarchies.length ? '<div class="info-note hx-note">' + icon('info') + '<span>New in Hierarchy Master on import: <b>' + r.newHierarchies.map(esc).join(', ') + '</b></span></div>' : '') +
                (r.invalidRows ? '<div class="warn-note hx-note">' + icon('alert') + '<span>' + plural(r.invalidRows, 'row') + ' cannot be imported and will be left out. Fix them in the file and validate again, or import the valid rows only.</span></div>' : '') +
                '<div class="tabs hu-tabs">' + tab('all', 'All', r.totalRows) + tab('valid', 'To add', r.validRows) + tab('skipped', 'Already exist', r.skippedRows) + tab('invalid', 'Invalid', r.invalidRows) + '</div>' +
                '<div class="hx-bulk-scroll"><table class="tbl hx-tbl hu-tbl"><thead><tr><th style="width:56px">Row</th><th>Hierarchy</th><th>Level Name</th><th>Code</th><th>Email ID</th><th style="width:70px">Active</th><th style="width:96px">Status</th></tr></thead><tbody>' +
                (shown.length ? shown.map(function (x) {
                    var e = x.errors || {}, bad = function (c) { return e[c] ? ' class="hu-bad" title="' + esc(e[c]) + '"' : ''; };
                    return '<tr' + (x.status === 'invalid' ? ' class="hx-row-err"' : x.status === 'skipped' ? ' class="hx-off"' : '') + '><td class="mono muted">' + x.rowNo + '</td>' +
                        '<td' + bad('HierarchyName') + '>' + esc(x.hierarchyName || '—') + (x.isNewHierarchy && x.status === 'valid' ? ' <span class="badge badge-primary">New</span>' : '') + '</td>' +
                        '<td' + bad('LevelName') + '>' + esc(x.levelName || '—') + '</td>' +
                        '<td' + bad('LevelCode') + '>' + (x.levelCode ? '<span class="hx-code">' + esc(x.levelCode) + '</span>' : '—') + '</td>' +
                        '<td' + bad('EmailId') + '>' + emailChips(x.emailId) + '</td>' +
                        '<td' + bad('IsActive') + '><span class="hx-status ' + (x.isActive ? 'on' : 'off') + '">' + (x.isActive ? 'YES' : 'NO') + '</span></td>' +
                        '<td>' + badge(x) + '</td></tr>' +
                        (x.message ? '<tr class="hx-row-err-msg' + (x.status === 'skipped' ? ' hu-skip' : '') + '"><td></td><td colspan="6">' + icon(x.status === 'skipped' ? 'info' : 'alert') + esc(x.message) + '</td></tr>' : '');
                }).join('') : '<tr><td colspan="7" class="muted" style="text-align:center;padding:24px">No rows here.</td></tr>') +
                '</tbody></table></div>' +
                (list.length > shown.length ? '<p class="small muted" style="margin:8px 2px 0">Showing the first ' + fmt(shown.length) + ' of ' + fmt(list.length) + ' rows. Download the error report to see every invalid row.</p>' : '');
            foot.innerHTML =
                (r.invalidRows ? '<button class="btn btn-ghost" type="button" data-u="report">' + icon('download') + 'Error report</button>' : '') +
                '<span class="grow"></span><button class="btn" type="button" data-u="close">Cancel</button>' +
                '<button class="btn btn-primary" type="button" data-u="import"' + (r.validRows ? '' : ' disabled') + '>' + icon('save') + (r.validRows ? 'Import ' + plural(r.validRows, 'row') : 'Nothing to import') + '</button>';
        }

        /** The invalid rows as a CSV made here (Row, Column, Error, and the row's values). */
        function errorReport() {
            var q = function (v) { v = v == null ? '' : String(v); if (/^[=+@\t\r]/.test(v)) v = '\'' + v; return /[",\n\r]/.test(v) ? '"' + v.replace(/"/g, '""') + '"' : v; };
            var lines = [['Row', 'Column', 'Error', 'HierarchyName', 'LevelName', 'LevelCode', 'EmailId'].join(',')];
            rowsOf('invalid').forEach(function (x) {
                var e = x.errors || {};
                Object.keys(e).forEach(function (c) { lines.push([x.rowNo, c, e[c], x.hierarchyName, x.levelName, x.levelCode, x.emailId].map(q).join(',')); });
            });
            var url = URL.createObjectURL(new Blob(['﻿' + lines.join('\r\n')], { type: 'text/csv' })), a = document.createElement('a');
            a.href = url; a.download = 'upload-error-report-' + st.file.name.replace(/\.[^.]+$/, '').replace(/[^\w-]+/g, '_') + '.csv';
            document.body.appendChild(a); a.click(); a.remove();
            setTimeout(function () { URL.revokeObjectURL(url); }, 4000);
        }

        function doImport(btn) {
            var r = st.res;
            var go = function () {
                st.busy = true; btn.disabled = true;
                btn.innerHTML = '<span class="spinner sm"></span>Importing…';
                api('HierarchyUploadImport', payload()).then(function (res) {
                    md.close();
                    toast('Imported ' + plural(res.insertedCount, 'level') + ' for ' + label +
                        (res.createdHierarchies.length ? ' · new: ' + res.createdHierarchies.join(', ') : '') +
                        (res.skippedCount ? ' · ' + fmt(res.skippedCount) + ' skipped' : '') + (res.inactiveCount ? ' · ' + fmt(res.inactiveCount) + ' set inactive' : '') + '.');
                    if (res.inactiveFailed) toast(plural(res.inactiveFailed, 'level') + ' could not be set inactive. Switch them off in the list.', 'err');
                    get(false);
                }).catch(function (e) {
                    st.busy = false;
                    toast(e.message, 'err');
                    check(null);   // the data may have changed: check the file again
                });
            };
            if (!r.invalidRows) { go(); return; }
            RP.confirmBox({ title: 'Import the valid rows only?', ok: 'Import ' + plural(r.validRows, 'row'),
                html: esc(plural(r.invalidRows, 'invalid row') + ' will be left out. ' + plural(r.validRows, 'row') + ' will be added to ' + label + '.') })
                .then(function (ok) { if (ok) go(); });
        }

        md.el.addEventListener('click', function (e) {
            var b = e.target.closest('[data-u]');
            if (!b || b.disabled) return;
            var a = b.getAttribute('data-u');
            if (a === 'close') { if (!st.busy) md.close(); }
            else if (a === 'tpl') downloadFile('HierarchyTemplate?format=' + b.getAttribute('data-v'));
            else if (a === 'check') check(b);
            else if (a === 'again') { st.file = null; st.content = null; drawPick(); }
            else if (a === 'tab') { st.tab = b.getAttribute('data-v'); drawPreview(); }
            else if (a === 'report') errorReport();
            else if (a === 'import') doImport(b);
        });
        drawPick();
    }

    function clearAll() {
        var go = function () {
            HC.corp = null; HC.group = null; HC.type = 'Group'; HC.view = 'form';
            resetResult();
            drawScope();
            markStale();
            drawIntro();
        };
        if (!HC.pending.length) { go(); return; }
        RP.confirmBox({ title: 'Clear the screen?', html: esc(plural(HC.pending.length, 'listed level') + ' have not been saved and will be discarded.'), ok: 'Clear', danger: true })
            .then(function (ok) { if (ok) go(); });
    }

    function bindCreation() {
        if (HC.bound) return;
        HC.bound = true;
        var searchLv = RP.debounce(function (id) { var st = lvState(id); st.page = 1; loadLevels(id); }, 300);
        VIEW.addEventListener('click', function (e) {
            if (!routeIs('hierarchy-creation')) return;
            var b = e.target.closest('[data-hx]');
            if (!b || b.disabled) return;
            var a = b.getAttribute('data-hx'), id = +b.getAttribute('data-sec') || +b.getAttribute('data-id');
            switch (a) {
                case 'type':
                    if (HC.type === b.getAttribute('data-v')) return;
                    HC.type = b.getAttribute('data-v');
                    drawScope(); markStale();
                    return;
                case 'get': get(true); return;
                case 'clear': clearAll(); return;
                case 'view-list': setView('list'); return;
                case 'view-form': setView('form'); return;
                case 'upload': openUpload(); return;
                case 'download': downloadMenu(b); return;
                case 'copy': copyFromGroup(b); return;
                case 'expand': sections().forEach(function (s) { HC.open[s.id] = true; }); drawSections(); return;
                case 'collapse': HC.open = {}; drawSections(); return;
                case 'newmode':
                    HC.newMode = !HC.newMode; HC.form.newName = ''; if (HC.newMode) HC.form.hier = '';
                    drawEntry();
                    var ni = document.getElementById(HC.newMode ? 'hc-new' : 'hc-hier'); if (ni) ni.focus();
                    return;
                case 'add': addToList(); return;
                case 'save': saveLevels(b); return;
                case 'unlist': var uid = +b.getAttribute('data-uid'); HC.pending = HC.pending.filter(function (p) { return p.uid !== uid; }); drawPending(); markStale(); return;
                case 'clear-list':
                    RP.confirmBox({ title: 'Clear the list?', html: esc(plural(HC.pending.length, 'listed level') + ' that are not saved will be removed.'), ok: 'Clear list', danger: true })
                        .then(function (ok) { if (ok) { HC.pending = []; drawPending(); markStale(); } });
                    return;
                case 'rf':
                    var d = rfDraft().slice(), k = d.indexOf(id);
                    if (k >= 0) d.splice(k, 1); else d.push(id);
                    HC.rf = d; drawSettings();
                    return;
                case 'rf-undo': HC.rf = null; drawSettings(); return;
                case 'rf-save': b.disabled = true; saveFilters(rfDraft()); return;
                case 'sec-toggle': HC.open[id] = !HC.open[id]; drawSection(id); return;
                case 'sec-menu': sectionMenu(b, id); return;
                case 'lv-edit': startLevelEdit(+b.getAttribute('data-sec'), b.getAttribute('data-id')); return;
                case 'lv-delete': deleteLevel(+b.getAttribute('data-sec'), b.getAttribute('data-id'), b); return;
                case 'lv-cancel': lvState(id).edit = null; drawLevels(id); return;
                case 'lv-update': updateLevel(id, b); return;
                case 'lv-pg': var st = lvState(id); st.page = +b.getAttribute('data-v'); st.edit = null; loadLevels(id); return;
                case 'lv-sort':
                    var s2 = lvState(id), key = b.getAttribute('data-k');
                    if (s2.sortBy === key) s2.sortDir = s2.sortDir === 'asc' ? 'desc' : 'asc'; else { s2.sortBy = key; s2.sortDir = 'asc'; }
                    s2.edit = null; loadLevels(id);
                    return;
            }
        });
        VIEW.addEventListener('change', function (e) {
            if (!routeIs('hierarchy-creation')) return;
            var t = e.target;
            if (t.id === 'hc-hier') { HC.form.hier = t.value; showErrors(document.getElementById('hc-entry'), {}); drawExisting(); }
            else if (t.id === 'hc-cc') setCostCenter(t.value ? +t.value : null);
            else if (t.getAttribute('data-hx') === 'lv-toggle') toggleLevel(+t.getAttribute('data-sec'), t.getAttribute('data-id'), t);
            else if (t.hasAttribute('data-hx-active')) { var id = +t.getAttribute('data-hx-active'), st = lvState(id); st.active = t.value; st.page = 1; st.edit = null; loadLevels(id); }
            else if (t.hasAttribute('data-hx-size')) { var sid = +t.getAttribute('data-hx-size'), s3 = lvState(sid); s3.pageSize = +t.value; s3.page = 1; s3.edit = null; loadLevels(sid); }
        });
        VIEW.addEventListener('input', function (e) {
            if (!routeIs('hierarchy-creation')) return;
            var t = e.target, map = { 'hc-lname': 'levelName', 'hc-lcode': 'levelCode', 'hc-lmail': 'emailId', 'hc-new': 'newName' };
            if (map[t.id]) {
                HC.form[map[t.id]] = t.value;
                var f = t.closest('.field');
                if (f && f.classList.contains('invalid')) { f.classList.remove('invalid'); f.querySelector('.field-error').hidden = true; }
                if (t.id === 'hc-new') { newHint(false); drawExisting(); }
            } else if (t.hasAttribute('data-hx-q')) {
                var id = +t.getAttribute('data-hx-q');
                lvState(id).q = t.value.trim(); lvState(id).edit = null;
                searchLv(id);
            } else if (t.hasAttribute('data-hx-edit')) {
                var ed = lvState(+t.getAttribute('data-sec')).edit;
                if (ed) ed.draft[t.getAttribute('data-hx-edit')] = t.value;
            }
        });
        VIEW.addEventListener('focusout', function (e) {
            if (routeIs('hierarchy-creation') && e.target.id === 'hc-new') newHint(true);
        });
        VIEW.addEventListener('keydown', function (e) {
            if (!routeIs('hierarchy-creation')) return;
            var t = e.target;
            if (t.hasAttribute && t.hasAttribute('data-hx-edit')) {
                var id = +t.getAttribute('data-sec');
                if (e.key === 'Enter') { e.preventDefault(); updateLevel(id, null); }
                else if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); lvState(id).edit = null; drawLevels(id); }
                return;
            }
            if (e.key !== 'Enter') return;
            if (t.id === 'hc-new') { e.preventDefault(); newHint(true); var n = document.getElementById('hc-lname'); if (n) n.focus(); }
            else if (t.id === 'hc-lname' || t.id === 'hc-lcode' || t.id === 'hc-lmail') { e.preventDefault(); var b = VIEW.querySelector('[data-hx="save"]'); if (b) saveLevels(b); }
        });
    }

    // ------------------------------------------------------------------ register with the shell

    // Both open from the Hierarchy Config screen (parent), not from the menu; the menu marks Hierarchy Config while they are open.
    RP.screens['hierarchy-master'] = { label: 'Hierarchy Master', icon: 'sitemap', section: 'Hierarchy', parent: 'hierarchy-config', render: renderMaster };
    RP.screens['hierarchy-creation'] = {
        label: 'Hierarchy Creation', icon: 'level', section: 'Hierarchy', parent: 'hierarchy-config', render: renderCreation,
        dirty: function () { return HC.pending.length ? plural(HC.pending.length, 'listed level') + ' have not been saved. Leaving this page discards them.' : null; },
        discard: function () { HC.pending = []; }
    };
})();
