/* =====================================================================
   Rights & Policies console — single-page UI (vanilla JS, no dependencies)
   Routes:  #/overview  #/policies  #/assign/g/{id}  #/assign/c/{id}[/employees]
            #/rights/g/{id}  #/rights/c/{id}  #/approvers/c/{id}
   ===================================================================== */
(function () {
    'use strict';

    var APP = document.getElementById('app');
    var API = APP.getAttribute('data-api');
    var VIEW = document.getElementById('view');
    var LAYER = document.getElementById('layer');

    // ------------------------------------------------------------------ icons

    var P = {
        arrowLeft: '<path d="M19 12H5M11 6l-6 6 6 6"/>',
        home:'<path d="M3 10.5 12 3l9 7.5"/><path d="M5 9.5V21h14V9.5"/><path d="M10 21v-6h4v6"/>',
        shield: '<path d="M12 2l8 4v6c0 5-3.5 8.5-8 10-4.5-1.5-8-5-8-10V6l8-4z"/><path d="m9 12 2 2 4-4"/>',
        layers: '<path d="m12 2 10 5-10 5L2 7z"/><path d="m2 17 10 5 10-5"/><path d="m2 12 10 5 10-5"/>',
        toggle: '<rect x="2" y="6" width="20" height="12" rx="6"/><circle cx="16" cy="12" r="3"/>',
        search: '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
        plus: '<path d="M12 5v14M5 12h14"/>',
        x: '<path d="M18 6 6 18M6 6l12 12"/>',
        check: '<path d="M20 6 9 17l-5-5"/>',
        chevronRight: '<path d="m9 6 6 6-6 6"/>',
        chevronDown: '<path d="m6 9 6 6 6-6"/>',
        chevronUp: '<path d="m6 15 6-6 6 6"/>',
        arrowUp: '<path d="M12 19V5"/><path d="m5 12 7-7 7 7"/>',
        train: '<rect x="5" y="3" width="14" height="14" rx="3"/><path d="M5 11h14M9 21l-2-4M15 21l2-4"/><circle cx="9" cy="14" r=".6"/><circle cx="15" cy="14" r=".6"/>',
        arrowDown: '<path d="M12 5v14"/><path d="m19 12-7 7-7-7"/>',
        chevronLeft: '<path d="m15 6-6 6 6 6"/>',
        building: '<rect x="4" y="3" width="16" height="18" rx="2"/><path d="M9 7h1M14 7h1M9 11h1M14 11h1M9 15h1M14 15h1M10 21v-3h4v3"/>',
        group: '<path d="M3 21h18"/><path d="M5 21V8l6-4v17"/><path d="M19 21V11l-8-4"/><path d="M8 10v.01M8 14v.01M8 18v.01M15 14v.01M15 18v.01"/>',
        users: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20a6.5 6.5 0 0 1 13 0"/><path d="M16 4.5a3.5 3.5 0 0 1 0 7M21.5 20a6.5 6.5 0 0 0-4-6"/>',
        user: '<circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0 1 16 0"/>',
        level: '<path d="M3 20h5v-5h5v-5h5V5h3"/>',
        edit: '<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z"/>',
        copy: '<rect x="9" y="9" width="12" height="12" rx="2"/><path d="M5 15V5a2 2 0 0 1 2-2h10"/>',
        trash: '<path d="M3 6h18M8 6V4h8v2M19 6l-1 14H6L5 6"/>',
        more: '<circle cx="5" cy="12" r="1.2"/><circle cx="12" cy="12" r="1.2"/><circle cx="19" cy="12" r="1.2"/>',
        moon: '<path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z"/>',
        sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>',
        menu: '<path d="M3 6h18M3 12h18M3 18h18"/>',
        userPlus: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20a6.5 6.5 0 0 1 13 0"/><path d="M19 8v6M16 11h6"/>',
        reset: '<path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/>',
        alert: '<path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z"/><path d="M12 9v4M12 17h.01"/>',
        info: '<circle cx="12" cy="12" r="10"/><path d="M12 16v-4M12 8h.01"/>',
        plane: '<path d="M17.8 19.2 16 11l3.5-3.5C21 6 21.5 4 21 3c-1-.5-3 0-4.5 1.5L13 8 4.8 6.2c-.5-.1-.9.1-1.1.5l-.3.5c-.2.5-.1 1 .3 1.3L9 12l-2 3H4l-1 1 3 2 2 3 1-1v-3l3-2 3.5 5.3c.3.4.8.5 1.3.3l.5-.2c.4-.3.6-.7.5-1.2z"/>',
        bed: '<path d="M2 20v-8a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v8"/><path d="M2 17h20"/><path d="M6 10V7a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v3"/>',
        bus: '<rect x="4" y="3" width="16" height="15" rx="2"/><path d="M4 11h16M8 21v-3M16 21v-3"/>',
        car: '<path d="M5 17h14v-5l-2-5H7l-2 5z"/><circle cx="7.5" cy="17" r="1.5"/><circle cx="16.5" cy="17" r="1.5"/><path d="M5 12h14"/>',
        lock: '<rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
        palette: '<circle cx="13.5" cy="6.5" r="1"/><circle cx="17.5" cy="10.5" r="1"/><circle cx="8.5" cy="7.5" r="1"/><circle cx="6.5" cy="12.5" r="1"/><path d="M12 2a10 10 0 0 0 0 20c1 0 1.7-.8 1.7-1.7 0-.4-.2-.8-.4-1.1-.3-.3-.4-.7-.4-1.1 0-.9.8-1.7 1.7-1.7H17a5 5 0 0 0 5-5C22 6 17.5 2 12 2z"/>',
        approval: '<rect x="6" y="4" width="12" height="17" rx="2"/><path d="M9 4V3h6v1"/><path d="m9 13 2 2 4-4"/>',
        sparkles: '<path d="M12 3l1.8 4.7 4.7 1.8-4.7 1.8L12 16l-1.8-4.7-4.7-1.8 4.7-1.8z"/><path d="M19 15l.8 2.2 2.2.8-2.2.8L19 21l-.8-2.2-2.2-.8 2.2-.8z"/>',
        bell: '<path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.9 1.9 0 0 0 3.4 0"/>',
        receipt: '<path d="M4 2v20l3-2 3 2 2-2 2 2 3-2 3 2V2l-3 2-3-2-2 2-2-2-3 2z"/><path d="M8 9h8M8 13h6"/>',
        plug: '<path d="M12 22v-5"/><path d="M9 8V2M15 8V2"/><path d="M18 8v5a6 6 0 0 1-12 0V8z"/>',
        key: '<circle cx="7.5" cy="15.5" r="5.5"/><path d="m21 2-9.6 9.6M15.5 7.5l3 3L22 7l-3-3"/>',
        clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
        activity: '<path d="M22 12h-4l-3 9L9 3l-3 9H2"/>',
        sliders: '<path d="M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M1 14h6M9 8h6M17 16h6"/>',
        arrowRight: '<path d="M5 12h14M13 6l6 6-6 6"/>',
        globe: '<circle cx="12" cy="12" r="10"/><path d="M2 12h20M12 2a15 15 0 0 1 0 20M12 2a15 15 0 0 0 0 20"/>',
        pin: '<path d="M20 10c0 6-8 12-8 12s-8-6-8-12a8 8 0 0 1 16 0z"/><circle cx="12" cy="10" r="3"/>',
        ban: '<circle cx="12" cy="12" r="9"/><path d="m5.6 5.6 12.8 12.8"/>',
        inherit: '<path d="M15 10l5 5-5 5"/><path d="M4 4v7a4 4 0 0 0 4 4h12"/>',
        panel: '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M9 3v18"/>',
        hash: '<path d="M4 9h16M4 15h16M10 3 8 21M16 3l-2 18"/>',
        grid: '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>',
        card: '<rect x="2" y="5" width="20" height="14" rx="2.5"/><path d="M2 10h20M6 15h4"/>',
        briefcase: '<rect x="3" y="7" width="18" height="13" rx="2"/><path d="M8 7V5a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2M3 13h18"/>',
        upload: '<path d="M12 16V4M7 9l5-5 5 5"/><path d="M4 16v3a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-3"/>',
        transfer: '<path d="M4 8h14l-4-4"/><path d="M20 16H6l4 4"/>',
        mail: '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m3 7 9 6 9-6"/>'
    };
    function svg(name) {
        return '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' + (P[name] || '') + '</svg>';
    }
    function icon(name) { return '<span data-icon="' + name + '">' + svg(name) + '</span>'; }
    function hydrateIcons(root) {
        (root || document).querySelectorAll('[data-icon]').forEach(function (el) {
            if (!el.firstElementChild) el.innerHTML = svg(el.getAttribute('data-icon'));
        });
    }

    var RIGHT_CAT_ICON = {
        'Travel Request Form': 'plane', 'Hotel configuration': 'bed', 'Car configuration': 'car', 'Train configuration': 'train', 'Bus configuration': 'bus', 'Payment mode configuration': 'card', 'Balance check': 'check', 'Booking access': 'key', 'Login & security': 'lock',
        'Airline search': 'search', 'Fare types': 'receipt', 'SSR': 'layers', 'Departure & fare display': 'clock',
        'Booking actions': 'check', 'Layover & stop over': 'pin', 'Communication & itinerary': 'bell', 'Branding & documents': 'palette', 'Approver Option': 'sliders', 'Trip': 'approval',
        'Booking experience': 'sparkles', 'Notifications & alerts': 'bell', 'Integrations & reports': 'plug'
    };
    // Left-menu groups on the Common Rights screen: these categories share one menu item, with a subheading each.
    var R_MENU_GROUP = 'Airline configuration';
    var R_MENU_OF = { 'Airline search': R_MENU_GROUP, 'Fare types': R_MENU_GROUP, 'SSR': R_MENU_GROUP, 'Departure & fare display': R_MENU_GROUP, 'Booking actions': R_MENU_GROUP };
    RIGHT_CAT_ICON[R_MENU_GROUP] = 'plane';
    // Only on the Air tab: other products (Common's "Booking actions", Hotel's…) keep their own menu items.
    // Product tabs: the left menu is just the product's trip types (Domestic Flight, International Flight…); the right
    // panel shows every right of that product and trip type, under a subheading per category.
    var R_TRIP_MENUS = {
        Air: { name: 'Flight', ic: 'plane', trips: ['Domestic', 'International'] },
        Hotel: { name: 'Hotel', ic: 'bed', trips: ['Domestic', 'International'] },
        Car: { name: 'Car', ic: 'car', trips: ['Domestic'] },
        Bus: { name: 'Bus', ic: 'bus', trips: ['Domestic'] },
        Train: { name: 'Train', ic: 'train', trips: ['Domestic'] },
        Insurance: { name: 'Insurance', ic: 'shield', trips: ['Domestic'] },
        Visa: { name: 'Visa', ic: 'globe', trips: ['International'] }
    };
    Object.keys(R_TRIP_MENUS).forEach(function (p) {
        var m = R_TRIP_MENUS[p];
        m.trips.forEach(function (t) { RIGHT_CAT_ICON[t + ' ' + m.name] = t === 'International' && p !== 'Visa' ? 'globe' : m.ic; });
    });
    // ---- Master Menu (dbo.T_M_RP_MASTER_MENU): the modules (General Rights, Policies, Approvers), their tabs and
    // submenus come from the server (S.menu). Only active rows are sent, in order; a submenu lists the rights it shows.
    // Where a right is shown never changes where it is saved (rights are saved by key).
    function menuModules() { return (S.menu && S.menu.modules) || []; }
    /** The module that opens a screen (RIGHTS / POLICIES / APPROVERS); null when there is none (or it is switched off). */
    function screenModule(screen) { return menuModules().filter(function (m) { return m.screen === screen; })[0] || null; }
    function modName(screen, fallback) { var m = screenModule(screen); return m ? m.name : fallback; }
    /** The General Rights module on screen (several modules can use that screen, each with its own tabs). */
    function rModule() {
        var list = menuModules().filter(function (m) { return m.screen === 'RIGHTS'; });
        return list.filter(function (m) { return m.code === S.rModule; })[0] || list[0] || null;
    }
    function rTab() {
        var m = rModule();
        if (!m || !m.tabs.length) return null;
        return m.tabs.filter(function (t) { return S.r && t.code === S.r.tab; })[0] || m.tabs[0];
    }
    function rSub() {
        var t = rTab();
        if (!t || !t.subs.length) return null;
        return t.subs.filter(function (s) { return S.r && s.code === S.r.cat; })[0] || t.subs[0];
    }
    /** The rights a submenu shows, in its order. A right with options switched off (N in the Master Menu) comes without those settings. */
    function subDefs(sub) {
        if (!sub) return [];
        return sub.rights.map(function (k) {
            var d = S.rights[k], off = sub.hide && sub.hide[k];
            if (!d || !off || !off.length || !d.fields) return d;
            var c = {};
            Object.keys(d).forEach(function (p) { c[p] = d[p]; });
            c.fields = d.fields.filter(function (f) { return off.indexOf(f.key) < 0; });
            return c;
        }).filter(Boolean);
    }
    /** Every right of a tab (each once). */
    function tabDefs(tab) {
        var seen = {}, out = [];
        (tab ? tab.subs : []).forEach(function (s) { subDefs(s).forEach(function (d) { if (!seen[d.key]) { seen[d.key] = 1; out.push(d); } }); });
        return out;
    }
    function moduleDefs(m) {
        var seen = {}, n = 0;
        (m ? m.tabs : []).forEach(function (t) { tabDefs(t).forEach(function (d) { if (!seen[d.key]) { seen[d.key] = 1; n++; } }); });
        return n;
    }
    /** The submenu on screen when it is a trip-type menu (Domestic Flight...): its rights show only that trip's settings. */
    function rTripMenu() { var s = rSub(); return s && s.trip ? s : null; }
    /** The trip type of the submenu on screen. */
    function rTabTrip() { var s = rTripMenu(); return s ? s.trip : 'Domestic'; }
    /** Open the submenu that shows a right (from the Overview's Edit): the right's product tab first. */
    function rJumpTo(r, j) {
        var key = j.key, def = key && S.rights[key];
        if (!def) def = S.screenRights.filter(function (d) { return d.name === j.q && (!j.cat || d.category === j.cat); })[0];
        if (!def) return;
        var prod = String(j.product || def.product || 'Common').split(' · ')[0];
        var mods = [rModule()].concat(menuModules().filter(function (m) { return m.screen === 'RIGHTS' && m !== rModule(); })).filter(Boolean);
        for (var pass = 0; pass < 2; pass++)
            for (var i = 0; i < mods.length; i++)
                for (var t = 0; t < mods[i].tabs.length; t++) {
                    var tab = mods[i].tabs[t];
                    if (pass === 0 && tab.product !== prod) continue;
                    var sub = tab.subs.filter(function (s) { return s.rights.indexOf(def.key) >= 0; })[0];
                    if (sub) { S.rModule = mods[i].code; r.tab = tab.code; r.cat = sub.code; return; }
                }
    }
    /** The menus the app always had, for a server that sends no Master Menu. */
    function builtinMenu() {
        var code = function (s) { return String(s).toUpperCase().replace(/[^A-Z0-9]+/g, '_').replace(/^_|_$/g, ''); };
        var byCat = function (list) {
            return list.map(function (d, i) { return [d, i]; }).sort(function (a, b) {
                return S.screenCats.indexOf(a[0].category) - S.screenCats.indexOf(b[0].category) || a[1] - b[1];
            }).map(function (x) { return x[0].key; });
        };
        var tabs = R_PRODUCTS.map(function (p) {
            var defs = S.screenRights.filter(function (d) { return rightInProduct(d, p.v); }), tm = R_TRIP_MENUS[p.v], subs = [];
            if (tm) tm.trips.forEach(function (t) {
                subs.push({ code: code(t + ' ' + tm.name), name: t + ' ' + tm.name, icon: RIGHT_CAT_ICON[t + ' ' + tm.name], trip: t, rights: byCat(defs.filter(function (d) { return rightInTrip(d, t); })) });
            });
            else S.screenCats.forEach(function (c) {
                var l = defs.filter(function (d) { return d.category === c; });
                if (l.length) subs.push({ code: code(c), name: c, icon: RIGHT_CAT_ICON[c] || 'toggle', trip: null, rights: l.map(function (d) { return d.key; }) });
            });
            return { code: code(p.v), name: p.label, icon: p.ic, product: p.v, subs: subs };
        });
        return {
            source: 'builtin', modules: [
                { code: 'RIGHTS', name: 'General Rights', icon: 'toggle', screen: 'RIGHTS', nav: true, tabs: tabs },
                { code: 'POLICIES', name: 'Policies', icon: 'shield', screen: 'POLICIES', nav: false, tabs: [{ code: 'POLICY_ALL', name: 'All products', icon: 'layers', product: 'ALL', subs: [] }].concat(S.boot.catalog.products.map(function (p) {
                    return { code: 'POLICY_' + code(p), name: p, icon: PRODUCT_ICON[p] || 'layers', product: p, subs: [] };
                })) },
                { code: 'APPROVERS', name: 'Approvers', icon: 'approval', screen: 'APPROVERS', nav: true, tabs: [] }
            ]
        };
    }
    /** Rights that apply to one trip type only (by what they do). */
    var R_TRIP_ONLY = { singleInvoiceRoundtrip: 'International' };
    var TRF_TRIP_FIELDS = { Domestic: ['domestic', 'domApproval', 'domCabin'], International: ['international', 'intlApproval', 'intlCabin'] };
    /** Does a right have anything for this trip type? Rights without Domestic / International settings apply to both. */
    function rightInTrip(def, trip) {
        if (R_TRIP_ONLY[def.key]) return R_TRIP_ONLY[def.key] === trip;
        var f = def.fields || [];
        if (def.category === 'Travel Request Form') return f.some(function (x) { return TRF_TRIP_FIELDS[trip].indexOf(x.key) >= 0; });
        var grouped = f.filter(function (x) { return x.group === 'Domestic' || x.group === 'International'; });
        if (!grouped.length || grouped.length < f.length) return true;
        return grouped.some(function (x) { return x.group === trip; });
    }
    var RULE_CAT_ICON = { 'Approval options': 'approval', 'Approval flow': 'approval', 'Fare controls': 'sliders', 'Booking window': 'clock', 'Hotel controls': 'bed', 'Products & search': 'search' };
    var PRODUCT_ICON = { Air: 'plane', Hotel: 'bed', Bus: 'bus', Car: 'car' };
    var PALETTE = ['#5b4ff5', '#0ea5a4', '#f59e0b', '#ec4899', '#3b82f6', '#10b981', '#8b5cf6', '#ef4444'];
    var AV_COLORS = ['#6366f1', '#0ea5a4', '#f59e0b', '#ec4899', '#3b82f6', '#10b981', '#8b5cf6', '#f43f5e', '#14b8a6', '#a855f7'];
    var SRC_LABEL = { Employee: 'Employee override', Combo: 'From hierarchy', Level: 'From level', Department: 'From hierarchy', Corporate: 'From corporate', Group: 'From group', None: 'Not covered' };
    var SRC_COLOR = { Employee: 'var(--src-employee)', Combo: 'var(--src-department)', Level: 'var(--src-level)', Department: 'var(--src-department)', Corporate: 'var(--src-corporate)', Group: 'var(--src-group)', None: 'var(--src-none)' };

    // ------------------------------------------------------------------ utils

    function esc(s) {
        return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
            return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
        });
    }
    function fmt(n) { return (n || 0).toLocaleString('en-IN'); }
    function plural(n, w) {
        if (n === 1) return fmt(n) + ' ' + w;
        return fmt(n) + ' ' + (/[^aeiou]y$/i.test(w) ? w.slice(0, -1) + 'ies' : w + 's');   // hierarchy → hierarchies
    }
    // What a scope is called on screen. "Department" is shown as "Hierarchy"; the data still says Department.
    function scopeLabel(scope) { return scope === 'Department' || scope === 'Combo' ? 'Hierarchy' : scope; }
    function pct(a, b) { return b ? Math.round(a * 100 / b) : 0; }
    function initials(name) {
        var p = String(name || '').replace(/[^A-Za-z ]/g, ' ').trim().split(/\s+/);
        return ((p[0] || '')[0] || '').toUpperCase() + ((p[1] || '')[0] || '').toUpperCase();
    }
    function colorFor(s) {
        var h = 0; s = String(s);
        for (var i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) | 0;
        return AV_COLORS[Math.abs(h) % AV_COLORS.length];
    }
    function avatar(name, cls) { return '<span class="avatar ' + (cls || '') + '" style="--av:' + colorFor(name) + '">' + esc(initials(name)) + '</span>'; }
    function debounce(fn, ms) {
        var t; return function () { var a = arguments, self = this; clearTimeout(t); t = setTimeout(function () { fn.apply(self, a); }, ms); };
    }
    function qs(o) {
        return Object.keys(o).filter(function (k) { return o[k] !== '' && o[k] != null; })
            .map(function (k) { return encodeURIComponent(k) + '=' + encodeURIComponent(o[k]); }).join('&');
    }
    function ago(iso) {
        var d = new Date(iso), s = (Date.now() - d.getTime()) / 1000;
        if (isNaN(s)) return '';
        if (s < 60) return 'just now';
        if (s < 3600) return Math.floor(s / 60) + ' min ago';
        if (s < 86400) return Math.floor(s / 3600) + ' h ago';
        if (s < 86400 * 7) return Math.floor(s / 86400) + ' d ago';
        return d.toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' });
    }
    function clone(o) { return JSON.parse(JSON.stringify(o)); }
    function byName(a, b) { return a.name.localeCompare(b.name); }
    function matches(q, text) {
        if (!q) return true;
        var hay = String(text).toLowerCase();
        return q.toLowerCase().split(/\s+/).filter(Boolean).every(function (t) { return hay.indexOf(t) >= 0; });
    }

    // ---------------- loader: shown while a request to the server (SQL Server) takes longer than a moment
    var BUSY = { reads: 0, saves: 0, timer: null, el: null };
    function busyEl() {
        if (BUSY.el) return BUSY.el;
        var el = document.createElement('div');
        el.className = 'busy';
        el.setAttribute('role', 'status');
        el.setAttribute('aria-live', 'polite');
        el.innerHTML = '<div class="busy-bar"><span></span></div>' +
            '<div class="busy-pill"><span class="spinner"></span><span class="busy-text">Loading data…</span></div>';
        document.body.appendChild(el);
        return BUSY.el = el;
    }
    function busyShow() {
        var el = busyEl();
        el.querySelector('.busy-text').textContent = BUSY.saves ? 'Saving…' : 'Loading data…';
        el.classList.add('on');
    }
    function busyStart(save) {
        if (save) BUSY.saves++; else BUSY.reads++;
        if (BUSY.el && BUSY.el.classList.contains('on')) { busyShow(); return; }
        // Quick answers show nothing; only a wait of 250 ms or more brings the loader up (no flicker).
        if (!BUSY.timer) BUSY.timer = setTimeout(function () { BUSY.timer = null; if (BUSY.reads + BUSY.saves > 0) busyShow(); }, 250);
    }
    function busyEnd(save) {
        if (save) BUSY.saves = Math.max(0, BUSY.saves - 1); else BUSY.reads = Math.max(0, BUSY.reads - 1);
        if (BUSY.reads + BUSY.saves > 0) { if (BUSY.el && BUSY.el.classList.contains('on')) busyShow(); return; }
        if (BUSY.timer) { clearTimeout(BUSY.timer); BUSY.timer = null; }
        if (BUSY.el) BUSY.el.classList.remove('on');
    }

    function api(path, body) {
        var opt = { headers: { 'Accept': 'application/json' } };
        var save = body !== undefined;
        if (save) {
            opt.method = 'POST';
            opt.headers['Content-Type'] = 'application/json';
            opt.headers['X-RP-Client'] = '1';   // the server rejects POSTs without it (cross-site protection)
            opt.body = JSON.stringify(body);
        }
        busyStart(save);
        return fetch(API + path, opt).then(function (r) {
            return r.text().then(function (t) {
                var data;
                // No (or an expired) CBT sign-in: go to the page that takes the CBT token (Views/Session/Index.cshtml).
                if (r.status === 401) { window.location.href = API.replace(/Data\/?$/, 'Session'); throw new Error('Sign in to CBT first.'); }
                try { data = JSON.parse(t); } catch (e) { throw new Error('Server error (' + r.status + ')'); }
                if (!r.ok || (data && data.error)) {
                    var err = new Error((data && data.error) || ('Request failed (' + r.status + ')'));
                    err.status = r.status; err.data = data;   // field errors (data.errors) for the Hierarchy screens
                    throw err;
                }
                return data;
            });
        }).then(function (data) { busyEnd(save); return data; }, function (err) { busyEnd(save); throw err; });
    }

    function toast(msg, kind) {
        var host = document.getElementById('toasts');
        var el = document.createElement('div');
        el.className = 'toast' + (kind === 'err' ? ' err' : '');
        el.innerHTML = '<span class="t-ico">' + svg(kind === 'err' ? 'alert' : 'check') + '</span><span>' + esc(msg) + '</span>';
        host.appendChild(el);
        setTimeout(function () { el.classList.add('out'); setTimeout(function () { el.remove(); }, 250); }, kind === 'err' ? 5000 : 3000);
    }

    // ------------------------------------------------------------------ state

    /** Screens added by other scripts: route name → { label, icon, section, render(route), dirty(), discard() }. */
    var SCREENS = {};

    var S = {
        boot: null,
        g: {}, c: {}, dp: {}, lv: {}, p: {}, asg: {}, empOv: {},
        rules: {}, rights: {},
        deptOpen: {}, deptQ: '',
        gsel: { groupId: null, ids: {} },
        emp: null,
        r: null,
        pol: { q: '', status: 'all', product: 'all' },
        editor: null,
        ap: null, apf: null, people: {}, flows: {},
        pop: null,
        skipHash: false,
        lastHash: location.hash
    };

    function indexBoot(b) {
        S.boot = b;
        S.g = {}; S.c = {}; S.dp = {}; S.lv = {}; S.combo = {}; S.hd = {}; S.p = {}; S.asg = {}; S.empOv = {}; S.rules = {}; S.rights = {};
        // A group with no name in T_M_GROUP is shown by its code everywhere (pickers, crumbs, lists), never as a blank.
        b.groups.forEach(function (g) { if (!g.name || !String(g.name).trim()) g.name = g.code || ('Group ' + g.id); S.g[g.id] = g; });
        // Hierarchy: Group › Corporate › Department › Level (L1, L2, L3…) › Employee.
        b.corporates.forEach(function (c) {
            S.c[c.id] = c;
            // Hierarchies stay in the server's order: Location, Department, Job band, Cost center.
            c.departments = (c.departments || []).slice();
            c.levels = [];   // every level of every department, for counts
            c.departments.forEach(function (d) {
                d.corporateId = c.id;
                S.dp[d.id] = { dept: d, corp: c };
                d.levels.forEach(function (l) {
                    l.departmentId = d.id;
                    S.lv[l.id] = { level: l, dept: d, corp: c };
                    c.levels.push(l);
                });
            });
        });
        (b.combos || []).forEach(function (x) { S.combo[x.id] = x; });
        S.policies = b.policies.map(function (x) { var p = x.policy; p.usage = x.usage; return p; });
        S.policies.forEach(function (p) { S.p[p.id] = p; });
        b.assignments.forEach(function (a) { S.asg[a.scope + ':' + a.targetId] = a.policyId; });
        b.employeeOverrides.forEach(function (x) { S.empOv[x.corporateId] = x.count; });
        b.catalog.rules.forEach(function (r) { S.rules[r.key] = r; });
        b.catalog.rights.forEach(function (r) { S.rights[r.key] = r; });
        // The Common Rights screen: the rights of the sheet's "Rights" tab (chosen by product) plus the approval options.
        S.screenRights = b.catalog.rights.filter(function (r) { return r.inRightsSheet || r.category === 'Approver Option'; });
        S.screenCats = b.catalog.rightCategories.filter(function (c) { return S.screenRights.some(function (r) { return r.category === c; }); });
        // The modules, tabs and submenus to show (Master Menu). An older server sends none: use the built-in menus.
        S.menu = b.menu && b.menu.modules ? b.menu : builtinMenu();
        S.flows = {};
        // Missing when the browser has the new script but the server still runs an older build.
        b.catalog.approvalFlows = b.catalog.approvalFlows || [];
        b.catalog.approvalFlows.forEach(function (f) { S.flows[f.name] = f; });
    }

    function loadBoot() {
        return api('Bootstrap').then(function (b) { S.limited = null; indexBoot(b); }, function (e) {
            // No right to the workspace (403), or a CBT service without it (404): open the master screens only. Each of them
            // reads its own data, and the CBT service still checks the user's right on every request.
            if (e.status !== 403 && e.status !== 404) throw e;
            indexBoot(emptyBoot());
            S.limited = e.message;
        });
    }

    /** A workspace without data, for the master-screens-only mode (S.limited). */
    function emptyBoot() {
        return {
            groups: [], corporates: [], combos: [], policies: [], assignments: [], employeeOverrides: [], totals: { employees: 0 }, menu: { modules: [] },
            catalog: { products: [], rules: [], ruleCategories: [], rights: [], rightCategories: [], actions: [], stages: [], approvalFlows: [] }
        };
    }

    var MASTER_HOME = 'hierarchy-config';   // the first screen of the master-screens-only mode

    function sortedPolicies() {
        return S.policies.slice().sort(function (a, b) {
            if (a.status !== b.status) return a.status === 'Active' ? -1 : 1;
            return a.name.localeCompare(b.name);
        });
    }
    function corpsOf(gid) { return S.boot.corporates.filter(function (c) { return c.groupId === gid; }).sort(byName); }
    function direct(scope, id) { return S.asg[scope + ':' + id] || null; }
    function groupEff(gid) { var p = direct('Group', gid); return { policyId: p, source: p ? 'Group' : 'None' }; }
    function corpEff(cid) {
        var p = direct('Corporate', cid);
        if (p) return { policyId: p, source: 'Corporate' };
        return groupEff(S.c[cid].groupId);
    }
    function deptEff(did) {
        var p = direct('Department', did);
        if (p) return { policyId: p, source: 'Department' };
        return corpEff(S.dp[did].corp.id);
    }
    function levelEff(lid) {
        var p = direct('Level', lid);
        if (p) return { policyId: p, source: 'Level' };
        return deptEff(S.lv[lid].dept.id);
    }
    function levelOverrides(cid) { return S.c[cid].levels.filter(function (l) { return direct('Level', l.id); }).length; }
    function deptOverrides(cid) { return S.c[cid].departments.filter(function (d) { return direct('Department', d.id); }).length; }
    /** "Sales › L2 · Manager" — a level named with its department. */
    function levelPath(lid) { var x = S.lv[lid]; return x ? x.dept.name + ' › ' + x.level.name : ''; }
    /** The chosen value per hierarchy of a combination: { hierarchyId: levelId }. */
    function comboPick(x) {
        var pick = {};
        (x && x.values || []).forEach(function (v) { if (S.lv[v]) pick[S.lv[v].dept.id] = v; });
        return pick;
    }
    /** "Location: Chennai · Job band: L3 · Manager" — a hierarchy combination, in hierarchy order. */
    function comboLabel(x) {
        if (!x) return '';
        var c = S.c[x.corporateId], pick = comboPick(x);
        return (c ? c.departments : []).filter(function (h) { return pick[h.id]; })
            .map(function (h) { return h.name + ': ' + S.lv[pick[h.id]].level.name; }).join(' · ');
    }
    // ---------------- hierarchy dropdowns and employee search, served by SQL Server (Data/DirHierarchy, DirEmployees)
    // Nothing about a corporate's employees is downloaded in full: the dropdowns get their values and live counts
    // from the server for the choices made so far, and people are searched for (or paged through) on the server.

    /** The chosen values of a corporate's hierarchies, in hierarchy order (only those before index upTo, if given). */
    function hierChosen(c, pick, upTo) {
        var out = [];
        for (var i = 0; i < c.departments.length && (upTo == null || i < upTo); i++) if (pick[c.departments[i].id]) out.push(pick[c.departments[i].id]);
        return out;
    }

    /**
     * The hierarchies of a corporate with their values and employee counts among the people who hold every value in
     * vals: { hierarchyId: { id, name, levels: [{ id, name, employeeCount }] } }. Read once per set of values and kept
     * until the next refresh. Returns null while loading; done() is called when it arrives.
     */
    function hierData(cid, vals, done) {
        var all = S.hd = S.hd || {}, m = all[cid] = all[cid] || {};
        var key = vals.slice().sort(function (a, b) { return a - b; }).join(',');
        var e = m[key];
        if (e && e.data) return e.data;
        if (!e) {
            e = m[key] = { busy: true };
            api('DirHierarchy?' + qs({ corporateId: cid, values: key })).then(function (d) {
                var map = {};
                (d.hierarchies || []).forEach(function (h) { map[h.id] = h; });
                e.data = map; e.busy = false;
                (e.waiters || []).forEach(function (f) { f(map); });
                e.waiters = null;
                if (e.done) e.done();
            }).catch(function (err) { delete m[key]; (e.waiters || []).forEach(function (f) { f(null); }); toast(err.message, 'err'); });
        }
        if (done) e.done = done;   // the latest screen to ask is redrawn
        return null;
    }
    /** hierData as a Promise (null if it could not be read). */
    function hierDataP(cid, vals) {
        return new Promise(function (resolve) {
            var d = hierData(cid, vals);
            if (d) return resolve(d);
            var key = vals.slice().sort(function (a, b) { return a - b; }).join(','), e = S.hd[cid][key];
            if (!e) return resolve(null);
            (e.waiters = e.waiters || []).push(resolve);
        });
    }
    /**
     * After a dropdown changes: sets later choices that have nobody under the earlier ones back to ALL, reading the
     * narrowed lists from the server as needed. Resolves when pick is settled (call the combination look-up then).
     */
    function hierSettle(c, pick) {
        var i = 0;
        function step() {
            if (i >= c.departments.length) return Promise.resolve(pick);
            var h = c.departments[i], v = pick[h.id], idx = i++;
            if (!v) return step();
            return hierDataP(c.id, hierChosen(c, pick, idx)).then(function (d) {
                if (d && !(d[h.id] && d[h.id].levels.some(function (l) { return l.id === v; }))) pick[h.id] = null;
                return step();
            });
        }
        return step();
    }

    /**
     * One dropdown per hierarchy, numbered from `first` (default 1). Each lists only the values with employees under
     * the choices before it, with live counts. A choice that no longer has anyone under the earlier ones is set back
     * to ALL (pick is changed in place). Returns { steps (the dropdowns), html (wrapped in a row), count } where count
     * is the number of employees in the selection (null while loading).
     */
    function hierPick(c, pick, attr, redraw, first) {
        first = first || 1;
        if (!c.departments.length) return { steps: '', html: '', count: c.employeeCount };   // no hierarchies: no dropdowns and no note
        var parts = [];
        for (var i = 0; i < c.departments.length; i++) {
            var h = c.departments[i], data = hierData(c.id, hierChosen(c, pick, i), redraw);
            var opts = data && data[h.id] ? data[h.id].levels : (data ? [] : null);
            if (opts && pick[h.id] && !opts.some(function (l) { return l.id === pick[h.id]; })) pick[h.id] = null;
            parts.push('<label class="r-hier-field"><span class="r-target-label"><span class="ed-step">' + (i + first) + '</span>' + esc(h.name) + '</span>' +
                '<select class="select' + (pick[h.id] ? ' picked' : '') + '" ' + attr + '="' + h.id + '" aria-label="' + esc(h.name) + '"' + (opts ? '' : ' disabled') + '>' +
                (opts ? '<option value="">ALL</option>' + opts.map(function (l) {
                    return '<option value="' + l.id + '"' + (pick[h.id] === l.id ? ' selected' : '') + '>' + esc(l.name) + ' · ' + fmt(l.employeeCount) + '</option>';
                }).join('') : '<option>Loading…</option>') + '</select></label>');
        }
        var chosen = hierChosen(c, pick), count = c.employeeCount;
        if (chosen.length) {
            var full = hierData(c.id, chosen, redraw);
            count = null;
            if (full) c.departments.some(function (h) {
                var l = pick[h.id] && full[h.id] && full[h.id].levels.filter(function (x) { return x.id === pick[h.id]; })[0];
                if (l) { count = l.employeeCount; return true; }
                return false;
            });
        }
        var steps = parts.join('<span class="ed-arrow" aria-hidden="true">' + svg('chevronRight') + '</span>');
        return { steps: steps, html: '<div class="r-hier ed-hier-row">' + steps + '</div>', count: count };
    }

    /**
     * A page of a corporate's employees who hold every chosen value, matching q (name, code or email), from the
     * server: Promise of { items, next, total? }. Pass the previous page's next for the following page.
     */
    function hierEmpPage(c, pick, q, next, top, withTotal) {
        var a = { corporateId: c.id, values: hierChosen(c, pick).join(','), q: (q || '').trim(), top: top || 50 };
        if (withTotal) a.total = true;
        return dirPage('DirEmployees', a, next).then(function (d) {
            (d.items || []).forEach(function (e) { S.people[e.id] = S.people[e.id] || e; });
            return d;
        });
    }

    /** "All employees / Specific employees" switch shown under the hierarchy dropdowns. */
    function hierModeSwitch(action, mode, n, what) {
        return '<div class="ed-mode hier-mode" role="radiogroup" aria-label="Apply to">' +
            '<button type="button" role="radio" aria-checked="' + (mode !== 'emp') + '" class="ed-mode-opt' + (mode !== 'emp' ? ' on' : '') + '" data-action="' + action + '" data-v="all">' +
            '<span class="ed-mode-ico">' + svg('users') + '</span><span><b>All employees</b><small>Everyone in ' + esc(what) + (n != null ? ' (' + fmt(n) + ')' : '') + '</small></span></button>' +
            '<button type="button" role="radio" aria-checked="' + (mode === 'emp') + '" class="ed-mode-opt' + (mode === 'emp' ? ' on' : '') + '" data-action="' + action + '" data-v="emp">' +
            '<span class="ed-mode-ico">' + svg('user') + '</span><span><b>Specific employee</b><small>Choose one person in ' + esc(what) + '</small></span></button></div>';
    }
    /** "Mumbai › Sales", or the corporate's name when everything is at ALL. */
    function hierWhat(c, pick) {
        var names = c.departments.filter(function (h) { return pick[h.id] && S.lv[pick[h.id]]; }).map(function (h) { return S.lv[pick[h.id]].level.name; });
        return names.length ? names.join(' › ') : c.name;
    }

    function levelBadge(l, pid) {
        return '<span class="level-badge" style="' + (pid && S.p[pid] ? 'background:color-mix(in srgb,' + S.p[pid].color + ' 16%,var(--surface));color:' + S.p[pid].color : '') + '">L' + l.rank + '</span>';
    }
    function levelTitle(l) { return l.name.replace(/^L\d+\s*·\s*/, ''); }
    /** "EMP0042 · Sales › L2 · Manager" (escaped) for an employee row. */
    function empWhere(e) {
        var dept = e.departmentName || (S.lv[e.levelId] ? S.lv[e.levelId].dept.name : '');
        return esc(e.code) + ' · ' + esc((dept ? dept + ' › ' : '') + (e.levelName || ''));
    }

    // ------------------------------------------------------------------ shared fragments

    function chip(pid, noneText) {
        if (!pid || !S.p[pid]) return '<span class="pchip none"><span class="dot"></span><span class="name">' + esc(noneText || 'No policy') + '</span></span>';
        var p = S.p[pid];
        return '<span class="pchip' + (p.status === 'Draft' ? ' draft' : '') + '" style="--pc:' + p.color + '" title="' + esc(p.name) + '"><span class="dot"></span><span class="name">' + esc(p.name) + '</span></span>';
    }
    function srcTag(source) { return '<span class="src src-' + source + '">' + SRC_LABEL[source] + '</span>'; }
    function effCell(eff) { return '<div class="row" style="gap:8px;flex-wrap:wrap">' + chip(eff.policyId, 'No policy') + srcTag(eff.source) + '</div>'; }
    function productBadges(list) {
        if (!list || !list.length) return '<span class="badge">All products</span>';
        return list.map(function (p) {
            return '<span class="badge badge-outline">' + (PRODUCT_ICON[p] ? '<span data-icon="' + PRODUCT_ICON[p] + '" style="width:13px">' + svg(PRODUCT_ICON[p]) + '</span>' : '') + esc(p) + '</span>';
        }).join('');
    }

    /** Button that opens a policy picker popover. The current value is the *direct* assignment. */
    function pickerBtn(attrs, directPid, inheritedPid, small) {
        var inner = directPid
            ? chip(directPid)
            : '<span class="row small muted" style="gap:6px;padding-left:6px">' + icon('inherit') + '<span class="ellipsis">Inherit</span></span>' +
              (inheritedPid ? '<span style="opacity:.7">' + chip(inheritedPid) + '</span>' : '');
        return '<button type="button" class="picker-btn' + (small ? ' sm' : '') + '" ' + attrs + '>' + inner +
            '<span class="caret">' + svg('chevronDown') + '</span></button>';
    }

    function setCrumbs(items) {
        var el = document.getElementById('crumbs');
        if (!el) return;   // the breadcrumb is not shown
        el.innerHTML = items.map(function (it, i) {
            var last = i === items.length - 1;
            var cls = (i > 0 && !last) ? ' crumb-mid' : '';
            var html = last ? '<span class="cur">' + esc(it.label) + '</span>' : '<a class="' + cls + '" href="' + it.href + '">' + esc(it.label) + '</a>';
            return (i > 0 ? '<span class="sep' + cls + '">/</span>' : '') + html;
        }).join('');
    }

    function emptyState(ic, title, text, extra) {
        return '<div class="empty"><div class="empty-ico">' + svg(ic) + '</div><h4>' + esc(title) + '</h4><div>' + esc(text) + '</div>' + (extra || '') + '</div>';
    }

    // ------------------------------------------------------------------ popover

    function closePop() {
        if (S.pop) { S.pop.el.remove(); S.pop = null; }
    }

    /**
     * items: [{ value, label, sub, icon, chipPid, cur, danger, head, sep, disabled }]
     */
    function openPop(anchor, items, onPick, opts) {
        closePop();
        opts = opts || {};
        var el = document.createElement('div');
        el.className = 'pop';
        var searchable = opts.search != null ? opts.search : items.filter(function (i) { return !i.head && !i.sep; }).length > 8;
        el.innerHTML = (searchable ? '<div class="pop-search"><div class="input-icon">' + icon('search') + '<input class="input" placeholder="' + esc(opts.placeholder || 'Search…') + '" /></div></div>' : '') + '<div class="pop-list"></div>';
        document.body.appendChild(el);
        if (opts.width) el.style.width = opts.width + 'px';
        var list = el.querySelector('.pop-list');
        var hl = -1, visible = [];

        function draw(q) {
            visible = [];
            var html = '';
            items.forEach(function (it, idx) {
                if (it.sep) { if (!q) html += '<div class="pop-sep"></div>'; return; }
                if (it.head) { if (!q) html += '<div class="pop-head">' + esc(it.head) + '</div>'; return; }
                if (q && !matches(q, it.label + ' ' + (it.sub || '') + ' ' + (it.keywords || ''))) return;
                visible.push(idx);
                var lead = it.chipPid ? chip(it.chipPid) : (it.icon ? icon(it.icon) : '');
                html += '<button type="button" class="pop-item' + (it.cur ? ' cur' : '') + (it.danger ? ' danger' : '') + '" data-i="' + idx + '"' + (it.disabled ? ' disabled' : '') + '>' +
                    (it.chipPid ? lead : lead + '<span class="grow"><div class="ellipsis">' + esc(it.label) + '</div>' + (it.sub ? '<div class="sub ellipsis">' + esc(it.sub) + '</div>' : '') + '</span>') +
                    (it.chipPid && it.sub ? '<span class="sub grow" style="text-align:right">' + esc(it.sub) + '</span>' : '') +
                    (it.cur ? '<span style="margin-left:auto;color:var(--primary-text)">' + svg('check') + '</span>' : '') + '</button>';
            });
            list.innerHTML = html || '<div class="muted small" style="padding:12px">No matches</div>';
            hl = -1;
        }
        draw('');

        var r = anchor.getBoundingClientRect();
        var w = el.offsetWidth, h = el.offsetHeight;
        var left = opts.alignRight ? r.right - w : r.left;
        left = Math.max(8, Math.min(left, window.innerWidth - w - 8));
        var top = r.bottom + 6;
        if (top + h > window.innerHeight - 8 && r.top - h - 6 > 8) top = r.top - h - 6;
        el.style.left = left + 'px';
        el.style.top = Math.max(8, top) + 'px';

        var input = el.querySelector('input');
        if (input) {
            input.focus();
            input.addEventListener('input', function () { draw(input.value.trim()); });
            input.addEventListener('keydown', function (e) {
                var btns = list.querySelectorAll('.pop-item');
                if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
                    e.preventDefault();
                    hl = Math.max(0, Math.min(btns.length - 1, hl + (e.key === 'ArrowDown' ? 1 : -1)));
                    btns.forEach(function (b, i) { b.classList.toggle('hl', i === hl); });
                    if (btns[hl]) btns[hl].scrollIntoView({ block: 'nearest' });
                } else if (e.key === 'Enter') {
                    e.preventDefault();
                    var b = btns[hl >= 0 ? hl : 0];
                    if (b) b.click();
                }
            });
        }
        list.addEventListener('click', function (e) {
            var b = e.target.closest('.pop-item');
            if (!b || b.disabled) return;
            var it = items[+b.getAttribute('data-i')];
            closePop();
            onPick(it.value, it);
        });
        S.pop = { el: el, anchor: anchor };
    }

    function policyItems(inheritLabel, inheritedPid, currentPid, opts) {
        opts = opts || {};
        var items = [];
        if (inheritLabel) {
            items.push({ value: 'inherit', icon: 'inherit', label: inheritLabel, sub: inheritedPid ? 'Currently: ' + S.p[inheritedPid].name : 'Nothing to inherit', cur: !currentPid });
            items.push({ sep: true });
        }
        items.push({ head: 'Policies' });
        sortedPolicies().forEach(function (p) {
            items.push({ value: p.id, chipPid: p.id, label: p.name, sub: p.status === 'Draft' ? 'Draft' : plural(ruleCount(p), 'rule'), cur: currentPid === p.id });
        });
        if (opts.create !== false) {
            items.push({ sep: true });
            items.push({ value: 'new', icon: 'plus', label: 'Create a new policy' });
        }
        return items;
    }

    // ------------------------------------------------------------------ modal / confirm

    function closeTop() {
        var top = LAYER.querySelector('[data-top]:last-of-type');
        if (top) { var ov = top.previousElementSibling; top.remove(); if (ov && ov.classList.contains('overlay')) ov.remove(); }
    }

    function confirmBox(o) {
        return new Promise(function (resolve) {
            var ov = document.createElement('div');
            ov.className = 'overlay top';
            var m = document.createElement('div');
            m.className = 'modal';
            m.setAttribute('data-top', '1');
            m.setAttribute('role', 'dialog');
            m.innerHTML = '<div class="modal-body"><div class="modal-ico' + (o.danger ? ' danger' : '') + '">' + svg(o.icon || (o.danger ? 'alert' : 'info')) + '</div>' +
                '<h3>' + esc(o.title) + '</h3><p>' + o.html + '</p></div>' +
                '<div class="modal-foot"><button class="btn" data-r="0" type="button">' + esc(o.cancel || 'Cancel') + '</button>' +
                '<button class="btn ' + (o.danger ? 'btn-danger-solid' : 'btn-primary') + '" data-r="1" type="button">' + esc(o.ok || 'Confirm') + '</button></div>';
            LAYER.appendChild(ov);
            LAYER.appendChild(m);
            function done(v) { ov.remove(); m.remove(); document.removeEventListener('keydown', key, true); resolve(v); }
            function key(e) { if (e.key === 'Escape') { e.stopPropagation(); done(false); } }
            document.addEventListener('keydown', key, true);
            ov.addEventListener('click', function () { done(false); });
            m.addEventListener('click', function (e) { var b = e.target.closest('[data-r]'); if (b) done(b.getAttribute('data-r') === '1'); });
            m.querySelector('[data-r="1"]').focus();
        });
    }

    // ------------------------------------------------------------------ navigation shell

    function renderNav() {
        var name = S.route.name;
        var active = 0, drafts = 0;
        S.policies.forEach(function (p) { if (p.status === 'Active') active++; else drafts++; });
        var items = [
            { href: '#/overview', on: name === 'overview', ic: 'home', label: 'Overview' },
            { href: '#/assign', on: name === 'assign', ic: 'layers', label: 'Assignments' }
        ];
        // The modules of the Master Menu, in its order. A module can be kept out of this list (Policies is, by default:
        // it still opens from "Create policy" and via #/policies).
        var curR = name === 'rights' ? rModule() : null;
        menuModules().forEach(function (m) {
            if (!m.nav) return;
            if (m.screen === 'RIGHTS') items.push({ href: '#/m/' + encodeURIComponent(m.code), on: curR === m, ic: m.icon, label: m.name, count: moduleDefs(m) });
            else if (m.screen === 'POLICIES') items.push({ href: '#/policies', on: name === 'policies', ic: m.icon, label: m.name });
            else if (m.screen === 'APPROVERS') items.push({ href: '#/approvers', on: name === 'approvers', ic: m.icon, label: m.name });
        });
        var link = function (it) {
            return '<a class="nav-item' + (it.on ? ' active' : '') + '" href="' + it.href + '"><span class="ico">' + svg(it.ic || 'toggle') + '</span><span>' + esc(it.label) + '</span>' +
                (it.count != null ? '<span class="count">' + it.count + '</span>' : '') + '</a>';
        };
        // Screens added by other scripts (Scripts/rp-hierarchy.js): their own menu section.
        // A screen with a parent opens from that screen: it has no menu item, and the parent's item is marked while it is open.
        var extra = {};
        var curParent = SCREENS[name] && SCREENS[name].parent;
        Object.keys(SCREENS).forEach(function (k) {
            var sc = SCREENS[k];
            if (sc.parent) return;
            (extra[sc.section] = extra[sc.section] || []).push({ href: '#/' + k, on: name === k || curParent === k, ic: sc.icon, label: sc.label });
        });
        if (S.limited) {
            document.getElementById('nav').innerHTML = Object.keys(extra).map(function (s) {
                return '<div class="nav-label">' + esc(s) + '</div>' + extra[s].map(link).join('');
            }).join('');
            return;
        }
        document.getElementById('nav').innerHTML = '<div class="nav-label">Workspace</div>' + items.map(link).join('') +
            Object.keys(extra).map(function (s) { return '<div class="nav-label">' + esc(s) + '</div>' + extra[s].map(link).join(''); }).join('') +
            // Employee Management (migrated module): its own pages, /EmployeeProfile/Create, with View (/Employees, the list) at its top right.
            '<div class="nav-label">Employee Management</div>' + link({ href: '/EmployeeProfile/Create', on: false, ic: 'users', label: 'Employees' }) +
            // Employee Operations: one item; Bulk Upload, Invite, Update and Transfer switch with the tabs on the page.
            link({ href: '/EmployeeOperations/BulkUpload', on: false, ic: 'upload', label: 'Employee Operations' }) +
            // Employee Role Access: the roles a travel co-ordinator can be given ("Assign role" on the employee profile).
            link({ href: '/UserRoleAccess', on: false, ic: 'lock', label: 'Employee Role Access' }) +
            '<div class="nav-label">Settings</div>' + link({ href: '#/menu', on: name === 'menu', ic: 'panel', label: 'Master Menu' });
        // The Employee Management pages show this same menu (Scripts in wwwroot/js/rp-nav.js read it back).
        try { localStorage.setItem('rp-nav', JSON.stringify({ html: document.getElementById('nav').innerHTML })); } catch (e) { }
    }

    /** The topbar's Back button: shown on a screen that opens from a parent screen (Hierarchy Master › Hierarchy Config). */
    function renderBack(parent) {
        var b = document.getElementById('topbar-back');
        var sc = parent && SCREENS[parent];
        var crumbs = document.getElementById('crumbs');
        if (!sc || !crumbs) { if (b) b.remove(); return; }   // no breadcrumb: no Back button
        if (!b) {
            b = document.createElement('a');
            b.id = 'topbar-back';
            b.className = 'btn btn-sm topbar-back';
            crumbs.parentNode.insertBefore(b, crumbs);
        }
        b.href = '#/' + parent;
        b.title = 'Back to ' + sc.label;
        b.innerHTML = svg('arrowLeft') + '<span>Back</span>';
    }

    function parseHash() {
        var parts = location.hash.replace(/^#\/?/, '').split('/').filter(Boolean);
        return { name: parts[0] || 'overview', parts: parts };
    }

    function rightsDirty() { return S.r && (Object.keys(S.r.pending).length > 0 || Object.keys(S.r.pendingSet || {}).length > 0); }

    function onHashChange() {
        if (S.skipHash) { S.skipHash = false; return; }
        var next = parseHash();
        // The policy editor floats over every page: close it when navigating, but ask first if it has changes.
        if (S.editor) {
            if (S.editor.dirty) {
                var dest = location.hash;
                S.skipHash = true;
                location.hash = S.lastHash;
                confirmBox({ title: 'Discard this policy?', html: 'Your changes to this policy have not been saved. Leaving will discard them.', ok: 'Discard and leave', danger: true })
                    .then(function (ok) {
                        if (ok) { closeEditor(true); location.hash = dest; }
                    });
                return;
            }
            closeEditor(true);
        }
        // Same for the approver form.
        if (S.apf) {
            if (S.apf.dirty) {
                var apDest = location.hash;
                S.skipHash = true;
                location.hash = S.lastHash;
                confirmBox({ title: 'Discard these changes?', html: 'The approvers have not been saved. Leaving will discard them.', ok: 'Discard and leave', danger: true })
                    .then(function (ok) {
                        if (ok) { closeApproverForm(); location.hash = apDest; }
                    });
                return;
            }
            closeApproverForm();
        }
        // The approver mapping of a policy (Policy Based Approver).
        if (S.pa) {
            if (S.pa.dirty) {
                var paDest = location.hash;
                S.skipHash = true;
                location.hash = S.lastHash;
                confirmBox({ title: 'Discard these changes?', html: 'The approvers of this policy have not been saved. Leaving will discard them.', ok: 'Discard and leave', danger: true })
                    .then(function (ok) { if (ok) { paClose(); location.hash = paDest; } });
                return;
            }
            paClose();
        }
        // A registered screen (Hierarchy Creation) with unsaved work: ask before leaving it.
        var curSc = S.route && SCREENS[S.route.name];
        if (curSc && next.name !== S.route.name && curSc.dirty && curSc.dirty()) {
            var scDest = location.hash;
            S.skipHash = true;
            location.hash = S.lastHash;
            confirmBox({ title: 'Discard unsaved records?', html: esc(curSc.dirty()), ok: 'Discard and leave', danger: true })
                .then(function (ok) { if (ok) { if (curSc.discard) curSc.discard(); location.hash = scDest; } });
            return;
        }
        // The Master Menu screen: ask before leaving it with unsaved changes.
        if (S.route && S.route.name === 'menu' && next.name !== 'menu' && S.mm && S.mm.dirty) {
            var mmDest = location.hash;
            S.skipHash = true;
            location.hash = S.lastHash;
            confirmBox({ title: 'Discard menu changes?', html: 'Your changes to the Master Menu have not been saved. Leaving will discard them.', ok: 'Discard and leave', danger: true })
                .then(function (ok) { if (ok) { S.mm = null; location.hash = mmDest; } });
            return;
        }
        // #/m/<module> only switches the General Rights module: unsaved switches stay (they are kept by right).
        var leavingRights = S.route && S.route.name === 'rights' && next.name !== 'm' && (next.name !== 'rights' || next.parts.join('/') !== S.route.parts.join('/'));
        if (leavingRights && rightsDirty()) {
            var target = location.hash;
            S.skipHash = true;
            location.hash = S.lastHash;
            confirmBox({ title: 'Discard unsaved changes?', html: 'You have ' + plural(Object.keys(S.r.pending).length, 'unsaved right change') + '. Leaving this page will discard them.', ok: 'Discard and leave', danger: true })
                .then(function (ok) {
                    if (ok) { S.r.pending = {}; S.r.pendingSet = {}; location.hash = target; }
                });
            return;
        }
        S.lastHash = location.hash;
        route();
    }

    function route() {
        closePop();
        APP.classList.remove('nav-open');
        S.route = parseHash();
        var n = S.route.name;
        // Master screens only: every other address opens the first master screen.
        if (S.limited && !SCREENS[n] && SCREENS[MASTER_HOME]) {
            S.skipHash = location.hash !== '#/' + MASTER_HOME;
            location.replace('#/' + MASTER_HOME);
            S.lastHash = location.hash;
            S.route = parseHash();
            n = S.route.name;
        }
        // #/m/<code>: open a General Rights module of the Master Menu (at the same group / corporate / employee).
        if (n === 'm') {
            var mcode = decodeURIComponent(S.route.parts[1] || '');
            if (S.rModule !== mcode) { S.rModule = mcode; if (S.r) { S.r.tab = null; S.r.cat = null; } }
            location.replace(S.rHash || '#/rights');
            return;
        }
        renderNav();
        renderBack(SCREENS[n] && SCREENS[n].parent);
        if (SCREENS[n]) return SCREENS[n].render(S.route);
        if (n === 'menu') return renderMasterMenu();
        if (n === 'policies') return renderPolicies();
        if (n === 'assign') return renderAssign();
        if (n === 'rights') return renderRights();
        if (n === 'approvers') return renderApprovers();
        return renderOverview();
    }

    function refresh() { return loadBoot().then(route); }

    // ================================================================== MASTER MENU
    // The modules, tabs and submenus of the app (dbo.T_M_RP_MASTER_MENU) and the rights each submenu shows.
    // Edited here as a whole and saved in one go (Data/SaveMasterMenu). Saved rights are never touched.

    var MM_LEVEL = { 1: 'Module', 2: 'Tab', 3: 'Submenu' };
    var MM_SCREEN = { RIGHTS: 'General Rights screen', POLICIES: 'Policies screen', APPROVERS: 'Approvers screen' };

    function renderMasterMenu() {
        setCrumbs([{ label: 'Master Menu' }]);
        bindMasterMenu();
        if (S.mm && S.mm.dirty) { mmRender(); return; }   // unsaved changes stay while moving around the app
        var keep = S.mm || S.mmKeep;
        S.mmKeep = null;
        VIEW.innerHTML = '<div class="loading-screen"><div class="spinner"></div></div>';
        api('MasterMenuRows').then(function (d) {
            if (S.route.name !== 'menu') return;
            S.mm = mmState(d);
            if (keep) {
                if (mmRow(keep.sel)) S.mm.sel = keep.sel;
                S.mm.open = keep.open || S.mm.open;
            }
            mmRender();
        }).catch(function (e) {
            VIEW.innerHTML = '<div class="card">' + emptyState('alert', 'Could not load the Master Menu', e.message,
                '<button class="btn" style="margin-top:14px" data-mm="reload">' + icon('reset') + 'Try again</button>') + '</div>';
        });
    }

    function mmState(d) {
        var saved = d.source === 'table';
        var rows = d.rows.map(function (x) {
            return {
                code: x.code, parent: x.parent || null, level: x.level, name: x.name, icon: x.icon || '', screen: x.screen || null,
                product: x.product || null, trip: x.trip || null, sort: x.sort || 0, nav: x.nav !== false, active: x.active !== false,
                rights: (x.rights || []).slice(), hide: clone(x.hide || {}), saved: saved, codeAuto: false
            };
        });
        var by = {}, rb = {};
        d.rights.forEach(function (r) { by[r.key] = r; });
        (d.rules || []).forEach(function (r) { rb[r.key] = r; });
        var M = { rows: rows, meta: d, rightsBy: by, rulesBy: rb, source: d.source, error: d.error, sel: null, open: {}, dirty: false, q: '' };
        S.mm = M;
        var mods = mmKids(null);
        mods.forEach(function (m) { M.open[m.code] = true; });
        M.sel = mods.length ? mods[0].code : null;
        return M;
    }

    function mmSort(a, b) { return a.sort - b.sort || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0); }
    function mmRow(code) { return S.mm.rows.filter(function (r) { return r.code === code; })[0] || null; }
    function mmKids(code) { return S.mm.rows.filter(function (r) { return r.parent === code; }).sort(mmSort); }
    function mmModuleOf(row) { while (row && row.level > 1) row = mmRow(row.parent); return row; }
    function mmPath(row) { var p = []; while (row) { p.unshift(row.name); row = mmRow(row.parent); } return p.join(' › '); }
    /** Hidden because it, or a row above it, is switched off. */
    function mmHidden(row) { while (row) { if (!row.active) return true; row = mmRow(row.parent); } return false; }
    /** Is this row in the Policies module (its submenus list policy rules, not rights)? */
    function mmIsPol(row) { var m = mmModuleOf(row); return !!m && m.screen === 'POLICIES'; }
    /** The submenus that show a right (pol false) or a policy rule (pol true). */
    function mmWhere(key, pol) { return S.mm.rows.filter(function (r) { return r.level === 3 && r.rights.indexOf(key) >= 0 && mmIsPol(r) === !!pol; }); }
    /** A free code made from a name ("Booking actions" -> BOOKING_ACTIONS). */
    function mmCode(name, self) {
        var base = String(name || '').toUpperCase().replace(/[^A-Z0-9]+/g, '_').replace(/^_+|_+$/g, '').slice(0, 54) || 'MENU', c = base, n = 2;
        while (S.mm.rows.some(function (r) { return r !== self && r.code === c; })) c = base + '_' + n++;
        return c;
    }
    function mmRecode(row, code) {
        var old = row.code;
        if (old === code) return;
        S.mm.rows.forEach(function (r) { if (r.parent === old) r.parent = code; });
        if (S.mm.open[old]) { S.mm.open[code] = true; delete S.mm.open[old]; }
        if (S.mm.sel === old) S.mm.sel = code;
        row.code = code;
    }
    function mmChanged() {
        S.mm.dirty = true;
        VIEW.querySelectorAll('[data-mm="save"], [data-mm="discard"]').forEach(function (b) { b.disabled = S.mm.source === 'missing'; });
    }

    function mmRender() {
        var M = S.mm;
        // Keep the scroll positions of the lists while re-drawing.
        var keep = {};
        ['mm-list', 'mm-pick'].forEach(function (id) { var x = document.getElementById(id); if (x) keep[id] = x.scrollTop; });
        var note = M.source === 'missing'
            ? '<div class="info-note mm-note warn">' + icon('alert') + '<div><b>The Master Menu tables are not in the database yet.</b> Run <span class="mono">Database/T_M_RP_MASTER_MENU.sql</span> on RBT_APP_BETA, then reload this page. Until then the app shows the built-in menus below.</div></div>'
            : M.source === 'error'
                ? '<div class="info-note mm-note warn">' + icon('alert') + '<div><b>The Master Menu could not be read.</b> ' + esc(M.error || '') + ' The app shows the built-in menus below.</div></div>'
                : M.source === 'builtin'
                    ? '<div class="info-note mm-note">' + icon('info') + '<div><b>The Master Menu table is empty.</b> These are the menus the app always had. Save to store them in <span class="mono">dbo.T_M_RP_MASTER_MENU</span>; from then on the app shows what is saved here.</div></div>'
                    : '';
        var canSave = M.source !== 'missing' && (M.dirty || M.source === 'builtin');
        VIEW.innerHTML = '<div class="page-head"><div><h1 class="page-title">Master Menu</h1><p class="page-sub">The modules, tabs and submenus the app shows, and the rights each submenu lists. Changes show for everyone once saved. Moving or hiding a right only changes where it is shown: its saved values stay as they are.</p></div>' +
            '<div class="row" style="gap:8px"><button type="button" class="btn" data-mm="discard"' + (M.dirty ? '' : ' disabled') + '>' + icon('reset') + 'Discard</button>' +
            '<button type="button" class="btn btn-primary" data-mm="save"' + (canSave ? '' : ' disabled') + '>' + icon('check') + 'Save changes</button></div></div>' +
            note +
            '<div class="mm-layout">' +
            '<div class="card mm-tree"><div class="card-head"><div><h3 class="card-title">Menu</h3><p class="card-sub">Modules › tabs › submenus. Click a row to edit it.</p></div>' +
            '<button type="button" class="btn btn-sm" data-mm="add-module">' + icon('plus') + 'Add module</button></div>' +
            '<div class="mm-list" id="mm-list">' + mmTreeHtml() + '</div></div>' +
            '<div class="card mm-edit" id="mm-edit">' + mmEditHtml() + '</div></div>';
        Object.keys(keep).forEach(function (id) { var x = document.getElementById(id); if (x) x.scrollTop = keep[id]; });
    }

    function mmTreeHtml() {
        var M = S.mm, out = [];
        var walk = function (code, depth) {
            mmKids(code).forEach(function (r) {
                var kids = mmKids(r.code), open = !!M.open[r.code];
                var badges = '';
                if (r.level === 1) badges += '<span class="badge">' + esc({ RIGHTS: 'Rights', POLICIES: 'Policies', APPROVERS: 'Approvers' }[r.screen] || '?') + '</span>' + (r.nav ? '' : '<span class="badge" title="Not in the left navigation">Not in nav</span>');
                if (r.level === 2) badges += '<span class="badge">' + esc(r.product === 'ALL' ? 'All products' : r.product || '?') + '</span>';
                if (r.level === 3) badges += (r.trip ? '<span class="badge badge-primary">' + esc(r.trip) + '</span>' : '') + '<span class="badge">' + plural(mmGroups(r).length, mmIsPol(r) ? 'rule' : 'right') + '</span>';
                if (!r.active) badges += '<span class="badge badge-warn">Off</span>';
                out.push('<div class="mm-row lvl' + r.level + (M.sel === r.code ? ' on' : '') + (mmHidden(r) ? ' off' : '') + '" data-mm="sel" data-code="' + esc(r.code) + '" style="padding-left:' + (8 + depth * 22) + 'px">' +
                    (kids.length ? '<button type="button" class="mm-caret' + (open ? ' open' : '') + '" data-mm="fold" data-code="' + esc(r.code) + '" aria-label="' + (open ? 'Collapse' : 'Expand') + '">' + svg('chevronRight') + '</button>' : '<span class="mm-caret"></span>') +
                    '<span class="mm-ico">' + svg(r.icon || 'toggle') + '</span>' +
                    '<span class="grow ellipsis" style="min-width:0"><span class="mm-name">' + esc(r.name || '(no name)') + '</span><span class="mm-code">' + esc(r.code) + '</span></span>' +
                    '<span class="mm-badges">' + badges + '</span></div>');
                if (open) walk(r.code, depth + 1);
            });
        };
        walk(null, 0);
        return out.join('') || emptyState('grid', 'No modules', 'Add a module to start.');
    }

    function mmEditHtml() {
        var M = S.mm, r = M.sel ? mmRow(M.sel) : null;
        if (!r) return emptyState('panel', 'Nothing selected', 'Choose a module, tab or submenu on the left.');
        var mod = mmModuleOf(r), meta = M.meta;
        var field = function (label, html, hint) { return '<label class="mm-field"><span class="mm-lbl">' + label + '</span>' + html + (hint ? '<span class="small muted">' + hint + '</span>' : '') + '</label>'; };
        var opt = function (v, label, cur) { return '<option value="' + esc(v) + '"' + (v === (cur || '') ? ' selected' : '') + '>' + esc(label) + '</option>'; };
        var check = function (k, label, on, hint) { return '<label class="mm-check"><input type="checkbox" data-mmf="' + k + '"' + (on ? ' checked' : '') + '/><span>' + label + (hint ? '<span class="small muted" style="display:block">' + hint + '</span>' : '') + '</span></label>'; };
        var h = '<div class="card-head"><div style="min-width:0"><div class="small muted">' + MM_LEVEL[r.level] + (r.parent ? ' in ' + esc(mmPath(mmRow(r.parent))) : '') + '</div>' +
            '<h3 class="card-title ellipsis" id="mm-title">' + esc(r.name || '(no name)') + '</h3></div>' +
            '<button type="button" class="btn btn-sm btn-ghost mm-del" data-mm="delete">' + icon('trash') + 'Delete</button></div><div class="mm-form">';
        h += field('Name', '<input class="input" data-mmf="name" maxlength="150" value="' + esc(r.name) + '"/>');
        h += field('Code', '<input class="input mono" data-mmf="code" maxlength="60" value="' + esc(r.code) + '"' + (r.saved ? ' readonly' : '') + '/>',
            r.saved ? 'Fixed once saved.' : 'Capital letters, digits and _; unique.');
        if (r.level === 1) {
            h += field('Opens', r.saved ? '<input class="input" readonly value="' + esc(MM_SCREEN[r.screen] || r.screen) + '"/>'
                : '<select class="input" data-mmf="screen">' + meta.screens.map(function (s) { return opt(s, MM_SCREEN[s], r.screen); }).join('') + '</select>',
                'Several modules can open the General Rights screen, each with its own tabs. Policies and Approvers have one module each.');
            h += check('nav', 'Show in the left navigation', r.nav);
        }
        if (r.level === 2) {
            var pol = mod && mod.screen === 'POLICIES';
            var prods = pol ? meta.policyProducts.map(function (p) { return { value: p, label: p === 'ALL' ? 'All products' : p }; }) : meta.rightsProducts;
            h += field('Product', '<select class="input" data-mmf="product">' + prods.map(function (p) { return opt(p.value, p.label, r.product); }).join('') + '</select>',
                pol ? 'The policies this filter shows.' : 'Whose rights this tab is for (General Rights = rights for every product).');
        }
        if (r.level === 3 && !mmIsPol(r))
            h += field('Trip type', '<select class="input" data-mmf="trip">' + opt('', 'None: every setting', r.trip) + meta.trips.map(function (t) { return opt(t, t + ' only', r.trip); }).join('') + '</select>',
                'Domestic or International shows only that trip’s settings of each right (as Domestic Flight does).');
        h += check('active', 'Active', r.active, 'Off hides it, and everything under it, from the app.');
        h += '</div>';
        var canChild = r.level === 1 ? r.screen !== 'APPROVERS' : r.level === 2 && mod && (mod.screen === 'RIGHTS' || mod.screen === 'POLICIES');
        if (canChild) {
            var kids = mmKids(r.code), word = r.level === 1 ? 'tab' : 'submenu';
            h += '<div class="mm-kids"><div class="row" style="justify-content:space-between;gap:8px"><span class="strong">' + (r.level === 1 ? 'Tabs' : 'Submenus') + ' (' + kids.length + ')</span>' +
                '<button type="button" class="btn btn-sm" data-mm="add-child">' + icon('plus') + 'Add ' + word + '</button></div>' +
                (kids.length ? '<div class="mm-kid-list">' + kids.map(function (k) {
                    return '<button type="button" class="chip" data-mm="sel" data-code="' + esc(k.code) + '">' + icon(k.icon || 'toggle') + esc(k.name) + (k.active ? '' : ' (off)') + '</button>';
                }).join('') + '</div>' : '<div class="small muted" style="margin-top:6px">None yet.</div>') + '</div>';
        } else if (r.level === 1)
            h += '<div class="mm-kids small muted">The Approvers screen has no tabs or submenus.</div>';
        if (r.level === 3) h += mmRightsHtml(r);
        return h;
    }

    // ---- One row per name: a right that exists once per product (Product Wise Configuration for Air, Hotel...)
    // is shown as one row with its products as a multi-select. Each product is still its own right key in
    // MM_RIGHTS, so where values are saved does not change.
    function mmNameKey(name) { return String(name || '').trim().toLowerCase(); }
    /** The rights (or rules) of the app with the same name as d, in the app's order: its products. */
    function mmFamily(d, pol) {
        if (!d) return [];
        var M = S.mm, cache = pol ? (M.famPol = M.famPol || {}) : (M.famRights = M.famRights || {});
        if (!cache.__built) {
            (pol ? M.meta.rules || [] : M.meta.rights || []).forEach(function (x) { var n = mmNameKey(x.name); (cache[n] = cache[n] || []).push(x); });
            cache.__built = true;
        }
        return cache[mmNameKey(d.name)] || [d];
    }
    /** The rights of a submenu grouped by name, in order of first appearance: [{ name, d, keys }]. */
    function mmGroups(r) {
        var pol = mmIsPol(r), by = pol ? S.mm.rulesBy : S.mm.rightsBy, groups = [], at = {};
        r.rights.forEach(function (k) {
            var d = by[k], g = d ? 'n:' + mmNameKey(d.name) : 'k:' + k;
            if (!(g in at)) { at[g] = groups.length; groups.push({ id: g, d: d, keys: [] }); }
            groups[at[g]].keys.push(k);
        });
        return groups;
    }
    /** Rewrites a submenu's rights from its groups (keeps each group's keys together). */
    function mmFlatten(r, groups) { r.rights = [].concat.apply([], groups.map(function (g) { return g.keys; })); }
    function mmProductLabel(d) { return d ? (d.product === 'Common' ? 'General' : d.product || '') : ''; }

    function mmRightsHtml(r) {
        var pol = mmIsPol(r), by = pol ? S.mm.rulesBy : S.mm.rightsBy, word = pol ? 'rule' : 'right';
        var groups = mmGroups(r);
        var list = groups.map(function (g, i) {
            var d = g.d, k = g.keys[0], fam = mmFamily(d, pol);
            var other = [];
            g.keys.forEach(function (key) { mmWhere(key, pol).forEach(function (x) { if (x !== r && other.indexOf(x) < 0) other.push(x); }); });
            var products = fam.length > 1
                ? '<div class="multi mm-prods">' + fam.map(function (f) {
                    var on = g.keys.indexOf(f.key) >= 0;
                    return '<button type="button" class="chip' + (on ? ' on' : '') + '" data-mm="r-prod" data-k="' + esc(f.key) + '" aria-pressed="' + on + '" title="' + (on ? 'Shown for ' : 'Not shown for ') + esc(mmProductLabel(f)) + ': click to ' + (on ? 'remove' : 'add') + '">' + esc(mmProductLabel(f)) + '</button>';
                }).join('') + '</div>'
                : '';
            var sub = d ? esc(d.category) + (fam.length > 1 ? ' · ' + g.keys.length + ' of ' + fam.length + ' products' : ' · ' + esc(d.product)) : 'No longer a ' + word + ' of the app';
            return '<div class="mm-right"><span class="mono small muted" style="width:22px;text-align:right">' + (i + 1) + '</span>' +
                '<span class="grow" style="min-width:0"><span class="strong ellipsis" style="display:block">' + esc(d ? d.name : k) + '</span>' +
                '<span class="small muted ellipsis" style="display:block">' + sub +
                (other.length ? ' · also in ' + other.map(function (x) { return esc((pol && mmRow(x.parent) ? mmRow(x.parent).name + ' › ' : '') + x.name); }).join(', ') : '') + '</span></span>' +
                '<button type="button" class="icon-btn" data-mm="r-up" data-k="' + esc(k) + '" title="Move up"' + (i === 0 ? ' disabled' : '') + '>' + svg('arrowUp') + '</button>' +
                '<button type="button" class="icon-btn" data-mm="r-down" data-k="' + esc(k) + '" title="Move down"' + (i === groups.length - 1 ? ' disabled' : '') + '>' + svg('arrowDown') + '</button>' +
                '<button type="button" class="icon-btn" data-mm="r-del" data-k="' + esc(k) + '" title="Remove from this submenu">' + svg('x') + '</button></div>' +
                products +
                g.keys.map(function (key) { return mmOptionsHtml(r, key, by[key], fam.length > 1 ? mmProductLabel(by[key]) : null); }).join('');
        }).join('');
        var Words = pol ? 'Rules' : 'Rights', words = pol ? 'rules' : 'rights';
        return '<div class="mm-rights"><div class="row" style="justify-content:space-between;margin-bottom:6px"><span class="strong">' + Words + ' shown (' + groups.length + ')</span>' +
            (r.rights.length ? '<button type="button" class="btn btn-sm btn-ghost" data-mm="r-clear">Remove all</button>' : '') + '</div>' +
            (list || '<div class="small muted" style="padding:8px 0">No ' + words + ' yet: add them from the list below.</div>') +
            '<div class="strong" style="margin:16px 0 8px">Add ' + words + '</div>' +
            '<div class="input-icon">' + icon('search') + '<input class="input" id="mm-q" placeholder="Search ' + words + ' by name, category or product…" value="' + esc(S.mm.q) + '"/></div>' +
            '<div class="mm-pick-list" id="mm-pick">' + mmPickHtml(r) + '</div></div>';
    }

    /** The options of a right in this submenu (Airline, Accommodation, Domestic...): Y shown / N hidden. */
    function mmOptionsHtml(r, k, d, product) {
        var opts = d && d.options || [];
        if (!opts.length) return '';
        var off = (r.hide || {})[k] || [];
        var on = opts.filter(function (o) { return off.indexOf(o) < 0; }).length;
        return '<div class="mm-opts"><span class="small muted mm-opts-lbl">' + (product ? esc(product) + ' options ' : 'Options ') + on + '/' + opts.length + '</span>' + opts.map(function (o) {
            var y = off.indexOf(o) < 0;
            return '<button type="button" class="mm-opt' + (y ? ' on' : '') + '" data-mm="o-tog" data-k="' + esc(k) + '" data-o="' + esc(o) + '" aria-pressed="' + y + '" title="' + (y ? 'Shown (Y): click to hide' : 'Hidden (N): click to show') + '">' +
                '<span class="mm-yn">' + (y ? 'Y' : 'N') + '</span>' + esc(o) + '</button>';
        }).join('') + '</div>';
    }

    function mmPickHtml(r) {
        var q = (S.mm.q || '').toLowerCase().trim();
        var pol = mmIsPol(r), tab = mmRow(r.parent), word = pol ? 'rule' : 'right';
        // Policies: only the rules for this tab's product.
        var source = pol ? (S.mm.meta.rules || []).filter(function (d) { return !tab || d.products.indexOf(tab.product) >= 0; }) : S.mm.meta.rights;
        // One entry per name (its products together); a name already in this submenu is changed with its product chips.
        var shownNames = {};
        r.rights.forEach(function (k) { var x = (pol ? S.mm.rulesBy : S.mm.rightsBy)[k]; if (x) shownNames[mmNameKey(x.name)] = true; });
        var seen = {}, avail = [];
        source.forEach(function (d) {
            var n = mmNameKey(d.name);
            if (seen[n] || shownNames[n] || r.rights.indexOf(d.key) >= 0) return;
            seen[n] = true;
            var fam = pol ? [d] : mmFamily(d, pol).filter(function (f) { return source.indexOf(f) >= 0; });
            var text = (d.name + ' ' + d.category + ' ' + fam.map(function (f) { return f.product; }).join(' ')).toLowerCase();
            if (!q || text.indexOf(q) >= 0) avail.push({ d: d, fam: fam });
        });
        var cats = [];
        avail.forEach(function (a) { if (cats.indexOf(a.d.category) < 0) cats.push(a.d.category); });
        return cats.map(function (c) {
            return '<div class="mm-pick-cat">' + esc(c) + '</div>' + avail.filter(function (a) { return a.d.category === c; }).map(function (a) {
                var d = a.d, w = [];
                a.fam.forEach(function (f) { mmWhere(f.key, pol).forEach(function (x) { if (w.indexOf(x) < 0) w.push(x); }); });
                var prods = a.fam.length > 1 ? a.fam.map(mmProductLabel).join(', ') : d.product;
                return '<button type="button" class="mm-pick" data-mm="r-add" data-k="' + esc(d.key) + '">' + svg('plus') +
                    '<span class="grow" style="min-width:0"><span class="ellipsis" style="display:block">' + esc(d.name) + '</span>' +
                    '<span class="small muted ellipsis" style="display:block">' + esc(prods) + (w.length ? ' · in ' + w.map(function (x) { return esc((pol && mmRow(x.parent) ? mmRow(x.parent).name + ' › ' : '') + x.name); }).join(', ') : ' · not shown anywhere') + '</span></span></button>';
            }).join('');
        }).join('') || '<div class="small muted" style="padding:10px">' + (q ? 'No more ' + word + 's match.' : 'Every ' + word + ' is in this submenu.') + '</div>';
    }

    function mmAdd(parent) {
        var M = S.mm, level = parent ? parent.level + 1 : 1, mod = parent ? mmModuleOf(parent) : null;
        var sibs = mmKids(parent ? parent.code : null);
        var name = level === 1 ? 'New module' : level === 2 ? 'New tab' : 'New submenu';
        var row = {
            code: '', parent: parent ? parent.code : null, level: level, name: name, icon: level === 2 ? 'layers' : 'toggle',
            screen: level === 1 ? 'RIGHTS' : null, product: level === 2 ? (mod && mod.screen === 'POLICIES' ? 'ALL' : 'Common') : null,
            trip: null, sort: (sibs.length ? sibs[sibs.length - 1].sort : 0) + 1, nav: true, active: true, rights: [], hide: {}, saved: false, codeAuto: true
        };
        row.code = mmCode(name, row);
        M.rows.push(row);
        if (parent) M.open[parent.code] = true;
        M.sel = row.code;
        mmChanged();
    }

    function mmMove(row, dir) {
        var sibs = mmKids(row.parent);
        sibs.forEach(function (s, i) { s.sort = i + 1; });
        var i = sibs.indexOf(row), j = i + dir;
        if (j < 0 || j >= sibs.length) return;
        sibs[i].sort = j + 1; sibs[j].sort = i + 1;
        mmChanged();
    }

    function mmDelete(r) {
        var M = S.mm, gone = [r];
        for (var i = 0; i < gone.length; i++) gone = gone.concat(mmKids(gone[i].code));
        var under = gone.length - 1;
        confirmBox({
            title: 'Delete this ' + MM_LEVEL[r.level].toLowerCase() + '?',
            html: 'Delete <b>' + esc(r.name) + '</b>' + (under ? ' and the ' + plural(under, 'tab or submenu', 'tabs and submenus') + ' under it' : '') +
                '? Saved rights are not affected, only where they are shown. Nothing changes until you save.',
            ok: 'Delete', danger: true
        }).then(function (ok) {
            if (!ok) return;
            M.rows = M.rows.filter(function (x) { return gone.indexOf(x) < 0; });
            M.sel = r.parent || (mmKids(null)[0] || {}).code || null;
            mmChanged();
            mmRender();
        });
    }

    function mmSave() {
        var M = S.mm;
        var bad = M.rows.filter(function (r) { return !r.code || M.rows.filter(function (x) { return x.code === r.code; }).length > 1; })[0];
        if (bad) { M.sel = bad.code; mmRender(); toast('Code ' + (bad.code || '(empty)') + ' of “' + bad.name + '” must be filled in and unique.', 'err'); return; }
        var byParent = {};
        M.rows.forEach(function (r) { (byParent[r.parent || ''] = byParent[r.parent || ''] || []).push(r); });
        Object.keys(byParent).forEach(function (p) { byParent[p].sort(mmSort).forEach(function (r, i) { r.sort = i + 1; }); });
        var rows = M.rows.map(function (r) {
            return {
                code: r.code, parent: r.parent, level: r.level, name: r.name.trim(), screen: r.level === 1 ? r.screen : null,   // the server fills it in for tabs and submenus
                product: r.level === 2 ? r.product : null, trip: r.level === 3 ? r.trip || null : null, nav: !!r.nav, active: !!r.active,
                rights: r.level === 3 ? r.rights.slice() : [],
                hide: r.level === 3 ? r.hide || {} : {}
            };
        });
        api('SaveMasterMenu', { rows: rows }).then(function (res) {
            S.menu = res.menu;
            S.mmKeep = { sel: M.sel, open: M.open };
            S.mm = null;
            toast('Master Menu saved' + (res.inserted || res.deleted ? ' · ' + plural(res.inserted, 'row') + ' added, ' + plural(res.deleted, 'row') + ' deleted' : ''));
            renderNav();
            renderMasterMenu();
        }).catch(function (e) { toast(e.message, 'err'); });
    }

    function bindMasterMenu() {
        if (S.mmBound) return;
        S.mmBound = true;
        VIEW.addEventListener('click', function (e) {
            var el = e.target.closest('[data-mm]');
            if (!el || !S.route || S.route.name !== 'menu') return;
            var a = el.getAttribute('data-mm');
            if (a === 'reload') { S.mm = null; renderMasterMenu(); return; }
            var M = S.mm;
            if (!M) return;
            var code = el.getAttribute('data-code'), k = el.getAttribute('data-k'), r = M.sel ? mmRow(M.sel) : null, i;
            switch (a) {
                case 'sel': M.sel = code; if (mmKids(code).length) M.open[code] = true; S.mm.q = ''; break;
                case 'fold': M.open[code] = !M.open[code]; break;
                case 'up': case 'down': mmMove(mmRow(code), a === 'up' ? -1 : 1); break;
                case 'add-module': mmAdd(null); break;
                case 'add-child': if (r) mmAdd(r); break;
                case 'delete': if (r) mmDelete(r); return;
                case 'r-add':
                    // A name with several products comes in with all of them; untick the ones not wanted.
                    if (!r) break;
                    (function () {
                        var pol = mmIsPol(r), d = (pol ? M.rulesBy : M.rightsBy)[k];
                        var fam = pol ? [d] : mmFamily(d, pol);
                        (fam.length && fam[0] ? fam.map(function (f) { return f.key; }) : [k]).forEach(function (key) { if (r.rights.indexOf(key) < 0) r.rights.push(key); });
                        mmFlatten(r, mmGroups(r));
                    })();
                    mmChanged();
                    break;
                case 'r-del':
                    if (!r) break;
                    (function () {
                        var g = mmGroups(r).filter(function (x) { return x.keys.indexOf(k) >= 0; })[0];
                        var keys = g ? g.keys : [k];
                        r.rights = r.rights.filter(function (x) { return keys.indexOf(x) < 0; });
                        if (r.hide) keys.forEach(function (x) { delete r.hide[x]; });
                    })();
                    mmChanged();
                    break;
                case 'r-prod':
                    // A product of a right shown once per name: add or remove that product's right in this submenu.
                    if (!r) break;
                    (function () {
                        var groups = mmGroups(r), pol = mmIsPol(r), d = (pol ? M.rulesBy : M.rightsBy)[k];
                        var g = groups.filter(function (x) { return x.d && d && mmNameKey(x.d.name) === mmNameKey(d.name); })[0];
                        if (!g) return;
                        var at = g.keys.indexOf(k);
                        if (at >= 0) {
                            if (g.keys.length === 1) { toast('Keep at least one product, or use × to remove this ' + (pol ? 'rule' : 'right') + '.', 'err'); return; }
                            g.keys.splice(at, 1);
                            if (r.hide) delete r.hide[k];
                        } else {
                            // keep the app's product order inside the row
                            var order = mmFamily(d, pol).map(function (f) { return f.key; });
                            g.keys.push(k);
                            g.keys.sort(function (a, b) { return order.indexOf(a) - order.indexOf(b); });
                        }
                        mmFlatten(r, groups);
                        mmChanged();
                    })();
                    break;
                case 'o-tog':
                    // An option of a right: Y (shown) / N (hidden) in this submenu.
                    if (!r) break;
                    var o = el.getAttribute('data-o');
                    r.hide = r.hide || {};
                    var off = (r.hide[k] || []).slice(), at = off.indexOf(o);
                    if (at >= 0) off.splice(at, 1); else off.push(o);
                    if (off.length) r.hide[k] = off; else delete r.hide[k];
                    mmChanged();
                    break;
                case 'r-up': case 'r-down':
                    // Moves the whole row (every product of the name) past the row above / below.
                    if (!r) break;
                    var gs = mmGroups(r);
                    i = -1;
                    gs.forEach(function (g, n) { if (g.keys.indexOf(k) >= 0) i = n; });
                    var j = a === 'r-up' ? i - 1 : i + 1;
                    if (i < 0 || j < 0 || j >= gs.length) break;
                    var tmp = gs[i]; gs[i] = gs[j]; gs[j] = tmp;
                    mmFlatten(r, gs);
                    mmChanged();
                    break;
                case 'r-clear': if (r) { r.rights = []; r.hide = {}; mmChanged(); } break;
                case 'discard':
                    confirmBox({ title: 'Discard menu changes?', html: 'Every change since the last save will be undone.', ok: 'Discard', danger: true })
                        .then(function (ok) { if (ok) { S.mmKeep = { sel: M.sel, open: M.open }; S.mm = null; renderMasterMenu(); } });
                    return;
                case 'save': mmSave(); return;
                default: return;
            }
            mmRender();
        });
        VIEW.addEventListener('input', function (e) {
            if (!S.route || S.route.name !== 'menu' || !S.mm) return;
            var M = S.mm, r = M.sel ? mmRow(M.sel) : null;
            if (e.target.id === 'mm-q') {
                M.q = e.target.value;
                var p = document.getElementById('mm-pick');
                if (p && r) p.innerHTML = mmPickHtml(r);
                return;
            }
            var f = e.target.getAttribute('data-mmf');
            if (!r || (f !== 'name' && f !== 'code')) return;
            if (f === 'name') {
                r.name = e.target.value;
                if (!r.saved && r.codeAuto) {
                    mmRecode(r, mmCode(r.name, r));
                    var ci = VIEW.querySelector('[data-mmf="code"]');
                    if (ci) ci.value = r.code;
                }
                var t = document.getElementById('mm-title');
                if (t) t.textContent = r.name || '(no name)';
            } else {
                var pos = e.target.selectionStart;
                var nc = e.target.value.toUpperCase().replace(/[^A-Z0-9_]/g, '');
                r.codeAuto = false;
                mmRecode(r, nc);
                if (e.target.value !== nc) { e.target.value = nc; try { e.target.setSelectionRange(pos, pos); } catch (x) { } }
            }
            mmChanged();
            var list = document.getElementById('mm-list');
            if (list) { var top = list.scrollTop; list.innerHTML = mmTreeHtml(); list.scrollTop = top; }
        });
        VIEW.addEventListener('change', function (e) {
            if (!S.route || S.route.name !== 'menu' || !S.mm) return;
            var r = S.mm.sel ? mmRow(S.mm.sel) : null, f = e.target.getAttribute('data-mmf');
            if (!r || !f || f === 'name' || f === 'code') return;
            if (f === 'nav' || f === 'active') r[f] = e.target.checked;
            else if (f === 'trip') r.trip = e.target.value || null;
            else r[f] = e.target.value;
            // A module that opens another screen can no longer keep tabs of the old kind.
            if (f === 'screen') mmKids(r.code).forEach(function (t) { t.product = r.screen === 'POLICIES' ? 'ALL' : 'Common'; });
            mmChanged();
            mmRender();
        });
    }

    // ================================================================== OVERVIEW

    /** The Overview's scope from the hash: #/overview (everything), #/overview/g/<id> (a group) or #/overview/c/<id> (a corporate). */
    function ovScope() {
        var p = S.route.parts, id = parseInt(p[2], 10);
        if (p[1] === 'c' && S.c[id]) return { corp: S.c[id], group: S.g[S.c[id].groupId] || null };
        if (p[1] === 'g' && S.g[id]) return { corp: null, group: S.g[id] };
        return { corp: null, group: null };
    }
    function ovCorpId() { var s = ovScope(); return s.corp ? s.corp.id : null; }
    function ovHash(gid, cid) { return cid ? '#/overview/c/' + cid : gid ? '#/overview/g/' + gid : '#/overview'; }

    /** Group picker of the Overview: every group (data shows only once a group is chosen). */
    function pickOverviewGroup(anchor) {
        var cur = ovScope().group;
        var items = [];
        S.boot.groups.slice().sort(byName).forEach(function (g) {
            items.push({ value: g.id, icon: 'layers', label: g.name, sub: g.code + ' · ' + plural(corpsOf(g.id).length, 'corporate'), cur: !!cur && cur.id === g.id });
        });
        openPop(anchor, items, function (id) { location.hash = ovHash(id, 0); }, { search: true, width: 300, placeholder: 'Search groups…' });
    }

    /** Corporate picker of the Overview: the chosen group's corporates (or every group's, under its name). */
    function pickOverviewCorp(anchor) {
        var sc = ovScope(), cur = sc.corp ? sc.corp.id : null;
        // The chosen group's corporates (there is no "All corporates"); without a group, picking a corporate also picks its group.
        var items = [];
        var groups = sc.group ? [sc.group] : S.boot.groups.slice().sort(byName);
        groups.forEach(function (g) {
            if (!sc.group) items.push({ head: g.name });
            corpsOf(g.id).forEach(function (c) {
                items.push({ value: c.id, icon: 'building', label: c.name, sub: c.code + ' · ' + c.city, keywords: g.name, cur: c.id === cur });
            });
        });
        openPop(anchor, items, function (id) { location.hash = ovHash(sc.group ? sc.group.id : 0, id); }, { search: true, width: 320, placeholder: 'Search corporates…' });
    }

    /** The Overview dashboards: one per screen of the Master Menu's active modules, in its order, with its names. */
    function ovTabs() {
        var out = [], k = { RIGHTS: 'rights', POLICIES: 'pol', APPROVERS: 'ap' };
        menuModules().forEach(function (m) {
            if (k[m.screen] && !out.some(function (x) { return x.k === k[m.screen]; })) out.push({ k: k[m.screen], label: m.name, icon: m.icon || 'toggle' });
        });
        return out;
    }

    function ovBar(v, total, color) {
        var cv = pct(v, total);
        return '<div class="coverage-cell"><div class="bar"><div style="width:' + cv + '%;background:' + (color || (cv < 60 ? 'var(--warn)' : 'var(--success)')) + '"></div></div><span class="mono small strong">' + cv + '%</span></div>';
    }

    // ---- Rights mapping (Common rights dashboard): like the old mapping grid — Edit, Delete, then where each right is set.
    var OV_MAP_KINDS = [
        { k: 'all', label: 'All' }, { k: 'Corporate', label: 'Corporate' }, { k: 'Department', label: 'Hierarchy' },
        { k: 'Level', label: 'Level' }, { k: 'Combo', label: 'Hierarchy' }, { k: 'Employee', label: 'Employee' }
    ];
    // Rights are mapped to corporates, hierarchy combinations and employees; approvers to hierarchies, levels and employees.
    var OV_RIGHT_KINDS = OV_MAP_KINDS.filter(function (x) { return x.k !== 'Department' && x.k !== 'Level'; });
    var OV_MAP_T = { Corporate: 'c', Department: 'd', Level: 'l', Combo: 'x', Employee: 'e' };

    function ovMapTargetLabel(m, t) {
        if (m.scope === 'Corporate') return m.corporate;
        if (m.scope === 'Department' || m.scope === 'Combo') return t.hierarchy;
        if (m.scope === 'Level') return t.hierarchy + ' › ' + t.level;
        return t.name + ' (' + t.code + ')';
    }

    /** Edit: open the right on the Common Rights screen at that hierarchy / level / employee (asks which, when several). */
    function ovMapEdit(el) {
        var m = (S.ovMapRows || [])[+el.getAttribute('data-i')];
        if (!m) return;
        var go = function (id) {
            S.rJump = { key: m.key, product: m.product, cat: m.category, q: m.name };
            location.hash = '#/rights/' + OV_MAP_T[m.scope] + '/' + id;
        };
        if (m.targets.length === 1) return go(m.targets[0].id);
        openPop(el, m.targets.map(function (t) {
            return { value: t.id, icon: m.scope === 'Employee' ? 'user' : m.scope === 'Level' ? 'level' : 'grid', label: ovMapTargetLabel(m, t), sub: t.email || '' };
        }), go, { search: m.targets.length > 6, width: 320, placeholder: 'Search…' });
    }

    /** Delete: remove the right from every target of the row, so they follow the level above again. */
    function ovMapDelete(el) {
        var m = (S.ovMapRows || [])[+el.getAttribute('data-i')];
        if (!m) return;
        var where = m.targets.length === 1 ? ovMapTargetLabel(m, m.targets[0]) : plural(m.targets.length, OV_MAP_KINDS.filter(function (x) { return x.k === m.scope; })[0].label.toLowerCase());
        var above = { Corporate: 'its group default', Department: 'the corporate', Combo: 'the corporate (or a broader hierarchy combination)', Level: 'their hierarchy', Employee: 'their hierarchy' }[m.scope];
        confirmBox({
            title: 'Remove this mapping?', ok: 'Remove', danger: true,
            html: '<b>' + esc(m.name) + '</b> (' + (m.value ? 'On' : 'Off') + ') will be removed for <b>' + esc(where) + '</b>. ' + (m.targets.length === 1 ? 'It' : 'They') + ' will follow ' + above + ' again.'
        }).then(function (ok) {
            if (!ok) return;
            api('ClearRightMapping', { scope: m.scope, targetIds: m.targets.map(function (t) { return t.id; }), key: m.key }).then(function () {
                toast('Mapping removed: ' + m.name);
                S.ovCache = null;
                if (S.r) S.r.data = null;   // the Common Rights screen reloads instead of showing the removed override
                renderOverview();
            }).catch(function (e) { toast(e.message, 'err'); S.ovCache = null; renderOverview(); });
        });
    }

    // ---- Approver mapping (Approvers dashboard): Edit opens the Approvers screen's form, Delete removes the set-ups.
    var OV_AP_SCOPE = { Department: 'hierarchy', Level: 'level', Combo: 'hierarchy', Employee: 'employee' };

    function ovApTargetLabel(m, t) {
        if (m.scope === 'Department' || m.scope === 'Combo') return t.hierarchy;
        if (m.scope === 'Level') return t.hierarchy + ' › ' + t.level;
        return t.name + ' (' + t.code + ')';
    }

    function ovApMapEdit(el) {
        var m = (S.ovApMapRows || [])[+el.getAttribute('data-i')];
        if (!m) return;
        var go = function (id) {
            S.apJump = { corpId: m.corporateId, scope: m.scope, id: id, product: m.product };
            location.hash = '#/approvers/c/' + m.corporateId;
        };
        if (m.targets.length === 1) return go(m.targets[0].id);
        openPop(el, m.targets.map(function (t) {
            return { value: t.id, icon: m.scope === 'Employee' ? 'user' : m.scope === 'Level' ? 'level' : 'grid', label: ovApTargetLabel(m, t), sub: t.email || '' };
        }), go, { search: m.targets.length > 6, width: 320, placeholder: 'Search…' });
    }

    function ovApMapDelete(el) {
        var m = (S.ovApMapRows || [])[+el.getAttribute('data-i')];
        if (!m) return;
        var where = m.targets.length === 1 ? ovApTargetLabel(m, m.targets[0]) : plural(m.targets.length, OV_AP_SCOPE[m.scope]);
        var after = { Department: 'Its levels without their own approvers will have none for this product.', Level: 'They will follow their hierarchy again.', Employee: 'They will follow their level or hierarchy again.' }[m.scope];
        confirmBox({
            title: 'Remove these approvers?', ok: 'Remove', danger: true,
            html: 'The <b>' + esc(prodLabel(m.product)) + '</b> approvers (' + esc(m.flow || 'not set') + ') will be removed for <b>' + esc(where) + '</b>. ' + esc(after)
        }).then(function (ok) {
            if (!ok) return;
            api('DeleteApprover', { scope: m.scope, targetIds: m.targets.map(function (t) { return t.id; }), product: m.product }).then(function () {
                toast('Approvers removed for ' + where);
                S.ovCache = null;
                if (S.ap && S.ap.corpId === m.corporateId) S.ap.data = null;   // the Approvers screen reloads them
                renderOverview();
            }).catch(function (e) { toast(e.message, 'err'); });
        });
    }

    /** Opened from the Overview's Approver mapping (Edit): open the approver form for that target. */
    function apConsumeJump(A) {
        var j = S.apJump;
        if (!j || j.corpId !== A.corpId || !A.data) return;
        S.apJump = null;
        if (j.scope === 'Combo') { if (S.combo[j.id]) { A.pick = comboPick(S.combo[j.id]); A.combo = j.id; renderApBody(); } openComboApprovers(j.id); }
        else if (j.scope === 'Department') openDeptApprovers(j.id);
        else if (j.scope === 'Level') openLevelApprovers([j.id]);
        else openEmployeeApprovers(j.id);
    }

    /** Search in the mapping table: hides rows that don't match (no re-render, so typing keeps focus). */
    function ovMapFilter(st) {
        var q = ((st && st.q) || '').trim().toLowerCase(), shown = 0;
        document.querySelectorAll('.map-tbl tbody tr[data-s]').forEach(function (tr) {
            var ok = !q || tr.getAttribute('data-s').indexOf(q) >= 0;
            tr.style.display = ok ? '' : 'none';
            if (ok) shown++;
        });
        var none = document.getElementById('map-none');
        if (none) none.style.display = shown ? 'none' : '';
    }

    /**
     * Quick actions shown before a corporate is chosen: the same cards as the corporate dashboard, without its
     * counts (nothing is loaded yet). They go to the screens for the chosen group, or let you pick there.
     */
    function ovQuickActionsCommon(grp) {
        var rightsHref = grp ? '#/rights/g/' + grp.id : '#/rights';
        var assignHref = grp ? '#/assign/g/' + grp.id : '#/assign';
        var apHref = '#/approvers';
        var card = function (ic, title, stat, actions) {
            return '<div class="qa-card"><div class="qa-head qa-head-static">' +
                '<span class="qa-ico">' + icon(ic) + '</span><span class="grow" style="min-width:0;text-align:left"><span class="strong" style="display:block">' + title + '</span>' +
                '<span class="cell-sub">' + stat + '</span></span></div>' +
                '<div class="qa-actions">' + actions.map(function (a) {
                    return '<button type="button" class="btn btn-sm' + (a.primary ? ' btn-primary' : '') + '" data-action="' + a.action + '"' + (a.href ? ' data-href="' + a.href + '"' : '') + '>' + icon(a.icon) + a.label + '</button>';
                }).join('') + '</div></div>';
        };
        // One card per screen of the Master Menu's active modules, with the module's name and icon.
        var mR = screenModule('RIGHTS'), mP = screenModule('POLICIES'), mA = screenModule('APPROVERS');
        return '<div class="qa-wrap"><div class="qa-title">Quick actions</div><div class="qa-grid">' +
            (mR ? card(mR.icon || 'toggle', esc(mR.name), 'Switch rights on or off for a group, corporate, hierarchy, level or employee', [
                { action: 'go', href: rightsHref, icon: 'toggle', label: 'Set ' + esc(mR.name.toLowerCase()), primary: true }
            ]) : '') +
            (mP ? card(mP.icon || 'shield', esc(mP.name), fmt(S.policies.length) + ' polic' + (S.policies.length === 1 ? 'y' : 'ies') + ' · create one or assign it', [
                { action: 'new-policy', icon: 'plus', label: 'Create policy', primary: true },
                { action: 'go', href: assignHref, icon: 'layers', label: 'Assign policy' }
            ]) : '') +
            (mA ? card(mA.icon || 'approval', esc(mA.name), 'Who approves trips, per hierarchy, level or employee', [
                { action: 'go', href: apHref, icon: 'approval', label: 'Set approvers', primary: true },
                { action: 'ov-ap-emp', href: apHref, icon: 'user', label: 'Employee-wise' }
            ]) : '') +
            '</div></div>';
    }

    function renderOverview(useCache) {
        var sc = ovScope(), corp = sc.corp, grp = sc.group, key = location.hash;
        var tab = S.ovTab || 'rights';   // General Rights is the first dashboard
        var crumbs = [{ label: 'Overview', href: (corp || grp) ? '#/overview' : null }];
        if (grp) crumbs.push({ label: grp.name, href: corp ? '#/overview/g/' + grp.id : null });
        if (corp) crumbs.push({ label: corp.name });
        setCrumbs(crumbs);
        // No corporate chosen yet: show only the pickers and ask for one. Nothing is loaded for "all groups" or
        // "all corporates"; the data loads once a corporate is selected.
        if (!corp) {
            VIEW.innerHTML = '<div class="ov-scope">' +
                '<div class="ov-scope-field"><span class="ov-scope-lbl">Group</span><button type="button" class="picker-btn ov-corp-pick' + (grp ? '' : ' ov-pick-empty') + '" data-action="ov-group" aria-haspopup="listbox" title="Choose a group">' +
                '<span class="row" style="gap:8px;min-width:0;padding-left:4px">' + icon('layers') + '<span class="ellipsis">' + esc(grp ? grp.name : 'Select group') + '</span></span><span class="caret">' + svg('chevronDown') + '</span></button></div>' +
                '<div class="ov-scope-field"><span class="ov-scope-lbl">Corporate</span><button type="button" class="picker-btn ov-corp-pick ov-pick-empty" data-action="ov-corp" aria-haspopup="listbox" title="Choose a corporate">' +
                '<span class="row" style="gap:8px;min-width:0;padding-left:4px">' + icon('building') + '<span class="ellipsis">Select corporate</span></span><span class="caret">' + svg('chevronDown') + '</span></button></div>' +
                (grp ? '<button class="btn btn-ghost btn-sm" data-action="go" data-href="#/overview" title="Clear the group">' + icon('x') + 'Clear</button>' : '') + '</div>' +
                ovQuickActionsCommon(grp) +
                '<div class="card ov-pick-first">' + emptyState('building', 'Select a corporate',
                    (grp ? 'Choose a corporate of ' + esc(grp.name) : 'Choose a corporate (or a group first, to narrow the list)') + ' to see its general rights, approvers and policies.',
                    '<button type="button" class="btn btn-primary" data-action="ov-corp" style="margin-top:14px">' + icon('building') + 'Select corporate</button>') + '</div>';
            hydrateIcons(VIEW);
            return;
        }
        // Switching dashboards or mapping filters reuses the data already loaded for this page.
        var cached = useCache === true && S.ovCache && S.ovCache.key === key ? S.ovCache.o : null;
        if (!cached) VIEW.innerHTML = '<div class="loading-screen"><div class="spinner"></div><span>Crunching coverage…</span></div>';
        var q = corp ? '?' + qs({ corporateId: corp.id }) : grp ? '?' + qs({ groupId: grp.id }) : '';
        (cached ? Promise.resolve(cached) : api('Overview' + q)).then(function (o) {
            if (S.route.name !== 'overview' || location.hash !== key) return;
            S.ovCache = { key: key, o: o };
            var total = o.employees, rows = o.rows || [];
            var scopeName = corp ? corp.name : grp ? grp.name : 'All groups';
            var rowWord = corp ? 'Hierarchy' : grp ? 'Corporate' : 'Group';
            var childWord = corp ? 'Levels' : grp ? 'Hierarchies' : 'Corporates';
            var rowHref = function (r) { return corp ? null : grp ? '#/overview/c/' + r.id : '#/overview/g/' + r.id; };
            var rowName = function (r) {
                return '<div class="row">' + avatar(r.name, 'sq') + '<div><div class="cell-main">' + esc(r.name) + '</div><div class="cell-sub">' + esc(r.code) + (r.sub && r.sub !== r.code ? ' · ' + esc(r.sub) : '') + '</div></div></div>';
            };
            var tr = function (r, cells) {
                var h = rowHref(r);
                return '<tr' + (h ? ' data-href="' + h + '" style="cursor:pointer" title="Show ' + esc(r.name) + ' only"' : '') + '><td>' + rowName(r) + '</td>' + cells + '</tr>';
            };
            var tableCard = function (title, sub, head, body, extra) {
                return '<div class="card"><div class="card-head"><div><h3 class="card-title">' + title + '</h3><p class="card-sub">' + sub + '</p></div>' + (extra || '') + '</div>' +
                    '<div class="table-wrap"><table class="tbl"><thead><tr>' + head + '</tr></thead><tbody>' +
                    (body || '<tr><td colspan="6">' + emptyState('building', 'Nothing here yet', 'No ' + rowWord.toLowerCase() + ' in this selection.') + '</td></tr>') + '</tbody></table></div></div>';
            };
            var drill = corp ? '' : 'Click a ' + rowWord.toLowerCase() + ' to show its data only.';

            var P = o.policies, R = o.rights, A = o.approvers;

            var ovt = ovTabs();
            if (ovt.length && !ovt.some(function (t) { return t.k === tab; })) tab = ovt[0].k;
            var tabs = '<div class="tabs ov-tabs" role="tablist" aria-label="Dashboards">' + ovt.map(function (t) {
                return '<button type="button" role="tab" class="tab' + (tab === t.k ? ' on' : '') + '" aria-selected="' + (tab === t.k) + '" data-action="ov-tab" data-v="' + t.k + '">' + icon(t.icon) + esc(t.label) + '</button>';
            }).join('') + '</div>';

            var body = tab === 'rights' ? ovRights() : tab === 'ap' ? ovApprovers() : ovPolicies();

            // ---- Policies dashboard
            function ovPolicies() {
                var src = P.bySource;
                var segs = [
                    { k: 'employee', label: 'Employee overrides', c: SRC_COLOR.Employee },
                    { k: 'combo', label: 'Hierarchy policies', c: SRC_COLOR.Combo },
                    { k: 'level', label: 'Level policies', c: SRC_COLOR.Level },
                    { k: 'department', label: 'Hierarchy policies', c: SRC_COLOR.Department },
                    { k: 'corporate', label: 'Corporate policies', c: SRC_COLOR.Corporate },
                    { k: 'group', label: 'Group policies', c: SRC_COLOR.Group },
                    { k: 'none', label: 'Not covered', c: SRC_COLOR.None }
                ];
                var noneTxt = corp ? 'From corporate' : grp ? 'Inherits group' : 'No group policy';
                var ovWord = corp ? 'level override' : grp ? 'hierarchy override' : 'corporate override';
                var rowsHtml = rows.map(function (r) {
                    return tr(r, '<td class="mono hide-sm">' + r.children + '</td><td class="mono hide-sm">' + fmt(r.employees) + '</td>' +
                        '<td>' + chip(r.policy, noneTxt) + (r.policyOverrides ? '<div class="cell-sub" style="margin-top:4px">+' + plural(r.policyOverrides, ovWord) + '</div>' : '') + '</td>' +
                        '<td>' + ovBar(r.covered, r.employees) + '</td>');
                }).join('');
                var head = '<th>' + rowWord + '</th><th class="hide-sm">' + childWord + '</th><th class="hide-sm">Employees</th><th>' + rowWord + ' policy</th><th>Coverage</th>';
                var extra = (grp || corp) ? '<div class="row" style="gap:8px;flex-wrap:wrap"><span class="small muted">Group:</span>' + chip(P.groupPolicy, 'None') +
                    (corp ? '<span class="small muted">Corporate:</span>' + chip(P.corporatePolicy, 'Inherits group') : '') + '</div>' : '';

                var reachOf = {};
                (P.reach || []).forEach(function (x) { reachOf[x.policyId] = x.count; });
                var reachN = function (p) { return reachOf[p.id] || 0; };
                var maxReach = Math.max.apply(null, S.policies.map(reachN).concat([1]));
                var reach = sortedPolicies().filter(function (p) { return reachN(p) > 0; }).map(function (p) {
                    return '<div class="reach-row"><div style="min-width:0"><div class="row" style="justify-content:space-between">' + chip(p.id) + '<span class="small muted mono">' + fmt(reachN(p)) + '</span></div>' +
                        '<div class="bar"><div style="width:' + pct(reachN(p), maxReach) + '%;background:' + p.color + '"></div></div></div>' +
                        '<button class="btn btn-sm btn-ghost" data-action="edit-policy" data-id="' + p.id + '">Open</button></div>';
                }).join('');

                return '<div class="ov-grid"><div class="col">' +
                    '<div class="card"><div class="card-head"><div><h3 class="card-title">Policy coverage</h3><p class="card-sub">Where each employee’s effective policy comes from. Most specific wins: Employee › Level › Hierarchy › Corporate › Group.</p></div></div><div class="card-pad">' +
                    '<div class="stack-bar">' + segs.map(function (s) { return src[s.k] ? '<div title="' + s.label + ': ' + fmt(src[s.k]) + '" style="width:' + (src[s.k] * 100 / (total || 1)) + '%;background:' + s.c + '"></div>' : ''; }).join('') + '</div>' +
                    '<div class="legend">' + segs.map(function (s) {
                        return '<div class="legend-item"><span class="legend-sw" style="background:' + s.c + '"></span><div><div class="legend-val mono">' + fmt(src[s.k]) + ' <span class="small muted">' + pct(src[s.k], total) + '%</span></div><div class="small muted">' + s.label + '</div></div></div>';
                    }).join('') + '</div>' +
                    (src.none ? '<div class="warn-note" style="margin-top:16px">' + icon('alert') + '<div class="grow"><b>' + fmt(src.none) + ' employees have no policy.</b> Assign a group or corporate policy to cover them.</div><button class="btn btn-sm" data-action="go" data-href="' + (corp ? '#/assign/c/' + corp.id : grp ? '#/assign/g/' + grp.id : '#/assign') + '">Review</button></div>' : '') +
                    '</div></div>' +
                    tableCard(rowWord === 'Hierarchy' ? 'Hierarchies at a glance' : rowWord + 's at a glance', drill || esc(corp.name) + '’s hierarchies and their policies.', head, rowsHtml, extra) +
                    '</div><div class="col">' +
                    '<div class="card"><div class="card-head"><div><h3 class="card-title">Policy reach</h3><p class="card-sub">' + esc(scopeName) + ' employees each policy currently applies to</p></div>' +
                    '<button class="btn btn-sm" data-action="go" data-href="' + (corp ? '#/assign/c/' + corp.id : grp ? '#/assign/g/' + grp.id : '#/assign') + '">' + icon('layers') + 'Assign</button></div>' +
                    '<div style="padding:4px 20px 8px">' + (reach || emptyState('shield', 'No policy applies', 'No employee here is covered by a policy yet.')) + '</div></div>' +
                    '</div></div>';
            }

            // ---- Common rights dashboard
            function ovRights() {
                var rightsHref = corp ? '#/rights/c/' + corp.id : grp ? '#/rights/g/' + grp.id : '#/rights';
                return ovMapCard(R.mappings || [], rightsHref);
            }

            // ---- Rights mapping table: where each right is set (hierarchy, level, employee — or All)
            function ovMapCard(maps, rightsHref) {
                S.ovMap = S.ovMap || { kind: 'all', q: '' };
                var kind = S.ovMap.kind;
                var count = function (k) { return k === 'all' ? maps.length : maps.filter(function (m) { return m.scope === k; }).length; };
                var list = kind === 'all' ? maps : maps.filter(function (m) { return m.scope === kind; });
                S.ovMapRows = list;
                var uniq = function (a) { return a.filter(function (x, i) { return x && a.indexOf(x) === i; }); };
                var ALL = '<span class="map-all">All</span>';
                var many = function (items, max) {
                    max = max || 3;
                    var shown = items.slice(0, max).join('');
                    return '<div class="map-list">' + shown + (items.length > max ? '<span class="map-more">+' + (items.length - max) + ' more</span>' : '') + '</div>';
                };
                var scopeLbl = { Corporate: 'Corporate', Department: 'Hierarchy', Combo: 'Hierarchy', Level: 'Level', Employee: 'Employee' };
                var body = list.map(function (m, i) {
                    var t = m.targets, hier, lvl, emp;
                    if (m.scope === 'Corporate') { hier = ALL; lvl = ALL; emp = ALL; }
                    else {
                        hier = many(uniq(t.map(function (x) { return x.hierarchy; })).map(function (h) { return '<span class="map-item">' + esc(h) + '</span>'; }));
                        lvl = m.scope === 'Department' ? ALL : m.scope === 'Combo' ? '<span class="muted">—</span>' : many(uniq(t.map(function (x) { return x.level; })).map(function (l) { return '<span class="map-item">' + esc(l) + '</span>'; }));
                        emp = m.scope !== 'Employee' ? ALL : many(t.map(function (x) {
                            return '<span class="map-emp"><span class="map-emp-name">' + esc(x.name) + ' <span class="muted mono">' + esc(x.code) + '</span></span><span class="map-emp-mail">' + esc(x.email) + '</span></span>';
                        }), 2);
                    }
                    var search = [m.name, m.product, m.category, m.corporate, scopeLbl[m.scope]].concat(t.map(function (x) { return [x.hierarchy, x.level, x.name, x.email, x.code].join(' '); })).join(' ').toLowerCase();
                    var acts = rowActions('data-action="ov-map-edit" data-i="' + i + '"', 'data-action="ov-map-del" data-i="' + i + '"', { editTitle: 'Open on the General Rights screen', delTitle: 'Remove this mapping' });
                    return '<tr data-s="' + esc(search) + '">' +
                        '<td><div class="cell-main">' + esc(m.name) + '</div><div class="cell-sub">' + esc(prodLabel(m.product)) + ' · ' + esc(m.category) + '</div></td>' +
                        '<td><span class="badge ' + (m.value ? 'badge-success' : 'badge-outline') + '">' + (m.value ? 'On' : 'Off') + '</span></td>' +
                        (corp ? '' : '<td class="hide-sm">' + esc(m.corporate) + '</td>') +
                        '<td><span class="src src-' + m.scope + '">' + scopeLbl[m.scope] + '</span></td>' +
                        '<td>' + hier + '</td><td>' + lvl + '</td><td>' + emp + '</td><td class="rp-act-cell">' + acts + '</td></tr>';
                }).join('');
                var chips = '<div class="seg map-kinds">' + OV_RIGHT_KINDS.map(function (x) {
                    return '<button type="button" class="' + (kind === x.k ? 'on' : '') + '" data-action="ov-map-kind" data-v="' + x.k + '">' + x.label + ' <span class="n">' + count(x.k) + '</span></button>';
                }).join('') + '</div>';
                return '<div class="card map-card"><div class="card-head" style="flex-wrap:wrap;gap:12px"><div><h3 class="card-title">Rights mapping</h3>' +
                    '<p class="card-sub">Where each right is set for ' + esc(scopeName) + ': the hierarchies, levels and employees it is mapped to. “All” means it applies to everyone at that level. Everything else follows the group defaults.</p></div>' +
                    '<div class="row" style="gap:10px;flex-wrap:wrap;margin-left:auto">' + chips +
                    '<div class="input-icon map-q">' + icon('search') + '<input class="input" id="map-q" placeholder="Search right, hierarchy, level, employee or email…" value="' + esc(S.ovMap.q) + '"/></div>' +
                    '<button class="btn btn-sm" data-action="go" data-href="' + rightsHref + '">' + icon('toggle') + 'Open general rights</button></div></div>' +
                    '<div class="table-wrap"><table class="tbl map-tbl"><thead><tr><th>Right</th><th>Status</th>' + (corp ? '' : '<th class="hide-sm">Corporate</th>') +
                    '<th>Mapped at</th><th>Hierarchy</th><th>Level</th><th>Employee</th><th class="rp-act-cell">Action</th></tr></thead><tbody>' + body + '</tbody></table>' +
                    '<div id="map-none" style="' + (list.length ? 'display:none' : '') + '">' + emptyState('toggle', list.length || !maps.length ? 'No mappings' : 'No match', maps.length ? 'No mapping matches this filter.' : 'Every right here follows the group defaults: nothing is set for a corporate, hierarchy, level or employee.') + '</div></div></div>';
            }

            // ---- Approvers dashboard: the Approver mapping table only (like Common rights)
            function ovApprovers() {
                var apHref = corp ? '#/approvers/c/' + corp.id : '#/approvers';
                return ovApMapCard(A.mappings || [], apHref);
            }

            // ---- Approver mapping table: who approves, and the hierarchies / levels / employees it is set for (or All)
            function ovApMapCard(maps, apHref) {
                S.ovApMap = S.ovApMap || { kind: 'all', q: '' };
                var kind = S.ovApMap.kind;
                var count = function (k) { return k === 'all' ? maps.length : maps.filter(function (m) { return m.scope === k; }).length; };
                var list = kind === 'all' ? maps : maps.filter(function (m) { return m.scope === kind; });
                S.ovApMapRows = list;
                var uniq = function (a) { return a.filter(function (x, i) { return x && a.indexOf(x) === i; }); };
                var ALL = '<span class="map-all">All</span>';
                var many = function (items, max) {
                    max = max || 3;
                    return '<div class="map-list">' + items.slice(0, max).join('') + (items.length > max ? '<span class="map-more">+' + (items.length - max) + ' more</span>' : '') + '</div>';
                };
                var person = function (p, n) {
                    return '<span class="map-emp"><span class="map-emp-name">' + (n ? '<span class="map-step">' + n + '</span>' : '') + esc(p.name) + ' <span class="muted mono">' + esc(p.code) + '</span></span>' +
                        (p.email ? '<span class="map-emp-mail">' + esc(p.email) + '</span>' : '') + '</span>';
                };
                var scopeLbl = { Department: 'Hierarchy', Combo: 'Hierarchy', Level: 'Level', Employee: 'Employee' };
                var body = list.map(function (m, i) {
                    var t = m.targets, serial = m.approvers.length > 1, gs = m.groups || [];
                    var lineHtml = function (l, k) {
                        return '<div class="map-line">' + person(l.person, k + 1) +
                            '<span class="map-tags">' + (l.type === 'Intimation' ? '<span class="badge badge-outline">Intimation</span>' : '') + (l.serial ? '<span class="badge badge-primary">Serial</span>' : '') + '</span>' +
                            (l.behalfOf ? '<div class="map-behalf"><span class="muted">Behalf of:</span> ' + esc(l.behalfOf.name) + '</div>' : '') + '</div>';
                    };
                    var who;
                    if (gs.length) {
                        who = gs.map(function (g, gi) {
                            var bt = apdCat().bookTypes.filter(function (b) { return b.key === g.bookType; })[0];
                            return '<div class="map-grp">' + (m.productWise ? '<div class="map-grp-head"><span class="apd-gnum sm">' + (gi + 1) + '</span>' + esc(g.products.length > 3 ? g.products.slice(0, 3).join(', ') + ' +' + (g.products.length - 3) : g.products.join(', ')) + (bt ? ' <span class="muted">· ' + esc(bt.name) + '</span>' : '') + '</div>' : '') +
                                g.approvers.map(lineHtml).join('') + '</div>';
                        }).join('');
                    } else {
                        who = m.approvers.length
                            ? many(m.approvers.map(function (p, k) { return person(p, serial ? k + 1 : 0); }), 3)
                            : '<span class="small muted">No named approver</span>';
                        if (m.behalfOf.length) who += '<div class="map-behalf"><span class="muted">Behalf of:</span> ' + m.behalfOf.map(function (p) { return esc(p.name); }).join(', ') + '</div>';
                    }
                    var hier = many(uniq(t.map(function (x) { return x.hierarchy; })).map(function (h) { return '<span class="map-item">' + esc(h) + '</span>'; }));
                    var lvl = m.scope === 'Department' ? ALL : m.scope === 'Combo' ? '<span class="muted">—</span>' : many(uniq(t.map(function (x) { return x.level; })).map(function (l) { return '<span class="map-item">' + esc(l) + '</span>'; }));
                    var emp = m.scope !== 'Employee' ? ALL : many(t.map(function (x) { return person(x, 0); }), 2);
                    var search = [m.flow, m.product, prodLabel(m.product), m.corporate, scopeLbl[m.scope]]
                        .concat(m.approvers.concat(m.behalfOf).map(function (p) { return [p.name, p.code, p.email].join(' '); }))
                        .concat(t.map(function (x) { return [x.hierarchy, x.level, x.name, x.email, x.code].join(' '); })).join(' ').toLowerCase();
                    var acts = rowActions('data-action="ov-apmap-edit" data-i="' + i + '"', 'data-action="ov-apmap-del" data-i="' + i + '"', { editTitle: 'Open the approver form', delTitle: 'Remove these approvers' });
                    return '<tr data-s="' + esc(search) + '">' +
                        '<td>' + who + '</td>' +
                        '<td><span class="badge ' + (m.flow === 'Serial approval' ? 'badge-primary' : 'badge-outline') + '">' + esc(m.flow === 'Serial approval' ? 'Serial' : m.flow === 'Normal approver' ? 'Normal' : (m.flow || 'Not set')) + '</span></td>' +
                        '<td><span class="map-prod">' + (m.productWise ? 'Product wise · ' + plural(gs.length, 'group') : esc(prodLabel(m.product))) + '</span></td>' +
                        (corp ? '' : '<td class="hide-sm">' + esc(m.corporate) + '</td>') +
                        '<td><span class="src src-' + m.scope + '">' + scopeLbl[m.scope] + '</span></td>' +
                        '<td>' + hier + '</td><td>' + lvl + '</td><td>' + emp + '</td><td class="rp-act-cell">' + acts + '</td></tr>';
                }).join('');
                var chips = '<div class="seg map-kinds">' + OV_MAP_KINDS.filter(function (x) { return x.k !== 'Corporate'; }).map(function (x) {
                    return '<button type="button" class="' + (kind === x.k ? 'on' : '') + '" data-action="ov-apmap-kind" data-v="' + x.k + '">' + x.label + ' <span class="n">' + count(x.k) + '</span></button>';
                }).join('') + '</div>';
                return '<div class="card map-card"><div class="card-head" style="flex-wrap:wrap;gap:12px"><div><h3 class="card-title">Approver mapping</h3>' +
                    '<p class="card-sub">Who approves trips for ' + esc(scopeName) + ', and the hierarchies, levels and employees each set-up is mapped to. “All” means everyone at that level. Most specific wins: Employee › Level › Hierarchy.</p></div>' +
                    '<div class="row" style="gap:10px;flex-wrap:wrap;margin-left:auto">' + chips +
                    '<div class="input-icon map-q">' + icon('search') + '<input class="input" id="map-q" placeholder="Search approver, hierarchy, level, employee or email…" value="' + esc(S.ovApMap.q) + '"/></div>' +
                    '<button class="btn btn-sm" data-action="go" data-href="' + apHref + '">' + icon('approval') + 'Open approvers</button></div></div>' +
                    '<div class="table-wrap"><table class="tbl map-tbl"><thead><tr><th>Approvers</th><th>Approval type</th><th>Product</th>' + (corp ? '' : '<th class="hide-sm">Corporate</th>') +
                    '<th>Mapped at</th><th>Hierarchy</th><th>Level</th><th>Employee</th><th class="rp-act-cell">Action</th></tr></thead><tbody>' + body + '</tbody></table>' +
                    '<div id="map-none" style="' + (list.length ? 'display:none' : '') + '">' + emptyState('approval', maps.length ? 'No match' : 'No approver mappings', maps.length ? 'No mapping matches this filter.' : 'No approvers are set for a hierarchy, level or employee here yet.') + '</div></div></div>';
            }

            // ---- page: scope pickers at the top left, then title, KPIs, dashboard tabs
            var gBtn = '<button type="button" class="picker-btn ov-corp-pick" data-action="ov-group" aria-haspopup="listbox" title="Choose a group">' +
                '<span class="row" style="gap:8px;min-width:0;padding-left:4px">' + icon('layers') + '<span class="ellipsis">' + esc(grp ? grp.name : 'All groups') + '</span></span><span class="caret">' + svg('chevronDown') + '</span></button>';
            var cBtn = '<button type="button" class="picker-btn ov-corp-pick" data-action="ov-corp" aria-haspopup="listbox" title="Choose a corporate">' +
                '<span class="row" style="gap:8px;min-width:0;padding-left:4px">' + icon('building') + '<span class="ellipsis">' + esc(corp ? corp.name : 'All corporates') + '</span></span><span class="caret">' + svg('chevronDown') + '</span></button>';
            VIEW.innerHTML =
                '<div class="ov-scope">' +
                '<div class="ov-scope-field"><span class="ov-scope-lbl">Group</span>' + gBtn + '</div>' +
                '<div class="ov-scope-field"><span class="ov-scope-lbl">Corporate</span>' + cBtn + '</div>' +
                ((grp || corp) ? '<button class="btn btn-ghost btn-sm" data-action="go" data-href="#/overview" title="Show every group and corporate">' + icon('x') + 'Clear</button>' : '') +
                '</div>' +
                '<div class="page-head"><div><h1 class="page-title">' + esc(corp ? corp.name : grp ? grp.name : 'Overview') + '</h1><p class="page-sub">' +
                (corp ? 'Policies, general rights and approvers of ' + esc(corp.name) + (grp ? ' (' + esc(grp.name) + ')' : '') + '.'
                    : grp ? 'Policies, general rights and approvers across the corporates of ' + esc(grp.name) + '.'
                        : 'Policies, general rights and approvers across your groups, corporates, hierarchies, levels and employees.') + '</p></div>' +
                '</div>' + quickActions() + tabs + body;

            // ---- Quick actions: the common jobs of each dashboard, for the group / corporate chosen above
            function quickActions() {
                var assignHref = corp ? '#/assign/c/' + corp.id : grp ? '#/assign/g/' + grp.id : '#/assign';
                var rightsHref = corp ? '#/rights/c/' + corp.id : grp ? '#/rights/g/' + grp.id : '#/rights';
                var apHref = corp ? '#/approvers/c/' + corp.id : '#/approvers';
                var covered = total - (P.bySource.None || P.bySource.none || 0);
                var maps = (R.mappings || []).length, apMaps = (A.mappings || []).length;
                var card = function (k, ic, title, stat, actions) {
                    return '<div class="qa-card' + (tab === k ? ' on' : '') + '">' +
                        '<button type="button" class="qa-head" data-action="ov-tab" data-v="' + k + '" title="Show the ' + title + ' dashboard">' +
                        '<span class="qa-ico">' + icon(ic) + '</span><span class="grow" style="min-width:0;text-align:left"><span class="strong" style="display:block">' + title + '</span>' +
                        '<span class="cell-sub">' + stat + '</span></span><span class="qa-go">' + svg('chevronRight') + '</span></button>' +
                        '<div class="qa-actions">' + actions.map(function (a) {
                            return '<button type="button" class="btn btn-sm' + (a.primary ? ' btn-primary' : '') + '" data-action="' + a.action + '"' + (a.href ? ' data-href="' + a.href + '"' : '') + (a.v ? ' data-v="' + a.v + '"' : '') + '>' + icon(a.icon) + a.label + '</button>';
                        }).join('') + '</div></div>';
                };
                // One card per screen of the Master Menu's active modules, with the module's name and icon.
                var mR = screenModule('RIGHTS'), mP = screenModule('POLICIES'), mA = screenModule('APPROVERS');
                return '<div class="qa-wrap"><div class="qa-title">Quick actions</div><div class="qa-grid">' +
                    (mR ? card('rights', mR.icon || 'toggle', esc(mR.name), plural(maps, 'mapping') + ' set for corporates, hierarchies, levels or employees', [
                        { action: 'go', href: rightsHref, icon: 'toggle', label: 'Set ' + esc(mR.name.toLowerCase()), primary: true }
                    ]) : '') +
                    (mP ? card('pol', mP.icon || 'shield', esc(mP.name), fmt(S.policies.length) + ' polic' + (S.policies.length === 1 ? 'y' : 'ies') + ' · ' + pct(covered, total) + '% of employees covered', [
                        { action: 'new-policy', icon: 'plus', label: 'Create policy', primary: true },
                        { action: 'go', href: assignHref, icon: 'layers', label: 'Assign policy' }
                    ]) : '') +
                    (mA ? card('ap', mA.icon || 'approval', esc(mA.name), plural(apMaps, 'approver mapping') + ' · ' + plural(A.setups, 'set-up'), [
                        { action: 'go', href: apHref, icon: 'approval', label: 'Set approvers', primary: true },
                        { action: 'ov-ap-emp', href: apHref, icon: 'user', label: 'Employee-wise' }
                    ]) : '') +
                    '</div></div>';
            }
            var mq = document.getElementById('map-q');
            if (mq) {
                var mst = tab === 'ap' ? S.ovApMap : S.ovMap;
                mq.addEventListener('input', debounce(function (e) { mst.q = e.target.value; ovMapFilter(mst); }, 120));
                ovMapFilter(mst);
            }
        }).catch(function (e) { VIEW.innerHTML = emptyState('alert', 'Could not load overview', e.message); });
    }

    // ================================================================== POLICIES

    function stagesOf(p) {
        var on = {};
        p.rules.forEach(function (r) { var d = S.rules[r.key]; if (d) d.stages.forEach(function (s) { on[s] = 1; }); });
        return on;
    }

    function renderPolicies() {
        var pTitle = modName('POLICIES', 'Policies');
        setCrumbs([{ label: pTitle }]);
        var f = S.pol;
        var counts = { all: S.policies.length, Active: 0, Draft: 0 };
        S.policies.forEach(function (p) { counts[p.status]++; });
        // Product filters: the tabs of the Policies module in the Master Menu ("ALL" = every product).
        var pm = screenModule('POLICIES'), pTabs = (pm ? pm.tabs : []).map(function (t) { return { v: t.product === 'ALL' ? 'all' : t.product, name: t.name, icon: t.icon }; });
        if (!pTabs.some(function (t) { return t.v === f.product; })) f.product = 'all';

        VIEW.innerHTML =
            '<div class="page-head"><div><h1 class="page-title">' + esc(pTitle) + '</h1><p class="page-sub">A policy bundles travel rules (fare and hotel limits, booking windows, product controls). Create it once and assign it to any group, corporate, level or employee. Who approves trips is set separately, in Approvers.</p></div>' +
            '<button class="btn btn-primary" data-action="new-policy">' + icon('plus') + 'Create policy</button></div>' +
            '<div class="toolbar"><div class="input-icon">' + icon('search') + '<input class="input" id="pol-q" placeholder="Search policies…" value="' + esc(f.q) + '"/></div>' +
            '<div class="seg">' + ['all', 'Active', 'Draft'].map(function (s) {
                return '<button type="button" class="' + (f.status === s ? 'on' : '') + '" data-action="pol-status" data-v="' + s + '">' + (s === 'all' ? 'All' : s) + ' <span class="n">' + counts[s] + '</span></button>';
            }).join('') + '</div>' +
            '<div class="chips">' + pTabs.map(function (t) {
                return '<button type="button" class="chip' + (f.product === t.v ? ' on' : '') + '" data-action="pol-product" data-v="' + esc(t.v) + '">' + (t.icon && t.v !== 'all' ? icon(t.icon) : '') + esc(t.name) + '</button>';
            }).join('') + '</div></div>' +
            '<div class="pgrid" id="pol-grid"></div>';
        renderPolicyGrid();
        document.getElementById('pol-q').addEventListener('input', debounce(function (e) { S.pol.q = e.target.value; renderPolicyGrid(); }, 120));
    }

    function renderPolicyGrid() {
        var f = S.pol, el = document.getElementById('pol-grid');
        if (!el) return;
        var list = sortedPolicies().filter(function (p) {
            return (f.status === 'all' || p.status === f.status) &&
                (f.product === 'all' || p.products.indexOf(f.product) >= 0) &&
                matches(f.q, p.name + ' ' + p.description);
        });
        var html = list.map(function (p) {
            var st = stagesOf(p), u = p.usage;
            var targets = [];
            if (u.groups) targets.push(plural(u.groups, 'group'));
            if (u.corporates) targets.push(plural(u.corporates, 'corporate'));
            if (u.departments) targets.push(plural(u.departments, 'department'));
            if (u.levels) targets.push(plural(u.levels, 'level'));
            if (u.hierarchies) targets.push(plural(u.hierarchies, 'hierarchy', 'hierarchies'));
            if (u.employees) targets.push(plural(u.employees, 'employee'));
            return '<div class="card pcard" style="--pc:' + p.color + '" data-action="edit-policy" data-id="' + p.id + '" tabindex="0">' +
                '<div class="pcard-top"></div><div class="pcard-body">' +
                '<div class="pcard-title"><div class="pcard-ico">' + svg('shield') + '</div><div class="grow"><div class="pcard-name ellipsis">' + esc(p.name) + '</div>' +
                '<div class="row" style="gap:6px;margin-top:3px">' + (p.status === 'Active' ? '<span class="badge badge-success"><span class="dot"></span>Active</span>' : '<span class="badge badge-warn"><span class="dot"></span>Draft</span>') +
                '<span class="badge">' + plural(ruleCount(p), 'rule') + '</span></div></div>' +
                '<button class="icon-btn" data-action="policy-menu" data-id="' + p.id + '" aria-label="More actions">' + svg('more') + '</button></div>' +
                '<div class="pcard-desc">' + esc(p.description || 'No description') + '</div>' +
                '<div><div class="stage-meter">' + S.boot.catalog.stages.map(function (s) { return '<span class="' + (st[s] ? 'on' : '') + '" title="' + s + '"></span>'; }).join('') + '</div>' +
                '<div class="stage-labels">' + S.boot.catalog.stages.map(function (s) { return '<span style="' + (st[s] ? 'color:var(--text-2);font-weight:600' : '') + '">' + s + '</span>'; }).join('') + '</div></div>' +
                '<div class="row wrap" style="gap:6px">' + productBadges(p.products) + '</div>' +
                '</div><div class="pcard-foot"><span class="row" style="gap:6px">' + icon('users') + '<b class="mono">' + fmt(u.reach) + '</b> employees</span>' +
                '<span class="ellipsis small muted" style="max-width:60%">' + (targets.length ? targets.join(' · ') : 'Not assigned yet') + '</span></div></div>';
        }).join('');
        html += '<button type="button" class="card pcard pcard-new" data-action="new-policy"><span class="plus">' + svg('plus') + '</span>Create a new policy<span class="small muted" style="font-weight:400">Start from scratch or duplicate an existing one</span></button>';
        el.innerHTML = list.length || !S.policies.length ? html : emptyState('search', 'No policies match', 'Try a different search or filter.') ;
    }

    function policyMenu(btn, id) {
        var p = S.p[id];
        openPop(btn, [
            { value: 'edit', icon: 'edit', label: 'Edit policy' },
            { value: 'assign', icon: 'layers', label: 'Manage assignments' },
            { value: 'dup', icon: 'copy', label: 'Duplicate' },
            { value: 'status', icon: p.status === 'Active' ? 'clock' : 'check', label: p.status === 'Active' ? 'Move to draft' : 'Activate' },
            { sep: true },
            { value: 'del', icon: 'trash', label: 'Delete policy', danger: true }
        ], function (v) {
            if (v === 'edit') openEditor(id, 0);
            if (v === 'assign') openEditor(id, 2);
            if (v === 'dup') openEditor(id, 0, true);
            if (v === 'status') {
                var copy = clone(p); delete copy.usage;
                copy.status = p.status === 'Active' ? 'Draft' : 'Active';
                api('SavePolicy', { policy: copy }).then(function () { toast('“' + p.name + '” is now ' + copy.status.toLowerCase()); return refresh(); }).catch(function (e) { toast(e.message, 'err'); });
            }
            if (v === 'del') deletePolicy(id);
        }, { alignRight: true, search: false });
    }

    function deletePolicy(id) {
        var p = S.p[id], u = p.usage;
        var n = u.groups + u.corporates + (u.departments || 0) + u.levels + (u.hierarchies || 0) + u.employees;
        return confirmBox({
            title: 'Delete “' + p.name + '”?',
            html: n ? 'It is assigned to <b>' + plural(n, 'target') + '</b> and currently applies to <b>' + fmt(u.reach) + ' employees</b>. Those targets will fall back to their inherited policy. This cannot be undone.' : 'This policy is not assigned anywhere. This cannot be undone.',
            ok: 'Delete policy', danger: true
        }).then(function (ok) {
            if (!ok) return false;
            return api('DeletePolicy', { id: id }).then(function () {
                if (S.ap) S.ap.data = null;
                toast('Policy deleted');
                closeEditor(true);
                return refresh();
            }).catch(function (e) { toast(e.message, 'err'); });
        });
    }

    // ================================================================== POLICY EDITOR

    function fieldDefault(f) { return Array.isArray(f.default) ? f.default.slice() : f.default; }

    function openEditor(id, step, duplicate) {
        closePop();
        var src = id ? S.p[id] : null;
        var E = {
            id: src && !duplicate ? src.id : 0,
            name: src ? (duplicate ? src.name + ' (copy)' : src.name) : '',
            description: src ? src.description : '',
            color: src ? src.color : PALETTE[S.policies.length % PALETTE.length],
            status: src ? (duplicate ? 'Draft' : src.status) : 'Active',
            // A new policy starts with Air and Hotel, if the Master Menu has them switched on.
            products: src ? src.products.slice() : ['Air', 'Hotel'].filter(function (p) { return policyProducts().indexOf(p) >= 0; }),
            rules: {},
            open: {},
            step: step || 0,
            ruleCat: 'all', ruleQ: '', onlyOn: false, ruleProd: 'All',
            assign: { Group: {}, Corporate: {}, Department: {}, Level: {}, Combo: {}, Employee: {} },
            assignTab: 'Group', assignQ: '', empResults: null, empLoaded: true, empTotal: 0,
            ctx: { groupId: null, corpId: null },   // Assign step: the Group > Corporate the lists are narrowed to
            assignTouched: false, errors: {}, ruleErrors: {}, dirty: false
        };
        if (src) src.rules.forEach(function (r) { E.rules[rid(r.key, r.product || 'All')] = { action: r.action, params: clone(r.params || {}) }; });
        if (src && !duplicate) {
            Object.keys(S.asg).forEach(function (k) {
                if (S.asg[k] === src.id) { var parts = k.split(':'); E.assign[parts[0]][parts[1]] = true; }
            });
            // Start the Assign step on where the policy already applies.
            var c0 = Object.keys(E.assign.Corporate)[0], x0 = Object.keys(E.assign.Combo)[0], g0 = Object.keys(E.assign.Group)[0];
            if (c0 && S.c[c0]) edSetCorp(E, +c0);
            else if (x0 && S.combo[x0] && S.c[S.combo[x0].corporateId]) edSetCorp(E, S.combo[x0].corporateId);
            else if (g0 && S.g[g0]) E.ctx.groupId = +g0;
            if (src.usage.employees) {
                E.empLoaded = false;
                api('Employees?' + qs({ directPolicyId: src.id, pageSize: 200 })).then(function (d) {
                    d.items.forEach(function (e) { E.assign.Employee[e.id] = e; });
                    E.empTotal = d.total; E.empLoaded = true;
                    if (S.editor === E) renderEditor();
                });
            }
        }
        S.editor = E;
        LAYER.querySelectorAll('.drawer, .overlay.drawer-ov').forEach(function (n) { n.remove(); });
        var ov = document.createElement('div');
        ov.className = 'overlay drawer-ov';
        ov.setAttribute('data-action', 'editor-close');
        var dr = document.createElement('div');
        dr.className = 'drawer';
        dr.id = 'editor';
        dr.setAttribute('role', 'dialog');
        dr.setAttribute('aria-label', 'Policy editor');
        LAYER.appendChild(ov);
        LAYER.appendChild(dr);
        dr.addEventListener('input', editorInput);
        dr.addEventListener('change', editorChange);
        dr.addEventListener('keydown', editorKey);
        renderEditor();
        setTimeout(function () { var n = dr.querySelector('#ed-name'); if (n && E.step === 0) n.focus(); }, 60);
    }

    function closeEditor(force) {
        var E = S.editor;
        if (!E) return Promise.resolve(true);
        var go = function () {
            LAYER.querySelectorAll('.drawer, .overlay.drawer-ov').forEach(function (n) { n.remove(); });
            S.editor = null;
            return true;
        };
        if (!force && E.dirty) {
            return confirmBox({ title: 'Discard this policy?', html: 'Your changes to this policy have not been saved.', ok: 'Discard', danger: true }).then(function (ok) { return ok ? go() : false; });
        }
        return Promise.resolve(go());
    }

    // A policy rule is stored per product: id = "<ruleKey>@<All|Air|Hotel|Bus|Car>".
    // "All" applies to every product; a product entry overrides "All" for that product.
    function rid(key, prod) { return key + '@' + (prod || 'All'); }
    function ridKey(id) { return id.split('@')[0]; }
    function ridProd(id) { return id.split('@')[1] || 'All'; }
    function ruleSupports(def, prod) { return prod === 'All' || def.products.indexOf('All') >= 0 || def.products.indexOf(prod) >= 0; }
    /** The products a policy can cover: the active product tabs of the Policies module in the Master Menu (built-in list without one). */
    function policyProducts() {
        var all = S.boot.catalog.products, mod = screenModule('POLICIES');
        if (!mod) return all.slice();
        var on = mod.tabs.map(function (t) { return t.product; });
        return all.filter(function (p) { return on.indexOf(p) >= 0; });
    }
    function ruleProducts(E) {
        var all = policyProducts();
        return E.products.length ? all.filter(function (p) { return E.products.indexOf(p) >= 0; }) : all.slice();
    }
    /** Every product whose rules a save keeps (also products switched off in the Master Menu: hiding never deletes settings). */
    function ruleProductsKept(E) {
        var all = S.boot.catalog.products;
        return E.products.length ? all.filter(function (p) { return E.products.indexOf(p) >= 0; }) : all.slice();
    }
    // Distinct rules in a saved policy (a rule set for Air and Hotel counts once).
    function ruleCount(p) { var s = {}; p.rules.forEach(function (r) { s[r.key] = 1; }); return Object.keys(s).length; }

    // Distinct rules switched on (a rule set for All and for Hotel counts once), matching the policy cards.
    function enabledCount(E) { var s = {}; Object.keys(E.rules).forEach(function (id) { s[ridKey(id)] = 1; }); return Object.keys(s).length; }
    function productSpecificCount(E) { return Object.keys(E.rules).filter(function (id) { return ridProd(id) !== 'All'; }).length; }

    var TIME_RE = /^([01]\d|2[0-3]):[0-5]\d$/;
    function fieldVisible(f, params) {
        if (!f.showIf) return true;
        var kv = f.showIf.split('=');
        return String(params[kv[0]]) === kv[1];
    }
    /** Same checks as Models/RuleValidator.cs. Returns { field, msg } or null. */
    function validateRule(def, cfg) {
        var p = cfg.params || {};
        for (var i = 0; i < def.fields.length; i++) {
            var f = def.fields[i];
            if (!fieldVisible(f, p)) continue;
            var v = p[f.key] === undefined ? fieldDefault(f) : p[f.key], err = null;
            switch (f.type) {
                case 'number':
                    if ((v === null || v === '' || v === undefined) && f.optional) break;
                    if (v === null || v === '' || typeof v !== 'number' || isNaN(v)) err = 'needs a number.';
                    else if (v < 0) err = 'can’t be negative.';
                    else if (v > 100000000) err = 'is too large.';
                    break;
                case 'select': case 'radio': if (f.options.indexOf(v) < 0) err = 'needs a value from the list.'; break;
                case 'multi': if ((!v || !v.length) && !f.optional) err = 'needs at least one option.'; break;
                case 'fareRules': break;   // checked row by row in the airline-wise window, and on the server
                case 'rbdBlocks': break;   // checked row by row in the Block RBD window, and on the server
                case 'fareCompare': break; // checked row by row in the Fare Comparison window, and on the server
                case 'excludeFares': break; // checked row by row in the Personal Booking (Exclude Fares) window, and on the server
                case 'payModes':
                    var pm = (v && v.modes) || [];
                    PAY_EXCLUSIVE.forEach(function (pair) { if (pm.indexOf(pair[0]) >= 0 && pm.indexOf(pair[1]) >= 0) err = 'can’t have both ' + pair[0] + ' and ' + pair[1] + '.'; });
                    break;
                case 'tags':
                    var tags = (v || []).filter(function (t) { return String(t).trim(); });
                    if (!tags.length && !f.optional) err = 'needs at least one entry.';
                    else if (tags.length > 50) err = 'can have at most 50 entries.';
                    else if (tags.some(function (t) { return String(t).trim().length > 60; })) err = 'entries must be 60 characters or fewer.';
                    break;
                case 'time': if (!TIME_RE.test(v || '')) err = 'needs a time (HH:mm).'; break;
                case 'bool': break;
                default: if (String(v || '').trim().length > 300) err = 'must be 300 characters or fewer.';
            }
            if (err) return { field: f.key, msg: '“' + f.label + '” ' + err };
        }
        if (def.key === 'basedOnAmount' && p.operator === 'Between' && !(Number(p.amountTo) > Number(p.amount)))
            return { field: 'amountTo', msg: '“Upper amount” must be greater than “Amount”.' };
        if (def.key === 'timeWindow' && TIME_RE.test(p.from || '') && TIME_RE.test(p.to || '') && !(p.from < p.to))
            return { field: 'to', msg: '“Allowed from” must be earlier than “Allowed until”.' };
        if ((def.key === 'approvalEscalation' || def.key === 'bypassApprovalWindow' || def.key === 'preApprovalWindow') && !(Number(p.hours) >= 1 && Number(p.hours) <= 720))
            return { field: 'hours', msg: 'Hours must be between 1 and 720.' };
        if (def.key === 'approvalEscalation' && p.escalateTo === 'Specific employee' && !String(p.employee || '').trim())
            return { field: 'employee', msg: 'Enter the employee ID or email to escalate to.' };
        if (def.hasAction && !cfg.action) return { field: null, msg: 'Choose what happens when the rule is breached.' };
        return null;
    }
    /** Re-checks a rule that is already showing an error, so the message clears as soon as it is fixed. */
    function recheckRule(E, id) {
        if (!E.ruleErrors || !E.ruleErrors[id]) return;
        var err = E.rules[id] ? validateRule(S.rules[ridKey(id)], E.rules[id]) : null;
        if (err) E.ruleErrors[id] = err; else delete E.ruleErrors[id];
    }
    /** Updates a rule's error message in place (used while typing, where a full re-render would steal focus). */
    function refreshRuleErrorDom(E, id) {
        var card = document.getElementById('rule-' + id.replace('@', '-'));
        if (!card) return;
        var err = E.ruleErrors[id];
        card.classList.toggle('invalid', !!err);
        var box = card.querySelector('.rule-error');
        if (err && box) box.querySelector('span').textContent = err.msg;
        else if (!err && box) box.remove();
        card.querySelectorAll('.field.invalid').forEach(function (x) { x.classList.remove('invalid'); });
        if (err && err.field) {
            var inp = card.querySelector('[data-field="' + err.field + '"]');
            var fld = inp && inp.closest('.field');
            if (fld) fld.classList.add('invalid');
        }
    }
    function assignCount(E) {
        return Object.keys(E.assign.Group).length + Object.keys(E.assign.Corporate).length + Object.keys(E.assign.Department).length + Object.keys(E.assign.Level).length + Object.keys(E.assign.Combo).length + Object.keys(E.assign.Employee).length;
    }

    function renderEditor() {
        var E = S.editor, dr = document.getElementById('editor');
        if (!E || !dr) return;
        var body = dr.querySelector('.drawer-body');
        var scroll = body ? body.scrollTop : 0;
        var focusKey = document.activeElement && document.activeElement.getAttribute('data-fk');
        var steps = [
            { t: 'Details', n: E.name ? '✓' : '1' },
            { t: 'Rules', n: enabledCount(E) || '2' },
            { t: 'Assign', n: assignCount(E) || '3' }
        ];
        dr.innerHTML =
            '<div class="drawer-head"><div class="pcard-ico" style="--pc:' + E.color + '">' + svg('shield') + '</div>' +
            '<div class="grow"><div class="small muted">' + (E.id ? 'Edit policy' : 'New policy') + '</div><div class="strong ellipsis" style="font-size:16px">' + esc(E.name || 'Untitled policy') + '</div></div>' +
            (E.id ? '<button class="btn btn-sm btn-ghost btn-danger hide-sm" data-action="editor-delete">' + icon('trash') + 'Delete</button>' : '') +
            '<button class="icon-btn" data-action="editor-close" aria-label="Close">' + svg('x') + '</button></div>' +
            '<div class="steps">' + steps.map(function (s, i) {
                return '<button type="button" class="step' + (E.step === i ? ' on' : '') + (E.step !== i && i < 2 && (i === 0 ? E.name : enabledCount(E)) ? ' done' : '') + '" data-action="editor-step" data-v="' + i + '"><span class="num">' + s.n + '</span>' + s.t + '</button>';
            }).join('') + '</div>' +
            '<div class="drawer-body">' + (E.step === 0 ? editorDetails(E) : E.step === 1 ? editorRules(E) : editorAssign(E)) + '</div>' +
            '<div class="drawer-foot"><div class="small muted grow hide-sm">' + plural(enabledCount(E), 'rule') + ' enabled' +
            (productSpecificCount(E) ? ' (' + productSpecificCount(E) + ' product-specific)' : '') + ' · ' + plural(assignCount(E), 'assignment') +
            (Object.keys(E.ruleErrors || {}).length ? ' · <span style="color:var(--danger);font-weight:600">' + plural(Object.keys(E.ruleErrors).length, 'rule') + ' to fix</span>' : '') + '</div>' +
            (E.step > 0 ? '<button class="btn" data-action="editor-step" data-v="' + (E.step - 1) + '">' + icon('chevronLeft') + 'Back</button>' : '<button class="btn" data-action="editor-close">Cancel</button>') +
            (E.step < 2 ? '<button class="btn" data-action="editor-step" data-v="' + (E.step + 1) + '">Next' + icon('chevronRight') + '</button>' : '') +
            '<button class="btn btn-primary" data-action="editor-save">' + icon('check') + (E.id ? 'Save changes' : 'Create policy') + '</button></div>';
        var nb = dr.querySelector('.drawer-body');
        nb.scrollTop = scroll;
        if (focusKey) {
            var f = dr.querySelector('[data-fk="' + focusKey + '"]');
            if (f) { f.focus(); if (f.setSelectionRange && f.type === 'text') { var l = f.value.length; f.setSelectionRange(l, l); } }
        }
    }

    function editorDetails(E) {
        return '<div class="card card-pad"><div class="form-grid">' +
            '<div class="field full"><label class="field-label" for="ed-name">Policy name</label><input class="input" id="ed-name" data-fk="name" data-m="name" maxlength="80" placeholder="e.g. Standard Travel Policy" value="' + esc(E.name) + '"/>' +
            (E.errors.name ? '<div class="field-error">' + esc(E.errors.name) + '</div>' : '') + '</div>' +
            '<div class="field full"><label class="field-label" for="ed-desc">Description</label><textarea class="textarea" id="ed-desc" data-fk="desc" data-m="description" placeholder="Who is this policy for, and what does it control?">' + esc(E.description) + '</textarea></div>' +
            // The products switched on in the Master Menu, plus any this policy already covers (so it can be taken off).
            '<div class="field full"><span class="field-label">Products covered</span><div class="prod-toggle">' + S.boot.catalog.products.filter(function (pr) {
                return policyProducts().indexOf(pr) >= 0 || E.products.indexOf(pr) >= 0;
            }).map(function (pr) {
                return '<button type="button" class="chip' + (E.products.indexOf(pr) >= 0 ? ' on' : '') + '" data-action="ed-product" data-v="' + pr + '">' + icon(PRODUCT_ICON[pr]) + pr + '</button>';
            }).join('') + '</div><div class="field-hint">Rules that only apply to other products are dimmed in the next step.</div></div>' +
            '<div class="field"><span class="field-label">Status</span><div class="seg">' + ['Active', 'Draft'].map(function (s) {
                return '<button type="button" class="' + (E.status === s ? 'on' : '') + '" data-action="ed-status" data-v="' + s + '">' + (s === 'Active' ? '<span class="dot" style="color:var(--success)"></span>' : '<span class="dot" style="color:var(--warn)"></span>') + s + '</button>';
            }).join('') + '</div><div class="field-hint">Drafts can be assigned but are flagged everywhere.</div></div>' +
            '<div class="field"><span class="field-label">Colour tag</span><div class="swatches">' + PALETTE.map(function (c) {
                return '<button type="button" class="swatch' + (E.color === c ? ' on' : '') + '" style="--sw:' + c + '" data-action="ed-color" data-v="' + c + '" aria-label="Colour ' + c + '"></button>';
            }).join('') + '</div><div class="field-hint">Used to recognise the policy across the hierarchy.</div></div>' +
            '</div></div>';
    }

    function ruleRelevant(E, def) {
        if (!E.products.length || def.products.indexOf('All') >= 0) return true;
        return def.products.some(function (p) { return E.products.indexOf(p) >= 0; });
    }

    /**
     * The rule groups of the policy editor for a product tab ('All' or Air, Hotel...): [{ key, name, icon, rules }].
     * From the Master Menu (Policies › product tab › submenus, each listing its rules; options marked N hidden);
     * built in (the rule categories) when the Master Menu has no Policies tab for that product.
     */
    function policyRuleGroups(P) {
        var mod = screenModule('POLICIES'), want = P === 'All' ? 'ALL' : P;
        // Driven by the Master Menu once any Policies tab has submenus: then only what is there shows.
        var used = mod && mod.tabs.some(function (t) { return t.subs && t.subs.length; });
        if (used) {
            var tab = mod.tabs.filter(function (t) { return t.product === want; })[0];
            return (tab ? tab.subs : []).map(function (s) {
                var shown = (s.rights || []).map(function (k) {
                    var d = S.rules[k], off = s.hide && s.hide[k];
                    if (!d || !ruleSupports(d, P)) return null;
                    if (!off || !off.length) return d;
                    var c = {};
                    Object.keys(d).forEach(function (p) { c[p] = d[p]; });
                    c.fields = d.fields.filter(function (f) { return off.indexOf(f.key) < 0; });
                    return c;
                }).filter(Boolean);
                return { key: s.code, name: s.name, icon: s.icon || RULE_CAT_ICON[s.name] || 'toggle', rules: shown };
            });
        }
        return S.boot.catalog.ruleCategories.map(function (c) {
            return { key: c, name: c, icon: RULE_CAT_ICON[c], rules: S.boot.catalog.rules.filter(function (r) { return r.category === c && ruleSupports(r, P); }) };
        });
    }

    function editorRules(E) {
        var P = E.ruleProd;
        var prods = ruleProducts(E);
        if (P !== 'All' && prods.indexOf(P) < 0) P = E.ruleProd = 'All';
        var groups = policyRuleGroups(P);
        if (E.ruleCat !== 'all' && !groups.some(function (g) { return g.key === E.ruleCat; })) E.ruleCat = 'all';
        var isOn = function (r) { return !!E.rules[rid(r.key, P)] || (P !== 'All' && !!E.rules[rid(r.key, 'All')]); };
        // The rules of a group ('all': every group, each rule once).
        var rulesIn = function (key) {
            var seen = {}, out = [];
            groups.forEach(function (g) {
                if (key !== 'all' && g.key !== key) return;
                g.rules.forEach(function (r) { if (!seen[r.key]) { seen[r.key] = 1; out.push(r); } });
            });
            return out;
        };
        var countIn = function (key) { return rulesIn(key).filter(function (r) { return E.rules[rid(r.key, P)]; }).length; };
        var totalIn = function (key) { return rulesIn(key).length; };

        // Product bar: "All" + each product the policy covers, with how many rules are set for it.
        var prodCount = function (pr) { return Object.keys(E.rules).filter(function (id) { return ridProd(id) === pr; }).length; };
        var bar = '<div class="prod-tabs" role="tablist" aria-label="Configure rules for">' + ['All'].concat(prods).map(function (pr) {
            var n = prodCount(pr);
            return '<button type="button" role="tab" aria-selected="' + (P === pr) + '" class="chip' + (P === pr ? ' on' : '') + '" data-action="ed-ruleprod" data-v="' + pr + '">' +
                (pr === 'All' ? '' : icon(PRODUCT_ICON[pr])) + pr + (n ? '<span class="cnt">' + n + '</span>' : '') + '</button>';
        }).join('') + '</div>' +
            '<div class="info-note" style="margin-bottom:14px">' + icon('info') + '<div>' + (P === 'All'
                ? '<b>All products</b> — rules set here apply to every product. Choose a product above to give it its own rules or values.'
                : '<b>' + P + ' only</b> — rules set here apply to ' + P + ' bookings and override the All products settings. Rules marked “From All products” already apply; switch one on to change its values for ' + P + '.') + '</div></div>';
        var nav = '<div class="rules-nav">' + [{ key: 'all', name: 'All rules', icon: 'grid' }].concat(groups).map(function (g) {
            var n = countIn(g.key);
            return '<button type="button" class="' + (E.ruleCat === g.key ? 'on' : '') + '" data-action="ed-rulecat" data-v="' + esc(g.key) + '"><span class="row" style="gap:8px">' + icon(g.icon || 'toggle') + esc(g.name) + '</span><span class="n' + (n ? ' has' : '') + '">' + n + '/' + totalIn(g.key) + '</span></button>';
        }).join('') + '</div>';

        var list = '', listed = {};
        groups.forEach(function (g) {
            if (E.ruleCat !== 'all' && E.ruleCat !== g.key) return;
            var rules = g.rules.filter(function (r) {
                return !listed[r.key] && (!E.onlyOn || isOn(r)) && matches(E.ruleQ, r.name + ' ' + r.description);
            });
            if (!rules.length) return;
            rules.forEach(function (r) { listed[r.key] = 1; });   // a rule in two submenus shows once
            list += '<div class="rule-group-title">' + esc(g.name) + '</div>' + rules.map(function (r) { return ruleCard(E, r, P); }).join('');
        });
        if (!list) list = totalIn('all')
            ? emptyState('search', 'No rules found', E.onlyOn ? 'No enabled rules match. Turn off “Enabled only”.' : 'Try another search.')
            : emptyState('toggle', 'No rules for ' + (P === 'All' ? 'All products' : P), 'Choose the rules this tab shows on the Master Menu screen.',
                '<a class="btn" style="margin-top:14px" href="#/menu">' + icon('panel') + 'Open Master Menu</a>');

        return bar + '<div class="toolbar"><div class="input-icon grow" style="max-width:380px">' + icon('search') + '<input class="input" data-fk="ruleq" data-m="ruleQ" placeholder="Search ' + totalIn('all') + ' rules…" value="' + esc(E.ruleQ) + '"/></div>' +
            '<label class="row small" style="gap:8px;cursor:pointer"><span class="switch sm primary"><input type="checkbox" data-action="ed-onlyon"' + (E.onlyOn ? ' checked' : '') + '/><span class="track"></span></span>Enabled only</label></div>' +
            '<div class="rules-layout">' + nav + '<div id="rules-list">' + list + '</div></div>';
    }

    function ruleCard(E, r, P) {
        var id = rid(r.key, P);
        var err = E.ruleErrors[id];
        var on = !!E.rules[id], open = on && (E.open[id] !== false || !!err);
        var fromAll = !on && P !== 'All' && !!E.rules[rid(r.key, 'All')];
        var relevant = P !== 'All' || ruleRelevant(E, r);
        // On the All tab, show which products have their own settings for this rule.
        var own = P === 'All' ? ruleProducts(E).filter(function (pr) { return E.rules[rid(r.key, pr)]; }) : [];
        // No stage (Availability / Approval / Booking) or product badges; only notes about this rule's state.
        var tags = (r.configLevel === 'Corporate' ? '<span class="badge badge-warn" title="From the rights sheet: configured at corporate level">Corporate-level rule</span>' : '') +
            (fromAll ? '<span class="badge badge-primary" title="Enabled on the All products tab">From All products</span>' : '') +
            (on && P !== 'All' && E.rules[rid(r.key, 'All')] ? '<span class="badge badge-primary">Overrides All products</span>' : '') +
            own.map(function (pr) { return '<span class="badge badge-primary" title="' + pr + ' has its own settings for this rule">' + icon(PRODUCT_ICON[pr]) + pr + ': own settings</span>'; }).join('') +
            (!relevant ? '<span class="badge badge-danger">Not for selected products</span>' : '');
        var html = '<div class="rule' + (on ? ' on' : '') + (err ? ' invalid' : '') + (fromAll ? ' inherited' : '') + (!relevant && !on ? ' dim' : '') + '" data-rule="' + id + '" id="rule-' + id.replace('@', '-') + '">' +
            '<div class="rule-head" data-action="ed-rulehead" data-key="' + id + '">' +
            '<div class="grow"><div class="rule-name">' + esc(r.name) + '</div><div class="rule-desc">' + esc(r.description) + '</div>' + (tags ? '<div class="rule-tags">' + tags + '</div>' : '') + '</div>' +
            (on ? '<span class="tree-caret' + (open ? ' open' : '') + '" style="transform:rotate(' + (open ? 90 : 0) + 'deg)">' + svg('chevronRight') + '</span>' : '') +
            // The switch sits on the right, like the General Rights screen.
            '<span class="switch primary rule-switch" data-stop="1"><input type="checkbox" data-action="ed-rule" data-key="' + id + '"' + (on ? ' checked' : '') + ' aria-label="Enable ' + esc(r.name) + (P === 'All' ? '' : ' for ' + P) + '"/><span class="track"></span></span>' +
            '</div>';
        if (open) {
            var cfg = E.rules[id];
            html += '<div class="rule-body">' + (err ? '<div class="rule-error" role="alert">' + icon('alert') + '<span>' + esc(err.msg) + '</span></div>' : '') +
                (P !== 'All' ? '<div class="rule-scope">' + icon(PRODUCT_ICON[P]) + 'These values apply to <b>' + P + '</b> only</div>' : '') +
                '<div class="rule-fields">' + r.fields.map(function (f) { return ruleField(r, f, cfg, id); }).join('') + '</div>';
            if (r.hasAction) {
                html += '<div class="action-pick"><span class="field-label">When the rule is breached</span><div class="chips">' + S.boot.catalog.actions.map(function (a) {
                    return '<button type="button" class="chip' + (cfg.action === a ? ' on' : '') + '" data-action="ed-ruleaction" data-key="' + id + '" data-v="' + esc(a) + '">' + esc(a) + '</button>';
                }).join('') + '</div></div>';
            }
            html += '</div>';
        }
        return html + '</div>';
    }

    function ruleField(r, f, cfg, id) {
        if (f.showIf) {
            var kv = f.showIf.split('=');
            if (String(cfg.params[kv[0]]) !== kv[1]) return '';
        }
        var v = cfg.params[f.key];
        if (v === undefined) v = fieldDefault(f);
        var fk = id + '.' + f.key;
        var attrs = 'data-fk="' + fk + '" data-rule="' + id + '" data-field="' + f.key + '"';
        var ctl;
        switch (f.type) {
            case 'number':
                ctl = '<div class="input-suffix"><input class="input mono" type="number" min="0" ' + attrs + ' data-type="number" value="' + esc(v) + '"/>' + (f.suffix ? '<span class="suffix">' + esc(f.suffix) + '</span>' : '') + '</div>';
                break;
            case 'time':
                ctl = '<input class="input" type="time" ' + attrs + ' value="' + esc(v) + '"/>';
                break;
            case 'select':
                ctl = '<select class="select" ' + attrs + ' data-rerender="1">' + f.options.map(function (o) { return '<option' + (o === v ? ' selected' : '') + '>' + esc(o) + '</option>'; }).join('') + '</select>';
                break;
            case 'multi':
                v = v || [];
                ctl = '<div class="multi">' + f.options.map(function (o) {
                    return '<button type="button" class="chip' + (v.indexOf(o) >= 0 ? ' on' : '') + '" data-action="ed-multi" data-rule="' + id + '" data-field="' + f.key + '" data-v="' + esc(o) + '">' + esc(o) + '</button>';
                }).join('') + '</div>';
                break;
            case 'tags':
                v = v || [];
                ctl = '<div class="tag-input">' + v.map(function (t, i) {
                    return '<span class="tag">' + esc(t) + '<button type="button" data-action="ed-untag" data-rule="' + id + '" data-field="' + f.key + '" data-i="' + i + '" aria-label="Remove">×</button></span>';
                }).join('') + '<input type="text" ' + attrs + ' data-tags="1" placeholder="' + esc(f.placeholder || 'Type and press Enter') + '"/></div>';
                break;
            case 'bool':
                return '<label class="row" style="gap:10px;cursor:pointer;align-self:end;min-height:36px"><span class="switch sm primary"><input type="checkbox" ' + attrs + ' data-type="bool"' + (v ? ' checked' : '') + '/><span class="track"></span></span><span>' + esc(f.label) + '</span></label>';
            default:
                ctl = '<input class="input" type="text" ' + attrs + ' value="' + esc(v) + '" placeholder="' + esc(f.placeholder || '') + '"/>';
        }
        var bad = S.editor && S.editor.ruleErrors[id] && S.editor.ruleErrors[id].field === f.key;
        return '<div class="field' + (bad ? ' invalid' : '') + (f.type === 'multi' || f.type === 'tags' ? '" style="grid-column:1/-1' : '') + '"><span class="field-label">' + esc(f.label) + '</span>' + ctl + '</div>';
    }

    function editorAssign(E) {
        var tabs = [
            { k: 'Group', t: 'Groups', ic: 'group' },
            { k: 'Corporate', t: 'Corporates', ic: 'building' },
            { k: 'Combo', t: 'Hierarchies', ic: 'grid' },
            { k: 'Employee', t: 'Employees', ic: 'user' }
        ];
        var replaced = 0;
        ['Group', 'Corporate', 'Department', 'Level', 'Combo'].forEach(function (sc) {
            Object.keys(E.assign[sc]).forEach(function (id) { var cur = direct(sc, id); if (cur && cur !== E.id) replaced++; });
        });
        Object.keys(E.assign.Employee).forEach(function (id) { var e = E.assign.Employee[id]; if (e.directPolicyId && e.directPolicyId !== E.id) replaced++; });

        var left = '<div class="card"><div class="card-head" style="flex-wrap:wrap"><div class="seg">' + tabs.map(function (t) {
            var n = Object.keys(E.assign[t.k]).length;
            return '<button type="button" class="' + (E.assignTab === t.k ? 'on' : '') + '" data-action="ed-atab" data-v="' + t.k + '">' + icon(t.ic) + '<span class="hide-sm">' + t.t + '</span>' + (n ? ' <span class="badge badge-primary">' + n + '</span>' : '') + '</button>';
        }).join('') + '</div>' +
            (E.assignTab === 'Combo' ? '' : '<div class="input-icon grow" style="min-width:180px">' + icon('search') + '<input class="input" data-fk="aq" data-m="assignQ" placeholder="' + (E.assignTab === 'Employee' ? 'Search employees by name, code or email…' : 'Filter…') + '" value="' + esc(E.assignQ) + '"/></div>') + '</div>' +
            edCtxBar(E) +
            '<div class="check-list" id="assign-list">' + assignList(E) + '</div></div>';

        var sum = tabs.map(function (t) {
            var n = Object.keys(E.assign[t.k]).length;
            return '<div class="summary-item"><span class="row" style="gap:8px">' + icon(t.ic) + t.t + '</span><b class="mono">' + n + '</b></div>';
        }).join('');

        return '<div class="assign-layout">' + left + '<div class="col" style="display:flex;flex-direction:column;gap:12px">' +
            '<div class="card card-pad"><h3 class="card-title" style="margin-bottom:12px">Assigned to</h3><div class="summary-list">' + sum + '</div></div>' +
            (replaced ? '<div class="warn-note">' + icon('alert') + '<div>' + plural(replaced, 'target') + ' currently use a different policy. Saving will replace it with this one.</div></div>' : '') +
            (!E.empLoaded ? '<div class="info-note">' + icon('clock') + '<div>Loading employee assignments…</div></div>' : '') +
            (E.empTotal > 200 ? '<div class="info-note">' + icon('info') + '<div>This policy has ' + fmt(E.empTotal) + ' employee overrides; employee assignments are not changed here. Use the Assignments screen for bulk employee changes.</div></div>' : '') +
            '<div class="info-note">' + icon('info') + '<div>Most specific wins: employee › hierarchy (the combination with the most values the employee holds) › corporate › group.</div></div>' +
            '</div></div>';
    }

    /**
     * Policy editor › Assign: the Group and Corporate dropdowns above every tab. They narrow the lists below
     * (Corporates of the group, Hierarchies and Employees of the corporate), and fill themselves in from what is
     * ticked: ticking a corporate selects its group, ticking a group selects it (and its corporate when it has one).
     */
    function edCtxBar(E) {
        var X = E.ctx, groups = S.boot.groups.slice().sort(byName);
        var gSel = '<select class="select' + (X.groupId ? ' picked' : '') + '" data-ed-cgroup="1" aria-label="Group"><option value="">All groups</option>' +
            groups.map(function (g) { return '<option value="' + g.id + '"' + (g.id === X.groupId ? ' selected' : '') + '>' + esc(g.name || g.code) + '</option>'; }).join('') + '</select>';
        var cOpt = function (c) { return '<option value="' + c.id + '"' + (c.id === X.corpId ? ' selected' : '') + '>' + esc(c.name) + '</option>'; };
        var cSel = '<select class="select' + (X.corpId ? ' picked' : '') + '" data-ed-ccorp="1" aria-label="Corporate"><option value="">' +
            (X.groupId ? 'All corporates of this group (' + corpsOf(X.groupId).length + ')' : 'All corporates') + '</option>' +
            (X.groupId ? corpsOf(X.groupId).map(cOpt).join('') : groups.map(function (g) {
                var cs = corpsOf(g.id);
                return cs.length ? '<optgroup label="' + esc(g.name || g.code) + '">' + cs.map(cOpt).join('') + '</optgroup>' : '';
            }).join('')) + '</select>';
        return '<div class="ed-ctx">' +
            '<label class="r-hier-field"><span class="r-target-label"><span class="ed-step">1</span>Group</span>' + gSel + '</label>' +
            '<span class="ed-arrow" aria-hidden="true">' + svg('chevronRight') + '</span>' +
            '<label class="r-hier-field"><span class="r-target-label"><span class="ed-step">2</span>Corporate</span>' + cSel + '</label>' +
            (X.groupId || X.corpId ? '<button type="button" class="btn btn-sm btn-ghost ed-clear" data-action="ed-cclear">Clear</button>' : '') + '</div>';
    }
    /** Selects a group; a corporate of another group is dropped, and a group's only corporate is selected with it. */
    function edSetGroup(E, gid) {
        var X = E.ctx;
        X.groupId = gid || null;
        if (X.corpId && (!X.groupId || !S.c[X.corpId] || S.c[X.corpId].groupId !== X.groupId)) X.corpId = null;
        if (X.groupId && !X.corpId) { var cs = corpsOf(X.groupId); if (cs.length === 1) X.corpId = cs[0].id; }
        edCtxChanged(E);
    }
    /** Selects a corporate, and its group with it. */
    function edSetCorp(E, cid) {
        var X = E.ctx;
        X.corpId = cid && S.c[cid] ? cid : null;
        if (X.corpId) X.groupId = S.c[X.corpId].groupId;
        edCtxChanged(E);
    }
    function edCtxChanged(E) {
        var cid = E.ctx.corpId;
        if (!cid) E.hc = null;
        else if (!E.hc || E.hc.corpId !== cid) E.hc = { corpId: cid, pick: {}, cur: null, mode: E.hc ? E.hc.mode : 'all', q: '' };
        E.empResults = null;
        if (E.assignTab === 'Employee' && !cid && E.assignQ.trim().length >= 2) searchEditorEmployees();
    }
    /** The hierarchy dropdowns of the selected corporate; each offers only what exists under the choices before it. */
    function edHierSteps(E, first) {
        var H = E.hc, c = S.c[H.corpId];
        return hierPick(c, H.pick, 'data-ed-hier', function () { edComboRedraw(E); }, first);
    }
    /**
     * The people of the selected corporate who hold the chosen hierarchy values and match q, read from the server
     * 50 at a time ("Show more" adds the next 50). Returns the list state { items, next, busy, total }.
     */
    function edList(E, q) {
        var H = E.hc, c = S.c[H.corpId], key = hierChosen(c, H.pick).join(',') + '|' + (q || '').trim();
        var L = H.list;
        if (!L || L.key !== key) { L = H.list = { key: key, items: [], next: null, busy: false, total: null, started: false }; }
        if (!L.started) { L.started = true; edListMore(E, L, q); }
        return L;
    }
    function edListMore(E, L, q) {
        var H = E.hc, c = S.c[H.corpId];
        if (L.busy) return;
        L.busy = true;
        hierEmpPage(c, H.pick, q, L.next, 50, !L.items.length).then(function (d) {
            L.busy = false;
            if (S.editor !== E || E.hc !== H || H.list !== L) return;
            L.items = L.items.concat(d.items || []); L.next = d.next || null;
            if (d.total != null) L.total = d.total;
            edComboRedraw(E);
        }).catch(function (err) { L.busy = false; toast(err.message, 'err'); });
    }
    /** The rows of a people list, then "Show more" while the server has more. */
    function edListRows(E, L, skipChosen) {
        var rows = L.items.filter(function (e) { return !skipChosen || !E.assign.Employee[e.id]; });
        return (rows.length ? rows.map(function (e) {
            return assignRow(E, 'Employee', e.id, e.name, e.code + ' · ' + (e.designation || ''), avatar(e.name));
        }).join('') : (L.busy ? '' : '<div class="muted small" style="padding:14px 16px">No ' + (skipChosen && L.items.length ? 'more ' : '') + 'employees match.</div>')) +
            (L.busy ? '<div class="loading-screen" style="padding:14px"><div class="spinner"></div></div>'
                : L.next ? '<div style="padding:8px 16px 12px"><button type="button" class="btn btn-sm" data-action="ed-hmore">Show more' + (L.total != null ? ' · ' + fmt(L.items.length) + ' of ' + fmt(L.total) + ' shown' : '') + '</button></div>' : '');
    }

    function assignRow(E, scope, id, title, sub, avatarHtml, extraCls) {
        var on = !!E.assign[scope][id];
        var cur = scope === 'Employee' ? (E.assign.Employee[id] || {}).directPolicyId : direct(scope, id);
        var other = cur && cur !== E.id && S.p[cur];
        return '<label class="check-row ' + (extraCls || '') + '"><span class="check"><input type="checkbox" data-action="ed-assign" data-scope="' + scope + '" data-id="' + id + '"' + (on ? ' checked' : '') + '/></span>' +
            (avatarHtml || '') + '<span class="grow" style="min-width:0"><div class="strong ellipsis">' + esc(title) + '</div>' + (sub ? '<div class="small muted ellipsis">' + esc(sub) + '</div>' : '') + '</span>' +
            (other ? '<span class="hide-sm" title="Currently assigned">' + chip(cur) + '</span>' : '') + '</label>';
    }

    function assignList(E) {
        var q = E.assignQ, html = '';
        if (E.assignTab === 'Group') {
            var gn = Object.keys(E.assign.Group).length;
            html += '<div class="' + (gn > 1 ? 'warn-note' : 'info-note') + '" style="margin:10px 16px">' + icon(gn > 1 ? 'alert' : 'info') + '<div>' +
                (gn > 1 ? 'This policy is on ' + gn + ' groups, but a policy can apply to <b>one group only</b>. Untick the others before saving.'
                    : 'A policy can apply to <b>one group only</b>. Ticking another group moves it there.') + '</div></div>';
            S.boot.groups.slice().sort(byName).forEach(function (g) {
                if (!matches(q, g.name + ' ' + g.code)) return;
                html += assignRow(E, 'Group', g.id, g.name, plural(g.corporateCount, 'corporate') + ' · ' + plural(g.employeeCount, 'employee'), avatar(g.name, 'sq'));
            });
        } else if (E.assignTab === 'Corporate') {
            S.boot.groups.slice().sort(byName).forEach(function (g) {
                if (E.ctx.groupId && g.id !== E.ctx.groupId) return;   // only the corporates of the selected group
                var rows = corpsOf(g.id).filter(function (c) { return matches(q, c.name + ' ' + c.code + ' ' + g.name + ' ' + c.city); });
                if (!rows.length) return;
                html += '<div class="check-group-head">' + esc(g.name) + '</div>' + rows.map(function (c) {
                    return assignRow(E, 'Corporate', c.id, c.name, c.code + ' · ' + c.city + ' · ' + plural(c.employeeCount, 'employee'), avatar(c.name, 'sq'));
                }).join('');
            });
        } else if (E.assignTab === 'Combo') {
            return edComboPane(E);
        } else if (E.assignTab === 'Department') {
            S.boot.corporates.slice().sort(byName).forEach(function (c) {
                var rows = c.departments.filter(function (d) { return matches(q, d.name + ' ' + d.code + ' ' + c.name + ' ' + S.g[c.groupId].name); });
                if (!rows.length) return;
                html += '<div class="check-group-head">' + esc(c.name) + ' <span class="muted" style="font-weight:500">· ' + esc(S.g[c.groupId].name) + '</span></div>' + rows.map(function (d) {
                    return assignRow(E, 'Department', d.id, d.name, plural(d.levels.length, 'level') + ' · ' + plural(d.employeeCount, 'employee'), '<span class="dept-ico sm">' + esc(d.code || initials(d.name)) + '</span>');
                }).join('');
            });
        } else if (E.assignTab === 'Level') {
            S.boot.corporates.slice().sort(byName).forEach(function (c) {
                c.departments.forEach(function (d) {
                    var rows = d.levels.filter(function (l) { return matches(q, l.name + ' ' + d.name + ' ' + c.name + ' ' + S.g[c.groupId].name); });
                    if (!rows.length) return;
                    html += '<div class="check-group-head">' + esc(c.name) + ' › ' + esc(d.name) + ' <span class="muted" style="font-weight:500">· ' + esc(S.g[c.groupId].name) + '</span></div>' + rows.map(function (l) {
                        return assignRow(E, 'Level', l.id, l.name, d.name + ' · ' + plural(l.employeeCount, 'employee'), levelBadge(l));
                    }).join('');
                });
            });
        } else {
            var sel = Object.keys(E.assign.Employee).map(function (k) { return E.assign.Employee[k]; });
            if (sel.length) {
                html += '<div class="check-group-head">Selected (' + sel.length + ')</div>' + sel.map(function (e) {
                    return assignRow(E, 'Employee', e.id, e.name, e.code + ' · ' + (e.corporateName || '') + (e.levelName ? ' · ' + e.levelName : ''), avatar(e.name));
                }).join('');
            }
            if (E.ctx.corpId && E.hc) {
                // A corporate is selected: its employees, narrowed by the hierarchy dropdowns and the search box.
                var ec = S.c[E.ctx.corpId], EH = E.hc;
                var st = edHierSteps(E, 3);
                if (ec.departments.length) html += '<div class="ed-hier">' + st.html + '</div>';
                var picked = ec.departments.filter(function (h) { return EH.pick[h.id] && S.lv[EH.pick[h.id]]; }).map(function (h) { return S.lv[EH.pick[h.id]].level.name; });
                var L = edList(E, q);
                html += '<div class="check-group-head">' + esc(ec.name) + (picked.length ? ' › ' + esc(picked.join(' › ')) : '') +
                    (L.total != null ? ' (' + fmt(L.total) + ')' : st.count != null && !q.trim() ? ' (' + fmt(st.count) + ')' : '') + '</div>' + edListRows(E, L, true);
                return html;
            }
            var eg = E.ctx.groupId && S.g[E.ctx.groupId];
            if (q.trim().length < 2) {
                html += '<div class="empty" style="padding:28px">' + svg('search').replace('<svg', '<svg style="width:28px;height:28px;margin:0 auto 8px;opacity:.5"') + '<div>' +
                    (eg ? 'Choose a <b>Corporate</b> above to list its employees, or type at least 2 characters to search ' + esc(eg.name || eg.code) + '.'
                        : 'Choose a <b>Group</b> and <b>Corporate</b> above to list their employees, or type at least 2 characters to search all corporates.') + '</div></div>';
            } else if (!E.empResults) {
                html += '<div class="loading-screen" style="padding:30px"><div class="spinner"></div></div>';
            } else {
                var res = E.empResults.items.filter(function (e) { return !E.assign.Employee[e.id]; });
                html += '<div class="check-group-head">Search results (' + fmt(E.empResults.total) + ')</div>' + (res.length ? res.map(function (e) {
                    return assignRow(E, 'Employee', e.id, e.name, e.code + ' · ' + e.corporateName + ' · ' + e.levelName, avatar(e.name));
                }).join('') : '<div class="muted small" style="padding:14px">No more employees match.</div>');
            }
            return html;
        }
        return html || '<div class="muted small" style="padding:16px">Nothing matches “' + esc(q) + '”.</div>';
    }

    /**
     * Policy editor › Assign › Hierarchies. Corporate, then one dropdown per hierarchy (Location, Department, …).
     * Each dropdown only offers the values that exist under the choices made before it (choose Bangalore and the
     * Department list shows Bangalore's departments). Then: assign to everyone in that selection, or to chosen people.
     */
    function edComboPane(E) {
        // The corporate comes from the Group > Corporate dropdowns above the tabs.
        var c = E.ctx.corpId && S.c[E.ctx.corpId];
        if (!c || !E.hc) {
            var eg = E.ctx.groupId && S.g[E.ctx.groupId];
            return '<div class="ed-hint" style="margin-top:14px">' + icon('info') + '<span>Choose a <b>Corporate</b> above' + (eg ? ' (' + corpsOf(eg.id).length + ' in ' + esc(eg.name || eg.code) + ')' : '') +
                ' to see its hierarchies.</span></div>' + edAssignedCombos(E);
        }
        var H = E.hc;
        var st = edHierSteps(E, 3), n = st.count;
        var html = '<div class="ed-hier">' + st.html + '</div>';
        var chosen = c.departments.filter(function (h) { return H.pick[h.id]; });
        // Hierarchy chosen on the Employees tab: find its combination now.
        if (chosen.length && !H.cur && !H.busy) setTimeout(function () { if (S.editor === E && E.hc === H && !H.cur && !H.busy) edComboGo(E); }, 0);
        if (!chosen.length)
            return html + '<div class="ed-hint">' + icon('info') + '<span>Choose a <b>' + esc((c.departments[0] || {}).name || 'value') + '</b> to start. The next lists then show only what exists under it; leave any at ALL.</span></div>' + edAssignedCombos(E);

        var what = chosen.map(function (h) { return S.lv[H.pick[h.id]] ? S.lv[H.pick[h.id]].level.name : ''; }).join(' › ');
        var allOn = H.cur && E.assign.Combo[H.cur.id];
        var pickedHere = Object.keys(E.assign.Employee).filter(function (k) {
            var e = E.assign.Employee[k], vals = chosen.map(function (h) { return H.pick[h.id]; });
            return e && e.values && vals.every(function (v) { return e.values.indexOf(v) >= 0; });
        }).length;
        html += '<div class="ed-sel-head"><span class="dept-ico sm">' + svg('grid') + '</span><div class="grow" style="min-width:0"><div class="strong ellipsis">' + esc(what) + '</div>' +
            '<div class="small muted">' + (n != null ? plural(n, 'employee') + ' in this selection' : 'Counting…') + '</div></div></div>' +
            '<div class="ed-mode" role="radiogroup" aria-label="Assign to">' +
            '<button type="button" role="radio" aria-checked="' + (H.mode === 'all') + '" class="ed-mode-opt' + (H.mode === 'all' ? ' on' : '') + '" data-action="ed-hmode" data-v="all">' +
            '<span class="ed-mode-ico">' + svg('users') + '</span><span><b>All employees</b><small>Everyone in ' + esc(what) + (n != null ? ' (' + fmt(n) + ')' : '') + ', including people who join later</small></span>' +
            (allOn ? '<span class="badge badge-primary">Assigned</span>' : '') + '</button>' +
            '<button type="button" role="radio" aria-checked="' + (H.mode === 'emp') + '" class="ed-mode-opt' + (H.mode === 'emp' ? ' on' : '') + '" data-action="ed-hmode" data-v="emp">' +
            '<span class="ed-mode-ico">' + svg('user') + '</span><span><b>Specific employees</b><small>Choose people in ' + esc(what) + '</small></span>' +
            (pickedHere ? '<span class="badge badge-primary">' + pickedHere + ' chosen</span>' : '') + '</button></div>';
        if (H.mode === 'all') {
            if (H.busy || !H.cur) html += '<div class="loading-screen" style="padding:18px"><div class="spinner"></div></div>';
            else html += '<div class="ed-all">' + assignRow(E, 'Combo', H.cur.id, 'Assign this policy to all ' + plural(H.cur.employeeCount, 'employee'),
                comboLabel(H.cur) + ' · ' + c.name, '<span class="dept-ico sm">' + svg('users') + '</span>') + '</div>';
        } else {
            html += '<div class="ed-emp-tools"><div class="input-icon grow">' + icon('search') + '<input class="input" data-ed-hq="1" placeholder="Search by name, code or email…" value="' + esc(H.q || '') + '"/></div>' +
                '<button type="button" class="btn btn-sm" data-action="ed-hall" title="Ticks everyone listed below">Select shown</button><button type="button" class="btn btn-sm btn-ghost" data-action="ed-hnone">Clear</button></div>' +
                '<div id="ed-hemps">' + edEmpRows(E) + '</div>';
        }
        return html + edAssignedCombos(E);
    }

    /** The employees of the current selection, filtered by the search box. */
    function edEmpShown(E) {
        var L = E.hc && E.hc.list;
        return L ? L.items : [];
    }
    function edEmpRows(E) {
        return edListRows(E, edList(E, E.hc.q || ''), false);
    }
    /** Combinations already assigned (other than the one on screen), so they can be unticked. */
    function edAssignedCombos(E) {
        var H = E.hc || {};
        var sel = Object.keys(E.assign.Combo).filter(function (id) { return S.combo[id] && (!H.cur || +id !== H.cur.id || H.mode !== 'all'); });
        if (!sel.length) return '';
        return '<div class="check-group-head">Assigned to all employees of (' + sel.length + ')</div>' + sel.map(function (id) {
            var x = S.combo[id], xc = S.c[x.corporateId];
            return assignRow(E, 'Combo', x.id, comboLabel(x), xc ? xc.name : '', '<span class="dept-ico sm">' + svg('grid') + '</span>');
        }).join('');
    }
    function edComboRedraw(E) {
        var el = document.getElementById('assign-list');
        if (el && S.editor === E && (E.assignTab === 'Combo' || E.assignTab === 'Employee')) el.innerHTML = assignList(E);
    }

    /** A dropdown changed: find (or create) the combination of the chosen values. */
    function edComboGo(E) {
        var H = E.hc, c = S.c[H.corpId];
        var vals = c.departments.map(function (h) { return H.pick[h.id]; }).filter(Boolean);
        var my = H.seq = (H.seq || 0) + 1;
        if (!vals.length) { H.cur = null; H.busy = false; edComboRedraw(E); return; }
        H.busy = true; edComboRedraw(E);
        api('Combo', { corporateId: c.id, values: vals, keep: Object.keys(E.assign.Combo).map(Number) }).then(function (x) {
            apComboAdd(null, x);
            if (my !== H.seq) return;
            H.busy = false; H.cur = x; edComboRedraw(E);
        }).catch(function (err) {
            if (my !== H.seq) return;
            H.busy = false; H.cur = null; edComboRedraw(E); toast(err.message, 'err');
        });
    }

    /** Redraws the people list a moment after typing stops (each redraw asks the server for the new text). */
    var edSearchSoon = debounce(function (E) {
        if (S.editor !== E || !E.hc) return;
        var hl = document.getElementById('ed-hemps');
        if (hl && E.assignTab === 'Combo') hl.innerHTML = edEmpRows(E);
        else edComboRedraw(E);
    }, 250);

    var searchEditorEmployees = debounce(function () {
        var E = S.editor;
        if (!E || E.assignTab !== 'Employee' || E.assignQ.trim().length < 2 || E.ctx.corpId) return;   // a corporate's list is filtered here
        var q = E.assignQ, gid = E.ctx.groupId;
        api('Employees?' + qs({ q: q, groupId: gid, pageSize: 30 })).then(function (d) {
            if (S.editor !== E || E.assignQ !== q || E.ctx.groupId !== gid || E.ctx.corpId) return;
            E.empResults = d;
            var el = document.getElementById('assign-list');
            if (el) el.innerHTML = assignList(E);
        });
    }, 220);

    function editorInput(e) {
        var E = S.editor, t = e.target;
        if (!E) return;
        if (t.hasAttribute('data-ed-hq')) { E.hc.q = t.value; edSearchSoon(E); return; }
        var m = t.getAttribute('data-m');
        if (m) {
            E[m] = t.value;
            if (m === 'name' || m === 'description') {
                E.dirty = true;
                if (m === 'name') {
                    E.errors.name = null;
                    var title = document.querySelector('#editor .drawer-head .strong');
                    if (title) title.textContent = E.name || 'Untitled policy';
                }
            }
            if (m === 'ruleQ') { var rl = document.getElementById('rules-list'); if (rl) { renderEditor(); } }
            if (m === 'assignQ') {
                if (E.assignTab === 'Employee' && E.ctx.corpId && E.hc) { edSearchSoon(E); return; }   // the corporate's list: searched on the server
                if (E.assignTab === 'Employee') { E.empResults = null; searchEditorEmployees(); }
                var al = document.getElementById('assign-list');
                if (al) al.innerHTML = assignList(E);
            }
            return;
        }
        var rk = t.getAttribute('data-rule'), fk = t.getAttribute('data-field');
        if (rk && fk && !t.getAttribute('data-tags') && t.tagName !== 'SELECT' && t.type !== 'checkbox') {
            var val = t.getAttribute('data-type') === 'number' ? (t.value === '' ? null : Number(t.value)) : t.value;
            E.rules[rk].params[fk] = val;
            E.dirty = true;
            if (E.ruleErrors[rk]) { recheckRule(E, rk); refreshRuleErrorDom(E, rk); }
        }
    }

    function editorChange(e) {
        var E = S.editor, t = e.target;
        if (!E) return;
        if (t.hasAttribute('data-ed-cgroup')) { edSetGroup(E, t.value ? +t.value : null); renderEditor(); return; }
        if (t.hasAttribute('data-ed-ccorp')) { edSetCorp(E, t.value ? +t.value : null); renderEditor(); return; }
        if (t.hasAttribute('data-ed-hier')) {
            var EH = E.hc;
            EH.pick[t.getAttribute('data-ed-hier')] = t.value ? +t.value : null; EH.q = ''; EH.list = null;
            EH.cur = null; EH.seq = (EH.seq || 0) + 1; edComboRedraw(E);
            hierSettle(S.c[EH.corpId], EH.pick).then(function () {
                if (S.editor !== E || E.hc !== EH) return;
                if (E.assignTab === 'Combo') edComboGo(E); else edComboRedraw(E);   // Employees tab: only narrows the list
            });
            return;
        }
        var rk = t.getAttribute('data-rule'), fk = t.getAttribute('data-field');
        if (rk && fk && t.tagName === 'SELECT') {
            E.rules[rk].params[fk] = t.value;
            E.dirty = true;
            recheckRule(E, rk);
            renderEditor();
        } else if (rk && fk && t.getAttribute('data-type') === 'bool') {
            E.rules[rk].params[fk] = t.checked;
            E.dirty = true;
            if (E.ruleErrors[rk]) { recheckRule(E, rk); refreshRuleErrorDom(E, rk); }
        }
    }

    function editorKey(e) {
        var E = S.editor, t = e.target;
        if (!E) return;
        if (t.getAttribute('data-tags') && (e.key === 'Enter' || e.key === ',')) {
            e.preventDefault();
            var v = t.value.trim().replace(/,$/, '');
            if (!v) return;
            var rk = t.getAttribute('data-rule'), fk = t.getAttribute('data-field');
            var arr = E.rules[rk].params[fk] || [];
            v.split(',').map(function (x) { return x.trim(); }).filter(Boolean).forEach(function (x) { if (arr.indexOf(x) < 0) arr.push(x); });
            E.rules[rk].params[fk] = arr;
            E.dirty = true;
            recheckRule(E, rk);
            renderEditor();
        } else if (t.getAttribute('data-tags') && e.key === 'Backspace' && !t.value) {
            var rk2 = t.getAttribute('data-rule'), fk2 = t.getAttribute('data-field');
            var arr2 = E.rules[rk2].params[fk2] || [];
            if (arr2.length) { arr2.pop(); E.dirty = true; recheckRule(E, rk2); renderEditor(); }
        }
    }

    function enableRule(E, id, on) {
        if (on) {
            var key = ridKey(id), prod = ridProd(id), def = S.rules[key];
            var base = prod !== 'All' ? E.rules[rid(key, 'All')] : null;
            if (base) {
                // Start a product's own settings from the All products values.
                E.rules[id] = { action: base.action, params: clone(base.params) };
            } else {
                var params = {};
                def.fields.forEach(function (f) { params[f.key] = fieldDefault(f); });
                E.rules[id] = { action: def.hasAction ? S.boot.catalog.actions[0] : null, params: params };
            }
            E.open[id] = true;
        } else {
            delete E.rules[id];
            delete E.ruleErrors[id];
        }
        E.dirty = true;
    }

    function saveEditor() {
        var E = S.editor;
        if (!E) return;
        if (!E.name.trim()) {
            E.errors.name = 'Give the policy a name.';
            E.step = 0;
            renderEditor();
            var n = document.getElementById('ed-name'); if (n) n.focus();
            return;
        }
        // Pick up any half-typed tag.
        document.querySelectorAll('#editor [data-tags]').forEach(function (t) {
            var v = t.value.trim();
            if (v) {
                var arr = E.rules[t.getAttribute('data-rule')].params[t.getAttribute('data-field')] || [];
                if (arr.indexOf(v) < 0) arr.push(v);
            }
        });
        // Validate every rule that will be saved; jump to the first problem.
        var keep = ['All'].concat(ruleProducts(E));
        E.ruleErrors = {};
        var firstBad = null;
        S.boot.catalog.rules.forEach(function (r) {
            keep.forEach(function (pr) {
                var id = rid(r.key, pr), cfg = E.rules[id];
                if (!cfg || !ruleSupports(r, pr)) return;
                r.fields.forEach(function (f) { if (cfg.params[f.key] === undefined) cfg.params[f.key] = fieldDefault(f); });
                var err = validateRule(r, cfg);
                if (err) { E.ruleErrors[id] = err; if (!firstBad) firstBad = id; }
            });
        });
        if (firstBad) {
            E.step = 1; E.ruleProd = ridProd(firstBad); E.ruleCat = 'all'; E.onlyOn = false; E.ruleQ = '';
            E.open[firstBad] = true;
            renderEditor();
            var card = document.getElementById('rule-' + firstBad.replace('@', '-'));
            if (card) card.scrollIntoView({ block: 'center' });
            var n2 = Object.keys(E.ruleErrors).length;
            toast(n2 === 1 ? E.ruleErrors[firstBad].msg : plural(n2, 'rule') + ' need fixing before saving', 'err');
            return;
        }
        var policy = {
            id: E.id, name: E.name.trim(), description: E.description, color: E.color, status: E.status, products: E.products,
            rules: []
        };
        // One entry per rule per product, in catalogue order; products the policy no longer covers are dropped.
        var keepProds = ['All'].concat(ruleProductsKept(E));
        S.boot.catalog.rules.forEach(function (r) {
            keepProds.forEach(function (pr) {
                var cfg = E.rules[rid(r.key, pr)];
                if (cfg && ruleSupports(r, pr)) policy.rules.push({ key: r.key, product: pr, action: r.hasAction ? cfg.action : null, params: cfg.params });
            });
        });
        var payload = { policy: policy };
        if (E.assignTouched && Object.keys(E.assign.Group).length > 1) {
            toast('A policy can apply to one group only. Keep a single group ticked on the Assign step.', 'err');
            E.assignTab = 'Group'; renderEditor();
            return;
        }
        if (E.assignTouched) {
            payload.assignments = {
                Group: Object.keys(E.assign.Group).map(Number),
                Corporate: Object.keys(E.assign.Corporate).map(Number),
                Department: Object.keys(E.assign.Department).map(Number),
                Level: Object.keys(E.assign.Level).map(Number),
                Combo: Object.keys(E.assign.Combo).map(Number)
            };
            if (E.empLoaded && E.empTotal <= 200) payload.assignments.Employee = Object.keys(E.assign.Employee).map(Number);
        }
        var btn = document.querySelector('[data-action="editor-save"]');
        if (btn) { btn.disabled = true; btn.innerHTML = '<span class="spinner" style="width:16px;height:16px;border-width:2px;border-top-color:#fff"></span>Saving…'; }
        api('SavePolicy', payload).then(function () {
            if (S.ap) S.ap.data = null;   // the Approvers screen lists the policies
            toast(E.id ? 'Policy “' + policy.name + '” saved' : 'Policy “' + policy.name + '” created');
            closeEditor(true);
            return refresh();
        }).catch(function (err) {
            toast(err.message, 'err');
            if (btn) { btn.disabled = false; renderEditor(); }
        });
    }

    function editorAction(a, el) {
        var E = S.editor;
        if (!E) return false;
        var v = el.getAttribute('data-v');
        switch (a) {
            case 'editor-close': closeEditor(); return true;
            case 'editor-delete': deletePolicy(E.id); return true;
            case 'editor-save': saveEditor(); return true;
            case 'editor-step': E.step = +v; renderEditor(); document.querySelector('#editor .drawer-body').scrollTop = 0; return true;
            case 'ed-product':
                var i = E.products.indexOf(v);
                if (i < 0) { E.products.push(v); E.dirty = true; renderEditor(); return true; }
                // Removing a product also removes the rule settings made only for that product: say so first.
                var own = Object.keys(E.rules).filter(function (rid2) { return ridProd(rid2) === v; });
                var removeProduct = function () {
                    E.products.splice(E.products.indexOf(v), 1);
                    own.forEach(function (rid2) { delete E.rules[rid2]; delete E.ruleErrors[rid2]; });
                    E.dirty = true; renderEditor();
                };
                if (!own.length) { removeProduct(); return true; }
                confirmBox({
                    title: 'Remove ' + v + ' from this policy?',
                    html: '<b>' + plural(own.length, 'rule') + '</b> set specifically for ' + v + ' (' + own.map(function (x) { return esc(S.rules[ridKey(x)].name); }).join(', ') +
                        ') will be removed. Rules on the All products tab are not affected.',
                    ok: 'Remove ' + v, danger: true
                }).then(function (ok) { if (ok) removeProduct(); });
                return true;
            case 'ed-status': E.status = v; E.dirty = true; renderEditor(); return true;
            case 'ed-color': E.color = v; E.dirty = true; renderEditor(); return true;
            case 'ed-rulecat': E.ruleCat = v; renderEditor(); return true;
            case 'ed-ruleprod': E.ruleProd = v; renderEditor(); var rb = document.querySelector('#editor .drawer-body'); if (rb) rb.scrollTop = 0; return true;
            case 'ed-onlyon': E.onlyOn = el.checked; renderEditor(); return true;
            case 'ed-rule': enableRule(E, el.getAttribute('data-key'), el.checked); renderEditor(); return true;
            case 'ed-rulehead':
                var key = el.getAttribute('data-key');
                if (!E.rules[key]) enableRule(E, key, true);
                else E.open[key] = E.open[key] === false;
                renderEditor(); return true;
            case 'ed-ruleaction': E.rules[el.getAttribute('data-key')].action = v; E.dirty = true; recheckRule(E, el.getAttribute('data-key')); renderEditor(); return true;
            case 'ed-multi':
                var cfg = E.rules[el.getAttribute('data-rule')], fk = el.getAttribute('data-field');
                var arr = (cfg.params[fk] || []).slice(), j = arr.indexOf(v);
                if (j >= 0) arr.splice(j, 1); else arr.push(v);
                cfg.params[fk] = arr; E.dirty = true; recheckRule(E, el.getAttribute('data-rule')); renderEditor(); return true;
            case 'ed-untag':
                var c2 = E.rules[el.getAttribute('data-rule')], f2 = el.getAttribute('data-field');
                c2.params[f2].splice(+el.getAttribute('data-i'), 1); E.dirty = true; recheckRule(E, el.getAttribute('data-rule')); renderEditor(); return true;
            case 'ed-hmode': E.hc.mode = v; edComboRedraw(E); return true;
            case 'ed-hall':
            case 'ed-hnone':
                edEmpShown(E).forEach(function (x) { if (a === 'ed-hall') E.assign.Employee[x.id] = x; else delete E.assign.Employee[x.id]; });
                E.assignTouched = true; E.dirty = true; renderEditor(); return true;
            case 'ed-atab': E.assignTab = v; E.assignQ = ''; E.empResults = null; renderEditor(); return true;
            case 'ed-cclear': edSetGroup(E, null); renderEditor(); return true;
            case 'ed-hmore':
                if (E.hc && E.hc.list) { edListMore(E, E.hc.list, E.assignTab === 'Combo' ? E.hc.q || '' : E.assignQ); edComboRedraw(E); }
                return true;
            case 'ed-assign':
                var sc = el.getAttribute('data-scope'), id = el.getAttribute('data-id');
                if (el.checked) {
                    if (sc === 'Employee') {
                        var found = (E.empResults && E.empResults.items.filter(function (x) { return String(x.id) === id; })[0]) ||
                            (E.hc && E.hc.list && E.hc.list.items.filter(function (x) { return String(x.id) === id; })[0]) || E.assign.Employee[id];
                        E.assign.Employee[id] = found;
                        // Picked from a group-wide search: select that employee's corporate (and group).
                        if (found && !E.ctx.corpId && S.c[found.corporateId]) edSetCorp(E, found.corporateId);
                    } else {
                        if (sc === 'Group') E.assign.Group = {};   // a policy applies to one group only
                        E.assign[sc][id] = true;
                        // Reverse selection: the ticked group / corporate becomes the Group > Corporate above.
                        if (sc === 'Group' && +id !== E.ctx.groupId) edSetGroup(E, +id);
                        if (sc === 'Corporate') edSetCorp(E, +id);
                    }
                } else delete E.assign[sc][id];
                E.assignTouched = true; E.dirty = true;
                renderEditor(); return true;
        }
        return false;
    }

    // ================================================================== ASSIGNMENTS

    function renderAssign() {
        var parts = S.route.parts;
        var type = parts[1], id = +parts[2];
        if (!type || (type === 'g' && !S.g[id]) || (type === 'c' && !S.c[id])) {
            var first = S.boot.groups.slice().sort(byName)[0];
            S.skipHash = false;
            location.replace('#/assign/g/' + first.id);
            return;
        }
        var sel = { type: type, id: id, tab: parts[3] || 'policy' };
        S.assignSel = sel;

        var gid = type === 'c' ? S.c[id].groupId : id, g = S.g[gid], c = type === 'c' ? S.c[id] : null;
        VIEW.innerHTML = '<div class="split"><aside class="card org-panel" id="org-panel">' +
            '<div class="org-panel-head"><div class="row" style="justify-content:space-between"><b>Organization</b><button class="icon-btn only-mobile" data-action="org-close" aria-label="Close">' + svg('x') + '</button></div>' +
            '<div class="combo org-pick"><label class="org-pick-label" for="org-gq"><span class="ed-step">1</span>Group</label>' +
            '<div class="input-icon">' + icon('group') + '<input class="input" id="org-gq" type="text" autocomplete="off" spellcheck="false" role="combobox" aria-expanded="false" aria-controls="org-glist" placeholder="Search groups by name or code…" value="' + esc(g.name || g.code) + '"/></div>' +
            '<div class="combo-list" id="org-glist" role="listbox" hidden></div></div>' +
            '<div class="combo org-pick"><label class="org-pick-label" for="org-cq"><span class="ed-step">2</span>Corporate</label>' +
            '<div class="input-icon">' + icon('building') + '<input class="input" id="org-cq" type="text" autocomplete="off" spellcheck="false" role="combobox" aria-expanded="false" aria-controls="org-clist" placeholder="Search corporates in this group…" value="' + esc(c ? c.name : '') + '"/></div>' +
            '<div class="combo-list" id="org-clist" role="listbox" hidden></div></div></div>' +
            '<div class="org-list-head"><span>Corporates in ' + esc(g.name || g.code) + '</span><span id="org-count"></span></div>' +
            '<div class="org-tree" id="org-tree"></div>' +
            '<div class="tree-legend"><span><span class="tree-dot" style="background:var(--primary)"></span>Assigned here</span><span><span class="tree-dot inherit" style="--tc:var(--primary)"></span>Inherited</span><span><span class="tree-dot" style="background:var(--src-none)"></span>None</span></div>' +
            '</aside><section id="org-detail" style="min-width:0"></section></div>';
        orgPickers(gid, c);
        orgCorpList(gid);
        if (type === 'g') renderGroupDetail(id); else renderCorpDetail(id, sel.tab);
    }

    /**
     * A search box whose list comes from the server one page at a time (Data/Dir* procedures): nothing is loaded until
     * the box is opened, each keystroke (after a short pause) asks the server, and scrolling to the end of the list
     * fetches the next page. Older answers that arrive late are ignored.
     *   o.input, o.list   the elements
     *   o.fetch(q, next)  → Promise of { items, next }   (next = null on the last page)
     *   o.row(item, q)    → HTML of one option
     *   o.pick(item)      called when an option is chosen (click or Enter)
     *   o.label()         the text the box shows when closed (the current choice)
     */
    function dirCombo(o) {
        var st = { q: '', items: [], next: null, seq: 0, busy: false, hl: -1, open: false, err: null, loaded: false };
        function draw() {
            o.input.setAttribute('aria-expanded', st.open ? 'true' : 'false');
            if (!st.open) { o.list.hidden = true; return; }
            var top = o.list.scrollTop;
            o.list.hidden = false;
            o.list.innerHTML = st.items.map(function (x, i) {
                return '<div class="combo-opt' + (i === st.hl ? ' hl' : '') + '" role="option" data-i="' + i + '">' + o.row(x, st.q) + '</div>';
            }).join('') +
                (st.busy ? '<div class="combo-note"><span class="spinner" style="width:14px;height:14px;border-width:2px"></span>Loading…</div>' :
                    st.err ? '<div class="combo-note err">' + esc(st.err) + '</div>' :
                        !st.items.length ? '<div class="combo-note">' + (st.q.trim() ? 'Nothing matches “' + esc(st.q.trim()) + '”.' : 'Nothing to show.') + '</div>' :
                            st.next ? '<div class="combo-note">Scroll for more…</div>' : '');
            o.list.scrollTop = top;
        }
        function load(reset) {
            if (reset) { st.seq++; st.items = []; st.next = null; st.hl = -1; o.list.scrollTop = 0; }
            var my = st.seq;
            st.busy = true; st.err = null; draw();
            o.fetch(st.q.trim(), reset ? null : st.next).then(function (d) {
                if (my !== st.seq) return;
                st.items = st.items.concat(d.items || []); st.next = d.next || null; st.busy = false; st.loaded = true; draw();
            }).catch(function (e) {
                if (my !== st.seq) return;
                st.busy = false; st.err = e.message; draw();
            });
        }
        var search = debounce(function () { load(true); }, 250);
        function choose(i) {
            var x = st.items[i];
            if (!x) return;
            st.open = false; draw();
            o.input.value = o.label();
            o.input.blur();
            o.pick(x);
        }
        o.input.addEventListener('focus', function () {
            st.open = true;
            o.input.select();
            var prevQ = st.q;
            st.q = '';   // opening shows the first page; typing then searches
            if (!st.loaded || prevQ.trim() !== '') load(true); else draw();
        });
        o.input.addEventListener('input', function () { st.q = o.input.value; st.open = true; search(); });
        o.input.addEventListener('blur', function () {
            setTimeout(function () { st.open = false; draw(); o.input.value = o.label(); }, 150);
        });
        o.input.addEventListener('keydown', function (e) {
            if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
                e.preventDefault();
                if (!st.items.length) return;
                st.hl = Math.max(0, Math.min(st.items.length - 1, st.hl + (e.key === 'ArrowDown' ? 1 : -1)));
                draw();
                var h = o.list.querySelector('.combo-opt.hl');
                if (h) h.scrollIntoView({ block: 'nearest' });
                if (st.hl >= st.items.length - 3 && st.next && !st.busy) load(false);
            } else if (e.key === 'Enter') {
                e.preventDefault();
                choose(st.hl >= 0 ? st.hl : 0);
            } else if (e.key === 'Escape') {
                o.input.blur();
            }
        });
        o.list.addEventListener('mousedown', function (e) { e.preventDefault(); });
        o.list.addEventListener('click', function (e) {
            var row = e.target.closest('.combo-opt');
            if (row) choose(+row.getAttribute('data-i'));
        });
        o.list.addEventListener('scroll', function () {
            if (st.next && !st.busy && o.list.scrollTop + o.list.clientHeight >= o.list.scrollHeight - 40) load(false);
        });
        return st;
    }

    /** One page of a Data/Dir* list: { items, next } (next = the keyset of the following page, or null). */
    function dirPage(path, args, next) {
        var a = {};
        Object.keys(args).forEach(function (k) { a[k] = args[k]; });
        if (next) { a.afterName = next.afterName; a.afterId = next.afterId; }
        return api(path + '?' + qs(a));
    }

    /** Assignments › Organization: the Group and Corporate search boxes (server-side search, paged). */
    function orgPickers(gid, corp) {
        var gIn = document.getElementById('org-gq'), cIn = document.getElementById('org-cq');
        dirCombo({
            input: gIn, list: document.getElementById('org-glist'),
            fetch: function (q, next) { return dirPage('DirGroups', { q: q, top: 50 }, next); },
            row: function (x, q) {
                return treeDot(groupEff(x.id), true) + '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + markMatch(x.name || x.code || '', q) + '</div>' +
                    '<div class="small muted ellipsis mono">' + markMatch(x.code || '', q) + '</div></div><span class="tree-meta">' + plural(x.corporateCount || 0, 'corporate') + '</span>';
            },
            label: function () { return S.g[gid] ? S.g[gid].name || S.g[gid].code : ''; },
            pick: function (x) {
                if (!S.g[x.id]) { toast('That group is not available in this workspace.', 'err'); return; }
                location.hash = '#/assign/g/' + x.id;
            }
        });
        dirCombo({
            input: cIn, list: document.getElementById('org-clist'),
            fetch: function (q, next) { return dirPage('DirCorporates', { groupId: gid, q: q, top: 50 }, next); },
            row: function (x, q) {
                return (S.c[x.id] ? treeDot(corpEff(x.id), !!direct('Corporate', x.id)) : '<span class="tree-dot" style="background:var(--src-none)"></span>') +
                    '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + markMatch(x.name, q) + '</div>' +
                    '<div class="small muted ellipsis"><span class="mono">' + markMatch(x.code || '', q) + '</span>' + (x.city ? ' · ' + esc(x.city) : '') + '</div></div>' +
                    '<span class="tree-meta">' + fmt(x.employeeCount) + '</span>';
            },
            label: function () { return corp ? corp.name : ''; },
            pick: function (x) { orgOpenCorp(x.id); }
        });
    }

    function orgOpenCorp(cid) {
        if (!S.c[cid]) { toast('That corporate is not available in this workspace.', 'err'); return; }
        location.hash = '#/assign/c/' + cid;
    }

    /** The corporates of the chosen group under the search boxes: 50 at a time, the next 50 when scrolled to the end. */
    function orgCorpList(gid) {
        var el = document.getElementById('org-tree'), cnt = document.getElementById('org-count');
        var L = { items: [], next: null, busy: false, done: false };
        var sel = S.assignSel;
        function draw() {
            if (!document.body.contains(el)) return;
            el.innerHTML = L.items.map(function (x) {
                var on = sel.type === 'c' && sel.id === x.id;
                var known = !!S.c[x.id];
                return '<button type="button" class="tree-row' + (on ? ' on' : '') + '" data-action="tree-corp" data-id="' + x.id + '">' +
                    (known ? treeDot(corpEff(x.id), !!direct('Corporate', x.id)) : '<span class="tree-dot" style="background:var(--src-none)"></span>') +
                    '<span class="tree-name">' + esc(x.name) + '</span><span class="tree-meta">' + fmt(x.employeeCount) + '</span></button>';
            }).join('') +
                (L.busy ? '<div class="combo-note"><span class="spinner" style="width:14px;height:14px;border-width:2px"></span>Loading…</div>' :
                    L.err ? '<div class="combo-note err">' + esc(L.err) + '</div>' :
                        !L.items.length ? '<div class="muted small" style="padding:16px">This group has no corporates.</div>' : '');
            if (cnt && S.g[gid]) cnt.textContent = fmt(S.g[gid].corporateCount);
        }
        function more() {
            if (L.busy || L.done) return;
            L.busy = true; L.err = null; draw();
            dirPage('DirCorporates', { groupId: gid, top: 50 }, L.next).then(function (d) {
                L.items = L.items.concat(d.items || []); L.next = d.next || null; L.done = !L.next; L.busy = false; draw();
                // Keep filling until the panel can scroll (tall screens).
                if (!L.done && el.scrollHeight <= el.clientHeight + 40) more();
            }).catch(function (e) { L.busy = false; L.err = e.message; draw(); });
        }
        el.addEventListener('scroll', function () { if (el.scrollTop + el.clientHeight >= el.scrollHeight - 60) more(); });
        more();
    }

    function treeDot(eff, isDirect) {
        if (!eff.policyId) return '<span class="tree-dot" style="background:var(--src-none)"></span>';
        var c = S.p[eff.policyId].color;
        return isDirect ? '<span class="tree-dot" style="background:' + c + '"></span>' : '<span class="tree-dot inherit" style="--tc:' + c + '"></span>';
    }

    function mobileOrgBtn() {
        return '<button class="btn btn-sm only-mobile" data-action="org-open">' + icon('panel') + 'Browse organization</button>';
    }

    // ---------------- group detail

    function renderGroupDetail(gid) {
        var g = S.g[gid], el = document.getElementById('org-detail');
        setCrumbs([{ label: 'Assignments', href: '#/assign' }, { label: g.name }]);
        if (S.gsel.groupId !== gid) S.gsel = { groupId: gid, ids: {}, q: '' };
        var gp = direct('Group', gid);
        var corps = corpsOf(gid);
        var overridden = corps.filter(function (c) { return direct('Corporate', c.id); }).length;

        el.innerHTML = '<div class="entity-head">' + avatar(g.name, 'lg sq') +
            '<div class="grow"><h2>' + esc(g.name) + '</h2><div class="entity-meta"><span>' + icon('hash') + esc(g.code) + '</span><span>' + icon('globe') + esc(g.region) + '</span><span>' + icon('building') + plural(g.corporateCount, 'corporate') + '</span><span>' + icon('users') + plural(g.employeeCount, 'employee') + '</span></div></div>' +
            mobileOrgBtn() + '<button class="btn btn-sm" data-action="go" data-href="#/rights/g/' + gid + '">' + icon('toggle') + 'General Rights</button></div>' +
            '<div class="card" style="margin-bottom:18px"><div class="policy-slot"><div class="kpi-ico" style="background:color-mix(in srgb,var(--src-group) 14%,var(--surface));color:var(--src-group)">' + svg('group') + '</div>' +
            '<div class="grow"><div class="slot-title">Group policy</div><div class="small muted">Applies to every corporate, hierarchy, level and employee in ' + esc(g.name) + ' unless something more specific overrides it.</div></div>' +
            pickerBtn('data-action="pick" data-scope="Group" data-id="' + gid + '"', gp, null) + '</div>' +
            (!gp ? '<div style="padding:0 20px 16px"><div class="warn-note">' + icon('alert') + '<div>No group policy. ' + (corps.length - overridden) + ' of ' + corps.length + ' corporates have nothing to inherit.</div></div></div>' : '') +
            '</div>' +
            '<div class="card"><div class="card-head" style="flex-wrap:wrap"><div><h3 class="card-title">Corporates</h3><p class="card-sub">' + plural(overridden, 'corporate') + ' override the group policy</p></div>' +
            '<div class="input-icon" style="width:240px;max-width:100%">' + icon('search') + '<input class="input" id="gc-q" placeholder="Filter corporates…" value="' + esc(S.gsel.q || '') + '"/></div></div>' +
            '<div id="gc-table"></div></div><div id="gc-bulk"></div>';
        renderGroupCorpTable();
        document.getElementById('gc-q').addEventListener('input', debounce(function (e) { S.gsel.q = e.target.value; renderGroupCorpTable(); }, 100));
    }

    function renderGroupCorpTable() {
        var gid = S.gsel.groupId, el = document.getElementById('gc-table');
        if (!el) return;
        var corps = corpsOf(gid).filter(function (c) { return matches(S.gsel.q, c.name + ' ' + c.code + ' ' + c.city); });
        var allSel = corps.length && corps.every(function (c) { return S.gsel.ids[c.id]; });
        var gp = direct('Group', gid);
        el.innerHTML = corps.length ? '<div class="table-wrap"><table class="tbl"><thead><tr><th class="chk"><input type="checkbox" data-action="gc-all"' + (allSel ? ' checked' : '') + ' aria-label="Select all"/></th><th>Corporate</th><th class="hide-sm">Employees</th><th class="hide-sm">Lower overrides</th><th>Corporate policy</th><th></th></tr></thead><tbody>' +
            corps.map(function (c) {
                var d = direct('Corporate', c.id), lo = levelOverrides(c.id), dO = deptOverrides(c.id) + comboOverrides(c.id), eo = S.empOv[c.id] || 0;
                return '<tr class="' + (S.gsel.ids[c.id] ? 'sel' : '') + '"><td class="chk"><input type="checkbox" data-action="gc-sel" data-id="' + c.id + '"' + (S.gsel.ids[c.id] ? ' checked' : '') + '/></td>' +
                    '<td><div class="row">' + avatar(c.name, 'sq') + '<div style="min-width:0"><div class="cell-main ellipsis">' + esc(c.name) + '</div><div class="cell-sub">' + esc(c.code) + ' · ' + esc(c.city) + '</div></div></div></td>' +
                    '<td class="mono hide-sm">' + fmt(c.employeeCount) + '</td>' +
                    '<td class="hide-sm small">' + (dO || lo || eo ? (dO ? '<span class="src src-Department">' + plural(dO, 'hierarchy') + '</span> ' : '') + (lo ? '<span class="src src-Level">' + plural(lo, 'level') + '</span> ' : '') + (eo ? '<span class="src src-Employee">' + plural(eo, 'employee') + '</span>' : '') : '<span class="muted">—</span>') + '</td>' +
                    '<td>' + pickerBtn('data-action="pick" data-scope="Corporate" data-id="' + c.id + '"', d, gp, true) + '</td>' +
                    '<td style="text-align:right"><a class="btn btn-sm btn-ghost" href="#/assign/c/' + c.id + '">Open' + icon('chevronRight') + '</a></td></tr>';
            }).join('') + '</tbody></table></div>' : emptyState('building', 'No corporates', 'Nothing matches this filter.');
        renderGroupBulk();
    }

    function renderGroupBulk() {
        var el = document.getElementById('gc-bulk');
        if (!el) return;
        var n = Object.keys(S.gsel.ids).length;
        el.innerHTML = n ? '<div class="bulk-bar"><b>' + plural(n, 'corporate') + ' selected</b><span class="grow"></span>' +
            '<button class="btn btn-sm btn-primary" data-action="gc-bulk-assign">' + icon('shield') + 'Assign policy</button>' +
            '<button class="btn btn-sm" data-action="gc-bulk-inherit">' + icon('inherit') + 'Inherit from group</button>' +
            '<button class="btn btn-sm" data-action="gc-clear">' + icon('x') + '</button></div>' : '';
    }

    // ---------------- corporate detail

    function renderCorpDetail(cid, tab) {
        var c = S.c[cid], g = S.g[c.groupId], el = document.getElementById('org-detail');
        setCrumbs([{ label: 'Assignments', href: '#/assign' }, { label: g.name, href: '#/assign/g/' + g.id }, { label: c.name }]);
        var gp = direct('Group', g.id), cp = direct('Corporate', cid), ce = corpEff(cid);
        var lo = levelOverrides(cid), dO = deptOverrides(cid), eo = S.empOv[cid] || 0;
        var node = function (label, ic, body, active) {
            return '<div class="chain-node' + (active ? ' active' : '') + '"><div class="chain-label">' + svg(ic).replace('<svg', '<svg style="width:13px;height:13px"') + label + '</div>' + body + '</div>';
        };

        el.innerHTML = '<div class="entity-head">' + avatar(c.name, 'lg sq') +
            '<div class="grow"><h2>' + esc(c.name) + '</h2><div class="entity-meta"><span>' + icon('group') + '<a href="#/assign/g/' + g.id + '">' + esc(g.name) + '</a></span><span>' + icon('hash') + esc(c.code) + '</span><span>' + icon('pin') + esc(c.city) + '</span><span>' + icon('users') + plural(c.employeeCount, 'employee') + '</span></div></div>' +
            mobileOrgBtn() + '<button class="btn btn-sm" data-action="go" data-href="#/approvers/c/' + cid + '">' + icon('approval') + 'Approvers</button><button class="btn btn-sm" data-action="go" data-href="#/rights/c/' + cid + '">' + icon('toggle') + 'General Rights</button></div>' +
            '<div class="card chain">' +
            node('Group', 'group', chip(gp, 'None'), false) +
            node('Corporate', 'building', cp ? chip(cp) : '<span class="small muted row" style="gap:6px">' + icon('inherit') + 'Inherits</span>', true) +
            node('Hierarchies', 'grid', '<span class="strong">' + comboOverrides(cid) + '</span><span class="small muted"> with own policy</span>', false) +
            node('Employees', 'user', '<span class="strong">' + fmt(eo) + '</span><span class="small muted"> individual overrides</span>', false) +
            '</div>' +
            '<div id="corp-tab"></div>';

        renderDeptTab(cid, gp, cp);
    }

    // Which department cards are expanded, per corporate: S.deptOpen[cid][did] = true/false.
    function deptIsOpen(cid, did, index) {
        var m = S.deptOpen[cid] || (S.deptOpen[cid] = {});
        return m[did] === undefined ? index === 0 : m[did];
    }

    /**
     * Assignments › corporate › Hierarchy: the corporate policy, then the hierarchy dropdowns (each list narrowed by
     * the choices before it). For the chosen selection: one policy for all its employees (a hierarchy combination),
     * or a policy per person.
     */
    function renderDeptTab(cid, gp, cp) {
        var c = S.c[cid];
        var el = document.getElementById('corp-tab');
        if (!el) return;
        var H = S.asgH && S.asgH.corpId === cid ? S.asgH : (S.asgH = { corpId: cid, pick: {}, mode: 'all', combo: null, q: '', hd: {} });
        var redraw = function () { if (S.asgH === H && document.getElementById('asg-hier')) renderDeptTab(cid, gp, cp); };
        // The chosen employee's row is read again after every save (its policies may have changed).
        if (H.mode === 'emp' && H.empId && !H.empBusy && (!H.empRow || H.empBoot !== S.boot)) asgLoadEmp(H, c, H.empId);
        var sel = hierPick(c, H.pick, 'data-asg-hier', redraw);   // may set choices that no longer exist back to ALL
        var n = sel.count, what = hierWhat(c, H.pick);
        var emps = n == null ? null : { length: n };   // only the size of the selection is needed here
        var chosenVals = c.departments.map(function (h) { return H.pick[h.id]; }).filter(Boolean);
        if (H.combo && S.combo[H.combo] && S.combo[H.combo].values.slice().sort().join() !== chosenVals.slice().sort().join()) H.combo = null;
        // The combination on screen may have been recreated or cleaned up: find it again from the choices.
        if (chosenVals.length && !H.busy && (!H.combo || !S.combo[H.combo])) asgComboGo(H, c);

        var panel;
        if (H.mode === 'emp') {
            // Search for one person in the selection (no full list); the chosen one is shown with a policy picker.
            var picked = H.empId ? (H.empRow && H.empRow.id === H.empId ? H.empRow : null) : undefined;
            panel = '<div class="card ap-combo-card"><div class="card-pad">' +
                '<div class="combo" id="asg-combo"><label class="field-label" for="asg-hq">Select employee in ' + esc(what) + (emps ? ' · ' + plural(emps.length, 'employee') : '') + '</label>' +
                '<div class="input-icon">' + icon('search') + '<input class="input" id="asg-hq" type="text" autocomplete="off" spellcheck="false" placeholder="Type an employee name or employee ID…" value="' + esc(H.q || '') + '"/></div>' +
                '<div class="combo-list" id="asg-hres" role="listbox" hidden></div></div>' +
                '<div class="field-hint" style="margin-top:6px">Give one person their own policy; it wins over the hierarchy and corporate.</div></div>' +
                (picked !== undefined ? '<div id="asg-hemps">' + asgEmpRows(H, picked ? [picked] : null) + '</div>' : '') + '</div>';
        } else if (!chosenVals.length) {
            panel = '<div class="card ap-combo-card">' + emptyState('grid', 'Choose the hierarchy',
                'Pick a ' + esc((c.departments[0] || {}).name || 'value') + ' above; the next lists then show only what exists under it. Leave any at ALL.') + '</div>';
        } else if (H.busy || !H.combo || !S.combo[H.combo]) {
            panel = '<div class="card ap-combo-card"><div class="loading-screen" style="padding:30px"><div class="spinner"></div></div></div>';
        } else {
            var x = S.combo[H.combo], own = direct('Combo', x.id), inh = comboInherited(x.id);
            var eff = own ? { policyId: own, source: 'Combo' } : inh;
            panel = '<div class="card ap-combo-card"><div class="policy-slot"><div class="kpi-ico" style="background:color-mix(in srgb,var(--src-department) 14%,var(--surface));color:var(--src-department)">' + svg('grid') + '</div>' +
                '<div class="grow" style="min-width:0"><div class="slot-title">' + esc(comboLabel(x)) + '</div><div class="small muted">' + (emps ? plural(emps.length, 'employee') + ' · ' : '') +
                (own ? 'Has its own policy' : 'No policy of its own — ' + (inh.label ? 'inherits from ' + esc(inh.label) : 'inherits the corporate policy')) + '</div>' +
                '<div style="margin-top:6px">' + effCell(eff) + '</div></div>' +
                pickerBtn('data-action="pick" data-scope="Combo" data-id="' + x.id + '"', own, inh.policyId) + '</div></div>';
        }

        el.innerHTML = '<div class="card" style="margin-bottom:18px"><div class="policy-slot"><div class="kpi-ico" style="background:color-mix(in srgb,var(--src-corporate) 14%,var(--surface));color:var(--src-corporate)">' + svg('building') + '</div>' +
            '<div class="grow"><div class="slot-title">Corporate policy</div><div class="small muted">' + (cp ? 'Applies to everyone in ' + esc(c.name) + ' without a hierarchy or personal policy.' : 'Inheriting from ' + esc(S.g[c.groupId].name) + '. Pick a policy to override it for the whole corporate.') + '</div></div>' +
            pickerBtn('data-action="pick" data-scope="Corporate" data-id="' + cid + '"', cp, gp) + '</div></div>' +
            '<div class="card" id="asg-hier" style="margin-bottom:16px"><div class="card-pad"><div class="dept-toolbar" style="margin-bottom:12px"><div><h3 class="card-title">Hierarchy</h3>' +
            '<p class="card-sub">Choose a value in one or more hierarchies; leave the rest at ALL. Most specific wins: employee › hierarchy › corporate.</p></div></div>' +
            sel.html +
            '<div style="margin-top:14px">' + hierModeSwitch('asg-hmode', H.mode, emps ? emps.length : null, what) + '</div></div></div>' +
            panel + '<div style="height:18px"></div>';

        [].forEach.call(el.querySelectorAll('select[data-asg-hier]'), function (s) {
            s.addEventListener('change', function () {
                H.pick[s.getAttribute('data-asg-hier')] = s.value ? +s.value : null;
                H.combo = null; H.q = ''; H.empId = null; H.empRow = null; H.res = null;
                renderDeptTab(cid, gp, cp);   // fetches the narrowed lists, drops choices that no longer exist, finds the combination
            });
        });
        var hq = document.getElementById('asg-hq');
        if (hq) {
            // Searched on the server (Data/DirEmployees) within the corporate and the chosen hierarchy values.
            var search = debounce(function () { asgEmpSearch(H, c); }, 250);
            hq.addEventListener('input', function () { H.q = hq.value; search(); });
            hq.addEventListener('focus', function () { if (H.res && (H.q || '').trim()) asgShowResults(H, H.res); });
            hq.addEventListener('blur', function () { setTimeout(function () { var l = document.getElementById('asg-hres'); if (l) l.hidden = true; }, 150); });
            document.getElementById('asg-hres').addEventListener('mousedown', function (ev) { ev.preventDefault(); });
        }
    }

    /** Specific employee: up to 8 matches from the server for the text typed, within the selection. */
    function asgEmpSearch(H, c) {
        var q = (H.q || '').trim(), my = H.qseq = (H.qseq || 0) + 1;
        if (!q) { H.res = null; asgShowResults(H, null); return; }
        api('DirEmployees?' + qs({ corporateId: c.id, values: hierChosen(c, H.pick).join(','), q: q, top: 8 })).then(function (d) {
            if (my !== H.qseq || S.asgH !== H) return;
            H.res = d.items || [];
            asgShowResults(H, H.res);
        }).catch(function (err) { if (my === H.qseq) toast(err.message, 'err'); });
    }

    /** The chosen employee with their current policies (one row from Data/Employees), then redraw. */
    function asgLoadEmp(H, c, id) {
        var hit = (H.res || []).filter(function (e) { return e.id === id; })[0];
        if (hit) H.empCode = hit.code || hit.name;
        else if (H.empRow && H.empRow.id === id) H.empCode = H.empRow.code;
        else if (H.empId !== id) H.empCode = '';
        H.empId = id; H.q = ''; H.res = null; H.empBusy = true;
        if (H.empRow && H.empRow.id !== id) H.empRow = null;
        var boot = S.boot;
        api('Employees?' + qs({ corporateId: c.id, q: H.empCode || '', pageSize: 50 })).then(function (d) {
            H.empBusy = false;
            if (S.asgH !== H || H.empId !== id) return;
            H.empRow = (d.items || []).filter(function (e) { return e.id === id; })[0] || null;
            H.empBoot = boot;
            if (!H.empRow) { H.empId = null; toast('Could not load that employee.', 'err'); }
            if (document.getElementById('asg-hier')) renderDeptTab(c.id, direct('Group', c.groupId), direct('Corporate', c.id));
        }).catch(function (err) { H.empBusy = false; toast(err.message, 'err'); });
    }

    /** Finds (or creates) the combination of the chosen values, then redraws. */
    function asgComboGo(H, c) {
        var vals = c.departments.map(function (h) { return H.pick[h.id]; }).filter(Boolean);
        var my = H.seq = (H.seq || 0) + 1;
        if (!vals.length) { H.combo = null; H.busy = false; return; }
        H.busy = true;
        api('Combo', { corporateId: c.id, values: vals }).then(function (x) {
            apComboAdd(null, x);
            if (my !== H.seq) return;
            H.busy = false; H.combo = x.id;
            if (S.asgH === H && document.getElementById('asg-hier')) renderDeptTab(c.id, direct('Group', c.groupId), direct('Corporate', c.id));
        }).catch(function (e) { if (my === H.seq) H.busy = false; toast(e.message, 'err'); });
    }

    /** What a combination gets without a policy of its own: the most specific broader combination with one, else the corporate. */
    function comboInherited(id) {
        var x = S.combo[id], best = null;
        Object.keys(S.combo).forEach(function (k) {
            var y = S.combo[k];
            if (y.id === x.id || y.corporateId !== x.corporateId || !direct('Combo', y.id)) return;
            if (!y.values.every(function (v) { return x.values.indexOf(v) >= 0; })) return;
            if (!best || y.values.length > best.values.length || (y.values.length === best.values.length && y.id > best.id)) best = y;
        });
        if (best) return { policyId: direct('Combo', best.id), source: 'Combo', label: comboLabel(best) };
        return corpEff(x.corporateId);
    }

    /** Assignments › Hierarchy › Specific employee: the people of the selection, each with a policy picker. */
    function asgEmpRows(H, list) {
        if (!list) return '<div class="loading-screen" style="padding:24px"><div class="spinner"></div></div>';
        var rows = list.filter(function (e) { return matches(H.q || '', e.name + ' ' + e.code + ' ' + (e.email || '')); });
        if (!rows.length) return '<div class="small muted" style="padding:16px 20px">No employees match.</div>';
        var shown = rows.slice(0, 200);
        return '<div class="table-wrap" style="max-height:480px;overflow:auto"><table class="tbl"><thead><tr><th>Employee</th><th class="hide-sm">Effective policy</th><th>Own policy</th></tr></thead><tbody>' +
            shown.map(function (e) {
                return '<tr><td><div class="row">' + avatar(e.name) + '<div style="min-width:0"><div class="cell-main ellipsis">' + esc(e.name) + '</div><div class="cell-sub mono">' + esc(e.code) + '</div></div></div></td>' +
                    '<td class="hide-sm">' + effCell({ policyId: e.effectivePolicyId, source: e.source || 'None' }) + '</td>' +
                    '<td>' + pickerBtn('data-action="pick" data-scope="Employee" data-id="' + e.id + '"', e.directPolicyId, e.inheritedPolicyId, true) + '</td></tr>';
            }).join('') + '</tbody></table></div>' +
            (rows.length > shown.length ? '<div class="small muted" style="padding:10px 20px">Showing 200 of ' + fmt(rows.length) + ' — search to narrow.</div>' : '');
    }
    /** Matching people under the search box (name or employee ID), at most 8. */
    function asgShowResults(H, list) {
        var el = document.getElementById('asg-hres');
        if (!el) return;
        var q = (H.q || '').trim();
        if (!q || !list) { el.hidden = true; el.innerHTML = ''; return; }
        var rows = list.filter(function (e) { return matches(q, e.name + ' ' + e.code + ' ' + (e.email || '')); }).slice(0, 8);
        el.hidden = false;
        el.innerHTML = rows.length ? rows.map(function (e) {
            return '<div class="combo-opt" role="option" data-action="asg-pick-emp" data-id="' + e.id + '">' + avatar(e.name) +
                '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + markMatch(e.name, q) + ' <span class="mono small muted">' + markMatch(e.code, q) + '</span></div>' +
                '<div class="small muted ellipsis">' + esc(e.designation || e.levelName || '') + '</div></div>' + (e.effectivePolicyId !== undefined ? chip(e.effectivePolicyId, 'No policy') : '') + '</div>';
        }).join('') : '<div class="small muted" style="padding:12px">No employee in this selection matches “' + esc(q) + '”.</div>';
    }
    function comboOverrides(cid) { return Object.keys(S.combo).filter(function (k) { return S.combo[k].corporateId === cid && direct('Combo', +k); }).length; }
    // ---------------- employees tab

    function renderEmployeesTab(cid) {
        var c = S.c[cid];
        if (!S.emp || S.emp.corpId !== cid) {
            S.emp = { corpId: cid, q: S.pendingEmpQ || '', departmentId: '', levelId: '', source: '', page: 1, pageSize: 25, data: null, sel: {}, all: false, seq: 0 };
        }
        S.pendingEmpQ = null;
        var e = S.emp;
        var el = document.getElementById('corp-tab');
        // Level choices follow the department: one department's levels, or every level grouped by department.
        var levelOptions = function () {
            var depts = e.departmentId ? c.departments.filter(function (d) { return String(d.id) === String(e.departmentId); }) : c.departments;
            return '<option value="">All levels</option>' + depts.map(function (d) {
                var opts = d.levels.map(function (l) { return '<option value="' + l.id + '"' + (String(e.levelId) === String(l.id) ? ' selected' : '') + '>' + esc(l.name) + '</option>'; }).join('');
                return e.departmentId ? opts : '<optgroup label="' + esc(d.name) + '">' + opts + '</optgroup>';
            }).join('');
        };
        el.innerHTML = '<div class="card"><div class="card-head" style="flex-wrap:wrap;gap:10px">' +
            '<div class="input-icon grow" style="min-width:200px;max-width:340px">' + icon('search') + '<input class="input" id="emp-q" placeholder="Search name, code or email…" value="' + esc(e.q) + '"/></div>' +
            '<select class="select" id="emp-dept" style="width:auto;min-width:170px" aria-label="Hierarchy"><option value="">All hierarchies</option>' + c.departments.map(function (d) {
                return '<option value="' + d.id + '"' + (String(e.departmentId) === String(d.id) ? ' selected' : '') + '>' + esc(d.name) + '</option>';
            }).join('') + '</select>' +
            '<select class="select" id="emp-level" style="width:auto;min-width:170px" aria-label="Level">' + levelOptions() + '</select>' +
            '<select class="select" id="emp-source" style="width:auto;min-width:170px" aria-label="Policy source">' + [['', 'Any policy source'], ['Employee', 'Employee overrides'], ['Combo', 'From hierarchy'], ['Corporate', 'From corporate'], ['Group', 'From group'], ['None', 'Not covered']].map(function (o) {
                return '<option value="' + o[0] + '"' + (e.source === o[0] ? ' selected' : '') + '>' + o[1] + '</option>';
            }).join('') + '</select></div>' +
            '<div id="emp-table"><div class="loading-screen" style="padding:60px"><div class="spinner"></div></div></div></div><div id="emp-bulk"></div>';

        var reload = function () { e.page = 1; e.sel = {}; e.all = false; loadEmployees(); };
        document.getElementById('emp-q').addEventListener('input', debounce(function (ev) { e.q = ev.target.value; reload(); }, 220));
        document.getElementById('emp-dept').addEventListener('change', function (ev) {
            e.departmentId = ev.target.value;
            if (e.levelId && S.lv[e.levelId] && e.departmentId && String(S.lv[e.levelId].dept.id) !== String(e.departmentId)) e.levelId = '';
            document.getElementById('emp-level').innerHTML = levelOptions();
            reload();
        });
        document.getElementById('emp-level').addEventListener('change', function (ev) { e.levelId = ev.target.value; reload(); });
        document.getElementById('emp-source').addEventListener('change', function (ev) { e.source = ev.target.value; reload(); });
        loadEmployees();
    }

    /** The employee list only loads once there is something to look for: a search, a filter, or "Show all". */
    function empHasCriteria(e) { return !!((e.q && e.q.trim()) || e.departmentId || e.levelId || e.source || e.browse); }

    function loadEmployees() {
        var e = S.emp, seq = ++e.seq;
        if (!empHasCriteria(e)) {
            e.data = null; e.sel = {}; e.all = false;
            var el = document.getElementById('emp-table');
            var c = S.c[e.corpId];
            if (el) el.innerHTML = emptyState('search', 'Search for employees',
                'Type a name, employee code or email, or pick a hierarchy, level or policy source above.',
                '<button class="btn btn-sm" style="margin-top:14px" data-action="emp-browse">' + icon('users') + 'Show all ' + (c ? fmt(c.employeeCount) + ' ' : '') + 'employees</button>');
            renderEmpBulk();
            var qi = document.getElementById('emp-q'); if (qi && document.activeElement !== qi) qi.focus();
            return;
        }
        var tbl = document.getElementById('emp-table');
        if (tbl && !e.data) tbl.innerHTML = '<div class="loading-screen" style="padding:60px"><div class="spinner"></div></div>';
        api('Employees?' + qs({ corporateId: e.corpId, q: e.q, departmentId: e.departmentId, levelId: e.levelId, source: e.source, page: e.page, pageSize: e.pageSize })).then(function (d) {
            if (seq !== e.seq || S.emp !== e) return;
            e.data = d; e.page = d.page;
            renderEmpTable();
        }).catch(function (err) { toast(err.message, 'err'); });
    }

    function renderEmpTable() {
        var e = S.emp, d = e.data, el = document.getElementById('emp-table');
        if (!el || !d) return;
        if (!d.items.length) {
            el.innerHTML = emptyState('users', 'No employees found', 'Try clearing the search or filters.');
            renderEmpBulk();
            return;
        }
        var pageAll = d.items.every(function (x) { return e.sel[x.id]; });
        var banner = '';
        if (e.all) banner = '<div class="select-all-banner">All <b>' + fmt(d.total) + '</b> matching employees are selected. <button data-action="emp-clear">Clear selection</button></div>';
        else if (pageAll && d.total > d.items.length) banner = '<div class="select-all-banner">All ' + d.items.length + ' on this page are selected. <button data-action="emp-all">Select all ' + fmt(d.total) + ' matching employees</button></div>';

        var html = banner + '<div class="table-wrap"><table class="tbl"><thead><tr><th class="chk"><input type="checkbox" data-action="emp-page"' + (pageAll || e.all ? ' checked' : '') + ' aria-label="Select page"/></th><th>Employee</th><th class="hide-sm">Code</th><th class="hide-sm">Hierarchy · Level</th><th>Effective policy</th><th>Override</th></tr></thead><tbody>' +
            d.items.map(function (x) {
                var s = e.all || e.sel[x.id];
                return '<tr class="' + (s ? 'sel' : '') + '"><td class="chk"><input type="checkbox" data-action="emp-sel" data-id="' + x.id + '"' + (s ? ' checked' : '') + (e.all ? ' disabled' : '') + '/></td>' +
                    '<td><div class="row">' + avatar(x.name) + '<div style="min-width:0"><div class="cell-main ellipsis">' + esc(x.name) + '</div><div class="cell-sub ellipsis">' + esc(x.email) + '</div></div></div></td>' +
                    '<td class="hide-sm mono small">' + esc(x.code) + '</td>' +
                    '<td class="hide-sm"><div class="small strong ellipsis">' + esc(x.departmentName || '') + '</div><span class="badge">' + esc(x.levelName) + '</span></td>' +
                    '<td>' + effCell({ policyId: x.effectivePolicyId, source: x.source }) + '</td>' +
                    '<td>' + pickerBtn('data-action="pick" data-scope="Employee" data-id="' + x.id + '" data-level="' + x.levelId + '"', x.directPolicyId, x.inheritedPolicyId !== undefined ? x.inheritedPolicyId : levelEff(x.levelId).policyId, true) + '</td></tr>';
            }).join('') + '</tbody></table></div>' +
            '<div class="pager"><span class="small muted">Showing <b>' + fmt((d.page - 1) * d.pageSize + 1) + '–' + fmt((d.page - 1) * d.pageSize + d.items.length) + '</b> of <b>' + fmt(d.total) + '</b></span>' +
            '<div class="row"><select class="select" id="emp-size" style="width:auto;height:32px">' + [25, 50, 100].map(function (n) { return '<option' + (n === d.pageSize ? ' selected' : '') + '>' + n + '</option>'; }).join('') + '</select>' +
            '<button class="btn btn-sm" data-action="emp-pg" data-v="' + (d.page - 1) + '"' + (d.page <= 1 ? ' disabled' : '') + '>' + icon('chevronLeft') + '</button>' +
            '<span class="small mono">' + d.page + ' / ' + d.pages + '</span>' +
            '<button class="btn btn-sm" data-action="emp-pg" data-v="' + (d.page + 1) + '"' + (d.page >= d.pages ? ' disabled' : '') + '>' + icon('chevronRight') + '</button></div></div>';
        el.innerHTML = html;
        document.getElementById('emp-size').addEventListener('change', function (ev) { e.pageSize = +ev.target.value; e.page = 1; loadEmployees(); });
        renderEmpBulk();
    }

    function empSelCount() {
        var e = S.emp;
        return e.all ? e.data.total : Object.keys(e.sel).length;
    }

    function renderEmpBulk() {
        var el = document.getElementById('emp-bulk');
        if (!el) return;
        var n = S.emp && S.emp.data ? empSelCount() : 0;
        el.innerHTML = n ? '<div class="bulk-bar"><b>' + plural(n, 'employee') + ' selected</b><span class="grow"></span>' +
            '<button class="btn btn-sm btn-primary" data-action="emp-bulk-assign">' + icon('shield') + 'Assign policy</button>' +
            '<button class="btn btn-sm" data-action="emp-bulk-inherit">' + icon('inherit') + 'Clear overrides</button>' +
            '<button class="btn btn-sm" data-action="emp-clear" aria-label="Clear selection">' + icon('x') + '</button></div>' : '';
    }

    function bulkEmployees(policyId) {
        var e = S.emp, n = empSelCount();
        var p = policyId ? S.p[policyId] : null;
        var run = function () {
            var req = e.all
                ? api('AssignEmployeesByFilter', { corporateId: e.corpId, departmentId: e.departmentId || null, levelId: e.levelId || null, q: e.q, source: e.source, policyId: policyId })
                : api('Assign', { scope: 'Employee', targetIds: Object.keys(e.sel).map(Number), policyId: policyId });
            return req.then(function (r) {
                toast(p ? '“' + p.name + '” assigned to ' + plural(r.count, 'employee') : 'Cleared overrides for ' + plural(r.count, 'employee'));
                e.sel = {}; e.all = false;
                return refresh();
            }).catch(function (err) { toast(err.message, 'err'); });
        };
        if (n > 50) {
            return confirmBox({
                title: p ? 'Assign to ' + plural(n, 'employee') + '?' : 'Clear ' + plural(n, 'override') + '?',
                html: p ? 'Each selected employee will get <b>' + esc(p.name) + '</b> as a personal override, replacing any existing override.' : 'Selected employees will inherit their policy from their level, hierarchy, corporate or group again.',
                ok: p ? 'Assign policy' : 'Clear overrides', icon: 'users'
            }).then(function (ok) { if (ok) run(); });
        }
        return run();
    }

    // ---------------- assignment actions

    function assign(scope, ids, policyId, label) {
        return api('Assign', { scope: scope, targetIds: ids, policyId: policyId }).then(function () {
            var p = policyId ? S.p[policyId] : null;
            toast(p ? '“' + p.name + '” assigned to ' + label : label + ' now inherits its policy');
            return refresh();
        }).catch(function (e) { toast(e.message, 'err'); });
    }

    function targetLabel(scope, id) {
        if (scope === 'Group') return S.g[id].name;
        if (scope === 'Corporate') return S.c[id].name;
        if (scope === 'Department') return S.dp[id].corp.name + ' › ' + S.dp[id].dept.name;
        if (scope === 'Level') return S.lv[id].corp.name + ' › ' + levelPath(id);
        if (scope === 'Combo') return S.c[S.combo[id].corporateId].name + ' › ' + comboLabel(S.combo[id]);
        var row = S.emp && S.emp.data && S.emp.data.items.filter(function (x) { return x.id === id; })[0];
        return row ? row.name : S.people && S.people[id] ? S.people[id].name : 'employee';
    }

    function openPicker(btn) {
        var scope = btn.getAttribute('data-scope'), id = +btn.getAttribute('data-id');
        var cur, inherited, inheritLabel;
        if (scope === 'Group') { cur = direct('Group', id); inherited = null; inheritLabel = 'No group policy'; }
        else if (scope === 'Corporate') { cur = direct('Corporate', id); inherited = direct('Group', S.c[id].groupId); inheritLabel = 'Inherit from group'; }
        else if (scope === 'Department') { cur = direct('Department', id); inherited = corpEff(S.dp[id].corp.id).policyId; inheritLabel = 'Inherit from corporate'; }
        else if (scope === 'Level') { cur = direct('Level', id); inherited = deptEff(S.lv[id].dept.id).policyId; inheritLabel = 'Inherit from ' + S.lv[id].dept.name; }
        else if (scope === 'Combo') { var ci = comboInherited(id); cur = direct('Combo', id); inherited = ci.policyId; inheritLabel = 'Inherit from ' + (ci.label || 'corporate'); }
        else {
            var row = (S.emp && S.emp.data && S.emp.data.items.filter(function (x) { return x.id === id; })[0]) ||
                (S.asgH && S.asgH.empRow && S.asgH.empRow.id === id ? S.asgH.empRow : null);
            cur = row.directPolicyId; inherited = row.inheritedPolicyId !== undefined ? row.inheritedPolicyId : levelEff(row.levelId).policyId; inheritLabel = 'Inherit (no override)';
        }
        var items = policyItems(inheritLabel, inherited, cur);
        if (scope === 'Group') { items[0].icon = 'ban'; items[0].sub = 'Corporates then have nothing to inherit'; }
        openPop(btn, items, function (v) {
            if (v === 'new') return openEditor(null, 0);
            var pid = v === 'inherit' ? null : v;
            if (pid === cur) return;
            assign(scope, [id], pid, targetLabel(scope, id));
        }, { width: 300 });
    }

    // ================================================================== COMMON RIGHTS

    // Rights scopes, broadest first. Each inherits from the one before it: Employee › Hierarchy › Corporate › Group.
    // Hierarchy is a combination of values from the hierarchy dropdowns (Location, Department, Job band, Cost
    // center — each ALL or one value); the levels are those values, so there is no separate Level tab.
    var R_SCOPES = [
        { t: 'g', scope: 'Group', label: 'Group', ic: 'group' },
        { t: 'c', scope: 'Corporate', label: 'Corporate', ic: 'building' },
        { t: 'x', scope: 'Combo', label: 'Hierarchy', ic: 'grid' },
        { t: 'e', scope: 'Employee', label: 'Employee', ic: 'user' }
    ];
    function rIsLower(scope) { return scope === 'Department' || scope === 'Level' || scope === 'Employee' || scope === 'Combo'; }
    /** Can this right be set at the current scope? Below the corporate only "Corporate / Level / Employee" rights. */
    function rEditable(def) { return !rIsLower(S.r.scope) || def.allowsExceptions; }
    function rTargetName(r) {
        if (r.scope === 'Group') return S.g[r.id].name;
        if (r.scope === 'Corporate') return S.c[r.id].name;
        if (r.scope === 'Department') return S.dp[r.id].corp.name + ' › ' + S.dp[r.id].dept.name;
        if (r.scope === 'Level') return S.lv[r.id].corp.name + ' › ' + levelPath(r.id);
        if (r.scope === 'Combo') return S.c[S.combo[r.id].corporateId].name + ' › ' + comboLabel(S.combo[r.id]);
        var e = r.data && r.data.context && r.data.context.employee;
        return e ? e.name + ' (' + e.code + ')' : 'Employee';
    }

    function renderRights() {
        var parts = S.route.parts;
        var type = parts[1], id = parts[2] ? +parts[2] : null, via = null;
        // Hierarchy › Specific employee: #/rights/x/{combination or 0}/e/{employee}
        if (type === 'x' && parts[3] === 'e' && parts[4]) { via = id || 0; id = +parts[4]; }
        var def = R_SCOPES.filter(function (x) { return x.t === type; })[0];
        var ok = def && (type === 'g' ? S.g[id] : type === 'c' ? S.c[id] : type === 'x' ? (via !== null ? (!via || S.combo[via]) : (!id || S.combo[id])) : true);
        if (!ok) {
            location.replace('#/rights/g/' + S.boot.groups.slice().sort(byName)[0].id);
            return;
        }
        var scope = via !== null ? 'Employee' : def.scope;
        if (via !== null) S.rMode = 'emp';
        S.rctx = S.rctx || {};
        if (via) S.rctx = { corpId: S.combo[via].corporateId, pick: comboPick(S.combo[via]) };
        // Where we are in the hierarchy (used by the pickers and when switching scope).
        if (scope === 'Corporate') S.rctx = { corpId: id };
        else if (scope === 'Department') S.rctx = { corpId: S.dp[id].corp.id, deptId: id };
        else if (scope === 'Level') S.rctx = { corpId: S.lv[id].corp.id, deptId: S.lv[id].dept.id, levelId: id };
        else if (scope === 'Combo' && id) S.rctx = { corpId: S.combo[id].corporateId, pick: comboPick(S.combo[id]) };
        else if (scope === 'Group') S.rctx = { groupId: id };

        if (!S.r || S.r.scope !== scope || S.r.id !== id || S.r.via !== via) {
            var keep = S.r || {};
            // tab / cat: the Master Menu tab and submenu on screen (kept when moving to another group, corporate...).
            S.r = { scope: scope, id: id, via: via, data: null, pending: {}, pendingSet: {}, q: keep.q || '', filter: 'all', tab: keep.tab || null, cat: keep.cat || null, empQ: '', empResults: null, empSeq: 0 };
        }
        var r = S.r;
        S.rHash = location.hash;   // where #/m/<module> comes back to
        // Opened from the Overview's Rights mapping (Edit): show the submenu that has that right (its product tab first).
        if (S.rJump) { rJumpTo(r, S.rJump); r.q = ''; S.rJump = null; }
        var rTitle = (rModule() || { name: 'General Rights' }).name;
        setCrumbs([{ label: rTitle, href: '#/rights' }, { label: id ? (scope === 'Employee' ? 'Employee' : rTargetName(r)) : scope === 'Combo' ? 'Hierarchy' : 'Employee' }]);

        VIEW.innerHTML = '' +   // no page title: the breadcrumb names the screen
            '<div class="card scope-bar r-scope-bar">' +
            '<div class="seg r-scopes">' + R_SCOPES.map(function (x) {
                return '<button type="button" class="' + ((via !== null ? 'Combo' : scope) === x.scope ? 'on' : '') + '" data-action="r-scope" data-v="' + x.scope + '">' + icon(x.ic) + x.label + '</button>';
            }).join('') + '</div>' +
            '<div class="r-targets r-targets-inline" id="r-targets-top"></div>' +
            '<div class="scope-stats" id="r-stats" style="display:none"></div>' +   // on / off / overrides counts: not shown
            '<button class="icon-btn" data-action="r-more" aria-label="More actions">' + svg('more') + '</button>' +
            '<div class="r-targets" id="r-targets"></div></div>' +
            '<div id="r-body"><div class="loading-screen"><div class="spinner"></div></div></div><div id="r-save"></div>';
        renderRightsTargets();

        if (scope === 'Employee' && !id) {
            document.getElementById('r-body').innerHTML = '<div class="card">' + emptyState('user', 'Choose an employee', 'Search for an employee above (name or employee ID) to see and set their rights.') + '</div>';
            var eq = document.getElementById('r-emp-q'); if (eq) eq.focus();
            return;
        }
        if (scope === 'Combo' && S.rMode === 'emp') {
            document.getElementById('r-body').innerHTML = '<div class="card">' + emptyState('user', 'Choose an employee',
                'Pick the person from the Employee list above to see and set rights just for them. Their own rights win over the hierarchy’s.') + '</div>';
            return;
        }
        if (scope === 'Combo' && !id) {
            document.getElementById('r-body').innerHTML = '<div class="card">' + emptyState('grid', 'Choose the hierarchy',
                'Pick a value in one or more hierarchies above (leave the others at ALL) to see and set the rights for everyone who matches.') + '</div>';
            return;
        }
        if (r.data) { renderRightsBody(); return; }
        api('Rights?' + qs({ scope: scope, id: id })).then(function (d) {
            if (S.r !== r) return;
            r.data = d;
            if (d.context) S.rctx = {
                corpId: d.context.corporateId, deptId: d.context.departmentId, levelId: d.context.levelId,
                empId: d.context.employee ? d.context.employee.id : null,
                pick: d.context.comboId && S.combo[d.context.comboId] ? comboPick(S.combo[d.context.comboId]) : (S.rctx && S.rctx.pick) || {}
            };
            if (scope === 'Employee') {
                setCrumbs([{ label: rTitle, href: '#/rights' }, { label: rTargetName(r) }]);
                renderRightsTargets();
            }
            renderRightsBody();
        }).catch(function (e) {
            var body = document.getElementById('r-body');
            if (body && S.r === r) body.innerHTML = '<div class="card">' + emptyState('alert', 'Could not load these rights', e.message,
                '<button class="btn" style="margin-top:14px" data-action="r-retry">' + icon('reset') + 'Try again</button>') + '</div>';
        });
    }

    /** The "where" pickers under the scope switch: group / corporate, then hierarchy, level and employee for the lower scopes. */
    /** The pickers above the rights: the Group or Corporate picker on the scope tabs' line, the others (hierarchies, employee) on the row below. */
    function renderRightsTargets() {
        renderRightsTargetsIn();
        var el = document.getElementById('r-targets'), top = document.getElementById('r-targets-top');
        if (!el || !top) return;
        top.innerHTML = '';
        // Moved, not copied, so their listeners stay. Group / Corporate: the picker. Employee: the corporate and the employee search.
        // Hierarchy: the corporate and the All employees / Specific employee choice; the hierarchy dropdowns stay on the row below.
        var scope = S.r && S.r.scope, kids = [].slice.call(el.children), lift;
        if (scope === 'Employee') lift = kids.filter(function (k) { return k.classList.contains('r-target'); });
        else {
            lift = kids[0] && kids[0].classList.contains('r-target') ? [kids[0]] : [];
            var mode = el.querySelector(':scope > .hier-mode');
            if (mode && lift.length) lift.push(mode);
        }
        lift.forEach(function (k) { top.appendChild(k); });
    }

    function renderRightsTargetsIn() {
        var r = S.r, el = document.getElementById('r-targets');
        if (!el) return;
        var mini = function (name) { return avatar(name, 'sq').replace('class="avatar sq"', 'class="avatar sq" style="width:24px;height:24px;font-size:10px;border-radius:6px;--av:' + colorFor(name) + '"'); };
        var pickBtn = function (action, name, sub) {
            return '<button type="button" class="picker-btn" data-action="' + action + '">' + mini(name) + '<span class="grow" style="min-width:0"><div class="strong ellipsis">' + esc(name) + '</div></span>' +
                (sub ? '<span class="small muted hide-sm">' + esc(sub) + '</span>' : '') + '<span class="caret">' + svg('chevronDown') + '</span></button>';
        };
        var field = function (label, ic, inner) { return '<div class="r-target"><span class="r-target-label">' + icon(ic) + label + '</span>' + inner + '</div>'; };

        if (r.scope === 'Group') { el.innerHTML = field('Group', 'group', pickBtn('r-target', S.g[r.id].name, '')); return; }
        if (r.scope === 'Corporate') { el.innerHTML = field('Corporate', 'building', pickBtn('r-target', S.c[r.id].name, S.g[S.c[r.id].groupId].name)); return; }

        var ctx = S.rctx || {};
        if (!ctx.corpId || !S.c[ctx.corpId]) {
            var g0 = S.boot.groups.slice().sort(byName).filter(function (g) { return corpsOf(g.id).length; })[0];
            ctx.corpId = g0 ? corpsOf(g0.id)[0].id : null;
            S.rctx = ctx;
        }
        var c = S.c[ctx.corpId];
        if (!c) { el.innerHTML = '<div class="small muted">No corporates yet.</div>'; return; }
        var corpField = field('Corporate', 'building', pickBtn('r-corp-pick', c.name, S.g[c.groupId].name));

        // Hierarchy: one dropdown per hierarchy (Location, Department, Job band, Cost center), each ALL or one of
        // its values (the levels). Changing one loads the rights of that combination straight away.
        if (r.scope === 'Combo' || r.via != null) {
            var pick = ctx.pick = ctx.pick || {}, rcid = c.id;
            var rsel = hierPick(c, pick, 'data-hier', function () { if (S.r && (S.r.scope === 'Combo' || S.r.via != null) && S.rctx && S.rctx.corpId === rcid) renderRightsTargets(); });
            var rn = rsel.count, rwhat = hierWhat(c, pick);
            var empPick = '';
            if (S.rMode === 'emp') {
                // Searched on the server within the selection, 30 at a time (scroll for more): no full list in the browser.
                var curEmp = r.via != null && S.people[r.id];
                empPick = '<div class="r-hier-field r-emp-pick"><label class="r-target-label" for="r-hemp">' + icon('user') + 'Employee' + (rn != null ? ' · ' + fmt(rn) + ' in ' + esc(rwhat) : '') + '</label>' +
                    '<div class="combo"><div class="input-icon">' + icon('search') + '<input class="input' + (r.via != null ? ' picked' : '') + '" id="r-hemp" type="text" autocomplete="off" spellcheck="false" role="combobox" aria-expanded="false" placeholder="Search name or employee ID…" value="' +
                    esc(curEmp ? curEmp.name + ' · ' + curEmp.code : '') + '"/></div><div class="combo-list" id="r-hemp-list" role="listbox" hidden></div></div></div>';
            }
            el.innerHTML = corpField + rsel.html + hierModeSwitch('r-hmode', S.rMode, rn, rwhat) + empPick;
            var ein = document.getElementById('r-hemp');
            if (ein) dirCombo({
                input: ein, list: document.getElementById('r-hemp-list'),
                fetch: function (q, next) { return hierEmpPage(c, pick, q, next, 30); },
                row: function (e, q) {
                    return avatar(e.name) + '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + markMatch(e.name, q) + ' <span class="mono small muted">' + markMatch(e.code || '', q) + '</span></div>' +
                        '<div class="small muted ellipsis">' + esc(e.designation || '') + '</div></div>';
                },
                label: function () { var p = r.via != null && S.people[r.id]; return p ? p.name + ' · ' + p.code : ''; },
                pick: function (e) {
                    var cid = r.via != null ? r.via : (r.scope === 'Combo' && r.id) || 0;
                    location.hash = '#/rights/x/' + cid + '/e/' + e.id;
                }
            });
            [].forEach.call(el.querySelectorAll('select[data-hier]'), function (s) {
                s.addEventListener('change', function () {
                    var p = S.rctx.pick = S.rctx.pick || {};
                    p[s.getAttribute('data-hier')] = s.value ? +s.value : null;
                    hierSettle(c, p).then(rHierGo);
                });
            });
            return;
        }

        var dept = ctx.deptId && S.dp[ctx.deptId] ? S.dp[ctx.deptId].dept : null;
        var isEmp = r.scope === 'Employee';
        if (isEmp) {
            // Search the corporate's employees by name or employee ID.
            var who = r.data && r.data.context && r.data.context.employee;
            el.innerHTML = corpField + field('Employee', 'user', '<div class="combo r-emp-combo"><div class="input-icon">' + icon('search') +
                '<input class="input" id="r-emp-q" type="text" autocomplete="off" placeholder="' + (who ? esc(who.name + ' · ' + who.code) + ' — search another…' : 'Search name or employee ID…') + '" value="' + esc(r.empQ || '') + '"/></div>' +
                '<div class="combo-list" id="r-emp-results" hidden></div></div>');
            var eq2 = document.getElementById('r-emp-q');
            eq2.addEventListener('input', function () { r.empQ = eq2.value; r.empResults = null; renderRightsEmpResults(); rEmpSearch(); });
            eq2.addEventListener('focus', function () { renderRightsEmpResults(); });
            eq2.addEventListener('blur', function () { setTimeout(function () { var l = document.getElementById('r-emp-results'); if (l && document.activeElement !== eq2) l.hidden = true; }, 150); });
            document.getElementById('r-emp-results').addEventListener('mousedown', function (ev) { ev.preventDefault(); });
            return;
        }

        var deptSel = '<select class="select" id="r-dept" aria-label="Hierarchy">' + (isEmp ? '<option value="">All hierarchies</option>' : '') + c.departments.map(function (d) {
            return '<option value="' + d.id + '"' + (dept && dept.id === d.id ? ' selected' : '') + '>' + esc(d.name) + ' · ' + plural(d.employeeCount, 'employee') + '</option>';
        }).join('') + '</select>';
        var levelSel = '';
        if (r.scope === 'Level' || isEmp) {
            var levels = dept ? dept.levels : [];
            levelSel = field('Level', 'level', '<select class="select" id="r-level" aria-label="Level"' + (dept ? '' : ' disabled') + '>' +
                (dept ? (isEmp ? '<option value="">All levels</option>' : '') + levels.map(function (l) {
                    return '<option value="' + l.id + '"' + (ctx.levelId === l.id ? ' selected' : '') + '>' + esc(l.name) + ' · ' + plural(l.employeeCount, 'employee') + '</option>';
                }).join('') : '<option value="">Choose a hierarchy first</option>') + '</select>');
        }
        var empBox = '';
        if (isEmp) {
            var cur = r.data && r.data.context && r.data.context.employee;
            empBox = field('Employee', 'user', '<div class="combo r-emp-combo"><div class="input-icon">' + icon('search') +
                '<input class="input" id="r-emp-q" type="text" autocomplete="off" placeholder="' + (cur ? esc(cur.name + ' · ' + cur.code) + ' — search another…' : 'Search name or employee ID…') + '" value="' + esc(r.empQ || '') + '"/></div>' +
                '<div class="combo-list" id="r-emp-results" hidden></div></div>');
        }
        el.innerHTML = field('Corporate', 'building', pickBtn('r-corp-pick', c.name, S.g[c.groupId].name)) + field('Hierarchy', 'grid', deptSel) + levelSel + empBox;

        document.getElementById('r-dept').addEventListener('change', function (e) {
            var v = e.target.value ? +e.target.value : null;
            S.rctx = { corpId: c.id, deptId: v, levelId: null };
            if (r.scope === 'Department' && v) location.hash = '#/rights/d/' + v;
            else if (r.scope === 'Level' && v) location.hash = '#/rights/l/' + S.dp[v].dept.levels[0].id;
            else { r.empResults = null; renderRightsTargets(); rEmpSearch(); }
        });
        var ls = document.getElementById('r-level');
        if (ls) ls.addEventListener('change', function (e) {
            var v = e.target.value ? +e.target.value : null;
            S.rctx.levelId = v;
            if (r.scope === 'Level' && v) location.hash = '#/rights/l/' + v;
            else { r.empResults = null; rEmpSearch(); }
        });
        var q = document.getElementById('r-emp-q');
        if (q) {
            q.addEventListener('input', function () { r.empQ = q.value; r.empResults = null; renderRightsEmpResults(); rEmpSearch(); });
            q.addEventListener('focus', function () { renderRightsEmpResults(); });
            q.addEventListener('blur', function () { setTimeout(function () { var l = document.getElementById('r-emp-results'); if (l && document.activeElement !== q) l.hidden = true; }, 150); });
            document.getElementById('r-emp-results').addEventListener('mousedown', function (ev) { ev.preventDefault(); });
        }
    }

    /**
     * General Rights › Hierarchy: a dropdown changed. Opens the rights of the chosen combination (created on the
     * server the first time); with everything at ALL it shows the dropdowns only. Unsaved switches are asked about first.
     */
    function rHierGo() {
        var r = S.r, ctx = S.rctx || {}, hc = S.c[ctx.corpId];
        if (!hc) return;
        var my = S.rHierSeq = (S.rHierSeq || 0) + 1;   // only the latest change counts
        var go = function () {
            var vals = hc.departments.map(function (h) { return (ctx.pick || {})[h.id]; }).filter(Boolean);
            if (my !== S.rHierSeq) return;
            if (r) { r.pending = {}; r.pendingSet = {}; }
            if (!vals.length) {
                if (location.hash === '#/rights/x') { S.r = null; renderRights(); } else location.hash = '#/rights/x';
                return;
            }
            api('Combo', { corporateId: hc.id, values: vals }).then(function (x) {
                apComboAdd(null, x);
                if (my !== S.rHierSeq) return;
                toast(plural(x.employeeCount, 'employee') + ' match ' + x.label);
                if (location.hash === '#/rights/x/' + x.id) renderRightsTargets(); else location.hash = '#/rights/x/' + x.id;
            }).catch(function (err) { toast(err.message, 'err'); });
        };
        if (!rightsDirty()) return go();
        confirmBox({ title: 'Discard unsaved changes?', html: 'You have ' + plural(Object.keys(r.pending).length, 'unsaved right change') + ' for this hierarchy. Choosing another will discard them.', ok: 'Discard and continue', danger: true })
            .then(function (ok) {
                if (ok) return go();
                var rc = r && (r.via != null ? r.via : r.id);
                S.rctx.pick = rc && S.combo[rc] ? comboPick(S.combo[rc]) : {};
                renderRightsTargets();
            });
    }

    var rEmpSearch = debounce(function () {
        var r = S.r;
        if (!r || r.scope !== 'Employee' || (r.empQ || '').trim().length < 2) return;
        var my = ++r.empSeq, ctx = S.rctx || {};
        api('Employees?' + qs({ corporateId: ctx.corpId, departmentId: ctx.deptId || '', levelId: ctx.levelId || '', q: r.empQ.trim(), pageSize: 10 })).then(function (res) {
            if (S.r !== r || my !== r.empSeq) return;
            r.empResults = res.items;
            renderRightsEmpResults();
        }).catch(function (e) { toast(e.message, 'err'); });
    }, 220);

    function renderRightsEmpResults() {
        var r = S.r, el = document.getElementById('r-emp-results'), q = document.getElementById('r-emp-q');
        if (!el) return;
        var show = (r.empQ || '').trim().length >= 2 && document.activeElement === q;
        el.hidden = !show;
        if (!show) return;
        if (!r.empResults) { el.innerHTML = apSearching(); return; }
        el.innerHTML = r.empResults.length ? r.empResults.map(function (e) {
            return '<div class="combo-opt" data-action="r-emp-pick" data-id="' + e.id + '">' + avatar(e.name) + '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + markMatch(e.name, r.empQ) + ' <span class="mono small muted">' + markMatch(e.code, r.empQ) + '</span></div>' +
                '<div class="cell-sub ellipsis">' + esc((e.departmentName ? e.departmentName + ' › ' : '') + (e.levelName || '')) + '</div></div></div>';
        }).join('') : '<div class="small muted" style="padding:12px">No employee matches “' + esc(r.empQ.trim()) + '”.</div>';
    }

    /**
     * No scope starts blank: an employee gets what is mapped above (level › hierarchy › corporate › group) and shows
     * it as inherited; changing a switch or its settings there makes an employee-specific override.
     */
    function rBlankScope() { return false; }
    function rightOriginal(key) {
        var r = S.r, d = r.data;
        if (r.scope === 'Group') return { on: !!d.values[key], override: false };
        if (Object.prototype.hasOwnProperty.call(d.values, key)) return { on: !!d.values[key], override: true };
        return { on: rBlankScope() ? false : !!d.inherited[key], override: false };
    }
    function rightState(key) {
        var r = S.r;
        if (Object.prototype.hasOwnProperty.call(r.pending, key)) {
            var pv = r.pending[key];
            if (pv === null) return { on: rBlankScope() ? false : !!r.data.inherited[key], override: false, dirty: true };
            return { on: pv, override: r.scope !== 'Group', dirty: true };
        }
        var o = rightOriginal(key);
        o.dirty = false;
        // Changing a right's settings makes it an override here (settings are saved with the switch).
        if (r.pendingSet && r.pendingSet[key]) { o.dirty = true; o.override = r.scope !== 'Group'; }
        return o;
    }

    // ---- settings of rights that have fields (the approval options: hours, escalate to…)

    /** The settings shown for a right: unsaved edits, else this scope's own, else the ones inherited from above. */
    function rightSettings(key) {
        var r = S.r, rs = r.data.rightSettings || { own: {}, inherited: {} };
        var own = rs.own || {}, inh = rs.inherited || {};
        if (r.pendingSet[key]) return r.pendingSet[key];
        if (r.pending[key] !== null && Object.prototype.hasOwnProperty.call(own, key)) return own[key];
        if (rBlankScope()) return rBlankSettings(key);
        return inh[key] || {};
    }
    /** Every field of a right empty: boxes unticked, lists empty (other fields keep their default). */
    function rBlankSettings(key) {
        var out = {}, def = S.rights[key];
        ((def && def.fields) || []).forEach(function (f) { out[f.key] = blankFieldValue(f); });
        return out;
    }
    function blankFieldValue(f) {
        var v = fieldDefault(f);
        if (f.type === 'bool') return false;
        if (f.type === 'multi') return [];
        if (f.type === 'hotelRates') return (v || []).map(function (x) { var y = clone(x); y.on = false; return y; });
        if (f.type === 'payModes') { var p = clone(v || {}); p.modes = []; return p; }
        return v;
    }

    function settingValueText(f, v) {
        if (f.type === 'bool') return v ? 'Yes' : 'No';
        if (f.type === 'hotelRates') return (v || []).filter(function (x) { return x.on; }).map(function (x) { return hotelTypeName(x.code); }).join(', ') || '—';
        if (f.type === 'hotelTabs') return (v || []).map(function (t) { return t.name; }).join(', ') || '—';
        if (f.type === 'payModes') return ((v && v.modes) || []).join(', ') || '—';
        if (f.type === 'excludeFares' || f.type === 'rbdBlocks' || f.type === 'fareCompare' || f.type === 'fareRules') { var nr = (v || []).length; return nr ? nr + ' row' + (nr > 1 ? 's' : '') : '—'; }
        if (f.type === 'number') return fmt(Number(v)) + (f.suffix ? ' ' + f.suffix : '');
        return String(v == null || v === '' ? '—' : v);
    }

    /** Short "Label: value" chips for a right's settings. */
    function rightSettingsSummary(def, params) {
        return def.fields.filter(function (f) { return fieldVisible(f, params); }).map(function (f) {
            var v = params[f.key] === undefined ? fieldDefault(f) : params[f.key];
            return '<span class="set-chip"><span class="muted">' + esc(f.label) + ':</span> <b>' + esc(settingValueText(f, v)) + '</b></span>';
        }).join('');
    }

    /** Dialog to edit a right's settings. Resolves with the new values, or null when cancelled. */
    function rightSettingsBox(def, params, where) {
        return new Promise(function (resolve) {
            var vals = clone(params || {});
            def.fields.forEach(function (f) { if (vals[f.key] === undefined) vals[f.key] = fieldDefault(f); });
            var ov = document.createElement('div');
            ov.className = 'overlay top';
            var m = document.createElement('div');
            m.className = 'modal settings-modal';
            m.setAttribute('data-top', '1');
            m.setAttribute('role', 'dialog');
            m.setAttribute('aria-label', def.name + ' settings');
            var err = null;
            function control(f) {
                var v = vals[f.key], a = 'data-k="' + f.key + '"';
                switch (f.type) {
                    case 'number': return '<div class="input-suffix"><input class="input mono" type="number" min="0" ' + a + ' data-t="number" value="' + esc(v) + '"/>' + (f.suffix ? '<span class="suffix">' + esc(f.suffix) + '</span>' : '') + '</div>';
                    case 'select': return '<select class="select" ' + a + ' data-t="select">' + f.options.map(function (o) { return '<option' + (o === v ? ' selected' : '') + '>' + esc(o) + '</option>'; }).join('') + '</select>';
                    case 'bool': return '<label class="row" style="gap:10px;cursor:pointer;min-height:36px"><span class="switch sm primary"><input type="checkbox" ' + a + ' data-t="bool"' + (v ? ' checked' : '') + '/><span class="track"></span></span><span>' + esc(f.label) + '</span></label>';
                    default: return '<input class="input" type="text" ' + a + ' value="' + esc(v) + '" placeholder="' + esc(f.placeholder || '') + '"/>';
                }
            }
            function draw() {
                m.innerHTML = '<div class="modal-body" style="text-align:left"><h3 style="margin-top:0">' + esc(def.name) + '</h3><p class="small muted" style="margin:4px 0 16px">' + esc(def.description) + (where ? ' Applies to <b>' + esc(where) + '</b>.' : '') + '</p>' +
                    '<div class="settings-fields">' + def.fields.filter(function (f) { return fieldVisible(f, vals); }).map(function (f) {
                        return '<div class="field' + (err && err.field === f.key ? ' invalid' : '') + '">' + (f.type === 'bool' ? '' : '<span class="field-label">' + esc(f.label) + '</span>') + control(f) + '</div>';
                    }).join('') + '</div>' +
                    (err ? '<div class="rule-error" role="alert" style="margin-top:12px">' + icon('alert') + '<span>' + esc(err.msg) + '</span></div>' : '') + '</div>' +
                    '<div class="modal-foot"><button class="btn" data-r="0" type="button">Cancel</button><button class="btn btn-primary" data-r="1" type="button">' + icon('check') + 'Apply</button></div>';
            }
            function read(el) {
                var k = el.getAttribute('data-k'), t = el.getAttribute('data-t');
                vals[k] = t === 'number' ? (el.value === '' ? null : Number(el.value)) : t === 'bool' ? el.checked : el.value;
            }
            draw();
            LAYER.appendChild(ov);
            LAYER.appendChild(m);
            function done(v) { ov.remove(); m.remove(); document.removeEventListener('keydown', key, true); resolve(v); }
            function key(e) { if (e.key === 'Escape') { e.stopPropagation(); done(null); } }
            document.addEventListener('keydown', key, true);
            ov.addEventListener('click', function () { done(null); });
            m.addEventListener('input', function (e) { if (e.target.hasAttribute('data-k')) read(e.target); });
            m.addEventListener('change', function (e) {
                if (!e.target.hasAttribute('data-k')) return;
                read(e.target);
                if (e.target.getAttribute('data-t') === 'select') { draw(); }   // a select can show / hide other fields
            });
            m.addEventListener('click', function (e) {
                var b = e.target.closest('[data-r]');
                if (!b) return;
                if (b.getAttribute('data-r') === '0') return done(null);
                err = validateRule(def, { params: vals });
                if (err) { draw(); return; }
                // Keep only the fields that are showing; hidden ones go back to their defaults.
                def.fields.forEach(function (f) { if (!fieldVisible(f, vals)) vals[f.key] = fieldDefault(f); });
                done(vals);
            });
            var first = m.querySelector('[data-k]');
            if (first) first.focus();
        });
    }

    // ---- Travel Request Form (like the old product configuration): Domestic and International boxes

    // The Common "Travel Request Form" right has the approval choice; each product's right (trfAir, trfHotel…)
    // has whether it can be requested for domestic / international trips, and Air its cabin types.
    var TRF_SECTIONS = [
        { label: 'Domestic', ic: 'home', approval: 'domApproval', allow: 'domestic', cabin: 'domCabin' },
        { label: 'International', ic: 'globe', approval: 'intlApproval', allow: 'international', cabin: 'intlCabin' }
    ];

    // One Domestic / International switch in the category header decides which box every right below shows.
    var TRIPS = [{ v: 'Domestic', ic: 'home' }, { v: 'International', ic: 'globe' }];
    function curTrip() {
        if (rTripMenu()) return rTabTrip();   // product tabs: the Domestic / International menu decides
        return S.trip === 'International' ? 'International' : 'Domestic';
    }

    /** Does this right show Domestic / International boxes in place (so the header switch applies to it)? */
    function rightHasTrip(def) {
        if (!def.fields || !def.fields.length) return false;
        if (def.category === 'Travel Request Form') {
            return def.fields.some(function (f) { return TRF_SECTIONS.some(function (s) { return f.key === s.approval || f.key === s.allow || f.key === s.cabin; }); });
        }
        return rInline(def) && def.fields.some(function (f) { return f.group === 'Domestic' || f.group === 'International'; });
    }

    /** Note shown when a right has nothing for the trip type picked in the header. */
    function tripEmptyNote(other) {
        return '<div class="trip-empty">' + icon('info') + 'No ' + curTrip().toLowerCase() + ' settings for this right.' +
            (other ? ' <button type="button" class="link-btn" data-action="r-trip" data-v="' + other + '">Show ' + other.toLowerCase() + '</button>' : '') + '</div>';
    }

    /** The Domestic / International boxes of a Travel Request Form right, edited in place. Shows only the fields the right has. */
    function trfPanel(def, params, editable, on) {
        var fd = {};
        def.fields.forEach(function (f) { fd[f.key] = f; });
        var val = function (k) { return params[k] === undefined ? fieldDefault(fd[k]) : params[k]; };
        var input = function (type, field, opt, checked, disabled, label) {
            return '<label class="trf-opt' + (checked ? ' on' : '') + '"><input type="' + type + '" name="trf-' + def.key + '-' + field + '" data-action="r-trf" data-key="' + def.key + '" data-f="' + field + '" data-v="' + esc(opt) + '"' + (checked ? ' checked' : '') + (disabled ? ' disabled' : '') + '/><span>' + esc(label || opt) + '</span></label>';
        };
        var off = !(editable && on);
        var box = function (sec) {
            if (!fd[sec.approval] && !fd[sec.allow] && !fd[sec.cabin]) return '';
            var allowed = fd[sec.allow] ? !!val(sec.allow) : true;
            var html = '<fieldset class="trf-box' + (allowed ? '' : ' muted-box') + '"><legend>' + icon(sec.ic) + sec.label + '</legend>';
            if (fd[sec.allow]) html += '<div class="trf-allow">' + input('checkbox', sec.allow, 'true', allowed, off, 'Allow for ' + sec.label.toLowerCase() + ' requests') + '</div>';
            if (fd[sec.approval]) {
                var appr = val(sec.approval);
                html += '<div class="trf-approval">' + fd[sec.approval].options.map(function (o) { return input('radio', sec.approval, o, appr === o, off || !allowed); }).join('') + '</div>';
            }
            if (fd[sec.cabin]) {
                var cabs = val(sec.cabin) || [];
                html += '<div class="trf-group trf-cabin"><div class="trf-sub">Cabin type <span class="muted">' + cabs.length + '/' + fd[sec.cabin].options.length + '</span></div>' +
                    '<div class="trf-grid">' + fd[sec.cabin].options.map(function (o) { return input('checkbox', sec.cabin, o, cabs.indexOf(o) >= 0, off || !allowed); }).join('') + '</div></div>';
            }
            return html + '</fieldset>';
        };
        var label = def.key === 'travelRequestForm' ? 'The Travel Request Form' : def.name.replace(' in Travel Request Form', '');
        var trip = curTrip();
        var shown = TRF_SECTIONS.filter(function (s) { return s.label === trip; }).map(box).join('');
        var other = TRF_SECTIONS.filter(function (s) { return s.label !== trip && box(s); }).map(function (s) { return s.label; })[0];
        return '<div class="trf single' + (on ? '' : ' off') + '">' + (shown || tripEmptyNote(other)) +
            (on ? '' : '<div class="trf-off-note">' + icon('info') + esc(label) + ' is switched off here. Switch it on to use these settings.</div>') + '</div>';
    }

    /** A radio / checkbox in the Travel Request Form panel changed: keep it as an unsaved settings change. */
    function trfChange(el) {
        var r = S.r, key = el.getAttribute('data-key'), field = el.getAttribute('data-f'), opt = el.getAttribute('data-v');
        var def = S.rights[key];
        if (!def || !rEditable(def)) return;
        var cur = clone(rightSettings(key));
        def.fields.forEach(function (f) { if (cur[f.key] === undefined) cur[f.key] = fieldDefault(f); });
        var fdef = def.fields.filter(function (f) { return f.key === field; })[0];
        if (fdef.type === 'select') cur[field] = opt;
        else if (fdef.type === 'bool') cur[field] = el.checked;
        else {
            var picked = (cur[field] || []).slice(), i = picked.indexOf(opt);
            if (el.checked && i < 0) picked.push(opt);
            if (!el.checked && i >= 0) picked.splice(i, 1);
            cur[field] = fdef.options.filter(function (o) { return picked.indexOf(o) >= 0; });   // keep the catalogue order
        }
        r.pendingSet[key] = cur;
        if (r.pending[key] === null) delete r.pending[key];   // changing settings undoes a pending reset
        renderRightsBody();
    }

    // ---- Airline configuration (Air tab): settings edited in place, Domestic / International side by side

    var R_INLINE_CATS = { 'Payment mode configuration': 1, 'Balance check': 1, 'Hotel configuration': 1,'Car configuration': 1, 'Train configuration': 1, 'Bus configuration': 1, 'Airline search': 1, 'Fare types': 1, 'SSR': 1, 'Departure & fare display': 1, 'Booking actions': 1, 'Layover & stop over': 1, 'Communication & itinerary': 1 };
    var R_INLINE_KEYS = { corpApprovalType: 1, delegates: 1, printTicket: 1, ticketCopyFormat: 1, personalBookingExcludeFares: 1, theme: 1, availabilityTheme: 1, airlineTicketCopy: 1, hotelVoucher: 1, displayHotelRate: 1, bookingDisclaimer: 1 };   // single rights edited in place in a category that otherwise isn't
    // A product's copy of an "All products" right (printTicket_Air) is edited in place like the right itself.
    function rInline(def) { return !!(def.fields && def.fields.length && (R_INLINE_CATS[def.category] || R_INLINE_KEYS[def.key] || R_INLINE_KEYS[String(def.key).split('_')[0]])); }

    /** Current settings of a right with every field filled in (unsaved edits, own, inherited, else defaults). */
    function rFullSettings(key) {
        var def = S.rights[key], cur = clone(rightSettings(key));
        def.fields.forEach(function (f) { if (cur[f.key] === undefined) cur[f.key] = fieldDefault(f); });
        return cur;
    }

    /** Departure time slots of one slot length, e.g. 4 → "00 - 04", "04 - 08"... "20 - 24" (as the server builds them). */
    function timeSlotsOf(hours) {
        var h = +hours || 2, out = [], p = function (n) { return (n < 10 ? '0' : '') + n; };
        for (var s = 0; s + h <= 24; s += h) out.push(p(s) + ' - ' + p(s + h));
        return out;
    }
    /** The options a field shows now: the departure time slots follow the chosen slot length; others are fixed. */
    function fieldOptions(def, f, vals) {
        if (def.key === 'airDeptTimeFilter' && f.key === 'slots') {
            var of = timeSlotsOf(vals && vals.hours);
            return f.options.filter(function (o) { return of.indexOf(o) >= 0; });
        }
        // Approval by policy is chosen for a corporate; elsewhere it is listed only when already set.
        if (def.key === 'corpApprovalType' && f.key === 'type' && S.r && S.r.scope !== 'Corporate')
            return f.options.filter(function (o) { return o !== 'Policy based Approval' || (vals && vals.type === o); });
        return f.options;
    }

    /**
     * The hierarchy headers (level headers) the rights being edited can use: the corporate's own hierarchies, or for
     * group defaults those of every corporate in the group.
     */
    function rLevelHeaders() {
        var r = S.r || {}, corps = [];
        if (r.scope === 'Group') corps = Object.keys(S.c).map(function (k) { return S.c[k]; }).filter(function (c) { return c.groupId === r.id; });
        else {
            var cid = r.scope === 'Corporate' ? r.id : (S.rctx && S.rctx.corpId);
            if (cid != null && S.c[cid]) corps = [S.c[cid]];
        }
        var names = [];
        corps.forEach(function (c) { (c.departments || []).forEach(function (h) { if (h.name && names.indexOf(h.name) < 0) names.push(h.name); }); });
        return names;
    }

    /** One settings panel: ungrouped fields first, then a box per group (Domestic / International…). */
    function setPanel(def, params, editable, on) {
        var vals = {};
        def.fields.forEach(function (f) { vals[f.key] = params[f.key] === undefined ? fieldDefault(f) : params[f.key]; });
        var off = !(editable && on);
        var attrs = function (f) { return 'data-key="' + def.key + '" data-rf="' + f.key + '" data-t="' + f.type + '"'; };
        // "All airlines" ticked: the include / exclude list doesn't apply.
        var lockedByAll = function (f) {
            var m = /^(dom|intl)(AirlineMode|Airlines)$/.exec(f.key);
            return m ? !!vals[m[1] + 'AllAirlines'] : false;
        };
        var control = function (f) {
            var v = vals[f.key], dis = off || lockedByAll(f) ? ' disabled' : '';
            switch (f.type) {
                case 'bool':
                    return '<label class="trf-opt set-check' + (v ? ' on' : '') + '"><input type="checkbox" data-action="r-fld" ' + attrs(f) + (v ? ' checked' : '') + dis + '/><span>' + esc(f.label) + '</span></label>';
                case 'select':
                    return '<label class="set-field"><span class="trf-sub">' + esc(f.label) + '</span><select class="select" ' + attrs(f) + dis + '>' + fieldOptions(def, f, vals).map(function (o) { return '<option' + (o === v ? ' selected' : '') + '>' + esc(o) + '</option>'; }).join('') + '</select></label>';
                case 'multi':
                    var shownOpts = fieldOptions(def, f, vals);
                    var picked = (v || []).filter(function (o) { return shownOpts.indexOf(o) >= 0; });
                    return '<div class="trf-group set-multi"><div class="trf-sub">' + esc(f.label) + ' <span class="muted">' + picked.length + '/' + shownOpts.length + '</span>' +
                        (off ? '' : '<button type="button" class="link-btn" data-action="r-fld-all" data-key="' + def.key + '" data-rf="' + f.key + '" data-v="' + (picked.length === shownOpts.length ? '0' : '1') + '">' + (picked.length === shownOpts.length ? 'None' : 'All') + '</button>') + '</div>' +
                        '<div class="trf-grid">' + shownOpts.map(function (o) {
                            var c = picked.indexOf(o) >= 0;
                            return '<label class="trf-opt"><input type="checkbox" data-action="r-fld" ' + attrs(f) + ' data-v="' + esc(o) + '"' + (c ? ' checked' : '') + dis + '/><span>' + esc(o) + '</span></label>';
                        }).join('') + '</div></div>';
                case 'tags':
                    var all = lockedByAll(f);
                    return '<label class="set-field set-wide"><span class="trf-sub">' + esc(f.label) + '</span><input class="input" type="text" ' + attrs(f) + dis + ' value="' + esc(all ? 'ALL' : (v || []).join(', ')) + '" placeholder="' + esc(f.placeholder || '') + '"/></label>';
                case 'fareRules':
                    var rows = v || [];
                    return '<div class="set-field set-wide fare-rules-sum"><span class="trf-sub">' + esc(f.label) + '</span><div class="row wrap" style="gap:8px">' +
                        (rows.length ? rows.map(function (rw) { return '<span class="set-chip"><b>' + esc(rw.airlines.join(', ')) + '</b> <span class="muted">' + esc(rw.airportType) + ' · ' + esc(rw.fareTypes.concat(rw.subFareTypes).join(', ')) + '</span></span>'; }).join('') : '<span class="small muted">No airline-wise exclusions yet.</span>') +
                        '<button type="button" class="btn btn-sm" data-action="r-farerules" data-key="' + def.key + '"' + (off ? ' disabled' : '') + '>' + icon('edit') + (rows.length ? 'Edit airline-wise fares (' + rows.length + ')' : 'Set airline-wise fares') + '</button></div></div>';
                case 'levelHeader':
                    var heads = rLevelHeaders(), curHead = v || '--Select--';
                    var headOpts = ['--Select--'].concat(heads);
                    if (headOpts.indexOf(curHead) < 0) headOpts.push(curHead);   // a saved header no longer in the hierarchy stays visible
                    return '<label class="set-field"><span class="trf-sub">' + esc(f.label) + '</span><select class="select" ' + attrs(f) + dis + '>' +
                        headOpts.map(function (o) { return '<option' + (o === curHead ? ' selected' : '') + '>' + esc(o) + '</option>'; }).join('') + '</select>' +
                        (heads.length ? '' : '<span class="small muted">No hierarchies set up here yet.</span>') + '</label>';
                case 'rbdBlocks':
                    var blocks = v || [];
                    return '<div class="set-field set-wide fare-rules-sum"><span class="trf-sub">' + esc(f.label) + '</span><div class="row wrap" style="gap:8px">' +
                        (blocks.length ? blocks.map(function (rw) {
                            return '<span class="set-chip"><b>' + esc(rw.airline) + '</b> <span class="muted">' + esc((rw.rbds || []).join(',')) + ' · ' + esc(rw.airport === 'ALL' ? 'all airports' : rw.airport) +
                                (rw.location !== 'ALL' ? ' · ' + esc(rw.location) : '') + (rw.email !== 'ALL' ? ' · ' + esc(rw.email) : '') + '</span></span>';
                        }).join('') : '<span class="small muted">No booking classes blocked yet.</span>') +
                        '<button type="button" class="btn btn-sm" data-action="r-rbd" data-key="' + def.key + '"' + (off ? ' disabled' : '') + '>' + icon('edit') + (blocks.length ? 'Edit RBD blocks (' + blocks.length + ')' : 'Add RBD blocks') + '</button></div></div>';
                case 'fareCompare':
                    var cmp = v || [];
                    return '<div class="set-field set-wide fare-rules-sum"><span class="trf-sub">' + esc(f.label) + '</span><div class="row wrap" style="gap:8px">' +
                        (cmp.length ? cmp.map(function (rw) {
                            var who = [rw.location !== 'ALL' ? rw.location : '', rw.email !== 'ALL' ? rw.email : ''].filter(Boolean).join(' · ') || 'Everyone';
                            var what = (rw.fareTypes || []).length === f.options.length ? 'all fare types' : (rw.fareTypes || []).join(', ');
                            return '<span class="set-chip"><b>' + esc(who) + '</b> <span class="muted">' + esc([what, rw.restrictSameFlight ? 'restrict same flight fare' : ''].filter(Boolean).join(' · ')) + '</span></span>';
                        }).join('') : '<span class="small muted">No fare comparison set yet.</span>') +
                        '<button type="button" class="btn btn-sm" data-action="r-fcmp" data-key="' + def.key + '"' + (off ? ' disabled' : '') + '>' + icon('edit') + (cmp.length ? 'Edit fare comparison (' + cmp.length + ')' : 'Add fare comparison') + '</button></div></div>';
                case 'excludeFares':
                    var xr = v || [];
                    return '<div class="set-field set-wide fare-rules-sum"><span class="trf-sub">' + esc(f.label) + '</span><div class="row wrap" style="gap:8px">' +
                        (xr.length ? xr.map(function (rw) {
                            var who = [rw.department !== 'ALL' ? rw.department : '', rw.email !== 'ALL' ? rw.email : ''].filter(Boolean).join(' · ') || 'Everyone';
                            var where = [rw.airline === 'ALL' ? 'all airlines' : rw.airline, rw.airport === 'ALL' ? 'all airports' : rw.airport].join(' · ');
                            var what = (rw.fareTypes || []).length === f.options.length ? 'all fare types' : (rw.fareTypes || []).join(', ');
                            return '<span class="set-chip"><b>' + esc(who) + '</b> <span class="muted">' + esc(where + ' · ' + what) + '</span></span>';
                        }).join('') : '<span class="small muted">No fares excluded yet.</span>') +
                        '<button type="button" class="btn btn-sm" data-action="r-xfare" data-key="' + def.key + '"' + (off ? ' disabled' : '') + '>' + icon('edit') + (xr.length ? 'View / edit excluded fares (' + xr.length + ')' : 'Add excluded fares') + '</button></div></div>';
                case 'radio':
                    return '<div class="set-field"><span class="trf-sub">' + esc(f.label) + '</span><div class="row wrap" style="gap:14px;min-height:36px">' + f.options.map(function (o) {
                        return '<label class="trf-opt"><input type="radio" name="rf-' + def.key + '-' + f.key + '" ' + attrs(f) + ' value="' + esc(o) + '"' + (o === v ? ' checked' : '') + dis + '/><span>' + esc(o) + '</span></label>';
                    }).join('') + '</div></div>';
                case 'textarea':
                    return '<label class="set-field set-wide"><span class="trf-sub">' + esc(f.label) + '</span><textarea class="input set-textarea" rows="3" ' + attrs(f) + dis + ' placeholder="' + esc(f.placeholder || '') + '">' + esc(v || '') + '</textarea></label>';
                case 'hotelRates':
                    return hotelRatesControl(def, f, v, off);
                case 'hotelTabs':
                    return hotelTabsControl(def, f, v, vals, off);
                case 'payModes':
                    return payModesControl(def, f, v, off);
                default:
                    return '<label class="set-field"><span class="trf-sub">' + esc(f.label) + '</span><input class="input" type="' + (f.type === 'number' ? 'number' : 'text') + '"' + (f.type === 'number' ? ' min="0"' : '') + ' ' + attrs(f) + dis + ' value="' + esc(v == null ? '' : v) + '" placeholder="' + esc(f.placeholder || '') + '"/></label>';
            }
        };
        // Assign Delegates / Based On Employee, as the old screen: Assign Delegates on the left (Hierarchy wise opens its
        // Level Header and Apply All under it), Based On Employee with its own Level Header on the right.
        if (def.key === 'delegates') {
            var fd = function (k) { return def.fields.filter(function (f) { return f.key === k; })[0]; };
            var relabel = function (f, label) { var c = {}; for (var p in f) c[p] = f[p]; c.label = label; return c; };
            var by = fd('assignBy'), dh = fd('delegateLevelHeader'), da = fd('delegateApplyAll'), eh = fd('levelHeader');
            var hier = dh && fieldVisible(dh, vals);
            return '<div class="set-panel' + (on ? '' : ' off') + '"><div class="dlg-layout">' +
                '<div class="dlg-col">' + (by ? control(by) : '') +
                (hier ? '<div class="dlg-hier">' + control(dh) + (da ? '<div class="dlg-apply">' + control(da) + '</div>' : '') + '</div>' : '') + '</div>' +
                (eh ? '<div class="dlg-col"><span class="trf-sub dlg-head">Based On Employee</span>' + control(relabel(eh, 'Level Header')) + '</div>' : '') +
                '</div>' + (on ? '' : '<div class="trf-off-note">' + icon('info') + esc(def.name) + ' is switched off here. Switch it on to use these settings.</div>') + '</div>';
        }
        var visible = def.fields.filter(function (f) { return fieldVisible(f, vals); });
        var top = visible.filter(function (f) { return !f.group; });
        var groups = [];
        visible.forEach(function (f) { if (f.group && groups.indexOf(f.group) < 0) groups.push(f.group); });
        var gIcon = { Domestic: 'home', International: 'globe', 'Business trip': 'briefcase', 'Personal trip': 'user',
            Airline: 'plane', Accommodation: 'bed', Bus: 'bus', Train: 'train', Insurance: 'shield', Car: 'car' };
        // Domestic / International: only the one picked in the category header is shown.
        var trip = curTrip(), isTrip = function (g) { return g === 'Domestic' || g === 'International'; };
        var tripGroups = groups.filter(isTrip);
        var other = tripGroups.filter(function (g) { return g !== trip; })[0];
        if (tripGroups.length) groups = groups.filter(function (g) { return !isTrip(g) || g === trip; });
        var tripMissing = tripGroups.length && tripGroups.indexOf(trip) < 0;
        var html = '<div class="set-panel' + (on ? '' : ' off') + '">' +
            (top.length ? '<div class="set-top">' + top.map(control).join('') + (def.key === 'paymentModeConfig' && S.rPayBalance ? payBalanceBox() : '') + '</div>' : '') +
            (tripMissing ? tripEmptyNote(other) : '') +
            (groups.length ? '<div class="trf' + (tripGroups.length ? ' single' : '') + '">' + groups.map(function (g) {
                return '<fieldset class="trf-box"><legend>' + icon(gIcon[g] || 'grid') + esc(g) + '</legend><div class="set-group">' + visible.filter(function (f) { return f.group === g; }).map(control).join('') + '</div></fieldset>';
            }).join('') + '</div>' : '') +
            (on ? '' : '<div class="trf-off-note">' + icon('info') + esc(def.name) + ' is switched off here. Switch it on to use these settings.</div>') + '</div>';
        return html;
    }

    /** A setting in an inline panel changed: keep it as an unsaved change for that right. */
    function rFieldChange(el, allValue) {
        var r = S.r, key = el.getAttribute('data-key'), field = el.getAttribute('data-rf');
        var def = S.rights[key];
        if (!def || !rEditable(def)) return;
        var fdef = def.fields.filter(function (f) { return f.key === field; })[0];
        var cur = rFullSettings(key);
        var opts = fieldOptions(def, fdef, cur);
        if (allValue !== undefined) cur[field] = allValue ? opts.slice() : [];
        else if (fdef.type === 'bool') cur[field] = el.checked;
        else if (fdef.type === 'multi') {
            var picked = (cur[field] || []).slice(), opt = el.getAttribute('data-v'), i = picked.indexOf(opt);
            if (el.checked && i < 0) picked.push(opt);
            if (!el.checked && i >= 0) picked.splice(i, 1);
            cur[field] = opts.filter(function (o) { return picked.indexOf(o) >= 0; });
        }
        else if (fdef.type === 'tags') cur[field] = el.value.split(',').map(function (t) { return t.trim().toUpperCase(); }).filter(Boolean);
        else if (fdef.type === 'number') cur[field] = el.value === '' ? null : Number(el.value);
        else cur[field] = el.value;
        // A new slot length: all its slots ticked, as the old screen did.
        if (key === 'airDeptTimeFilter' && field === 'hours') cur.slots = timeSlotsOf(cur.hours);
        if (key === 'hotelAvailabilityDisplay') hotelSyncTabs(cur);
        r.pendingSet[key] = cur;
        if (r.pending[key] === null) delete r.pending[key];
        renderRightsBody();
        // Like the old screen: choosing "Airline wise" opens the airline-wise fare type window.
        if (fdef.type === 'select' && el.value === 'Airline wise' && def.fields.some(function (f) { return f.type === 'fareRules'; })) openFareRules(key);
    }

    // ---- Payment Mode Configuration, like the old Payment Mode screen

    var PAY_GATEWAY = 'Payment Gateway', PAY_PASS = 'Pass Through';
    var PAY_CARDS = ['Corporate Card', 'Employee Corporate Card', 'Employee Personal Card'];
    var PAY_PASS_OPTS = ['Pay at hotel', 'Bill to company'];
    var PAY_EXCLUSIVE = [['Topup', 'Non-UATP']];   // choosing one locks the other
    var PAY_NEEDS = { 'Payment collect through ADOC link': ['Topup', 'Non-UATP'] };   // a mode that can be ticked only with one of these
    /** The modes this one needs, as text, when none of them is ticked (of those the trip type offers), else null. */
    function payNeeds(o, modes, options) {
        var need = (PAY_NEEDS[o] || []).filter(function (n) { return options.indexOf(n) >= 0; });
        if (!need.length || need.some(function (n) { return modes.indexOf(n) >= 0; })) return null;
        return need.join(' or ');
    }

    /**
     * Balance Check, drawn in the Payment Mode Configuration card next to Payment authentication type. It is a right of its own
     * (saved as module BALANCE_CHECK): its own switch, and Corporate Check / Group Check while it is on.
     */
    function payBalanceBox() {
        var def = S.rights.balanceCheck;
        if (!def) return '';
        var s = rightState(def.key), editable = rEditable(def), vals = rightSettings(def.key) || {};
        var f = def.fields[0], v = vals[f.key] === undefined ? fieldDefault(f) : vals[f.key];
        var dis = editable && s.on ? '' : ' disabled';
        return '<div class="set-field pay-balance' + (s.dirty ? ' dirty' : '') + '"><span class="trf-sub pay-balance-head">' + esc(def.name) +
            '<label class="switch sm" title="' + esc(def.description) + '"><input type="checkbox" data-action="r-toggle" data-key="' + def.key + '"' + (s.on ? ' checked' : '') + (editable ? '' : ' disabled') + ' aria-label="' + esc(def.name) + '"/><span class="track"></span></label></span>' +
            '<div class="row wrap" style="gap:14px;min-height:36px">' + f.options.map(function (o) {
                return '<label class="trf-opt"><input type="radio" name="rf-' + def.key + '-' + f.key + '" data-key="' + def.key + '" data-rf="' + f.key + '" data-t="radio" value="' + esc(o) + '"' + (o === v ? ' checked' : '') + dis + '/><span>' + esc(o) + '</span></label>';
            }).join('') + '</div></div>';
    }

    /** The payment modes of a trip type. Payment Gateway opens its cards; Pass Through (Accommodation) opens Pay at hotel / Bill to company. */
    function payModesControl(def, f, v, off) {
        v = v || {};
        var modes = v.modes || [], cards = v.cards || [], pass = v.passThrough || PAY_PASS_OPTS[0];
        if (!f.options.length) return '<div class="small muted pm-none"><span class="trf-sub">' + esc(f.label) + '</span>No payment modes for ' + esc(f.label.toLowerCase()) + 's.</div>';
        var a = function (part, val) { return 'data-action="r-pm" data-key="' + def.key + '" data-pm="' + f.key + '" data-part="' + part + '" data-v="' + esc(val) + '"'; };
        var lockedBy = function (o) {
            var pair = PAY_EXCLUSIVE.filter(function (p) { return p.indexOf(o) >= 0; })[0];
            var other = pair ? pair[pair.indexOf(o) === 0 ? 1 : 0] : null;
            return other && modes.indexOf(other) >= 0 ? other : null;
        };
        return '<div class="set-field set-wide"><span class="trf-sub">' + esc(f.label) + '</span><div class="pm-list">' + f.options.map(function (o) {
            var need = payNeeds(o, modes, f.options);
            var on = modes.indexOf(o) >= 0 && !need, lock = lockedBy(o) || need;
            var html = '<label class="trf-opt' + (lock ? ' pm-locked' : '') + '"' + (lock ? ' title="' + (need ? 'Tick ' + esc(need) + ' first' : 'Not available with ' + esc(lock)) + '"' : '') + '><input type="checkbox" ' + a('mode', o) + (on ? ' checked' : '') + (off || lock ? ' disabled' : '') + '/><span>' + esc(o) + '</span></label>';
            var sub = '';
            if (o === PAY_PASS && f.passThroughChoice && on) {
                sub = '<span class="pm-sub"><span class="pm-br">[</span>' + PAY_PASS_OPTS.map(function (p) {
                    return '<label class="trf-opt"><input type="radio" name="pm-' + def.key + '-' + f.key + '" ' + a('pass', p) + (p === pass ? ' checked' : '') + (off ? ' disabled' : '') + '/><span>' + esc(p) + '</span></label>';
                }).join('') + '<span class="pm-br">]</span></span>';
            }
            if (o === PAY_GATEWAY && on) {
                sub = '<span class="pm-sub pm-cards"><span class="pm-sub-row"><span class="pm-br">[</span>' + PAY_CARDS.map(function (c) {
                    return '<label class="trf-opt"><input type="checkbox" ' + a('card', c) + (cards.indexOf(c) >= 0 ? ' checked' : '') + (off ? ' disabled' : '') + '/><span>' + esc(c) + '</span></label>';
                }).join('') + '<span class="pm-br">]</span></span><span class="pm-note">Applicable only in case of using Tokenization</span></span>';
            }
            return '<div class="pm-item' + (sub ? ' has-sub' : '') + '">' + html + sub + '</div>';
        }).join('') + '</div></div>';
    }

    /** A payment mode, Payment Gateway card or Pass Through option changed. Unticking a mode clears and hides its options. */
    function payModeChange(el) {
        var field = el.getAttribute('data-pm'), part = el.getAttribute('data-part'), val = el.getAttribute('data-v');
        var def = S.rights[el.getAttribute('data-key')];
        var fdef = def && def.fields.filter(function (f) { return f.key === field; })[0];
        if (!fdef) return;
        hotelEdit(def.key, function (cur) {
            var pv = cur[field] = cur[field] || {};
            pv.modes = (pv.modes || []).slice(); pv.cards = (pv.cards || []).slice(); pv.passThrough = pv.passThrough || PAY_PASS_OPTS[0];
            if (part === 'mode') {
                var i = pv.modes.indexOf(val);
                if (el.checked && i < 0) pv.modes.push(val);
                if (!el.checked && i >= 0) pv.modes.splice(i, 1);
                pv.modes = fdef.options.filter(function (o) { return pv.modes.indexOf(o) >= 0; });
                // Unticking Topup or Non-UATP, with neither left, also unticks ADOC link, which needs one of them.
                pv.modes = pv.modes.filter(function (o) { return !payNeeds(o, pv.modes, fdef.options); });
                if (val === PAY_GATEWAY && !el.checked) pv.cards = [];
                if (val === PAY_PASS && !el.checked) pv.passThrough = PAY_PASS_OPTS[0];
            } else if (part === 'card') {
                var j = pv.cards.indexOf(val);
                if (el.checked && j < 0) pv.cards.push(val);
                if (!el.checked && j >= 0) pv.cards.splice(j, 1);
                pv.cards = PAY_CARDS.filter(function (c) { return pv.cards.indexOf(c) >= 0; });
            } else if (part === 'pass') pv.passThrough = val;
        });
    }

    // ---- Accommodation (Hotel tab), like the old Accommodation product configuration

    function hotelTypes() { return (S.boot.catalog.hotelTypes || []); }
    function hotelTypeName(code) { var t = hotelTypes().filter(function (x) { return x.code === code; })[0]; return t ? t.name : code; }
    /** The name in a rates box: "Corporate Contracted Hotel" → "Hotel" (the box title already says whose rate it is). */
    function hotelShortName(code) { return hotelTypeName(code).replace(/^(Corporate|Riya) Contracted /, ''); }
    function hotelHasCode(code) { return (S.boot.catalog.hotelCodeTypes || []).indexOf(code) >= 0; }

    /** Hotel types of a rates box: tick, 1–5 stars, and a pricing code for GDS types (stored as corpCode). */
    function hotelRatesControl(def, f, v, off) {
        var rows = {};
        (v || []).forEach(function (x) { rows[x.code] = x; });
        var a = 'data-key="' + def.key + '" data-hr="' + f.key + '"';
        return '<div class="htl-rates">' + f.options.map(function (code) {
            var row = rows[code] || { code: code, on: false, stars: [], corpCode: '' };
            var dis = off || !row.on;
            // TrvInxt: its name opens the "TrvInxt Provider" window, with how many providers are set up.
            var name = code === 'TRV'
                ? '<label class="trf-opt"><input type="checkbox" data-action="r-hr" ' + a + ' data-code="' + code + '" data-part="on"' + (row.on ? ' checked' : '') + (off ? ' disabled' : '') + ' aria-label="' + esc(hotelShortName(code)) + '"/></label>' +
                  '<button type="button" class="htl-trv-link" data-action="r-trv" ' + a + ' title="Set up TrvInxt providers"' + (off ? ' disabled' : '') + '>' + esc(hotelShortName(code)) + ' (' + (row.providers || []).length + '/' + trvProviders().length + ')</button>'
                : '<label class="trf-opt"><input type="checkbox" data-action="r-hr" ' + a + ' data-code="' + code + '" data-part="on"' + (row.on ? ' checked' : '') + (off ? ' disabled' : '') + '/><span title="' + esc(hotelTypeName(code)) + '">' + esc(hotelShortName(code)) + '</span></label>';
            return '<div class="htl-type' + (row.on ? ' on' : '') + '">' +
                (code === 'TRV' ? '<div class="htl-trv">' + name + '</div>' : name) +
                '<div class="htl-stars" role="group" aria-label="' + esc(hotelShortName(code)) + ' star rating">' + [1, 2, 3, 4, 5].map(function (n) {
                    var lit = (row.stars || []).indexOf(n) >= 0;
                    return '<button type="button" class="htl-star' + (lit ? ' lit' : '') + '" data-action="r-hr" ' + a + ' data-code="' + code + '" data-part="star" data-v="' + n + '" aria-pressed="' + lit + '" title="' + n + ' star"' + (dis ? ' disabled' : '') + '>★</button>';
                }).join('') + '</div>' +
                (hotelHasCode(code) ? '<input class="input htl-code" type="text" maxlength="20" ' + a + ' data-code="' + code + '" data-part="code" value="' + esc(row.corpCode || '') + '" placeholder="Pricing Code" aria-label="' + esc(hotelShortName(code)) + ' pricing code"' + (dis ? ' disabled' : '') + '/>' : '') +
                '</div>';
        }).join('') + '</div>';
    }

    /** Availability display, Multiple: one row per tab with a name, hotel types (or Offline form) and a display order. */
    function hotelTabsControl(def, f, v, vals, off) {
        var tabs = hotelTabsFor(v, vals);
        var orders = (def.fields.filter(function (x) { return x.key === 'order'; })[0] || {}).options || ['Default'];
        var a = 'data-key="' + def.key + '"';
        return '<div class="set-field set-wide htl-tabs">' + tabs.map(function (t, i) {
            var dis = off ? ' disabled' : '', pdis = off || t.offline ? ' disabled' : '';
            return '<div class="htl-tab">' +
                '<label class="set-field"><span class="trf-sub">Tab ' + (i + 1) + ' name</span><input class="input" type="text" maxlength="40" ' + a + ' data-ht="' + i + '" data-part="name" value="' + esc(t.name) + '" placeholder="Name"' + dis + '/></label>' +
                '<div class="htl-tab-types">' + f.options.map(function (code) {
                    var c = (t.products || []).indexOf(code) >= 0;
                    return '<label class="trf-opt"><input type="checkbox" data-action="r-ht" ' + a + ' data-ht="' + i + '" data-part="product" data-v="' + code + '"' + (c ? ' checked' : '') + pdis + '/><span>' + esc(hotelTypeName(code)) + '</span></label>';
                }).join('') +
                '<label class="trf-opt"><input type="checkbox" data-action="r-ht" ' + a + ' data-ht="' + i + '" data-part="offline"' + (t.offline ? ' checked' : '') + dis + '/><span>Offline Form</span></label></div>' +
                '<label class="set-field"><span class="trf-sub">Display order</span><select class="select" ' + a + ' data-ht="' + i + '" data-part="order"' + pdis + '>' +
                orders.map(function (o) { return '<option' + (o === t.order ? ' selected' : '') + '>' + esc(o) + '</option>'; }).join('') + '</select></label>' +
                '</div>';
        }).join('') + '</div>';
    }

    function trvProviders() { return S.boot.catalog.trvProviders || []; }

    /** "TrvInxt Provider" window: rows of provider, pricing code, display name and hotel membership number (Yes / No). */
    function openTrvProviders(key, field) {
        var def = S.rights[key];
        if (!def || !rEditable(def)) return;
        var blank = function () { return { providerId: '', pricingCode: '', displayName: '', allowMembership: false }; };
        var cur = rFullSettings(key);
        var trv = (cur[field] || []).filter(function (x) { return x.code === 'TRV'; })[0] || {};
        var rows = clone(trv.providers || []);
        if (!rows.length) rows.push(blank());
        var all = trvProviders(), err = null;
        var where = (def.fields.filter(function (f) { return f.key === field; })[0] || {}).group || '';
        var ov = document.createElement('div'); ov.className = 'overlay top';
        var m = document.createElement('div'); m.className = 'modal trv-modal'; m.setAttribute('data-top', '1'); m.setAttribute('role', 'dialog'); m.setAttribute('aria-label', 'TrvInxt Provider');
        function draw() {
            m.innerHTML = '<div class="exc-head"><div class="modal-ico">' + svg('bed') + '</div><div class="grow" style="min-width:0"><h3>TrvInxt Provider</h3><p class="small muted">' + esc(def.name) + (where ? ' · ' + esc(where) : '') + '</p></div>' +
                '<button class="icon-btn" data-fx="close" aria-label="Close">' + svg('x') + '</button></div>' +
                '<div class="exc-body"><div class="trv-head"><span>Provider ID</span><span>Pricing Code</span><span>Display Name</span><span>Allow Hotel Membership Number</span><span></span></div>' +
                rows.map(function (rw, i) {
                    // A provider can be listed once: other rows' providers are not offered again.
                    var taken = rows.filter(function (x, j) { return j !== i && x.providerId; }).map(function (x) { return x.providerId; });
                    return '<div class="trv-row' + (err && err.row === i ? ' invalid' : '') + '">' +
                        '<select class="select" data-tv="providerId" data-i="' + i + '" aria-label="Provider ID"><option value="">--Select--</option>' +
                        all.filter(function (p) { return taken.indexOf(p) < 0; }).map(function (p) { return '<option' + (rw.providerId === p ? ' selected' : '') + '>' + esc(p) + '</option>'; }).join('') + '</select>' +
                        '<input class="input" type="text" maxlength="30" data-tv="pricingCode" data-i="' + i + '" value="' + esc(rw.pricingCode) + '" aria-label="Pricing code"/>' +
                        '<input class="input" type="text" maxlength="60" data-tv="displayName" data-i="' + i + '" value="' + esc(rw.displayName) + '" aria-label="Display name"/>' +
                        '<div class="trv-yesno" role="radiogroup" aria-label="Allow hotel membership number">' + [['Yes', true], ['No', false]].map(function (o) {
                            return '<label class="trf-opt"><input type="radio" name="trv-mem-' + i + '" data-tv="allowMembership" data-i="' + i + '" value="' + o[1] + '"' + (rw.allowMembership === o[1] ? ' checked' : '') + '/><span>' + o[0] + '</span></label>';
                        }).join('') + '</div>' +
                        '<div class="trv-acts">' +
                        (i === rows.length - 1 && rows.length < all.length ? '<button type="button" class="icon-btn trv-add" data-fx="add" title="Add a provider" aria-label="Add a provider">' + svg('plus') + '</button>' : '') +
                        '<button type="button" class="icon-btn trv-del" data-fx="del" data-i="' + i + '" title="Remove this provider" aria-label="Remove provider">' + svg('x') + '</button></div></div>';
                }).join('') +
                (err ? '<div class="rule-error" role="alert" style="margin-top:12px">' + icon('alert') + '<span>' + esc(err.msg) + '</span></div>' : '') + '</div>' +
                '<div class="modal-foot"><button class="btn" data-fx="close">Cancel</button><button class="btn btn-primary" data-fx="submit">' + icon('check') + 'Submit</button></div>';
        }
        function done() { ov.remove(); m.remove(); document.removeEventListener('keydown', onKey, true); }
        function onKey(e) { if (e.key === 'Escape') { e.stopPropagation(); done(); } }
        function readInputs() {
            m.querySelectorAll('[data-tv]').forEach(function (el) {
                var i = +el.getAttribute('data-i'), k = el.getAttribute('data-tv');
                if (k === 'allowMembership') { if (el.checked) rows[i][k] = el.value === 'true'; }
                else rows[i][k] = el.value;
            });
        }
        draw();
        LAYER.appendChild(ov); LAYER.appendChild(m);
        document.addEventListener('keydown', onKey, true);
        ov.addEventListener('click', done);
        // Picking a provider redraws, so the other rows stop offering it.
        m.addEventListener('change', function (e) { if (e.target.getAttribute('data-tv') === 'providerId') { readInputs(); err = null; draw(); } });
        m.addEventListener('click', function (e) {
            var b = e.target.closest('[data-fx]');
            if (!b) return;
            var x = b.getAttribute('data-fx'), i = +b.getAttribute('data-i');
            readInputs();
            if (x === 'close') return done();
            if (x === 'add') rows.push(blank());
            if (x === 'del') { rows.splice(i, 1); if (!rows.length) rows.push(blank()); }
            if (x === 'submit') {
                // An untouched empty row means "no providers".
                var keep = rows.filter(function (rw) { return rw.providerId || rw.pricingCode.trim() || rw.displayName.trim(); });
                err = null;
                for (var k = 0; k < keep.length; k++) {
                    if (!keep[k].providerId) { err = { row: rows.indexOf(keep[k]), msg: 'Row ' + (rows.indexOf(keep[k]) + 1) + ': choose a provider.' }; break; }
                }
                if (err) { draw(); return; }
                done();
                hotelEdit(key, function (now) {
                    var row = (now[field] || []).filter(function (x) { return x.code === 'TRV'; })[0];
                    if (row) row.providers = keep.map(function (rw) { return { providerId: rw.providerId, pricingCode: rw.pricingCode.trim(), displayName: rw.displayName.trim(), allowMembership: !!rw.allowMembership }; });
                });
                return;
            }
            err = null;
            draw();
        });
    }

    function hotelBlankTab() { return { name: '', products: [], offline: false, order: 'Default' }; }
    /** The tabs to show: as many as "Number of tabs", keeping the ones already set. */
    function hotelTabsFor(tabs, vals) {
        var n = vals.mode === 'Multiple' ? (parseInt(vals.tabCount, 10) || 2) : 0, out = (tabs || []).slice(0, n);
        while (out.length < n) out.push(hotelBlankTab());
        return out;
    }
    function hotelSyncTabs(cur) { cur.tabs = hotelTabsFor(cur.tabs, cur); }

    /** Keep a change to an Accommodation setting as an unsaved change. */
    function hotelEdit(key, change) {
        var r = S.r, def = S.rights[key];
        if (!def || !rEditable(def)) return;
        var cur = clone(rFullSettings(key));   // deep copy: the defaults come from the catalogue
        change(cur);
        r.pendingSet[key] = cur;
        if (r.pending[key] === null) delete r.pending[key];
        renderRightsBody();
    }

    /** A hotel type ticked, a star clicked, or a corporate code typed in a rates box. */
    function hotelRateChange(el) {
        var field = el.getAttribute('data-hr'), code = el.getAttribute('data-code'), part = el.getAttribute('data-part');
        hotelEdit(el.getAttribute('data-key'), function (cur) {
            var row = (cur[field] || []).filter(function (x) { return x.code === code; })[0];
            if (!row) { row = { code: code, on: false, stars: [1, 2, 3, 4, 5], corpCode: '' }; (cur[field] = cur[field] || []).push(row); }
            if (part === 'on') {
                row.on = el.checked;
                if (row.on && !(row.stars || []).length) row.stars = [1, 2, 3, 4, 5];
            } else if (part === 'star') {
                // Clicking star N lights stars 1 to N, like a rating.
                var n = Number(el.getAttribute('data-v')), s = [];
                for (var k = 1; k <= n; k++) s.push(k);
                row.stars = s;
            } else row.corpCode = el.value.trim().toUpperCase();
        });
        // Ticking TrvInxt opens its provider window straight away, so its providers can be entered.
        if (code === 'TRV' && part === 'on' && el.checked) openTrvProviders(el.getAttribute('data-key'), field);
    }

    /** A tab's name, hotel types, Offline form or display order changed. */
    function hotelTabChange(el) {
        var i = Number(el.getAttribute('data-ht')), part = el.getAttribute('data-part');
        hotelEdit(el.getAttribute('data-key'), function (cur) {
            hotelSyncTabs(cur);
            var t = cur.tabs[i];
            if (!t) return;
            if (part === 'name') t.name = el.value;
            else if (part === 'order') t.order = el.value;
            else if (part === 'offline') {
                // Like the old screen: Offline form clears and locks the hotel types and display order of that tab.
                t.offline = el.checked;
                if (t.offline) { t.products = []; t.order = 'Default'; }
            } else {
                var code = el.getAttribute('data-v'), p = (t.products || []).slice(), j = p.indexOf(code);
                if (el.checked && j < 0) p.push(code);
                if (!el.checked && j >= 0) p.splice(j, 1);
                var order = hotelTypes().map(function (x) { return x.code; });
                t.products = order.filter(function (c) { return p.indexOf(c) >= 0; });
            }
        });
    }

    /** "Airline Wise Fare Type (Exclude)": rows of airport type, airlines, fare types and sub fare types to remove. */
    function openFareRules(key) {
        var def = S.rights[key];
        var field = def.fields.filter(function (f) { return f.type === 'fareRules'; })[0];
        var cur = rFullSettings(key);
        var rows = clone(cur[field.key] || []);
        if (!rows.length) rows.push({ airportType: 'All', airlines: [], fareTypes: [], subFareTypes: [] });
        var err = null;
        var ov = document.createElement('div'); ov.className = 'overlay top';
        var m = document.createElement('div'); m.className = 'modal fare-rules-modal'; m.setAttribute('data-top', '1'); m.setAttribute('role', 'dialog'); m.setAttribute('aria-label', 'Airline wise fare type (exclude)');
        function draw() {
            m.innerHTML = '<div class="exc-head"><div class="modal-ico">' + svg('receipt') + '</div><div class="grow" style="min-width:0"><h3>Airline wise fare type (exclude)</h3><p class="small" style="color:var(--danger)">Select the fares that need to be removed for each airline.</p></div>' +
                '<button class="icon-btn" data-fx="close" aria-label="Close">' + svg('x') + '</button></div>' +
                '<div class="exc-body"><div class="fr-head"><span>Airport type</span><span>Airlines</span><span>Fare type description</span><span>Sub fare type</span><span></span></div>' +
                rows.map(function (rw, i) {
                    return '<div class="fr-row' + (err && err.row === i ? ' invalid' : '') + '">' +
                        '<select class="select" data-fr="airportType" data-i="' + i + '">' + ['All', 'Domestic', 'International'].map(function (o) { return '<option' + (rw.airportType === o ? ' selected' : '') + '>' + o + '</option>'; }).join('') + '</select>' +
                        '<input class="input" type="text" data-fr="airlines" data-i="' + i + '" value="' + esc(rw.airlines.join(', ')) + '" placeholder="e.g. 6E, AI, UK"/>' +
                        '<div class="fr-chips">' + field.options.map(function (o) { return '<button type="button" class="chip' + (rw.fareTypes.indexOf(o) >= 0 ? ' on' : '') + '" data-fx="fare" data-i="' + i + '" data-v="' + esc(o) + '">' + esc(o) + '</button>'; }).join('') + '</div>' +
                        '<div class="fr-subs">' + ['Refundable', 'Non-Refundable'].map(function (o) { return '<label class="trf-opt"><input type="checkbox" data-fx="sub" data-i="' + i + '" data-v="' + o + '"' + (rw.subFareTypes.indexOf(o) >= 0 ? ' checked' : '') + '/><span>' + o + '</span></label>'; }).join('') + '</div>' +
                        '<button type="button" class="icon-btn" data-fx="del" data-i="' + i + '" title="Remove this row" aria-label="Remove row">' + svg('trash') + '</button></div>';
                }).join('') +
                '<button type="button" class="btn btn-sm" data-fx="add" style="margin-top:10px">' + icon('plus') + 'Add airline row</button>' +
                (err ? '<div class="rule-error" role="alert" style="margin-top:12px">' + icon('alert') + '<span>' + esc(err.msg) + '</span></div>' : '') + '</div>' +
                '<div class="modal-foot">' + clearButton('data-fx="clear"') + '<button class="btn btn-primary" data-fx="submit">' + icon('check') + 'Submit</button></div>';
        }
        function done() { ov.remove(); m.remove(); document.removeEventListener('keydown', onKey, true); }
        function onKey(e) { if (e.key === 'Escape') { e.stopPropagation(); done(); } }
        function readInputs() {
            m.querySelectorAll('[data-fr]').forEach(function (el) {
                var i = +el.getAttribute('data-i'), k = el.getAttribute('data-fr');
                rows[i][k] = k === 'airlines' ? el.value.split(',').map(function (t) { return t.trim().toUpperCase(); }).filter(Boolean) : el.value;
            });
        }
        function check() {
            for (var i = 0; i < rows.length; i++) {
                var rw = rows[i];
                if (!rw.airlines.length) return { row: i, msg: 'Row ' + (i + 1) + ': enter at least one airline code.' };
                if (rw.airlines.some(function (a) { return a.length < 2 || a.length > 3; })) return { row: i, msg: 'Row ' + (i + 1) + ': airline codes are 2–3 characters (e.g. 6E, AI).' };
                if (!rw.fareTypes.length && !rw.subFareTypes.length) return { row: i, msg: 'Row ' + (i + 1) + ': choose a fare type or sub fare type to remove.' };
            }
            return null;
        }
        draw();
        LAYER.appendChild(ov); LAYER.appendChild(m);
        document.addEventListener('keydown', onKey, true);
        ov.addEventListener('click', done);
        m.addEventListener('click', function (e) {
            var b = e.target.closest('[data-fx]');
            if (!b) return;
            var x = b.getAttribute('data-fx'), i = +b.getAttribute('data-i'), v = b.getAttribute('data-v');
            readInputs();
            if (x === 'close') return done();
            if (x === 'add') rows.push({ airportType: 'All', airlines: [], fareTypes: [], subFareTypes: [] });
            if (x === 'del') { rows.splice(i, 1); if (!rows.length) rows.push({ airportType: 'All', airlines: [], fareTypes: [], subFareTypes: [] }); }
            if (x === 'fare' || x === 'sub') {
                var list = rows[i][x === 'fare' ? 'fareTypes' : 'subFareTypes'], at = list.indexOf(v);
                if (at >= 0) list.splice(at, 1); else list.push(v);
            }
            if (x === 'clear') rows = [{ airportType: 'All', airlines: [], fareTypes: [], subFareTypes: [] }];
            if (x === 'submit') {
                // An untouched empty row means "no exclusions".
                var keep = rows.filter(function (rw) { return rw.airlines.length || rw.fareTypes.length || rw.subFareTypes.length; });
                rows = keep.length ? keep : rows;
                err = keep.length ? check() : null;
                if (err) { draw(); return; }
                var r = S.r, now = rFullSettings(key);
                now[field.key] = keep;
                r.pendingSet[key] = now;
                if (r.pending[key] === null) delete r.pending[key];
                done();
                renderRightsBody();
                return;
            }
            err = null;
            draw();
        });
    }

    /** "Block RBD": rows of location, email id, airline, airport and the booking classes (RBD) blocked for them. */
    function openRbdBlocks(key) {
        var def = S.rights[key];
        var field = def.fields.filter(function (f) { return f.type === 'rbdBlocks'; })[0];
        var blank = function () { return { location: 'ALL', email: 'ALL', airline: '', airport: 'ALL', rbds: [] }; };
        var rows = clone(rFullSettings(key)[field.key] || []);
        if (!rows.length) rows.push(blank());
        var err = null;
        var ov = document.createElement('div'); ov.className = 'overlay top';
        var m = document.createElement('div'); m.className = 'modal fare-rules-modal'; m.setAttribute('data-top', '1'); m.setAttribute('role', 'dialog'); m.setAttribute('aria-label', 'Block RBD');
        var inp = function (k, i, val, ph) { return '<input class="input" type="text" data-rb="' + k + '" data-i="' + i + '" value="' + esc(val) + '" placeholder="' + esc(ph) + '"/>'; };
        function draw() {
            m.innerHTML = '<div class="exc-head"><div class="modal-ico">' + svg('receipt') + '</div><div class="grow" style="min-width:0"><h3>Block RBD</h3><p class="small muted">Booking classes travellers can’t book. ALL = every location, employee or airport.</p></div>' +
                '<button class="icon-btn" data-fx="close" aria-label="Close">' + svg('x') + '</button></div>' +
                '<div class="exc-body"><div class="fr-head rbd-grid"><span>Location</span><span>Email id</span><span>Airline</span><span>Airport</span><span>RBD Block</span><span></span></div>' +
                rows.map(function (rw, i) {
                    return '<div class="fr-row rbd-grid' + (err && err.row === i ? ' invalid' : '') + '">' +
                        inp('location', i, rw.location, 'ALL') + inp('email', i, rw.email, 'ALL') + inp('airline', i, rw.airline, 'e.g. AI') +
                        inp('airport', i, rw.airport, 'ALL or DEL') + inp('rbds', i, (rw.rbds || []).join(','), 'e.g. S,T,U') +
                        '<button type="button" class="icon-btn" data-fx="del" data-i="' + i + '" title="Remove this row" aria-label="Remove row">' + svg('trash') + '</button></div>';
                }).join('') +
                '<button type="button" class="btn btn-sm" data-fx="add" style="margin-top:10px">' + icon('plus') + 'Add row</button>' +
                (err ? '<div class="rule-error" role="alert" style="margin-top:12px">' + icon('alert') + '<span>' + esc(err.msg) + '</span></div>' : '') + '</div>' +
                '<div class="modal-foot">' + clearButton('data-fx="clear"') + '<button class="btn btn-primary" data-fx="submit">' + icon('check') + 'Update</button></div>';
        }
        function done() { ov.remove(); m.remove(); document.removeEventListener('keydown', onKey, true); }
        function onKey(e) { if (e.key === 'Escape') { e.stopPropagation(); done(); } }
        function readInputs() {
            m.querySelectorAll('[data-rb]').forEach(function (el) {
                var i = +el.getAttribute('data-i'), k = el.getAttribute('data-rb'), val = el.value.trim();
                if (k === 'rbds') rows[i].rbds = val.split(/[\s,]+/).map(function (t) { return t.toUpperCase(); }).filter(Boolean);
                else if (k === 'airline' || k === 'airport') rows[i][k] = val.toUpperCase();
                else rows[i][k] = val;
            });
            rows.forEach(function (rw) {
                ['location', 'email', 'airport'].forEach(function (k) { if (!rw[k] || rw[k].toUpperCase() === 'ALL') rw[k] = 'ALL'; });
            });
        }
        function check() {
            for (var i = 0; i < rows.length; i++) {
                var rw = rows[i], n = 'Row ' + (i + 1) + ': ';
                if (rw.email !== 'ALL' && rw.email.indexOf('@') < 0) return { row: i, msg: n + 'enter an email id, or ALL.' };
                if (rw.airline.length < 2 || rw.airline.length > 3 || rw.airline === 'ALL') return { row: i, msg: n + 'enter the airline code (2–3 characters, e.g. AI).' };
                if (rw.airport !== 'ALL' && !/^[A-Z]{3}$/.test(rw.airport)) return { row: i, msg: n + 'the airport is a 3-letter code (e.g. DEL), or ALL.' };
                if (!rw.rbds.length) return { row: i, msg: n + 'enter the booking classes to block (e.g. S,T,U).' };
                if (rw.rbds.some(function (x) { return !/^[A-Z]$/.test(x); })) return { row: i, msg: n + 'booking classes are single letters (e.g. S,T,U).' };
            }
            return null;
        }
        draw();
        LAYER.appendChild(ov); LAYER.appendChild(m);
        document.addEventListener('keydown', onKey, true);
        ov.addEventListener('click', done);
        m.addEventListener('click', function (e) {
            var b = e.target.closest('[data-fx]');
            if (!b) return;
            var x = b.getAttribute('data-fx'), i = +b.getAttribute('data-i');
            readInputs();
            if (x === 'close') return done();
            if (x === 'add') rows.push(blank());
            if (x === 'del') { rows.splice(i, 1); if (!rows.length) rows.push(blank()); }
            if (x === 'clear') rows = [blank()];
            if (x === 'submit') {
                // An untouched row (no airline, no classes) is left out: no rows = nothing blocked.
                var keep = rows.filter(function (rw) { return rw.airline || rw.rbds.length; });
                rows = keep.length ? keep : rows;
                err = keep.length ? check() : null;
                if (err) { draw(); return; }
                var r = S.r, now = rFullSettings(key);
                now[field.key] = keep;
                r.pendingSet[key] = now;
                if (r.pending[key] === null) delete r.pending[key];
                done();
                renderRightsBody();
                return;
            }
            err = null;
            draw();
        });
    }

    /** "Personal Booking (Exclude Fares)": rows of department, email id, airline, airport and the fare types left out (as the old screen). */
    function openExcludeFares(key) {
        var def = S.rights[key];
        var field = def.fields.filter(function (f) { return f.type === 'excludeFares'; })[0];
        var blank = function () { return { department: 'ALL', email: 'ALL', airline: 'ALL', airport: 'ALL', fareTypes: [] }; };
        var rows = clone(rFullSettings(key)[field.key] || []);
        if (!rows.length) rows.push(blank());
        var err = null;
        var heads = rLevelHeaders();
        var ov = document.createElement('div'); ov.className = 'overlay top';
        var m = document.createElement('div'); m.className = 'modal fare-rules-modal'; m.setAttribute('data-top', '1'); m.setAttribute('role', 'dialog'); m.setAttribute('aria-label', 'Personal Booking (Exclude Fares)');
        var inp = function (k, i, val, ph) { return '<input class="input" type="text" data-xf="' + k + '" data-i="' + i + '" value="' + esc(val) + '" placeholder="' + esc(ph) + '"/>'; };
        function draw() {
            m.innerHTML = '<div class="exc-head"><div class="modal-ico">' + svg('receipt') + '</div><div class="grow" style="min-width:0"><h3>Personal Booking (Exclude Fares)</h3><p class="small muted">Fare types not shown in personal booking availability. ALL = every department, employee, airline or airport.' +
                (heads.length ? ' Hierarchies here: ' + esc(heads.join(', ')) + '.' : '') + '</p></div>' +
                '<button class="icon-btn" data-fx="close" aria-label="Close">' + svg('x') + '</button></div>' +
                '<div class="exc-body"><div class="fr-head xfare-grid"><span>Department</span><span>Email id</span><span>Airline</span><span>Airport</span><span>Fare types</span><span></span></div>' +
                rows.map(function (rw, i) {
                    var all = rw.fareTypes.length === field.options.length;
                    return '<div class="fr-row xfare-grid' + (err && err.row === i ? ' invalid' : '') + '">' +
                        inp('department', i, rw.department, 'ALL') + inp('email', i, rw.email, 'ALL') + inp('airline', i, rw.airline, 'ALL or AI') + inp('airport', i, rw.airport, 'ALL or DEL') +
                        '<div><label class="trf-opt" style="margin-bottom:6px"><input type="checkbox" data-fx="all" data-i="' + i + '"' + (all ? ' checked' : '') + '/><span><b>All-Fare Types</b></span></label>' +
                        '<div class="fr-chips">' + field.options.map(function (o) { return '<button type="button" class="chip' + (rw.fareTypes.indexOf(o) >= 0 ? ' on' : '') + '" data-fx="fare" data-i="' + i + '" data-v="' + esc(o) + '">' + esc(o) + '</button>'; }).join('') + '</div></div>' +
                        '<button type="button" class="icon-btn" data-fx="del" data-i="' + i + '" title="Remove this row" aria-label="Remove row">' + svg('trash') + '</button></div>';
                }).join('') +
                '<button type="button" class="btn btn-sm" data-fx="add" style="margin-top:10px">' + icon('plus') + 'Add row</button>' +
                (err ? '<div class="rule-error" role="alert" style="margin-top:12px">' + icon('alert') + '<span>' + esc(err.msg) + '</span></div>' : '') + '</div>' +
                '<div class="modal-foot">' + clearButton('data-fx="clear"') + '<button class="btn btn-primary" data-fx="submit">' + icon('check') + 'Update</button></div>';
        }
        function done() { ov.remove(); m.remove(); document.removeEventListener('keydown', onKey, true); }
        function onKey(e) { if (e.key === 'Escape') { e.stopPropagation(); done(); } }
        function readInputs() {
            m.querySelectorAll('[data-xf]').forEach(function (el) {
                var k = el.getAttribute('data-xf'), val = el.value.trim();
                if (k === 'airline' || k === 'airport') val = val.toUpperCase();
                rows[+el.getAttribute('data-i')][k] = !val || val.toUpperCase() === 'ALL' ? 'ALL' : val;
            });
        }
        function check() {
            for (var i = 0; i < rows.length; i++) {
                var rw = rows[i], n = 'Row ' + (i + 1) + ': ';
                if (rw.email !== 'ALL' && rw.email.indexOf('@') < 0) return { row: i, msg: n + 'enter an email id, or ALL.' };
                if (rw.airline !== 'ALL' && (rw.airline.length < 2 || rw.airline.length > 3)) return { row: i, msg: n + 'the airline is a 2–3 character code (e.g. AI), or ALL.' };
                if (rw.airport !== 'ALL' && !/^[A-Z]{3}$/.test(rw.airport)) return { row: i, msg: n + 'the airport is a 3-letter code (e.g. DEL), or ALL.' };
                if (!rw.fareTypes.length) return { row: i, msg: n + 'choose at least one fare type to exclude.' };
            }
            return null;
        }
        draw();
        LAYER.appendChild(ov); LAYER.appendChild(m);
        document.addEventListener('keydown', onKey, true);
        ov.addEventListener('click', done);
        m.addEventListener('click', function (e) {
            var b = e.target.closest('[data-fx]');
            if (!b) return;
            var x = b.getAttribute('data-fx'), i = +b.getAttribute('data-i'), v = b.getAttribute('data-v');
            readInputs();
            if (x === 'close') return done();
            if (x === 'add') rows.push(blank());
            if (x === 'del') { rows.splice(i, 1); if (!rows.length) rows.push(blank()); }
            if (x === 'clear') rows = [blank()];
            if (x === 'all') rows[i].fareTypes = b.checked ? field.options.slice() : [];
            if (x === 'fare') {
                var at = rows[i].fareTypes.indexOf(v);
                if (at >= 0) rows[i].fareTypes.splice(at, 1); else rows[i].fareTypes.push(v);
                rows[i].fareTypes = field.options.filter(function (o) { return rows[i].fareTypes.indexOf(o) >= 0; });   // keep the list order
            }
            if (x === 'submit') {
                // An untouched row is left out: no rows = nothing excluded.
                var keep = rows.filter(function (rw) { return rw.fareTypes.length || rw.department !== 'ALL' || rw.email !== 'ALL' || rw.airline !== 'ALL' || rw.airport !== 'ALL'; });
                rows = keep.length ? keep : rows;
                err = keep.length ? check() : null;
                if (err) { draw(); return; }
                var r = S.r, now = rFullSettings(key);
                now[field.key] = keep;
                r.pendingSet[key] = now;
                if (r.pending[key] === null) delete r.pending[key];
                done();
                renderRightsBody();
                return;
            }
            err = null;
            draw();
        });
    }

    /** "Fare Comparison": rows of location, email id, the fare types compared and "Restrict same flight fare". */
    function openFareCompare(key) {
        var def = S.rights[key];
        var field = def.fields.filter(function (f) { return f.type === 'fareCompare'; })[0];
        var blank = function () { return { location: 'ALL', email: 'ALL', fareTypes: [], restrictSameFlight: false }; };
        var rows = clone(rFullSettings(key)[field.key] || []);
        if (!rows.length) rows.push(blank());
        var err = null;
        var ov = document.createElement('div'); ov.className = 'overlay top';
        var m = document.createElement('div'); m.className = 'modal fare-rules-modal'; m.setAttribute('data-top', '1'); m.setAttribute('role', 'dialog'); m.setAttribute('aria-label', 'Fare Comparison');
        var inp = function (k, i, val) { return '<input class="input" type="text" data-fc="' + k + '" data-i="' + i + '" value="' + esc(val) + '" placeholder="ALL"/>'; };
        function draw() {
            m.innerHTML = '<div class="exc-head"><div class="modal-ico">' + svg('receipt') + '</div><div class="grow" style="min-width:0"><h3>Fare Comparison</h3><p class="small muted">The fare types compared with the fare a traveller picks. ALL = every location or employee.</p></div>' +
                '<button class="icon-btn" data-fx="close" aria-label="Close">' + svg('x') + '</button></div>' +
                '<div class="exc-body"><div class="fr-head fcmp-grid"><span>Location</span><span>Email id</span><span>Fare types</span><span>Restrict</span><span></span></div>' +
                rows.map(function (rw, i) {
                    var all = rw.fareTypes.length === field.options.length;
                    return '<div class="fr-row fcmp-grid' + (err && err.row === i ? ' invalid' : '') + '">' +
                        inp('location', i, rw.location) + inp('email', i, rw.email) +
                        '<div><label class="trf-opt" style="margin-bottom:6px"><input type="checkbox" data-fx="all" data-i="' + i + '"' + (all ? ' checked' : '') + '/><span><b>Fare Types</b> (all)</span></label>' +
                        '<div class="fr-chips">' + field.options.map(function (o) { return '<button type="button" class="chip' + (rw.fareTypes.indexOf(o) >= 0 ? ' on' : '') + '" data-fx="fare" data-i="' + i + '" data-v="' + esc(o) + '">' + esc(o) + '</button>'; }).join('') + '</div></div>' +
                        '<label class="trf-opt"><input type="checkbox" data-fx="restrict" data-i="' + i + '"' + (rw.restrictSameFlight ? ' checked' : '') + '/><span>Restrict same Flight Fare</span></label>' +
                        '<button type="button" class="icon-btn" data-fx="del" data-i="' + i + '" title="Remove this row" aria-label="Remove row">' + svg('trash') + '</button></div>';
                }).join('') +
                '<button type="button" class="btn btn-sm" data-fx="add" style="margin-top:10px">' + icon('plus') + 'Add row</button>' +
                (err ? '<div class="rule-error" role="alert" style="margin-top:12px">' + icon('alert') + '<span>' + esc(err.msg) + '</span></div>' : '') + '</div>' +
                '<div class="modal-foot">' + clearButton('data-fx="clear"') + '<button class="btn btn-primary" data-fx="submit">' + icon('check') + 'Update</button></div>';
        }
        function done() { ov.remove(); m.remove(); document.removeEventListener('keydown', onKey, true); }
        function onKey(e) { if (e.key === 'Escape') { e.stopPropagation(); done(); } }
        function readInputs() {
            m.querySelectorAll('[data-fc]').forEach(function (el) {
                var val = el.value.trim();
                rows[+el.getAttribute('data-i')][el.getAttribute('data-fc')] = !val || val.toUpperCase() === 'ALL' ? 'ALL' : val;
            });
        }
        function check() {
            for (var i = 0; i < rows.length; i++) {
                var rw = rows[i], n = 'Row ' + (i + 1) + ': ';
                if (rw.email !== 'ALL' && rw.email.indexOf('@') < 0) return { row: i, msg: n + 'enter an email id, or ALL.' };
                if (!rw.fareTypes.length && !rw.restrictSameFlight) return { row: i, msg: n + 'choose a fare type, or Restrict same Flight Fare.' };
            }
            return null;
        }
        draw();
        LAYER.appendChild(ov); LAYER.appendChild(m);
        document.addEventListener('keydown', onKey, true);
        ov.addEventListener('click', done);
        m.addEventListener('click', function (e) {
            var b = e.target.closest('[data-fx]');
            if (!b) return;
            var x = b.getAttribute('data-fx'), i = +b.getAttribute('data-i'), v = b.getAttribute('data-v');
            readInputs();
            if (x === 'close') return done();
            if (x === 'add') rows.push(blank());
            if (x === 'del') { rows.splice(i, 1); if (!rows.length) rows.push(blank()); }
            if (x === 'clear') rows = [blank()];
            if (x === 'all') rows[i].fareTypes = b.checked ? field.options.slice() : [];
            if (x === 'restrict') rows[i].restrictSameFlight = b.checked;
            if (x === 'fare') {
                var at = rows[i].fareTypes.indexOf(v);
                if (at >= 0) rows[i].fareTypes.splice(at, 1); else rows[i].fareTypes.push(v);
                rows[i].fareTypes = field.options.filter(function (o) { return rows[i].fareTypes.indexOf(o) >= 0; });   // keep the list order
            }
            if (x === 'submit') {
                // An untouched row is left out: no rows = no fare comparison.
                var keep = rows.filter(function (rw) { return rw.fareTypes.length || rw.restrictSameFlight || rw.location !== 'ALL' || rw.email !== 'ALL'; });
                rows = keep.length ? keep : rows;
                err = keep.length ? check() : null;
                if (err) { draw(); return; }
                var r = S.r, now = rFullSettings(key);
                now[field.key] = keep;
                r.pendingSet[key] = now;
                if (r.pending[key] === null) delete r.pending[key];
                done();
                renderRightsBody();
                return;
            }
            err = null;
            draw();
        });
    }

    function editRightSettings(key) {
        var r = S.r, def = S.rights[key];
        if (!def || !def.fields || !rEditable(def)) return;
        // As the submenu on screen shows it (without the options switched off in the Master Menu).
        def = subDefs(rSub()).filter(function (d) { return d.key === key; })[0] || def;
        var where = r.scope === 'Group' ? S.g[r.id].name + ' (group defaults)' : rTargetName(r);
        rightSettingsBox(def, rightSettings(key), where).then(function (vals) {
            if (!vals) return;
            r.pendingSet[key] = vals;
            if (r.pending[key] === null) delete r.pending[key];   // editing settings undoes a pending reset
            renderRightsBody();
        });
    }
    function setRight(key, on) {
        var r = S.r, orig = rightOriginal(key);
        if (!rEditable(S.rights[key])) return;   // corporate-only right while on a hierarchy / level / employee
        if (r.scope === 'Group') {
            if (orig.on === on) delete r.pending[key]; else r.pending[key] = on;
            return;
        }
        if (orig.override) {
            if (orig.on === on) delete r.pending[key]; else r.pending[key] = on;
        } else {
            // Flipping back to the inherited value is no change.
            var base = rBlankScope() ? false : !!r.data.inherited[key];
            if (base === on) delete r.pending[key]; else r.pending[key] = on;
        }
    }
    function resetRight(key) {
        var r = S.r, orig = rightOriginal(key);
        delete r.pendingSet[key];
        if (orig.override) r.pending[key] = null; else delete r.pending[key];
    }

    function rightVisible(def) {
        // Which rights a submenu shows is the Master Menu's choice; this only applies the filters.
        var r = S.r, st = rightState(def.key);
        if (r.filter === 'on' && !st.on) return false;
        if (r.filter === 'off' && st.on) return false;
        if (r.filter === 'override' && !st.override) return false;
        if (r.filter === 'settable' && !rEditable(def)) return false;
        if (r.filter === 'changed' && !st.dirty) return false;
        return matches(r.q, def.name + ' ' + def.description + ' ' + def.category);
    }

    // Stretch the category list and the rights box down to the bottom of the screen.
    function fitRightsLayout() {
        var lay = document.querySelector('.rights-layout');
        if (!lay) return;
        if (window.innerWidth <= 980) { lay.style.height = ''; return; }
        var top = lay.getBoundingClientRect().top + window.pageYOffset;
        var gap = 24;
        lay.style.height = Math.max(420, window.innerHeight - top - gap) + 'px';
    }

    // Product choice for the Common Rights screen, from the Product column of the sheet's "Rights" tab.
    // Common first, then each product on its own (product rights never show under Common). There is no "All products"
    // tab: those rights are given to every product as rights of their own.
    var R_PRODUCTS = [
        { v: 'Common', label: 'General Rights', ic: 'toggle' },   // key stays 'Common' (stored rights use it)
        { v: 'Air', label: 'Air', ic: 'plane' },
        { v: 'Hotel', label: 'Hotel', ic: 'bed' },
        { v: 'Car', label: 'Car', ic: 'car' },
        { v: 'Bus', label: 'Bus', ic: 'bus' },
        { v: 'Train', label: 'Train', ic: 'train' },
        { v: 'Insurance', label: 'Insurance', ic: 'shield' },
        { v: 'Visa', label: 'Visa', ic: 'globe' }
    ];
    /** Does a right belong to the chosen product? "Air · Hotel" rights show under both; the approval options sit with Common. */
    function rightInProduct(def, p) {
        if (p === 'Common') return def.product === 'Common' || def.category === 'Approver Option';
        if (p === 'All') return def.product === 'All' && def.category !== 'Approver Option';
        return def.product.split(' · ').indexOf(p) >= 0;
    }

    function renderRightsBody() {
        var r = S.r, el = document.getElementById('r-body');
        if (!el || !r.data) return;
        // Tabs and submenus come from the Master Menu (the module on screen): a tab is a product (General Rights, Air...),
        // a submenu lists its rights. A trip-type submenu (Domestic Flight...) shows only that trip's settings.
        var mod = rModule(), tabs = mod ? mod.tabs : [], tab = rTab(), subs = tab ? tab.subs : [], sub = rSub();
        r.tab = tab ? tab.code : null;
        r.cat = sub ? sub.code : null;
        var subOf = {};
        subs.forEach(function (s) { subOf[s.code] = s; });
        var tm = rTripMenu(), isAir = subs.some(function (s) { return !!s.trip; });   // isAir: a tab of trip-type submenus
        var defs = tm ? subDefs(sub) : tabDefs(tab);
        var cats = subs.map(function (s) { return s.code; });
        var on = 0, ovr = 0, dirty = 0;
        defs.forEach(function (d) { var s = rightState(d.key); if (s.on) on++; if (s.override) ovr++; });
        S.screenRights.forEach(function (d) { if (rightState(d.key).dirty) dirty++; });   // unsaved changes in any product

        var lower = rIsLower(r.scope);
        var editableCount = defs.filter(rEditable).length;
        document.getElementById('r-stats').innerHTML =
            '<span class="stat-pill"><span class="dot" style="color:var(--success)"></span><b class="mono">' + on + '</b> on</span>' +
            '<span class="stat-pill"><span class="dot" style="color:var(--src-none)"></span><b class="mono">' + (defs.length - on) + '</b> off</span>' +
            (r.scope !== 'Group' ? '<span class="stat-pill"><span class="dot" style="color:var(--src-' + (lower ? r.scope.toLowerCase() : 'corporate') + ')"></span><b class="mono">' + ovr + '</b> overrides</span>'
                : (r.data.corporateOverrides ? '<span class="stat-pill" title="Switches overridden by corporates in this group"><span class="dot" style="color:var(--src-corporate)"></span><b class="mono">' + r.data.corporateOverrides + '</b> corp. overrides</span>' : '')) +
            (lower ? '<span class="stat-pill" title="Rights that can be set below the corporate"><b class="mono">' + editableCount + '</b> can be set here</span>' : '');

        // The search box and filter chips were removed, so every right of the category is always shown.
        r.filter = 'all'; r.q = '';

        var visibleByCat = {};
        subs.forEach(function (s) { visibleByCat[s.code] = subDefs(s).filter(rightVisible); });

        // One submenu at a time. A tab with a single submenu shows it without a menu (Car, Bus...).
        var noMenu = subs.length <= 1;
        var searching = false;
        var shownCats = r.cat ? [r.cat] : [];

        // Product tabs: which rights of the sheet you are setting (hidden when the module has a single tab).
        var products = tabs.length < 2 ? '' : '<div class="card r-products"><span class="r-products-label">' + icon('layers') + 'Product</span><div class="seg">' + tabs.map(function (x) {
            var list = tabDefs(x);
            var changed = list.some(function (d) { return rightState(d.key).dirty; });
            return '<button type="button" class="' + (r.tab === x.code ? 'on' : '') + '" data-action="r-product" data-v="' + esc(x.code) + '">' + icon(x.icon || 'layers') + esc(x.name) +
                '<span class="n">' + list.length + '</span>' + (changed ? '<span class="r-dirty-dot" title="Unsaved changes"></span>' : '') + '</button>';
        }).join('') + '</div><span class="small muted hide-sm">General Rights apply to every product; each product shows only its own rights</span></div>';

        if (!tab || !subs.length) {
            el.innerHTML = products + '<div class="card">' + emptyState('grid', tab ? 'No submenus in ' + tab.name : 'No menus to show here',
                'Add ' + (tab ? 'submenus to this tab' : 'tabs and submenus to ' + (mod ? mod.name : 'a General Rights module')) + ' on the Master Menu screen, and choose the rights each one shows.',
                '<a class="btn" style="margin-top:14px" href="#/menu">' + icon('panel') + 'Open Master Menu</a>') + '</div>';
            return;
        }

        // Submenus: on the left for a tab of plain submenus (General Rights); as one row below the Product bar for a
        // tab of trip-type submenus (Air, Hotel).
        var leftMenu = !isAir;
        var navItems = subs.map(function (s) {
            var all = subDefs(s);
            var n = all.filter(function (d) { return rightState(d.key).on; }).length;
            var dim = isAir ? false : !visibleByCat[s.code].length;
            return '<button type="button" class="' + (r.cat === s.code ? 'on' : '') + '" data-action="r-cat" data-v="' + esc(s.code) + '" title="' + esc(s.name) + '"' + (dim ? ' style="opacity:.45"' : '') + '><span class="ci">' + svg(s.icon || 'toggle') + '</span><span class="ellipsis">' + esc(s.name) + '</span><span class="n">' + n + '/' + all.length + '</span></button>';
        }).join('');
        var nav = noMenu ? '' : leftMenu
            ? '<div class="card cat-nav">' + navItems + '</div>'
            : '<div class="card cat-nav cat-nav-h"><span class="r-products-label">' + icon('grid') + 'Category</span><div class="cat-nav-items">' + navItems + '</div></div>';

        var sections = shownCats.map(function (c) {
            var sm = subOf[c], list = visibleByCat[c];
            if (!list.length) return '<div class="card cat-section">' + emptyState('toggle', 'No rights in ' + sm.name, 'Choose the rights this submenu shows on the Master Menu screen.',
                '<a class="btn" style="margin-top:14px" href="#/menu">' + icon('panel') + 'Open Master Menu</a>') + '</div>';
            var all = subDefs(sm);
            var n = all.filter(function (d) { return rightState(d.key).on; }).length;
            // A submenu with rights of other categories shows a subheading before each category's rights.
            // Balance Check is a right of its own, drawn as its own row above Payment Mode Configuration (not inside its card),
            // so it stays shown and can be set even while Payment Mode Configuration is off.
            S.rPayBalance = false;
            var payAt = list.map(function (d) { return d.key; }).indexOf('paymentModeConfig'), balAt = list.map(function (d) { return d.key; }).indexOf('balanceCheck');
            if (payAt >= 0 && balAt > payAt) { var bal = list[balAt]; list = list.filter(function (d) { return d.key !== 'balanceCheck'; }); list.splice(payAt, 0, bal); }
            var merged = list.some(function (d) { return d.category !== sm.name; }), lastSub = null;
            var tripSwitch = !sm.trip && list.some(rightHasTrip)
                ? '<div class="seg trip-seg" role="group" aria-label="Trip type">' + TRIPS.map(function (t) {
                    return '<button type="button" class="' + (curTrip() === t.v ? 'on' : '') + '" data-action="r-trip" data-v="' + t.v + '" aria-pressed="' + (curTrip() === t.v) + '">' + icon(t.ic) + t.v + '</button>';
                }).join('') + '</div>'
                : '';
            return '<div class="card cat-section" id="cat-' + c.replace(/\W+/g, '-') + '"><div class="cat-head"><span class="ci">' + svg(sm.icon || 'toggle') + '</span>' +
                '<div class="grow"><div class="strong">' + esc(sm.name) + '</div><div class="small muted">' + n + ' of ' + all.length + ' on</div></div>' + tripSwitch +
                '<div class="cat-progress hide-sm"><div class="bar" style="margin:0"><div style="width:' + pct(n, all.length) + '%;background:var(--success)"></div></div></div>' +
                '<button class="btn btn-sm btn-ghost" data-action="r-catall" data-cat="' + esc(c) + '" data-v="1">All on</button>' +
                '<button class="btn btn-sm btn-ghost" data-action="r-catall" data-cat="' + esc(c) + '" data-v="0">All off</button></div>' +
                '<div class="cat-rows">' + list.map(function (d) {
                    var s = rightState(d.key), editable = rEditable(d);
                    var src = r.scope === 'Corporate' ? 'Group' : ((r.data.inheritedFrom || {})[d.key] || 'Group');
                    var srcText = { Group: 'Group default', Corporate: 'From corporate', Department: 'From hierarchy', Level: 'From level', Combo: 'From hierarchy' }[src];
                    var srcTip = src === 'Combo' && r.data.inheritedFromLabel && r.data.inheritedFromLabel[d.key] ? r.data.inheritedFromLabel[d.key] : '';
                    var inhIcon = '<span>' + icon('inherit').replace('data-icon', 'style="width:14px" data-icon') + '</span>';
                    var stateText = r.scope === 'Group' ? ''
                        : !editable ? '<span class="lock-note" title="The rights sheet sets this right at corporate level only">' + icon('lock').replace('data-icon', 'style="width:13px" data-icon') + 'Set at corporate level</span>'
                        : s.override ? '<span class="ovr">Override</span><button class="reset-btn" data-action="r-reset" data-key="' + d.key + '" title="Reset — ' + srcText.toLowerCase() + ' (' + (r.data.inherited[d.key] ? 'On' : 'Off') + ')">' + svg('reset') + '</button>'
                        : rBlankScope() ? '<span class="muted" title="Not set for this employee — ' + srcText.toLowerCase() + ' is ' + (r.data.inherited[d.key] ? 'On' : 'Off') + '">Not set</span>'
                        : srcTip ? '<span title="' + esc(srcTip) + '">' + inhIcon + srcText + '</span>' : inhIcon + srcText;
                    var exc = r.scope === 'Corporate' && d.allowsExceptions
                        ? '<button type="button" class="exc-btn" data-action="r-exc" data-key="' + d.key + '" title="Set this right per level or per employee">' + icon('users') +
                          '<span class="hide-sm">Levels &amp; employees</span>' + ((r.data.exceptions || {})[d.key] ? '<span class="cnt">' + r.data.exceptions[d.key] + '</span>' : '') + '</button>'
                        : '';
                    // Balance Check, compact: its switch on the BALANCE CHECK heading line, then Corporate Check / Group Check (while on).
                    if (d.key === 'balanceCheck') {
                        lastSub = d.category;
                        var bf = d.fields && d.fields[0], bv = rightSettings(d.key) || {};
                        var bcur = bf ? (bv[bf.key] === undefined ? fieldDefault(bf) : bv[bf.key]) : null, bdis = editable ? '' : ' disabled';
                        return '<div class="cat-sub bal-head' + (s.dirty ? ' dirty' : '') + '" title="' + esc(d.description) + '"><span class="ci">' + svg(RIGHT_CAT_ICON[d.category] || 'toggle') + '</span>' +
                            '<span class="grow">' + esc(d.name) + '</span>' + exc + (stateText ? '<div class="right-state">' + stateText + '</div>' : '') +
                            '<label class="switch"><input type="checkbox" data-action="r-toggle" data-key="' + d.key + '"' + (s.on ? ' checked' : '') + (editable ? '' : ' disabled') + ' aria-label="' + esc(d.name) + '"/><span class="track"></span></label></div>' +
                            (s.on && bf ? '<div class="bal-opts' + (s.dirty ? ' dirty' : '') + '">' + bf.options.map(function (o) {
                                return '<label class="trf-opt"><input type="radio" name="rf-' + d.key + '-' + bf.key + '" data-key="' + d.key + '" data-rf="' + bf.key + '" data-t="radio" value="' + esc(o) + '"' + (o === bcur ? ' checked' : '') + bdis + '/><span>' + esc(o) + '</span></label>';
                            }).join('') + '</div>' : '');
                    }
                    // In a merged menu item, a subheading before each original category's rights.
                    var sub = '';
                    if (merged && d.category !== lastSub) {
                        lastSub = d.category;
                        sub = '<div class="cat-sub"><span class="ci">' + svg(RIGHT_CAT_ICON[d.category] || 'toggle') + '</span>' + esc(d.category) + '</div>';
                    }
                    return sub + '<div class="right-row' + (s.dirty ? ' dirty' : '') + (editable ? '' : ' locked') + '"><div class="grow" style="min-width:0"><div class="right-name">' + esc(d.name) +
                        '</div><div class="right-desc">' + esc(d.description) + '</div>' +
                        (d.category !== 'Travel Request Form' && !rInline(d) && d.fields && d.fields.length && s.on ? '<div class="right-settings">' + rightSettingsSummary(d, rightSettings(d.key)) +
                            (editable ? '<button type="button" class="btn btn-sm btn-ghost set-edit" data-action="r-settings" data-key="' + d.key + '">' + icon('sliders') + 'Edit settings</button>' : '') + '</div>' : '') +
                        '</div>' + exc +
                        (stateText ? '<div class="right-state">' + stateText + '</div>' : '') +
                        '<label class="switch"><input type="checkbox" data-action="r-toggle" data-key="' + d.key + '"' + (s.on ? ' checked' : '') + (editable ? '' : ' disabled') + ' aria-label="' + esc(d.name) + '"/><span class="track"></span></label></div>' +
                        // The Travel Request Form shows its Domestic / International configuration right under its switch.
                        // Settings show under the switch only while the right is on; switched off, they are hidden.
                        (s.on && d.category === 'Travel Request Form' && d.fields && d.fields.length ? '<div class="trf-wrap' + (s.dirty ? ' dirty' : '') + '">' + trfPanel(d, rightSettings(d.key), editable, s.on) + '</div>' : '') +
                        (s.on && rInline(d) ? '<div class="trf-wrap' + (s.dirty ? ' dirty' : '') + '">' + setPanel(d, rightSettings(d.key), editable, s.on) + '</div>' : '');
                }).join('') + '</div>' +
                // A plain Save button at the bottom right of every section (saves all unsaved changes).
                '<div class="cat-foot"><button type="button" class="btn btn-sm btn-primary" data-action="r-save"' + (dirty ? '' : ' disabled') + '>' + icon('check') + 'Save</button></div></div>';
        }).join('');

        // Keep the inner scroll position when re-rendering the same view (e.g. after flipping a switch).
        var viewKey = r.tab + ':' + (searching ? 'q' : 'c:' + r.cat);
        var oldScroller = el.querySelector('.rights-scroll.single .cat-rows') || el.querySelector('.rights-scroll');
        var keepTop = oldScroller && el.getAttribute('data-view') === viewKey ? oldScroller.scrollTop : 0;
        el.setAttribute('data-view', viewKey);

        // No search box or All / On / Off / Overridden chips on this screen: the category menu is the way around.
        el.innerHTML = products +
            (leftMenu ? '<div class="rights-layout">' + nav : nav + '<div class="rights-layout rights-layout-full">') + '<div class="rights-main"><div class="rights-scroll' + (searching && sections ? '' : ' single') + '">' + (sections || '<div class="card cat-section">' + emptyState('search', 'No rights match', 'Try a different search or filter.') + '</div>') + '</div></div></div>';

        fitRightsLayout();
        var newScroller = el.querySelector('.rights-scroll.single .cat-rows') || el.querySelector('.rights-scroll');
        if (newScroller && keepTop) newScroller.scrollTop = keepTop;

    }

    function saveRights() {
        var r = S.r, set = {}, clear = [], settings = {};
        Object.keys(r.pending).forEach(function (k) { if (r.pending[k] === null) clear.push(k); else set[k] = r.pending[k]; });
        Object.keys(r.pendingSet).forEach(function (k) {
            settings[k] = r.pendingSet[k];
            // Settings are saved with the switch: an inherited right becomes an override here.
            if (r.scope !== 'Group' && !(k in set) && !rightOriginal(k).override) set[k] = rightState(k).on;
        });
        return api('SaveRights', { scope: r.scope, id: r.id, set: set, clear: clear, settings: settings }).then(function (res) {
            if (S.ap) S.ap.data = null;   // the Approval Type may have changed: the Approvers screen reads it again
            toast(plural(res.changes, 'right') + ' updated');
            r.pending = {}; r.pendingSet = {}; r.data = null;
            renderRights();
        }).catch(function (e) { toast(e.message, 'err'); });
    }

    function rightsMore(btn) {
        var r = S.r, items;
        if (rIsLower(r.scope)) {
            var ovr2 = S.screenRights.filter(function (d) { return rightState(d.key).override; }).length;
            openPop(btn, [
                { value: 'reset', icon: 'reset', label: 'Reset all to inherited', sub: ovr2 ? plural(ovr2, 'override') + ' will be removed' : 'No overrides', disabled: !ovr2 },
                { sep: true },
                { value: 'corp', icon: 'building', label: 'Edit ' + S.c[S.rctx.corpId].name + ' (corporate)' }
            ], function (v) {
                if (v === 'corp') location.hash = '#/rights/c/' + S.rctx.corpId;
                if (v === 'reset') {
                    S.screenRights.forEach(function (d) { if (rightState(d.key).override) resetRight(d.key); });
                    renderRightsBody();
                    toast('Overrides cleared — review and save');
                }
            }, { alignRight: true, search: false, width: 300 });
            return;
        }
        if (r.scope === 'Corporate') {
            var ovr = S.screenRights.filter(function (d) { return rightState(d.key).override; }).length;
            items = [
                { value: 'copy', icon: 'copy', label: 'Copy switches from another corporate…' },
                { value: 'reset', icon: 'reset', label: 'Reset all to group defaults', sub: ovr ? plural(ovr, 'override') + ' will be removed' : 'No overrides', disabled: !ovr },
                { sep: true },
                { value: 'group', icon: 'group', label: 'Edit ' + S.g[S.c[r.id].groupId].name + ' defaults' }
            ];
        } else {
            items = [
                { value: 'push', icon: 'inherit', label: 'Apply defaults to every corporate', sub: r.data && r.data.corporateOverrides ? 'Clears ' + plural(r.data.corporateOverrides, 'corporate override') : 'No corporate overrides', disabled: !(r.data && r.data.corporateOverrides) },
                { value: 'copyg', icon: 'copy', label: 'Copy defaults from another group…' }
            ];
        }
        openPop(btn, items, function (v) {
            if (v === 'group') location.hash = '#/rights/g/' + S.c[r.id].groupId;
            if (v === 'reset') {
                S.screenRights.forEach(function (d) { if (rightState(d.key).override) resetRight(d.key); });
                renderRightsBody();
                toast('Overrides cleared — review and save');
            }
            if (v === 'copy') pickTarget(btn, 'Corporate', function (cid) { copyRightsFrom('Corporate', cid); }, r.id);
            if (v === 'copyg') pickTarget(btn, 'Group', function (gid) { copyRightsFrom('Group', gid); }, r.id);
            if (v === 'push') {
                confirmBox({
                    title: 'Apply group defaults everywhere?',
                    html: 'This removes <b>' + plural(r.data.corporateOverrides, 'override') + '</b> across the corporates of ' + esc(S.g[r.id].name) + '. Every corporate will follow the group defaults. Hierarchy, level and employee exceptions are kept.',
                    ok: 'Apply to all corporates', danger: true
                }).then(function (ok) {
                    if (!ok) return;
                    api('ResetCorporateRights', { groupId: r.id }).then(function (res) {
                        toast(plural(res.count, 'corporate') + ' reset to group defaults');
                        r.data = null; renderRights();
                    }).catch(function (e) { toast(e.message, 'err'); });
                });
            }
        }, { alignRight: true, search: false, width: 320 });
    }

    function copyRightsFrom(scope, id) {
        api('Rights?' + qs({ scope: scope, id: id })).then(function (d) {
            var r = S.r, n = 0;
            S.screenRights.forEach(function (def) {
                var v = scope === 'Group' ? d.values[def.key] : (Object.prototype.hasOwnProperty.call(d.values, def.key) ? d.values[def.key] : d.inherited[def.key]);
                if (rightState(def.key).on !== !!v) { setRight(def.key, !!v); n++; }
            });
            renderRightsBody();
            toast(n ? plural(n, 'switch') .replace('switchs', 'switches') + ' copied — review and save' : 'Already identical — nothing to copy');
        }).catch(function (e) { toast(e.message, 'err'); });
    }

    function pickTarget(anchor, scope, onPick, currentId) {
        var items = [];
        if (scope === 'Group') {
            S.boot.groups.slice().sort(byName).forEach(function (g) {
                items.push({ value: g.id, icon: 'group', label: g.name, sub: plural(g.corporateCount, 'corporate'), cur: g.id === currentId });
            });
        } else {
            S.boot.groups.slice().sort(byName).forEach(function (g) {
                items.push({ head: g.name });
                corpsOf(g.id).forEach(function (c) {
                    items.push({ value: c.id, icon: 'building', label: c.name, sub: c.code + ' · ' + c.city, keywords: g.name, cur: c.id === currentId });
                });
            });
        }
        openPop(anchor, items, onPick, { search: true, width: 320, placeholder: scope === 'Group' ? 'Search groups…' : 'Search corporates…' });
    }

    // ---------------- level / employee exceptions for one right (rights marked "Corporate / Level / Employee")

    function openRightExceptions(key) {
        var r = S.r, def = S.rights[key], corp = S.c[r.id];
        var X = { key: key, corpId: corp.id, data: null, q: '', results: null, seq: 0, busy: {} };
        S.exc = X;
        var ov = document.createElement('div');
        ov.className = 'overlay top';
        var m = document.createElement('div');
        m.className = 'modal wide exc-modal';
        m.setAttribute('data-top', '1');
        m.setAttribute('role', 'dialog');
        m.setAttribute('aria-label', def.name + ' exceptions');
        LAYER.appendChild(ov);
        LAYER.appendChild(m);

        function close() {
            ov.remove(); m.remove(); S.exc = null;
            document.removeEventListener('keydown', onKey, true);
            // Keep the count on the row in step with what was changed here.
            if (X.data && S.r === r && r.data) {
                r.data.exceptions = r.data.exceptions || {};
                r.data.exceptions[key] = (X.data.combos || []).filter(function (cb) { return cb.value !== null; }).length + X.data.employees.length;
                renderRightsBody();
            }
        }
        function onKey(e) { if (e.key === 'Escape' && !LAYER.querySelector('.modal:not(.exc-modal)')) { e.stopPropagation(); close(); } }
        document.addEventListener('keydown', onKey, true);
        ov.addEventListener('click', close);

        // The corporate value shown is what the switch on the page says right now (it may not be saved yet).
        var corpOn = function () { return rightState(key).on; };
        var onOff = function (v) { return v ? '<b style="color:var(--success)">On</b>' : '<b class="muted">Off</b>'; };
        var tri = function (attrs, value, inheritedOn) {
            return '<div class="seg tri">' + [[null, 'Inherit (' + (inheritedOn ? 'On' : 'Off') + ')'], [true, 'On'], [false, 'Off']].map(function (o) {
                return '<button type="button" class="' + (value === o[0] ? 'on' : '') + '" ' + attrs + ' data-val="' + String(o[0]) + '">' + o[1] + '</button>';
            }).join('') + '</div>';
        };

        function draw() {
            var d = X.data;
            var head = '<div class="exc-head"><div class="modal-ico">' + svg('users') + '</div><div class="grow"><h3>' + esc(def.name) + '</h3>' +
                '<p class="small">' + esc(corp.name) + ' · corporate value ' + onOff(corpOn()) + (rightState(key).dirty ? ' <span class="badge badge-warn">unsaved</span>' : '') + '</p></div>' +
                '<button class="icon-btn" data-x="close" aria-label="Close">' + svg('x') + '</button></div>';
            if (!d) { m.innerHTML = head + '<div class="loading-screen" style="padding:50px"><div class="spinner"></div></div>'; return; }

            // Hierarchy combinations: the most specific one an employee (or a narrower combination) matches wins.
            var comboOn = function (values, skipId) {
                var best = null;
                (d.combos || []).forEach(function (cb) {
                    if (cb.id === skipId || cb.value === null || cb.value === undefined) return;
                    if (!cb.values.every(function (v) { return values.indexOf(v) >= 0; })) return;
                    if (skipId && cb.values.length >= values.length) return;   // only broader ones for a combination
                    if (!best || cb.values.length > best.values.length || (cb.values.length === best.values.length && cb.id > best.id)) best = cb;
                });
                return best ? best.value : corpOn();
            };
            var levels = (d.combos || []).length ? d.combos.map(function (cb) {
                return '<div class="exc-row"><span class="dept-ico sm">' + svg('grid') + '</span><div class="grow" style="min-width:0"><div class="strong ellipsis" title="' + esc(cb.label) + '">' + esc(cb.label) + '</div><div class="cell-sub">' + plural(cb.employeeCount, 'employee') + '</div></div>' +
                    tri('data-x="combo" data-id="' + cb.id + '"', cb.value, comboOn(cb.values, cb.id)) + '</div>';
            }).join('') : '<div class="small muted" style="padding:6px 4px">Not set for any hierarchy yet.</div>';
            levels += '<button type="button" class="link-btn" style="margin:6px 4px 0" data-x="go-hier">' + icon('grid') + 'Set it for a hierarchy (Location, Department, Job band, Cost center)…</button>';
            var levelValue = function (e) { return comboOn(e.values || []); };            var emps = d.employees.map(function (e) {
                return '<div class="exc-row">' + avatar(e.name) + '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + esc(e.name) + '</div><div class="cell-sub ellipsis">' + empWhere(e) + '</div></div>' +
                    tri('data-x="emp" data-id="' + e.id + '"', e.value, levelValue(e)) + '</div>';
            }).join('');

            var results = '';
            if (X.q.trim().length >= 2) {
                if (!X.results) results = '<div class="row small muted" style="padding:10px 4px"><span class="spinner" style="width:14px;height:14px;border-width:2px"></span>Searching…</div>';
                else {
                    var fresh = X.results.filter(function (e) { return !d.employees.some(function (x) { return x.id === e.id; }); });
                    results = fresh.length ? fresh.map(function (e) {
                        return '<div class="exc-row">' + avatar(e.name) + '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + esc(e.name) + '</div><div class="cell-sub ellipsis">' + empWhere(e) + ' · now ' + (levelValue(e) ? 'On' : 'Off') + '</div></div>' +
                            '<button class="btn btn-sm" data-x="add" data-id="' + e.id + '" data-val="true">Set On</button><button class="btn btn-sm" data-x="add" data-id="' + e.id + '" data-val="false">Set Off</button></div>';
                    }).join('') : '<div class="small muted" style="padding:10px 4px">No other employees match.</div>';
                }
            }

            var hadFocus = document.activeElement && document.activeElement.id === 'exc-q';
            m.innerHTML = head + '<div class="exc-body">' +
                '<div class="info-note">' + icon('info') + '<div>Most specific wins: employee › hierarchy combination › corporate value. Changes here are saved immediately.</div></div>' +
                '<div class="exc-section">Hierarchy</div>' + levels +
                '<div class="exc-section">Employees <span class="muted" style="font-weight:500">(' + d.employees.length + ' with an exception)</span></div>' +
                '<div class="input-icon" style="margin-bottom:6px">' + icon('search') + '<input class="input" id="exc-q" placeholder="Find an employee in ' + esc(corp.name) + '…" value="' + esc(X.q) + '"/></div>' +
                results + emps + (!d.employees.length && !results ? '<div class="small muted" style="padding:6px 4px">No employee exceptions yet.</div>' : '') +
                '</div><div class="modal-foot"><button class="btn btn-primary" data-x="close">Done</button></div>';
            var q = m.querySelector('#exc-q');
            if (hadFocus) { q.focus(); q.setSelectionRange(q.value.length, q.value.length); }
        }

        var search = debounce(function () {
            var q = X.q.trim(), my = ++X.seq;
            if (q.length < 2) return;
            api('Employees?' + qs({ corporateId: X.corpId, q: q, pageSize: 8 })).then(function (res) {
                if (my !== X.seq || S.exc !== X) return;
                X.results = res.items; draw();
            }).catch(function (e) { toast(e.message, 'err'); });
        }, 220);

        function save(scope, id, value, after) {
            var busyKey = scope + id;
            if (X.busy[busyKey]) return;
            X.busy[busyKey] = true;
            api('SaveRightException', { scope: scope, targetId: id, key: key, value: value }).then(function () {
                delete X.busy[busyKey];
                after();
                draw();
            }).catch(function (e) { delete X.busy[busyKey]; toast(e.message, 'err'); });
        }

        m.addEventListener('input', function (e) {
            if (e.target.id !== 'exc-q') return;
            X.q = e.target.value; X.results = null; draw(); search();
        });
        m.addEventListener('click', function (e) {
            var b = e.target.closest('[data-x]');
            if (!b) return;
            var x = b.getAttribute('data-x'), id = +b.getAttribute('data-id');
            var raw = b.getAttribute('data-val'), val = raw === 'null' ? null : raw === 'true';
            if (x === 'close') return close();
            if (x === 'go-hier') { close(); S.rctx = { corpId: X.corpId, pick: {} }; location.hash = '#/rights/x'; return; }
            if (x === 'combo') {
                save('Combo', id, val, function () { X.data.combos.forEach(function (cb) { if (cb.id === id) cb.value = val; }); });
            }
            if (x === 'dept') {
                save('Department', id, val, function () { X.data.departments.forEach(function (dep) { if (dep.id === id) dep.value = val; }); });
            }
            if (x === 'level') {
                save('Level', id, val, function () { X.data.departments.forEach(function (dep) { dep.levels.forEach(function (l) { if (l.id === id) l.value = val; }); }); });
            }
            if (x === 'emp') {
                save('Employee', id, val, function () {
                    if (val === null) X.data.employees = X.data.employees.filter(function (e2) { return e2.id !== id; });
                    else X.data.employees.forEach(function (e2) { if (e2.id === id) e2.value = val; });
                });
            }
            if (x === 'add') {
                var emp = (X.results || []).filter(function (e2) { return e2.id === id; })[0];
                save('Employee', id, val, function () {
                    X.data.employees.push({ id: emp.id, name: emp.name, code: emp.code, levelId: emp.levelId, levelName: emp.levelName, departmentId: emp.departmentId, departmentName: emp.departmentName, values: emp.values, value: val });
                    X.data.employees.sort(byName);
                });
            }
        });

        draw();
        api('RightExceptions?' + qs({ corporateId: corp.id, key: key })).then(function (d) {
            if (S.exc !== X) return;
            X.data = d; draw();
        }).catch(function (e) { toast(e.message, 'err'); close(); });
    }

    // ================================================================== APPROVERS
    // Who approves trips. Set per department, level or employee, for all products or one product.
    // Most specific wins: Employee › Level › Department; within each, a product setting › All products.

    function prodLabel(p) { return p === 'All' ? 'All products' : p === 'Common' ? 'General Rights' : p; }
    function apKey(scope, id, prod) { return scope + ':' + id + ':' + prod; }
    function flowDef(name) { return S.flows[name] || { name: name, description: '', namedLevels: 0 }; }
    function personName(id) { var p = S.people[id]; return p ? p.name : 'Employee #' + id; }
    function apNames(ids) {
        var n = ids.map(personName);
        return n.length > 2 ? n.slice(0, 2).join(', ') + ' +' + (n.length - 2) : n.join(', ');
    }
    // Approver details: a first approver ("Normal approver"), optionally more approvers in order ("Serial approval"),
    // and optionally someone who can approve on their behalf ("Behalf of").
    var AP_NORMAL = 'Normal approver', AP_SERIAL = 'Serial approval';
    function apIsCurrentFlow(name) { return name === AP_NORMAL || name === AP_SERIAL; }
    function ordinal(n) { var s = ['th', 'st', 'nd', 'rd'], v = n % 100; return n + (s[(v - 20) % 10] || s[v] || s[0]); }
    function apDefaults() {
        return { flow: AP_NORMAL, level1: [], level2: [], behalfOf: [], behalfMultiple: false, escalateHours: 0, escalateTo: null, approveAndBook: false, bypassHours: 0, preApprovalHours: 0, hidePnr: false, rerouteOnCostCenter: false };
    }
    function apCopy(s) {
        var l1 = (s.level1 || []).slice(), l2 = (s.level2 || []).slice(), flow = s.flow;
        if (!apIsCurrentFlow(flow)) {
            // An older flow (reporting hierarchy, two-level…): keep any named people, in order, under the new model.
            l2.forEach(function (id) { if (l1.indexOf(id) < 0) l1.push(id); });
            flow = l1.length > 1 ? AP_SERIAL : AP_NORMAL;
            l2 = [];
        }
        return {
            flow: flow, level1: l1, level2: l2,
            behalfOf: Array.isArray(s.behalfOf) ? s.behalfOf.slice() : (s.behalfOf ? [s.behalfOf] : []), behalfMultiple: !!s.behalfMultiple,
            escalateHours: s.escalateHours || 0, escalateTo: s.escalateTo || null,
            approveAndBook: !!s.approveAndBook, bypassHours: s.bypassHours || 0, preApprovalHours: s.preApprovalHours || 0, hidePnr: !!s.hidePnr, rerouteOnCostCenter: !!s.rerouteOnCostCenter
        };
    }

    // Approver resolution, most specific first:
    // Employee (product › All) › Level (product › All) › Department (product › All).
    function apDeptEff(A, did, prod) {
        var s;
        if (did == null) return { setup: null, scope: null, prod: null };
        if (prod !== 'All' && (s = A.map[apKey('Department', did, prod)])) return { setup: s, scope: 'Department', prod: prod };
        if ((s = A.map[apKey('Department', did, 'All')])) return { setup: s, scope: 'Department', prod: 'All' };
        return { setup: null, scope: null, prod: null };
    }
    function apLevelEff(A, lid, prod) {
        var s;
        if (prod !== 'All' && (s = A.map[apKey('Level', lid, prod)])) return { setup: s, scope: 'Level', prod: prod };
        if ((s = A.map[apKey('Level', lid, 'All')])) return { setup: s, scope: 'Level', prod: 'All' };
        return apDeptEff(A, A.lvDept[lid], prod);
    }
    function apEmpEff(A, emp, prod) {
        var s;
        if (prod !== 'All' && (s = A.map[apKey('Employee', emp.id, prod)])) return { setup: s, scope: 'Employee', prod: prod };
        if ((s = A.map[apKey('Employee', emp.id, 'All')])) return { setup: s, scope: 'Employee', prod: 'All' };
        return apComboEff(A, emp.values && emp.values.length ? emp.values : [emp.levelId], prod);
    }
    /** A corporate's hierarchy combinations, most specific first (more values, then further right, then newer). */
    function apCombosSorted(A) {
        return ((A.data && A.data.combos) || []).slice().sort(function (a, b) {
            return (b.values.length - a.values.length) || ((b.rank || 0) - (a.rank || 0)) || (b.id - a.id);
        });
    }
    /**
     * Approvers for whoever holds these hierarchy values: the most specific combination they match that has
     * approvers. With selfId (a combination's own card), only combinations broader than it count.
     * Older set-ups on a single value or a whole hierarchy are still honoured after that.
     */
    function apComboEff(A, vals, prod, selfId) {
        var s, i, lid, list = apCombosSorted(A);
        for (i = 0; i < list.length; i++) {
            var x = list[i];
            if (x.id === selfId || (selfId && x.values.length >= vals.length)) continue;
            if (!x.values.every(function (v) { return vals.indexOf(v) >= 0; })) continue;
            if (prod !== 'All' && (s = A.map[apKey('Combo', x.id, prod)])) return { setup: s, scope: 'Combo', prod: prod, combo: x };
            if ((s = A.map[apKey('Combo', x.id, 'All')])) return { setup: s, scope: 'Combo', prod: 'All', combo: x };
        }
        if (selfId) return { setup: null, scope: null, prod: null };
        // Older set-ups: the right-most hierarchy value with approvers, then a whole hierarchy.
        for (i = vals.length - 1; i >= 0; i--) {
            lid = vals[i];
            if (prod !== 'All' && (s = A.map[apKey('Level', lid, prod)])) return { setup: s, scope: 'Level', prod: prod };
            if ((s = A.map[apKey('Level', lid, 'All')])) return { setup: s, scope: 'Level', prod: 'All' };
        }
        for (i = vals.length - 1; i >= 0; i--) {
            var de = apDeptEff(A, A.lvDept[vals[i]], prod);
            if (de.setup) return de;
        }
        // then the corporate's own approvers (Corporate tab)
        if (prod !== 'All' && (s = A.map[apKey('Corporate', A.corpId, prod)])) return { setup: s, scope: 'Corporate', prod: prod };
        if ((s = A.map[apKey('Corporate', A.corpId, 'All')])) return { setup: s, scope: 'Corporate', prod: 'All' };
        return { setup: null, scope: null, prod: null };
    }
    function apSource(eff) {
        if (!eff.setup) return '<span class="src src-None">Not configured</span>';
        return '<span class="src src-' + eff.scope + '">' + scopeLabel(eff.scope) + ' · ' + prodLabel(eff.prod) + '</span>';
    }
    // ---- Actions & approvals catalogue (product codes, policies, book types) from the server
    function apdCat() {
        if (S.apdCat) return S.apdCat;
        var c = (S.boot.catalog.approverDetails) || { sections: [], policies: [], bookTypes: [], types: ['Approval', 'Intimation'], maxApprovers: 6 };
        var cat = { sections: c.sections || [], policies: c.policies || [], bookTypes: c.bookTypes || [], types: c.types || [], maxApprovers: c.maxApprovers || 6, codes: [], sec: {} };
        cat.sections.forEach(function (s) {
            s.rows.forEach(function (r) { r.items.forEach(function (it) { cat.codes.push(it.key); cat.sec[it.key] = s; }); });
        });
        return (S.apdCat = cat);
    }
    var APD_SHORT = { air: 'Airline', other: '', ccr: 'Corporate rates', rcr: 'Riya rates' };

    // Product tabs of the approver form ("Product wise"), like the General Rights screen: Air, Hotel (corporate and
    // Riya rates, offline hotel), then each other product. Each tab holds the approver sets of its own product codes.
    var APD_TAB_ICON = { air: 'plane', hotel: 'bed', CARD: 'car', BUSD: 'bus', TRND: 'train', INSD: 'shield', VISAD: 'globe', FOREXD: 'card' };
    var APD_TAB_ORDER = ['air', 'hotel', 'CARD', 'BUSD', 'TRND', 'INSD', 'VISAD', 'FOREXD'];
    function apdTabs() {
        var cat = apdCat();
        if (cat.tabs) return cat.tabs;
        var tabs = [], hotel = { k: 'hotel', label: 'Hotel', ic: APD_TAB_ICON.hotel, rows: [], codes: [] }, offline = [];
        cat.sections.forEach(function (s) {
            if (s.key === 'other') {
                s.rows.forEach(function (r) {
                    r.items.forEach(function (it) {
                        if (it.key === 'OFFH') { offline.push(it); return; }
                        tabs.push({ k: it.key, label: it.name, ic: APD_TAB_ICON[it.key] || 'grid', rows: [{ label: null, items: [it] }], codes: [it.key] });
                    });
                });
            } else if (s.key === 'ccr' || s.key === 'rcr') {
                s.rows.forEach(function (r) {
                    hotel.rows.push({ label: (APD_SHORT[s.key] || s.name) + (r.label ? ' · ' + r.label : ''), items: r.items });
                    r.items.forEach(function (it) { hotel.codes.push(it.key); });
                });
            } else {
                var codes = [];
                s.rows.forEach(function (r) { r.items.forEach(function (it) { codes.push(it.key); }); });
                tabs.push({ k: s.key, label: s.key === 'air' ? 'Air' : s.name, ic: APD_TAB_ICON[s.key] || 'grid', rows: s.rows, codes: codes });
            }
        });
        if (offline.length) { hotel.rows.push({ label: 'Offline', items: offline }); offline.forEach(function (it) { hotel.codes.push(it.key); }); }
        if (hotel.codes.length) tabs.push(hotel);
        var rank = function (t) { var i = APD_TAB_ORDER.indexOf(t.k); return i < 0 ? 99 : i; };
        tabs.sort(function (a, b) { return rank(a) - rank(b); });
        cat.tabOf = {};
        tabs.forEach(function (t) { t.codes.forEach(function (c) { cat.tabOf[c] = t.k; }); });
        return (cat.tabs = tabs);
    }
    /** Product-wise groups split by product tab: a group covering Air and Bus becomes an Air set and a Bus set. */
    function apdSplitByTab(groups) {
        var out = [];
        groups.forEach(function (g) {
            apdTabs().forEach(function (t) {
                var p = (g.products || []).filter(function (c) { return t.codes.indexOf(c) >= 0; });
                if (p.length) out.push({ tab: t.k, products: p, bookType: g.bookType || '', approvers: clone(g.approvers) });
            });
        });
        return out;
    }
    /** "Airline · Bus, Car · Corporate rates 3/8": the products of a group in a few words. */
    function apdProductsShort(codes) {
        var cat = apdCat(), parts = [];
        cat.sections.forEach(function (s) {
            var items = [];
            s.rows.forEach(function (r) { r.items.forEach(function (it) { items.push(it); }); });
            var mine = items.filter(function (it) { return codes.indexOf(it.key) >= 0; });
            if (!mine.length) return;
            if (s.key === 'other') parts.push(mine.map(function (it) { return it.name; }).join(', '));
            else if (mine.length === items.length) parts.push(APD_SHORT[s.key] || s.name);
            else if (s.key === 'air') parts.push('Airline ' + mine.map(function (it) { return it.name; }).join(', '));
            else parts.push((APD_SHORT[s.key] || s.name) + ' ' + mine.length + '/' + items.length);
        });
        return parts.join(' · ');
    }
    /** "Asha → Ravi · Meena (intimation)": approvers in order; → waits for the one before. */
    function apdLinesText(lines) {
        return lines.map(function (l, i) {
            return (i ? (l.serial ? ' → ' : ' · ') : '') + personName(l.employeeId) + (l.serial ? ' (serial)' : '') + (l.type === 'Intimation' ? ' (intimation)' : '') + (l.behalfOf ? ' for ' + personName(l.behalfOf) : '');
        }).join('');
    }
    /** Whether the Approval Type is "Policy based Approval", and the policies, of the corporate on screen: { on, policies: [{ id, name, mappedAt }] }. */
    function apPolicyInfo() { return (S.ap && S.ap.data && S.ap.data.policyApprover) || { on: false, policies: [] }; }
    function apPolicyName(id) { var p = apPolicyInfo().policies.filter(function (x) { return x.id === id; })[0]; return p ? p.name : 'Policy ' + id; }
    function apSummary(s, inherited) {
        if (!s) return '<span class="muted small">No approvers set</span>';
        // Policy Based Approver: the approvers of every other policy, then those of each policy set (only while it is on).
        if (s.policySets && s.policySets.length) {
            var part = function (x) { var c = {}; Object.keys(s).forEach(function (k) { c[k] = s[k]; }); c.policySets = null; c.productWise = x.productWise; c.groups = x.groups; return c; };
            var rest = s.groups && s.groups.length ? apSummary(part(s), inherited) : '<span class="muted small">No approvers set</span>';
            if (!apPolicyInfo().on) return rest + '<div class="cell-sub" style="margin-top:4px">Approvers by policy are kept but not used: the Approval Type is not Policy based Approval.</div>';
            return s.policySets.map(function (p) {
                return '<div style="margin-bottom:8px"><div class="field-label">' + esc(p.policyIds.map(apPolicyName).join(', ')) + '</div>' + apSummary(part(p), inherited) + '</div>';
            }).join('') + '<div class="field-label">All other policies</div>' + rest;
        }
        var html = '<div class="ap-sum' + (inherited ? ' ap-inh' : '') + '"><div class="row wrap" style="gap:6px">';
        if (s.groups && s.groups.length) {
            if (!s.productWise) {
                var ls = s.groups[0].approvers || [];
                html += '<span class="badge badge-primary">' + (ls.length > 1 ? plural(ls.length, 'approver') : 'Approver') + '</span><span class="small">' + esc(apdLinesText(ls)) + '</span></div>';
            } else {
                html += '<span class="badge badge-primary">Product wise · ' + plural(s.groups.length, 'group') + '</span></div>' +
                    s.groups.map(function (g, i) {
                        var bt = apdCat().bookTypes.filter(function (b) { return b.key === g.bookType; })[0];
                        return '<div class="ap-sum-g"><span class="apd-gnum sm">' + (i + 1) + '</span><span class="small"><b>' + esc(apdProductsShort(g.products || [])) + '</b>' + (bt ? ' <span class="muted">(' + esc(bt.name) + ')</span>' : '') + ': ' + esc(apdLinesText(g.approvers || [])) + '</span></div>';
                    }).join('');
            }
            return html + '</div>';
        }
        if (!apIsCurrentFlow(s.flow)) {
            html += '<span class="badge badge-warn" title="Set up before approver details existed. Edit it to choose a first approver.">Old setting: ' + esc(s.flow) + '</span>';
            var old = (s.level1 || []).concat(s.level2 || []);
            if (old.length) html += '<span class="small">' + esc(apNames(old)) + '</span>';
        } else if (s.flow === AP_SERIAL) {
            var names = s.level1.map(function (id, i) { return (i + 1) + '. ' + personName(id); });
            html += '<span class="badge badge-primary">Serial</span><span class="small">' + esc(names.length > 3 ? names.slice(0, 3).join(' → ') + ' → +' + (names.length - 3) : names.join(' → ')) + '</span>';
        } else {
            html += '<span class="badge badge-primary">Normal approver</span>' + (s.level1.length ? '<span class="small">' + esc(personName(s.level1[0])) + '</span>' : '');
        }
        var behalf = Array.isArray(s.behalfOf) ? s.behalfOf : (s.behalfOf ? [s.behalfOf] : []);
        if (behalf.length) html += '<span class="badge badge-outline" title="Can approve on behalf of the approver">Behalf of: ' + esc(apNames(behalf)) + '</span>';
        html += '</div>';
        // Only the approver mapping is shown; escalation and booking options are no longer used.
        return html + '</div>';
    }

    function renderApprovers() {
        var parts = S.route.parts, cid = +parts[2];
        if (!S.boot.catalog.approvalFlows.length) {
            setCrumbs([{ label: 'Approvers' }]);
            VIEW.innerHTML = '<div class="card">' + emptyState('alert', 'The server needs a rebuild', 'This page is newer than the running server. Rebuild the project in Visual Studio (Ctrl+Shift+B), then reload this page.') + '</div>';
            return;
        }
        var apSeg = function (mode) {
            return '<div class="seg r-scopes" role="group" aria-label="Map approvers">' + [['corp', 'Corporate', 'building'], ['all', 'Hierarchy', 'grid'], ['emp', 'Employee', 'user']].map(function (x) {
                var on = (mode || 'corp') === x[0];
                return '<button type="button" class="' + (on ? 'on' : '') + '" aria-pressed="' + on + '" data-action="ap-scope" data-v="' + x[0] + '">' + icon(x[2]) + x[1] + '</button>';
            }).join('') + '</div>';
        };
        if (parts[1] !== 'c' || !S.c[cid]) {
            // No corporate is chosen for the user: they pick one in the Corporate picker.
            var aTitle0 = modName('APPROVERS', 'Approvers');
            setCrumbs([{ label: aTitle0 }]);
            if (S.ap) { S.apMode0 = S.ap.mode; S.ap = null; }
            if (S.apViewNext) { S.apMode0 = 'emp'; S.apViewNext = null; }
            VIEW.innerHTML = '<div class="page-head"><div><h1 class="page-title">' + esc(aTitle0) + '</h1></div></div>' +
                '<div class="card scope-bar">' + apSeg(S.apMode0) +
                '<button type="button" class="picker-btn" data-action="ap-target"><span class="grow" style="min-width:0"><div class="muted ellipsis">Select corporate</div></span><span class="caret">' + svg('chevronDown') + '</span></button>' +
                '<div class="scope-stats" id="ap-stats"></div></div>' +
                '<div id="ap-body"><div class="card">' + emptyState('building', 'Choose a corporate', 'Select a corporate above to see and set its approvers.') + '</div></div>';
            return;
        }
        if (!S.ap || S.ap.corpId !== cid) {
            var keep = S.ap || {};
            S.ap = { corpId: cid, product: 'All', view: keep.view || 'dept', mode: keep.mode || S.apMode0, data: null, map: {}, lvDept: {}, open: {}, sel: {}, q: '', results: null, seq: 0, check: null, checkQ: '', checkResults: null, checkSeq: 0 };
            S.apMode0 = null;
        }
        var A = S.ap, c = S.c[cid], g = S.g[c.groupId];
        // One view only (Hierarchy); 'Employee-wise' now opens it on Specific employee.
        A.view = 'dept';
        if (S.apViewNext) { A.mode = 'emp'; S.apViewNext = null; }
        if (S.apJump && S.apJump.corpId === cid) {
            A.product = 'All';
            if (S.apJump.scope === 'Employee') { A.mode = 'emp'; A.pick = {}; A.combo = null; A.hEmpId = S.apJump.id; A.hq = ''; }
        }
        var aTitle = modName('APPROVERS', 'Approvers');
        setCrumbs([{ label: aTitle, href: '#/approvers' }, { label: c.name }]);

        VIEW.innerHTML = '<div class="page-head"><div><h1 class="page-title">' + esc(aTitle) + '</h1></div></div>' +
            '<div class="card scope-bar">' + apSeg(A.mode) +
            '<button type="button" class="picker-btn" data-action="ap-target">' + avatar(c.name, 'sq').replace('class="avatar sq"', 'class="avatar sq" style="width:24px;height:24px;font-size:10px;border-radius:6px;--av:' + colorFor(c.name) + '"') +
            '<span class="grow" style="min-width:0"><div class="strong ellipsis">' + esc(c.name) + '</div></span><span class="small muted hide-sm">' + esc(g.name) + '</span><span class="caret">' + svg('chevronDown') + '</span></button>' +
            '<div class="scope-stats" id="ap-stats"></div></div>' +
            '<div id="ap-body"><div class="loading-screen"><div class="spinner"></div></div></div>';

        if (A.data) { renderApBody(); apConsumeJump(A); return; }
        loadAp(A);
    }

    function loadAp(A) {
        return api('Approvers?' + qs({ corporateId: A.corpId })).then(function (d) {
            if (S.ap !== A) return;
            A.data = d;
            A.map = {};
            A.lvDept = {};
            d.departments = (d.departments || []).slice();   // Location, Department, Job band, Cost center
            d.levels = [];
            d.departments.forEach(function (dep) { dep.levels.forEach(function (l) { A.lvDept[l.id] = dep.id; l.departmentId = dep.id; d.levels.push(l); }); });
            d.setups.forEach(function (s) { A.map[apKey(s.scope, s.targetId, s.product)] = s; });
            d.people.concat(d.employees).forEach(function (p) { S.people[p.id] = p; });
            renderApBody();
            // The combination on screen was cleaned up as unused (nothing set on it): look it up again.
            if (A.combo && !(d.combos || []).some(function (x) { return x.id === A.combo; })) apComboGo(A);
            apConsumeJump(A);
        }).catch(function (e) {
            var body = document.getElementById('ap-body');
            if (body && S.ap === A) body.innerHTML = '<div class="card">' + emptyState('alert', 'Could not load the approvers', e.message,
                '<button class="btn" style="margin-top:14px" data-action="ap-retry">' + icon('reset') + 'Try again</button>') + '</div>';
        });
    }

    var AP_CC_MSG = 'Please Enable Act as Cost Center in Hierarchy Creation screen.';
    /** The corporate of the approver mapping, with all its hierarchies. */
    /** The corporate of the approver mapping: with only the hierarchy chosen at the top (an Act as Cost Center one), once chosen. */
    function apCorp(A) {
        var c = S.c[A.corpId];
        if (!c || !A.ccHier) return c || null;
        var v = {};
        Object.keys(c).forEach(function (k) { v[k] = c[k]; });
        v.departments = c.departments.filter(function (h) { return h.id === A.ccHier; });
        return v;
    }
    /** The corporate's hierarchies with Act as Cost Center = Yes (Hierarchy Creation): [{ id, name }]. */
    function apCcList(A) {
        var cc = A.data && A.data.costCenter;
        if (!cc || cc.error) return [];
        if (cc.hierarchies) return cc.hierarchies;
        return cc.departmentId != null ? [{ id: cc.departmentId, name: cc.name }] : [];
    }
    /** The corporate's cost center hierarchy (Hierarchy Creation), found when the corporate is chosen: no choosing by hand. */
    function apHierTop(A) {
        var list = apCcList(A);
        if (!A.ccHier || !list.some(function (h) { return h.id === A.ccHier; })) A.ccHier = list.length ? list[0].id : null;
    }
    /**
     * Act as Cost Center (Hierarchy Creation), checked when a hierarchy value is picked: approvers are mapped only on the
     * corporate's cost center hierarchy. null = it may be used, otherwise the message to show.
     */
    function apCcProblem(A, deptId) {
        var cc = A.data && A.data.costCenter;
        if (!cc) return null;   // an older server: no check
        if (cc.error) return cc.error;
        return apCcList(A).some(function (h) { return h.id === deptId; }) ? null : AP_CC_MSG;
    }
    /** The Info message (as the old Approver Mapping showed it), with an OK button. */
    function apCcInfo(msg) {
        var ov = document.createElement('div'), m = document.createElement('div');
        ov.className = 'overlay top';
        m.className = 'modal';
        m.setAttribute('data-top', '1');
        m.setAttribute('role', 'alertdialog');
        m.setAttribute('aria-labelledby', 'ap-cc-title');
        m.innerHTML = '<div class="modal-body"><div class="modal-ico">' + svg('info') + '</div><h3 id="ap-cc-title">Info</h3><p>' + esc(msg || AP_CC_MSG) + '</p></div>' +
            '<div class="modal-foot"><button class="btn btn-primary" data-r="1" type="button">OK</button></div>';
        LAYER.appendChild(ov);
        LAYER.appendChild(m);
        function done() { ov.remove(); m.remove(); document.removeEventListener('keydown', key, true); }
        function key(e) { if (e.key === 'Escape' || e.key === 'Enter') { e.preventDefault(); e.stopPropagation(); done(); } }
        document.addEventListener('keydown', key, true);
        ov.addEventListener('click', done);
        m.querySelector('[data-r]').addEventListener('click', done);
        m.querySelector('[data-r]').focus();
    }

    function renderApBody() {
        var A = S.ap, el = document.getElementById('ap-body');
        if (!el || !A || !A.data) return;
        var d = A.data, P = A.product, c;
        apHierTop(A);
        var ccErr = d.costCenter && d.costCenter.error;
        if (A.mode === 'all' && (ccErr || (d.costCenter && !apCcList(A).length) || !A.ccHier)) {
            // Nothing to map until a cost center hierarchy is chosen at the top.
            document.getElementById('ap-stats').innerHTML = '';
            var cn = S.c[A.corpId].name;
            el.innerHTML = '<div class="card">' + (ccErr
                ? emptyState('alert', 'Could not check the cost center hierarchy', ccErr, '<button class="btn" style="margin-top:14px" data-action="ap-retry">' + icon('reset') + 'Try again</button>')
                : !apCcList(A).length
                ? emptyState('info', 'Act as Cost Center is not enabled', AP_CC_MSG + ' No hierarchy of ' + cn + ' acts as cost center.',
                    '<a class="btn btn-primary" style="margin-top:14px" href="#/hierarchy-creation">' + icon('grid') + 'Open Hierarchy Creation</a>')
                : emptyState('grid', 'Choose the hierarchy', 'Select a hierarchy at the top. Only the hierarchies of ' + cn + ' with Act as Cost Center = Yes are listed.')) + '</div>';
            if (!ccErr && !apCcList(A).length && A.ccInfo !== A.corpId) { A.ccInfo = A.corpId; apCcInfo(); }
            return;
        }
        c = apCorp(A);
        var prods = ['All'].concat(S.boot.catalog.products);
        var countFor = function (pr) { return d.setups.filter(function (s) { return s.product === pr; }).length; };
        var empIds = {};
        d.setups.forEach(function (s) { if (s.scope === 'Employee') empIds[s.targetId] = 1; });

        document.getElementById('ap-stats').innerHTML =
            '<span class="badge">' + plural((d.combos || []).filter(function (x) { return A.map[apKey('Combo', x.id, P)]; }).length, 'hierarchy') + ' with approvers</span>' +
            '<span class="badge">' + plural(Object.keys(empIds).length, 'employee') + ' with own approvers</span>';

        // Products are chosen inside each set-up ("Product wise" in the approver form), so there are no product tabs here.
        var pwCount = d.setups.filter(function (s) { return s.productWise; }).length;
        var bar = '<div class="info-note" style="margin-bottom:16px">' + icon('info') + '<div>' + (A.ccHier && A.mode === 'all' ? 'Approvers are mapped on <b>' + esc(c.departments[0].name) + '</b>, a hierarchy that acts as cost center (Hierarchy Creation).<br>' : '') + '<b>Actions &amp; approvals</b> — each set-up applies to every product, or is <b>product wise</b>: product groups (Airline, other products, contracted accommodation…) each with their own book type and approvers.' +
            (pwCount ? ' <span class="badge badge-primary" style="margin-left:4px">' + plural(pwCount, 'product-wise set-up') + '</span>' : '') + '</div></div>';

        if (A.mode !== 'all' && A.mode !== 'emp') {
            // Corporate tab: one set of approvers for everyone of the corporate (no hierarchy needed);
            // a hierarchy value (Hierarchy tab) or an employee (Employee tab) with their own wins.
            var corp = S.c[A.corpId];
            var cOwn0 = A.map[apKey('Corporate', corp.id, P)], cAll0 = !cOwn0 && P !== 'All' ? A.map[apKey('Corporate', corp.id, 'All')] || null : null;
            var byPol = apPolicyInfo().on, pSets = byPol ? d.policyApprovals || [] : [], edit = cOwn0 || pSets.length;   // Edit opens the screen of the Approval Type
            el.innerHTML = bar + '<div class="card ap-combo-card"><div class="ap-combo-head"><span class="dept-ico">' + svg('building') + '</span>' +
                '<div class="grow" style="min-width:0"><div class="strong">' + esc(corp.name) + '</div><div class="cell-sub">Everyone in the corporate' +
                (corp.employeeCount != null ? ' · ' + plural(corp.employeeCount, 'employee') : '') + '</div></div>' +
                '<div class="row" style="gap:4px"><button class="btn btn-sm' + (edit ? '' : ' btn-primary') + '" data-action="ap-edit-corp" data-id="' + corp.id + '">' + icon(edit ? 'edit' : 'plus') + (edit ? 'Edit approvers' : 'Set approvers') + '</button>' +
                (cOwn0 ? '<button class="icon-btn" data-action="ap-del-corp" data-id="' + corp.id + '" title="Remove these approvers" aria-label="Remove">' + svg('trash') + '</button>' : '') + '</div></div>' +
                '<div class="ap-combo-body">' + paSummary(pSets) + '<div class="field-label" style="margin-bottom:4px">' + (pSets.length ? 'All other policies' : 'Approvers') + '</div>' + apSummary(cOwn0 || cAll0, !cOwn0) + '<div style="margin-top:6px">' +
                (cOwn0 ? '<span class="src src-Corporate">Set here</span>' : cAll0 ? '<span class="src src-Corporate">From All products</span>' : '<span class="src src-None">Not configured</span>') +
                '</div><div class="field-hint" style="margin-top:8px">A hierarchy value (Hierarchy tab) or an employee (Employee tab) with their own approvers wins over these.</div></div></div>';
            return;
        }
        // ---- departments, each with its levels (L1, L2, L3…)
        var fromTag = function (own, eff) {
            if (own) return '<span class="src src-' + own.scope + '">' + (P === 'All' ? 'Set here' : P + ' setting') + '</span>';
            if (!eff.setup) return '<span class="src src-None">Not configured</span>';
            if (eff.scope === 'Department') return '<span class="src src-Department">From hierarchy' + (eff.prod !== P ? ' · All products' : '') + '</span>';
            return '<span class="src src-' + eff.scope + '">' + scopeLabel(eff.scope) + ' · All products</span>';
        };

        // Hierarchy: one dropdown per hierarchy (Location, Department, Job band, Cost center), each ALL or one value —
        // like General Rights › Hierarchy. The approvers shown are those of exactly that combination.
        var pick = A.pick || {};
        var cur = A.combo && (d.combos || []).filter(function (x) { return x.id === A.combo; })[0];
        var acid = c.id;
        A.pick = pick;
        var apSel = hierPick(c, pick, 'data-ap-hier', function () { if (S.ap === A && A.corpId === acid) renderApBody(); });
        var hierRow = apSel.html;

        var chosen;
        if (A.comboBusy) chosen = '<div class="card ap-combo-card"><div class="loading-screen" style="padding:30px"><div class="spinner"></div></div></div>';
        else if (!cur) chosen = '<div class="card ap-combo-card">' + emptyState('grid', 'Choose the hierarchy',
            'Pick a value in one or more hierarchies above (leave the others at ALL) to see and set the approvers for everyone who matches.') + '</div>';
        else {
            var cOwn = A.map[apKey('Combo', cur.id, P)], cEff = cOwn ? { setup: cOwn, scope: 'Combo', prod: P } : apComboEff(A, cur.values, P, cur.id);
            var cFrom = cOwn ? '<span class="src src-Combo">Set here</span>'
                : cEff.setup ? '<span class="src src-Combo" title="' + esc(cEff.combo ? cEff.combo.label : '') + '">From ' + esc(cEff.combo ? cEff.combo.label : 'a broader hierarchy') + '</span>'
                : '<span class="src src-None">Not configured</span>';
            chosen = '<div class="card ap-combo-card"><div class="ap-combo-head"><span class="dept-ico">' + svg('grid') + '</span>' +
                '<div class="grow" style="min-width:0"><div class="strong">' + esc(cur.label) + '</div><div class="cell-sub">' + plural(cur.employeeCount, 'employee') + ' match' + (cur.employeeCount === 1 ? 'es' : '') + '</div></div>' +
                '<div class="row" style="gap:4px"><button class="btn btn-sm' + (cOwn ? '' : ' btn-primary') + '" data-action="ap-edit-combo" data-id="' + cur.id + '">' + icon(cOwn ? 'edit' : 'plus') + (cOwn ? 'Edit approvers' : 'Set approvers') + '</button>' +
                (cOwn ? '<button class="icon-btn" data-action="ap-del-combo" data-id="' + cur.id + '" title="Remove these approvers" aria-label="Remove">' + svg('trash') + '</button>' : '') + '</div></div>' +
                '<div class="ap-combo-body"><div class="field-label" style="margin-bottom:4px">Approvers</div>' + apSummary(cEff.setup, !cOwn) + '<div style="margin-top:6px">' + cFrom + '</div></div></div>';
        }

        var aemps = apSel.count == null ? null : { length: apSel.count }, awhat = hierWhat(c, pick);
        if (A.mode === 'emp') {
            // Search for one person in the selection on the server; the chosen one is shown with their approvers.
            var apicked = A.hEmpId ? S.people[A.hEmpId] || null : null;
            if (A.hEmpId && !apicked && !A.hEmpBusy) apLoadEmp(A, A.hEmpId);
            chosen = '<div class="card ap-combo-card"><div class="card-pad">' +
                '<div class="combo"><label class="field-label" for="ap-hq">Select employee in ' + esc(awhat) + (aemps ? ' · ' + plural(aemps.length, 'employee') : '') + '</label>' +
                '<div class="input-icon">' + icon('search') + '<input class="input" id="ap-hq" type="text" autocomplete="off" spellcheck="false" placeholder="Type an employee name or employee ID…" value="' + esc(A.hq || '') + '"/></div>' +
                '<div class="combo-list" id="ap-hres" role="listbox" hidden></div></div>' +
                '<div class="field-hint" style="margin-top:6px">Set approvers for one person; theirs win over the hierarchy’s.</div></div>' +
                (A.hEmpId ? '<div id="ap-hemps">' + apHierEmpRows(A, apicked ? [apicked] : null) + '</div>' : '') + '</div>';
        }
        var levels = '<div class="card" style="margin-bottom:16px"><div class="card-pad"><div class="dept-toolbar" style="margin-bottom:12px"><div><h3 class="card-title">Hierarchy</h3>' +
            '<p class="card-sub">Choose a value in one or more hierarchies; leave the rest at ALL.</p></div></div>' + hierRow +
            '</div></div>' +
            chosen + '<div style="height:18px"></div>';
        // ---- employees with their own approvers (for this tab)
        var emps = A.data.employees.filter(function (e) {
            return A.map[apKey('Employee', e.id, P)] || (P !== 'All' && A.map[apKey('Employee', e.id, 'All')]);
        }).sort(byName);
        var empRows = emps.map(function (e) {
            var own = A.map[apKey('Employee', e.id, P)], eff = apEmpEff(A, e, P);
            return '<tr><td><div class="row">' + avatar(e.name) + '<div style="min-width:0"><div class="cell-main ellipsis">' + esc(e.name) + '</div><div class="cell-sub mono">' + esc(e.code) + '</div></div></div></td>' +
                '<td class="hide-sm"><div class="small strong ellipsis">' + esc(e.departmentName || '') + '</div><span class="badge">' + esc(e.levelName || '') + '</span></td>' +
                '<td>' + apSummary(eff.setup, !own) + (!own ? '<div class="cell-sub" style="margin-top:4px">From their All products setting</div>' : '') + '</td>' +
                '<td class="rp-act-cell">' + (own
                    ? rowActions('data-action="ap-edit-emp" data-id="' + e.id + '"', 'data-action="ap-del-emp" data-id="' + e.id + '"', { editTitle: 'Edit the ' + prodLabel(P) + ' setting', delTitle: 'Remove the ' + prodLabel(P) + ' setting — they will follow their level or hierarchy again' })
                    : '<div class="rp-row-actions"><button class="btn btn-sm" data-action="ap-edit-emp" data-id="' + e.id + '">' + icon('plus') + 'Set for ' + P + '</button></div>') + '</td></tr>';
        }).join('');
        var employees = '<div class="card ap-emp-card" style="margin-bottom:18px"><div class="card-head" style="flex-wrap:wrap"><div><h3 class="card-title">Employee-wise approvers</h3>' +
            '<p class="card-sub">Search for an employee by name or employee ID, pick them, and map approvers just for that person. This replaces their level’s and hierarchy’s approvers' + (P === 'All' ? '' : ' for ' + P) + '.</p></div>' +
            '<span class="badge badge-primary">' + plural(emps.length, 'employee') + ' mapped</span></div>' +
            '<div class="card-pad" style="padding-top:14px">' +
            '<div class="combo" id="ap-combo"><label class="field-label" for="ap-q">Select employee</label>' +
            '<div class="input-icon">' + icon('search') + '<input class="input" id="ap-q" type="text" autocomplete="off" spellcheck="false" role="combobox" aria-autocomplete="list" aria-expanded="false" aria-controls="ap-results" placeholder="Type an employee name or employee ID…" value="' + esc(A.q) + '"/></div>' +
            '<div class="combo-list" id="ap-results" role="listbox" aria-label="Matching employees" hidden></div></div>' +
            '<div class="field-hint" style="margin-top:6px">Type at least 2 characters. Use ↑ ↓ to move and Enter to select.</div></div>' +
            (empRows ? '<div class="table-wrap"><table class="tbl"><thead><tr><th>Employee</th><th class="hide-sm">Hierarchy · Level</th><th>Approvers' + (P === 'All' ? '' : ' (' + P + ')') + '</th><th></th></tr></thead><tbody>' + empRows + '</tbody></table></div>'
                : '<div class="small muted" style="padding:0 20px 18px">No employee has their own approvers' + (P === 'All' ? '' : ' for ' + P) + ' yet. Search above to map one.</div>') + '</div>';


        // Two views: Departments & levels, or Employee-wise approvers (only one is shown at a time).
        var view = A.view === 'emp' ? 'emp' : 'dept';
        var viewTabs = '<div class="tabs ap-views" role="tablist" aria-label="Approver mapping">' +
            '<button type="button" role="tab" class="tab' + (view === 'dept' ? ' on' : '') + '" aria-selected="' + (view === 'dept') + '" data-action="ap-view" data-v="dept">' + icon('grid') + 'Hierarchy <span class="n">' + d.departments.length + '</span></button>' +
            '<button type="button" role="tab" class="tab' + (view === 'emp' ? ' on' : '') + '" aria-selected="' + (view === 'emp') + '" data-action="ap-view" data-v="emp">' + icon('user') + 'Employee-wise approvers <span class="n">' + emps.length + '</span></button></div>';

        el.innerHTML = bar + levels;   // no Employee-wise tab: people are picked under Hierarchy › Specific employee
        var hq = document.getElementById('ap-hq');
        if (hq) {
            var apFind = debounce(function () {
                var text = (A.hq || '').trim(), my = A.hqSeq = (A.hqSeq || 0) + 1;
                if (!text) { A.hres = null; apHierShowResults(A, null); return; }
                hierEmpPage(c, A.pick || {}, text, null, 8).then(function (d) {
                    if (S.ap !== A || my !== A.hqSeq) return;
                    A.hres = d.items || [];
                    apHierShowResults(A, A.hres);
                }).catch(function (e) { toast(e.message, 'err'); });
            }, 250);
            hq.addEventListener('input', function () { A.hq = hq.value; apFind(); });
            hq.addEventListener('focus', function () { if (A.hres && (A.hq || '').trim()) apHierShowResults(A, A.hres); });
            hq.addEventListener('blur', function () { setTimeout(function () { var l = document.getElementById('ap-hres'); if (l) l.hidden = true; }, 150); });
            document.getElementById('ap-hres').addEventListener('mousedown', function (ev) { ev.preventDefault(); });
        }
        [].forEach.call(el.querySelectorAll('select[data-ap-hier]'), function (sel) {
            sel.addEventListener('change', function () {
                A.pick = A.pick || {};
                var hid = +sel.getAttribute('data-ap-hier'), ccMsg = sel.value && A.mode === 'all' ? apCcProblem(A, hid) : null;
                if (ccMsg) {
                    // Not the Act as Cost Center hierarchy: keep the previous choice and say why.
                    sel.value = A.pick[hid] ? String(A.pick[hid]) : '';
                    apCcInfo(ccMsg);
                    return;
                }
                A.pick[sel.getAttribute('data-ap-hier')] = sel.value ? +sel.value : null;
                A.hEmpId = null; A.hq = ''; A.hres = null;
                hierSettle(apCorp(A) || S.c[A.corpId], A.pick).then(function () { if (S.ap === A) apComboGo(A); });
            });
        });
        renderApBulk();
        renderApResults();
        renderApCheck();

        var q = document.getElementById('ap-q');
        if (!q) return;   // Departments & levels view: no employee search on screen
        q.addEventListener('input', function () { A.q = q.value; A.results = null; A.hl = 0; A.comboOpen = true; renderApResults(); apSearch(A, 'q'); });
        q.addEventListener('focus', function () { if (A.q.trim().length >= 2) { A.comboOpen = true; renderApResults(); } });
        // Keep focus in the box while clicking an option, so the click always lands.
        document.getElementById('ap-results').addEventListener('mousedown', function (ev) { ev.preventDefault(); });
        q.addEventListener('blur', function () { setTimeout(function () { if (S.ap === A && document.activeElement !== q) { A.comboOpen = false; renderApResults(); } }, 150); });
        q.addEventListener('keydown', function (ev) {
            var list = A.results || [];
            if (ev.key === 'ArrowDown' || ev.key === 'ArrowUp') {
                if (!list.length) return;
                ev.preventDefault();
                A.comboOpen = true;
                A.hl = ((A.hl || 0) + (ev.key === 'ArrowDown' ? 1 : -1) + list.length) % list.length;
                renderApResults();
            } else if (ev.key === 'Enter') {
                if (A.comboOpen && list[A.hl || 0]) { ev.preventDefault(); apPickEmployee(list[A.hl || 0].id); }
            } else if (ev.key === 'Escape') {
                if (A.comboOpen) { ev.preventDefault(); ev.stopPropagation(); A.comboOpen = false; renderApResults(); }
            }
        });
    }

    /** Searches employees of the current corporate for the "add" box (kind 'q') or the look-up box (kind 'check'). */
    var apSearch = debounce(function (A, kind) {
        var text = (kind === 'q' ? A.q : A.checkQ).trim();
        if (text.length < 2) return;
        var my = kind === 'q' ? ++A.seq : ++A.checkSeq;
        api('Employees?' + qs({ corporateId: A.corpId, q: text, pageSize: 8 })).then(function (res) {
            if (S.ap !== A || my !== (kind === 'q' ? A.seq : A.checkSeq)) return;
            res.items.forEach(function (p) { S.people[p.id] = p; });
            if (kind === 'q') { A.results = res.items; renderApResults(); } else { A.checkResults = res.items; renderApCheck(); }
        }).catch(function (e) { toast(e.message, 'err'); });
    }, 220);

    function apSearching() { return '<div class="row small muted" style="padding:10px 4px"><span class="spinner" style="width:14px;height:14px;border-width:2px"></span>Searching…</div>'; }

    /** Wraps the parts of `text` that match the search words in <mark> (input is escaped). */
    function markMatch(text, q) {
        var out = esc(text);
        q.trim().split(/\s+/).filter(function (t) { return t.length >= 2; }).forEach(function (t) {
            var re = new RegExp('(' + esc(t).replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + ')', 'ig');
            out = out.replace(re, '<mark>$1</mark>');
        });
        return out;
    }

    // Employee search dropdown (Employee-wise approvers).
    function renderApResults() {
        var A = S.ap, el = document.getElementById('ap-results'), input = document.getElementById('ap-q');
        if (!el) return;
        var show = A.comboOpen && A.q.trim().length >= 2;
        el.hidden = !show;
        if (input) input.setAttribute('aria-expanded', String(show));
        if (!show) { el.innerHTML = ''; return; }
        if (!A.results) { el.innerHTML = apSearching(); return; }
        if (!A.results.length) { el.innerHTML = '<div class="small muted" style="padding:12px">No employee in ' + esc(S.c[A.corpId].name) + ' matches “' + esc(A.q.trim()) + '”.</div>'; return; }
        var P = A.product;
        el.innerHTML = A.results.map(function (e, i) {
            var own = A.map[apKey('Employee', e.id, P)] || A.map[apKey('Employee', e.id, 'All')];
            var eff = apEmpEff(A, e, P);
            var state = own ? '<span class="src src-Employee">Own approvers</span>'
                : eff.setup ? '<span class="src src-' + eff.scope + '">From ' + scopeLabel(eff.scope).toLowerCase() + '</span>' : '<span class="src src-None">Not configured</span>';
            return '<div class="combo-opt' + (i === (A.hl || 0) ? ' hl' : '') + '" role="option" id="ap-opt-' + e.id + '" aria-selected="' + (i === (A.hl || 0)) + '" data-action="ap-pick-emp" data-id="' + e.id + '">' +
                avatar(e.name) + '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + markMatch(e.name, A.q) + ' <span class="mono small muted">' + markMatch(e.code, A.q) + '</span></div>' +
                '<div class="cell-sub ellipsis">' + esc((e.departmentName ? e.departmentName + ' › ' : '') + (e.levelName || '')) + (e.designation && (e.levelName || '').indexOf(e.designation) < 0 ? ' · ' + esc(e.designation) : '') + '</div></div>' +
                '<div class="combo-state hide-sm">' + state + '</div></div>';
        }).join('');
        if (input && A.results[A.hl || 0]) input.setAttribute('aria-activedescendant', 'ap-opt-' + A.results[A.hl || 0].id);
        var hl = el.querySelector('.combo-opt.hl');
        if (hl && hl.scrollIntoView) hl.scrollIntoView({ block: 'nearest' });
    }

    /** Selecting an employee from the dropdown opens their approver mapping form. */
    function apPickEmployee(id) {
        var A = S.ap;
        A.q = ''; A.results = null; A.comboOpen = false; A.hl = 0;
        var input = document.getElementById('ap-q');
        if (input) { input.value = ''; input.blur(); }
        renderApResults();
        openEmployeeApprovers(id);
    }

    function renderApCheck() {
        var A = S.ap, el = document.getElementById('ap-check');
        if (!el) return;
        if (A.check) {
            var e = A.check;
            el.innerHTML = '<div class="exc-row" style="border-bottom:0">' + avatar(e.name) + '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + esc(e.name) + '</div><div class="cell-sub ellipsis">' + empWhere(e) + '</div></div>' +
                '<button class="btn btn-sm btn-ghost" data-action="ap-edit-emp" data-id="' + e.id + '">' + icon('edit') + 'Set approvers</button></div>' +
                '<table class="tbl ap-check"><tbody>' + S.boot.catalog.products.map(function (pr) {
                    var eff = apEmpEff(A, e, pr);
                    return '<tr><td style="width:90px"><span class="row strong" style="gap:6px">' + icon(PRODUCT_ICON[pr]) + pr + '</span></td><td>' + apSummary(eff.setup) + '</td><td class="hide-sm" style="text-align:right">' + apSource(eff) + '</td></tr>';
                }).join('') + '</tbody></table>';
            return;
        }
        if (A.checkQ.trim().length < 2) { el.innerHTML = '<div class="small muted" style="padding:12px 4px 2px">Type at least two letters of a name, code or email.</div>'; return; }
        if (!A.checkResults) { el.innerHTML = apSearching(); return; }
        el.innerHTML = '<div class="ap-results">' + (A.checkResults.length ? A.checkResults.map(function (x) {
            return '<div class="exc-row">' + avatar(x.name) + '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + esc(x.name) + '</div><div class="cell-sub ellipsis">' + empWhere(x) + '</div></div>' +
                '<button class="btn btn-sm" data-action="ap-check-pick" data-id="' + x.id + '">View</button></div>';
        }).join('') : '<div class="small muted" style="padding:10px 4px">No employees match.</div>') + '</div>';
    }

    function renderApBulk() {
        var A = S.ap, el = document.getElementById('ap-bulk');
        if (!el) return;
        var ids = Object.keys(A.sel).map(Number);
        var withOwn = ids.filter(function (id) { return A.map[apKey('Level', id, A.product)]; }).length;
        el.innerHTML = ids.length ? '<div class="bulk-bar"><b>' + plural(ids.length, 'level') + ' selected</b><span class="grow"></span>' +
            '<button class="btn btn-sm btn-primary" data-action="ap-bulk-set">' + icon('approval') + 'Set approvers' + (A.product === 'All' ? '' : ' for ' + A.product) + '</button>' +
            (withOwn ? '<button class="btn btn-sm" data-action="ap-bulk-del">' + icon('trash') + 'Remove ' + prodLabel(A.product) + ' setting</button>' : '') +
            '<button class="btn btn-sm" data-action="ap-clear" aria-label="Clear selection">' + icon('x') + '</button></div>' : '';
    }

    function openLevelApprovers(ids) {
        var A = S.ap, P = A.product;
        var own = ids.length === 1 ? A.map[apKey('Level', ids[0], P)] : null;
        var first = apLevelEff(A, ids[0], P);
        var lv = S.lv[ids[0]];
        openApproverForm({
            scope: 'Level', ids: ids, product: P, own: own, base: own ? null : first.setup,
            baseFrom: first.setup ? (first.scope === 'Department' ? 'the hierarchy' : 'the level') + ' · ' + prodLabel(first.prod) : '',
            title: ids.length === 1 && lv ? levelPath(ids[0]) : plural(ids.length, 'level'),
            sub: S.c[A.corpId].name
        });
    }

    /** Matching people under the Approvers search box (name or employee ID), at most 8. */
    function apHierShowResults(A, list) {
        var el = document.getElementById('ap-hres');
        if (!el) return;
        var q = (A.hq || '').trim();
        if (!q || !list) { el.hidden = true; el.innerHTML = ''; return; }
        var P = A.product;
        var rows = list.filter(function (e) { return matches(q, e.name + ' ' + e.code + ' ' + (e.email || '')); }).slice(0, 8);
        el.hidden = false;
        el.innerHTML = rows.length ? rows.map(function (e) {
            var own = A.map[apKey('Employee', e.id, P)] || A.map[apKey('Employee', e.id, 'All')], eff = apEmpEff(A, e, P);
            var state = own ? '<span class="src src-Employee">Own approvers</span>'
                : eff.setup ? '<span class="src src-' + eff.scope + '">From ' + scopeLabel(eff.scope).toLowerCase() + '</span>' : '<span class="src src-None">Not configured</span>';
            return '<div class="combo-opt" role="option" data-action="ap-hpick-emp" data-id="' + e.id + '">' + avatar(e.name) +
                '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + markMatch(e.name, q) + ' <span class="mono small muted">' + markMatch(e.code, q) + '</span></div>' +
                '<div class="small muted ellipsis">' + esc(e.designation || e.levelName || '') + '</div></div>' + state + '</div>';
        }).join('') : '<div class="small muted" style="padding:12px">No employee in this selection matches “' + esc(q) + '”.</div>';
    }

    /** Reads people by id from the server (Data/DirEmployees?ids=) into S.people. */
    function loadPeople(ids) {
        ids = ids.filter(function (id) { return id && !S.people[id]; });
        if (!ids.length) return Promise.resolve();
        return api('DirEmployees?' + qs({ ids: ids.join(',') })).then(function (d) {
            (d.items || []).forEach(function (e) { S.people[e.id] = e; });
        });
    }
    /** The person chosen under Approvers › Specific employee, when only their id is known (e.g. a jump from Overview). */
    function apLoadEmp(A, id) {
        A.hEmpBusy = true;
        loadPeople([id]).then(function () {
            A.hEmpBusy = false;
            if (S.ap !== A || A.hEmpId !== id) return;
            if (!S.people[id]) { A.hEmpId = null; toast('Could not load that employee.', 'err'); }
            renderApBody();
        }).catch(function (e) { A.hEmpBusy = false; toast(e.message, 'err'); });
    }

    /** Approvers › Hierarchy › Specific employee: the chosen person with their approvers. */
    function apHierEmpRows(A, list) {
        if (!list) return '<div class="loading-screen" style="padding:24px"><div class="spinner"></div></div>';
        var P = A.product, q = A.hq || '';
        var rows = list.filter(function (e) { return matches(q, e.name + ' ' + e.code + ' ' + (e.email || '')); });
        if (!rows.length) return '<div class="small muted" style="padding:16px 20px">No employees match.</div>';
        var shown = rows.slice(0, 200);
        return '<div class="table-wrap" style="max-height:460px;overflow:auto"><table class="tbl"><thead><tr><th>Employee</th><th>Approvers' + (P === 'All' ? '' : ' (' + P + ')') + '</th><th></th></tr></thead><tbody>' +
            shown.map(function (e) {
                var own = A.map[apKey('Employee', e.id, P)], eff = apEmpEff(A, e, P);
                var from = own ? '<span class="src src-Employee">Own approvers</span>'
                    : eff.setup ? '<span class="src src-' + eff.scope + '">' + (eff.scope === 'Employee' ? 'Own · All products' : eff.combo ? 'From ' + esc(eff.combo.label) : 'From ' + scopeLabel(eff.scope).toLowerCase()) + '</span>'
                    : '<span class="src src-None">Not configured</span>';
                return '<tr><td><div class="row">' + avatar(e.name) + '<div style="min-width:0"><div class="cell-main ellipsis">' + esc(e.name) + '</div><div class="cell-sub mono">' + esc(e.code) + '</div></div></div></td>' +
                    '<td>' + apSummary(eff.setup, !own) + '<div style="margin-top:4px">' + from + '</div></td>' +
                    '<td class="rp-act-cell">' + (own
                        ? rowActions('data-action="ap-edit-emp" data-id="' + e.id + '"', 'data-action="ap-del-emp" data-id="' + e.id + '"', { editTitle: 'Edit their own approvers', delTitle: 'Remove their own approvers' })
                        : '<div class="rp-row-actions"><button class="btn btn-sm btn-primary" data-action="ap-edit-emp" data-id="' + e.id + '">' + icon('plus') + 'Set approvers</button></div>') + '</td></tr>';
            }).join('') + '</tbody></table></div>' +
            (rows.length > shown.length ? '<div class="small muted" style="padding:10px 20px">Showing 200 of ' + fmt(rows.length) + ' — search to narrow.</div>' : '');
    }

    /** Keeps a combination the server returned (and drops the ones it removed as unused). */
    function apComboAdd(A, x) {
        var rm = x.removed || [];
        rm.forEach(function (id) { delete S.combo[id]; });
        S.combo[x.id] = { id: x.id, corporateId: x.corporateId, values: x.values };
        if (!A || !A.data) return;
        A.data.combos = (A.data.combos || []).filter(function (y) { return y.id !== x.id && rm.indexOf(y.id) < 0; });
        A.data.combos.push({ id: x.id, values: x.values, label: x.label, rank: x.rank, employeeCount: x.employeeCount });
    }

    /** The dropdowns changed: show the combination of the chosen values (created on the server the first time). */
    function apComboGo(A) {
        var c = apCorp(A);
        if (!c) return;
        var vals = c.departments.map(function (h) { return (A.pick || {})[h.id]; }).filter(Boolean);
        var my = A.comboSeq = (A.comboSeq || 0) + 1;
        if (!vals.length) { A.combo = null; A.comboBusy = false; renderApBody(); return; }
        var key = vals.slice().sort(function (a, b) { return a - b; }).join(',');
        var hit = (A.data.combos || []).filter(function (x) { return x.values.slice().sort(function (a, b) { return a - b; }).join(',') === key; })[0];
        if (hit) { A.combo = hit.id; A.comboBusy = false; renderApBody(); return; }
        A.comboBusy = true; renderApBody();
        api('Combo', { corporateId: A.corpId, values: vals }).then(function (x) {
            if (S.ap !== A || my !== A.comboSeq) return;
            A.comboBusy = false;
            apComboAdd(A, x);
            A.combo = x.id;
            renderApBody();
        }).catch(function (e) { if (my === A.comboSeq) { A.comboBusy = false; renderApBody(); } toast(e.message, 'err'); });
    }

    /** Approver form for a hierarchy combination (made sure to exist first, as unused ones are cleaned up). */
    function openComboApprovers(id) {
        var A = S.ap, P = A.product, x = (A.data.combos || []).filter(function (c) { return c.id === id; })[0];
        if (!x) return;
        api('Combo', { corporateId: A.corpId, values: x.values }).then(function (y) {
            if (S.ap !== A) return;
            apComboAdd(A, y);
            A.combo = y.id;
            A.pick = comboPick(S.combo[y.id]);
            renderApBody();
            var own = A.map[apKey('Combo', y.id, P)], eff = apComboEff(A, y.values, P, y.id);
            openApproverForm({
                scope: 'Combo', ids: [y.id], product: P, own: own, base: own ? null : eff.setup,
                baseFrom: eff.setup ? (eff.combo ? eff.combo.label : 'a broader hierarchy') + ' · ' + prodLabel(eff.prod) : '',
                title: y.label, sub: S.c[A.corpId].name + ' · ' + plural(y.employeeCount, 'employee') + ' match'
            });
        }).catch(function (e) { toast(e.message, 'err'); });
    }

    function openDeptApprovers(did) {
        var A = S.ap, P = A.product, dep = S.dp[did];
        var own = A.map[apKey('Department', did, P)], eff = apDeptEff(A, did, P);
        openApproverForm({
            scope: 'Department', ids: [did], product: P, own: own, base: own ? null : eff.setup,
            baseFrom: eff.setup ? 'the hierarchy · ' + prodLabel(eff.prod) : '',
            title: (dep ? dep.dept.name : 'Hierarchy') + ' — hierarchy default',
            sub: S.c[A.corpId].name + ' · applies to every level unless a level has its own'
        });
    }

    function openCorpApprovers(cid) {
        // The Approval Type and the policies may have changed since the page was loaded: read them again first.
        var A0 = S.ap;
        var openBySetting = function () { if (apPolicyInfo().on) paOpenModal(); else showCorpApprovers(cid); };
        api('Approvers?' + qs({ corporateId: cid })).then(function (d) {
            if (S.ap !== A0 || !A0.data) return;
            A0.data.policyApprover = d.policyApprover;
            A0.data.policyApprovals = d.policyApprovals;
            d.setups.forEach(function (s) { A0.map[apKey(s.scope, s.targetId, s.product)] = s; });
            d.people.forEach(function (p) { S.people[p.id] = p; });
            renderApBody();
            openBySetting();
        }).catch(function (e) {
            toast(e.message, 'err');
            if (S.ap === A0 && A0.data) openBySetting();   // could not be read again (e.g. too many requests): open with what is loaded
        });
    }
    function showCorpApprovers(cid) {
        var A = S.ap, P = A.product, corp = S.c[cid];
        var own = A.map[apKey('Corporate', cid, P)], base = !own && P !== 'All' ? A.map[apKey('Corporate', cid, 'All')] || null : null;
        openApproverForm({
            scope: 'Corporate', ids: [cid], product: P, own: own, base: base, baseFrom: base ? 'the corporate · All products' : '',
            title: (corp ? corp.name : 'Corporate') + ' — corporate approvers',
            sub: 'Everyone in the corporate, unless a hierarchy value or an employee has their own'
        });
    }

    function openEmployeeApprovers(id) {
        var A = S.ap, P = A.product, e = S.people[id];
        if (!e) return;
        var own = A.map[apKey('Employee', id, P)], eff = apEmpEff(A, e, P);
        openApproverForm({
            scope: 'Employee', ids: [id], product: P, own: own, base: own ? null : eff.setup,
            baseFrom: eff.setup ? (eff.scope === 'Employee' ? 'their own' : eff.scope === 'Level' ? 'their level' : 'their hierarchy') + ' · ' + prodLabel(eff.prod) : '',
            title: e.name, sub: e.code + ' · ' + (e.departmentName ? e.departmentName + ' › ' : '') + e.levelName + ' · own approvers'
        });
    }

    function deleteApprovers(scope, ids, label) {
        var A = S.ap, P = A.product;
        var after = scope === 'Corporate' ? 'Employees without a hierarchy or their own approvers will have none.' : scope === 'Combo' ? 'Everyone who matches will follow a broader hierarchy that has approvers, if any.' : scope === 'Employee' ? (P === 'All' ? 'They will follow their level’s or hierarchy’s approvers again.' : 'Their ' + P + ' bookings will follow their All products setting, or their level and hierarchy.')
            : scope === 'Level' ? (P === 'All' ? 'These levels will follow their hierarchy’s approvers again.' : 'Their ' + P + ' bookings will follow the level’s All products setting, or the hierarchy.')
            : (P === 'All' ? 'Levels without a setting of their own will have no approvers for products without a hierarchy setting.' : 'The hierarchy’s ' + P + ' bookings will follow its All products setting.');
        confirmBox({ title: 'Remove these approvers?', html: '<b>' + esc(label) + '</b>: ' + esc(after), ok: 'Remove', danger: true }).then(function (ok) {
            if (!ok) return;
            api('DeleteApprover', { scope: scope, targetIds: ids, product: P }).then(function () {
                toast('Approvers removed for ' + label);
                if (scope === 'Level') A.sel = {};
                return loadAp(A);
            }).catch(function (e) { toast(e.message, 'err'); });
        });
    }

    // ---------------- Policy Based Approver: what Set / Edit approvers of a corporate opens while the Approval Type is "Policy based Approval" (else: openApproverForm).
    // Pick a policy and add the approver designations. When approval is needed is set in the policy's own rights, not here.

    var PA_MAX_DES = 12;
    var paSeq = 0;
    function paId() { return ++paSeq; }
    function paStored(policyId) { return ((S.ap && S.ap.data && S.ap.data.policyApprovals) || []).filter(function (x) { return x.policyId === policyId; })[0] || null; }
    function paBlank() { return { des: [] }; }
    /** The stored set-up as the screen edits it. One saved while the screen still had a grid takes the type from its grid. */
    function paModel(s) {
        var inGrid = function (name, type) {
            return ((s && s.rows) || []).some(function (r) { return (r.roles || []).some(function (o) { return o.designation === name && o.type === type; }); });
        };
        return {
            des: ((s && s.designations) || []).map(function (x) {
                return { id: paId(), name: x.name, mode: x.mode, email: x.email || '', type: x.type || (!inGrid(x.name, 'Approval') && inGrid(x.name, 'Intimation') ? 'Intimation' : 'Approval') };
            })
        };
    }

    /** What is wrong with the set-up, or null. The server checks everything again when saving. */
    function paCheck(m) {
        var i;
        if (!m.des.length) return 'Add at least one designation.';
        for (i = 0; i < m.des.length; i++) {
            m.des[i].email = (m.des[i].email || '').trim();
            if (m.des[i].mode === 'Fixed' && !/^[^@\s,;]+@[^@\s,;]+\.[^@\s,;.]+$/.test(m.des[i].email)) return m.des[i].name + ': enter a valid approver e-mail.';
        }
        if (!m.des.some(function (x) { return x.type === 'Approval'; })) return 'Set at least one designation to Approval.';
        return null;
    }

    function paPayload(V) {
        return { policyId: V.policyId, designations: V.m.des.map(function (x) { return { name: x.name, mode: x.mode, email: x.mode === 'Fixed' ? x.email : null, type: x.type }; }) };
    }

    function paOptions(list, cur) { return list.map(function (x) { return '<option value="' + esc(x[0]) + '"' + (x[0] === cur ? ' selected' : '') + '>' + esc(x[1]) + '</option>'; }).join(''); }

    /** The rights of the policy that ask for approval, as set on the Policies page. Shown only, never changed here. */
    function paRights(V) {
        var p = apPolicyInfo().policies.filter(function (x) { return x.id === V.policyId; })[0], list = (p && p.approvalRights) || [];
        return '<div class="field-hint" style="margin:12px 0 0">' + (list.length ? 'Approval rights of this policy: <b>' + esc(list.join(', ')) + '</b>'
            : 'No right of this policy has the action “Exceptional Approval”. Set it on the Policies page.') + '</div>';
    }

    function paDetails(V) {
        var m = V.m;
        return paRights(V) +
            '<fieldset class="pa-set"><legend>Approver Details</legend><span class="field-label">Designation</span><div class="pa-des-add">' +
            '<div class="tag-input">' + m.des.map(function (x) {
                return '<span class="tag">' + esc(x.name) + '<button type="button" data-pa="des-del" data-id="' + x.id + '" aria-label="Remove ' + esc(x.name) + '">×</button></span>';
            }).join('') + '<input type="text" data-pa-des maxlength="100" aria-label="Designation" placeholder="' + (m.des.length ? '' : 'Type a designation and press Enter') + '" value="' + esc(V.desText) + '"/></div>' +
            '<button type="button" class="btn btn-primary" data-pa="des-add">Apply</button></div>' +
            '<div class="pa-cards">' + m.des.filter(function (x) { return !x.wait; }).map(function (x) {
                return '<fieldset class="pa-set in"><legend>' + esc(x.name) + '</legend><span class="field-label">Approver / Intimation</span><div class="pa-pair">' +
                    '<select class="select pa-role is-' + x.type.toLowerCase() + '" data-pa-type="' + x.id + '" aria-label="' + esc(x.name) + ': approves or is informed">' + paOptions([['Approval', 'Approval'], ['Intimation', 'Intimation']], x.type) + '</select>' +
                    '<select class="select" data-pa-mode="' + x.id + '" aria-label="' + esc(x.name) + ': how the approver is found">' + paOptions([['Fixed', 'Set As Fixed'], ['Profile', 'Based On Profile']], x.mode) + '</select>' +
                    '<input class="input" type="email" data-pa-mail="' + x.id + '" maxlength="100" aria-label="' + esc(x.name) + ': e-mail" placeholder="Approver / Intimation"' +
                    (x.mode === 'Fixed' ? ' value="' + esc(x.email) + '"' : ' disabled') + '/></div></fieldset>';
            }).join('') + '</div></fieldset>';
    }

    /** The policies with their own set-up, for the corporate's card on the page. */
    function paSummary(sets) {
        return sets.map(function (x) {
            return '<div style="margin-bottom:10px"><div class="field-label" style="margin-bottom:4px">' + esc(apPolicyName(x.policyId)) + '</div><div class="row wrap" style="gap:6px"><span class="badge badge-primary">' +
                plural((x.designations || []).length, 'designation') + '</span><span class="small">' + esc((x.designations || []).map(function (y) { return y.name; }).join(', ')) + '</span></div></div>';
        }).join('');
    }

    function paClose() {
        var V = S.pa;
        if (!V) return;
        V.ov.remove(); V.el.remove();
        document.removeEventListener('keydown', V.onKey, true);
        S.pa = null;
    }

    function paOpenModal() {
        closePop();
        paClose();
        var A = S.ap, corp = S.c[A.corpId], ov = document.createElement('div'), el = document.createElement('div');
        var V = { corpId: A.corpId, policyId: 0, m: null, desText: '', dirty: false, err: null, busy: false, ov: ov, el: el };
        ov.className = 'overlay top';
        el.className = 'modal exc-modal ap-modal pa-modal';
        el.setAttribute('data-top', '1');
        el.setAttribute('role', 'dialog');
        el.setAttribute('aria-label', 'Policy based approvers for ' + corp.name);
        V.requestClose = function () {
            if (V.busy) return;
            if (!V.dirty) return paClose();
            confirmBox({ title: 'Discard these changes?', html: 'The approvers have not been saved.', ok: 'Discard', danger: true }).then(function (ok) { if (ok && S.pa === V) paClose(); });
        };
        V.onKey = function (e) { if (e.key === 'Escape' && !LAYER.querySelector('.modal:not(.ap-modal)')) { e.stopPropagation(); V.requestClose(); } };
        document.addEventListener('keydown', V.onKey, true);
        ov.addEventListener('click', V.requestClose);
        LAYER.appendChild(ov);
        LAYER.appendChild(el);
        S.pa = V;
        paListen(el);
        paRender();
        el.querySelector('[data-pa-policy]').focus();
    }

    function paRender() {
        var V = S.pa;
        if (!V) return;
        var el = V.el, list = apPolicyInfo().policies, corp = S.c[V.corpId], has = V.policyId && paStored(V.policyId);
        // Drawn again after each choice: keep the scroll positions and the field in use.
        var body0 = el.querySelector('.exc-body'), top = body0 ? body0.scrollTop : 0, shown0 = V.shown;
        var act = el.contains(document.activeElement) ? document.activeElement : null, again = act && [].slice.call(act.attributes).filter(function (a) { return a.name.indexOf('data-') === 0; })
            .map(function (a) { return '[' + a.name + '="' + a.value + '"]'; }).join('');
        V.shown = V.policyId;
        var top1 = '<div class="pa-top"><label class="field"><span class="field-label">Corporate</span><input class="input" readonly value="' + esc(corp.name) + '"/></label>' +
            '<label class="field"><span class="field-label">Policy Name</span><select class="select" data-pa-policy>' +
            paOptions([['', list.length ? 'Select policy' : 'No policies yet']].concat(list.map(function (p) { return [String(p.id), p.name + (paStored(p.id) ? ' (approvers set)' : '')]; })), String(V.policyId || '')) + '</select></label>' +
            (has ? '<button type="button" class="btn btn-danger" data-pa="remove">' + icon('trash') + 'Remove set-up</button>' : '') + '</div>';
        el.innerHTML = '<div class="exc-head"><div class="modal-ico">' + svg('approval') + '</div><div class="grow" style="min-width:0"><h3>' + esc(corp.name) + ' — policy based approvers</h3>' +
            '<p class="small muted">Set the approvers of each policy</p></div><button type="button" class="icon-btn" data-pa="close" aria-label="Close">' + svg('x') + '</button></div>' +
            '<div class="exc-body">' + top1 + (!V.policyId ? '<div class="field-hint" style="margin:10px 0">Select a policy to set its approvers.</div>' : paDetails(V)) + '</div>' +
            (V.err ? '<div class="pa-err" role="alert">' + icon('alert') + '<span>' + esc(V.err) + '</span></div>' : '') +
            '<div class="modal-foot">' + (!V.policyId ? '<button type="button" class="btn" data-pa="close">Close</button>'
                : '<button type="button" class="btn" data-pa="clear">Clear</button><button type="button" class="btn btn-primary" data-pa="save"' + (V.busy ? ' disabled' : '') + '>' + icon('check') + 'Save approvers</button>') + '</div>';
        if (shown0 === V.shown) el.querySelector('.exc-body').scrollTop = top;
        var f = again && el.querySelector(again);
        if (f && !f.disabled) f.focus({ preventScroll: true });
    }

    function paAddDes(V) {
        var bad = null;
        V.desText.split(',').forEach(function (t) {
            t = t.trim().replace(/\s+/g, ' ');
            if (!t) return;
            if (V.m.des.some(function (x) { return x.name.toLowerCase() === t.toLowerCase(); })) { bad = 'The designation “' + t + '” is already added.'; return; }
            if (V.m.des.length >= PA_MAX_DES) { bad = 'At most ' + PA_MAX_DES + ' designations can be added.'; return; }
            V.m.des.push({ id: paId(), name: t, mode: 'Fixed', email: '', type: 'Approval', wait: true });   // its box is shown by Apply
            V.dirty = true;
        });
        V.desText = '';
        V.err = bad;
    }

    /** Apply: every designation in the box gets its Approver / Intimation box. */
    function paApplyDes(V) {
        paAddDes(V);
        V.m.des.forEach(function (x) { delete x.wait; });
    }

    function paOpen(policyId) {
        var V = S.pa;
        V.policyId = policyId; V.m = policyId ? paModel(paStored(policyId)) : null;
        V.desText = ''; V.dirty = false; V.err = null;
        paRender();
    }

    function paSave() {
        var V = S.pa, A = S.ap;
        if (V.busy) return;
        paApplyDes(V);
        V.err = V.err || paCheck(V.m);
        if (V.err) { paRender(); return; }
        var setup = paPayload(V);
        V.busy = true; V.err = null;
        paRender();
        api('SavePolicyApproval', { corporateId: V.corpId, setup: setup }).then(function (res) {
            V.busy = false;
            if (A.data) A.data.policyApprovals = (A.data.policyApprovals || []).filter(function (x) { return x.policyId !== setup.policyId; }).concat([res.setup]);
            toast('Approvers saved for ' + apPolicyName(setup.policyId));
            renderApBody();
            if (S.pa === V) paOpen(0);
        }).catch(function (e) { V.busy = false; V.err = e.message; if (S.pa === V) paRender(); });
    }

    function paRemove() {
        var V = S.pa, A = S.ap, id = V.policyId, name = apPolicyName(id);
        confirmBox({ title: 'Remove this set-up?', html: 'The approver mapping of <b>' + esc(name) + '</b> will be removed from this corporate.', ok: 'Remove', danger: true }).then(function (ok) {
            if (!ok) return;
            return api('DeletePolicyApproval', { corporateId: V.corpId, policyId: id }).then(function () {
                if (A.data) A.data.policyApprovals = (A.data.policyApprovals || []).filter(function (x) { return x.policyId !== id; });
                toast('Approvers removed for ' + name);
                renderApBody();
                if (S.pa === V) paOpen(0);
            });
        }).catch(function (e) { toast(e.message, 'err'); });
    }

    function paListen(el) {
        var byId = function (list, id) { return list.filter(function (x) { return x.id === +id; })[0]; };
        el.addEventListener('click', function (e) {
            var b = e.target.closest('[data-pa]'), V = S.pa;
            if (!b || b.disabled) return;
            var id = +b.getAttribute('data-id'), m = V.m;
            switch (b.getAttribute('data-pa')) {
                case 'des-add': {
                    var fresh = V.m.des.length, first = V.m.des.filter(function (x) { return x.wait; })[0];
                    paApplyDes(V);
                    first = first || V.m.des[fresh];
                    if (!V.m.des.length && !V.err) V.err = 'Type a designation first, for example Functional Head.';
                    paRender();
                    var mail = first && el.querySelector('[data-pa-mail="' + first.id + '"]');
                    if (mail) mail.focus();
                    return;
                }
                case 'des-del':
                    m.des = m.des.filter(function (x) { return x.id !== id; });
                    V.dirty = true; break;
                case 'clear': V.m = paBlank(); V.desText = ''; V.err = null; V.dirty = true; break;
                case 'save': paSave(); return;
                case 'close': V.requestClose(); return;
                case 'remove': paRemove(); return;
                default: return;
            }
            paRender();
        });
        el.addEventListener('input', function (e) {
            var t = e.target, V = S.pa, a = function (n) { return t.getAttribute(n); };
            if (t.hasAttribute('data-pa-des')) { V.desText = t.value; return; }
            if (a('data-pa-mail')) byId(V.m.des, a('data-pa-mail')).email = t.value;
            else return;
            V.dirty = true;
        });
        el.addEventListener('change', function (e) {
            var t = e.target, V = S.pa, a = function (n) { return t.getAttribute(n); };
            if (t.hasAttribute('data-pa-policy')) {
                var next = +t.value || 0;
                if (!V.dirty) { paOpen(next); return; }
                confirmBox({ title: 'Discard these changes?', html: 'The approvers of <b>' + esc(apPolicyName(V.policyId)) + '</b> have not been saved.', ok: 'Discard', danger: true })
                    .then(function (ok) { if (ok) paOpen(next); else paRender(); });
                return;
            }
            if (a('data-pa-mode')) byId(V.m.des, a('data-pa-mode')).mode = t.value;
            else if (a('data-pa-type')) byId(V.m.des, a('data-pa-type')).type = t.value;
            else return;
            V.dirty = true;
            paRender();
        });
        el.addEventListener('keydown', function (e) {
            if ((e.key !== 'Enter' && e.key !== ',') || !e.target.hasAttribute('data-pa-des')) return;
            e.preventDefault();
            paAddDes(S.pa);
            paRender();
            var again = el.querySelector('[data-pa-des]');
            if (again) again.focus();
        });
    }

    // ---------------- approver form (modal): Actions & approvals
    // Off "Product wise": one group of approvers for every product. On: product groups, each with its products
    // (a product can be in one group only), a book type and up to six approvers. Each approver has a type
    // (Approval / Intimation), the policies they handle, "Serial" (waits for the approver above) and "Behalf of".

    function closeApproverForm() {
        var F = S.apf;
        if (!F) return;
        F.ov.remove(); F.el.remove();
        document.removeEventListener('keydown', F.onKey, true);
        S.apf = null;
    }

    /** An empty approver row. */
    function apdLine() { return { employeeId: 0, serial: false, behalfOn: false, behalfOf: null, type: 'Approval', policies: [] }; }

    /** The approver details of a set-up, as the form edits them (older set-ups are converted). */
    function apdFromSetup(s) {
        var allPol = apdCat().policies.map(function (p) { return p.key; });
        if (s && s.groups && s.groups.length) {
            return {
                productWise: !!s.productWise,
                groups: s.groups.map(function (g) {
                    return {
                        products: (g.products || []).slice(), bookType: g.bookType || '',
                        approvers: (g.approvers || []).map(function (l) {
                            return { employeeId: l.employeeId, serial: !!l.serial, behalfOn: !!l.behalfOf, behalfOf: l.behalfOf || null, type: l.type || 'Approval', policies: (l.policies || []).slice() };
                        })
                    };
                })
            };
        }
        // Older set-up (first approver / serial approval / behalf of): keep the named people, in order.
        var ids = s ? (s.level1 || []).concat((s.level2 || []).filter(function (x) { return (s.level1 || []).indexOf(x) < 0; })) : [];
        var behalf = s ? (Array.isArray(s.behalfOf) ? s.behalfOf[0] : s.behalfOf) : null;
        var lines = ids.slice(0, apdCat().maxApprovers).map(function (id, i) {
            return { employeeId: id, serial: i > 0 && s.flow === AP_SERIAL, behalfOn: i === 0 && !!behalf, behalfOf: i === 0 ? behalf || null : null, type: 'Approval', policies: allPol.slice() };
        });
        return { productWise: false, groups: [{ products: [], bookType: '', approvers: lines.length ? lines : [apdLine()] }] };
    }

    function openApproverForm(o) {
        closePop();
        closeApproverForm();
        var A = S.ap, CAT = apdCat();
        var start = o.own || o.base;
        var F = { o: o, s: apdFromSetup(start), pick: null, q: '', results: null, seq: 0, dirty: false, err: null, busy: false };
        F.legacy = o.own && !(o.own.groups && o.own.groups.length) && !apIsCurrentFlow(o.own.flow) ? o.own.flow : null;
        // "All products" edits one group; "Product wise" edits sets per product tab. Both are kept while switching,
        // and F.s.groups always points at the one shown.
        var TABS = apdTabs();
        F.allGroups = F.s.productWise
            ? [{ products: [], bookType: '', approvers: clone(F.s.groups[0].approvers) }]
            : F.s.groups.slice(0, 1);
        F.pwGroups = F.s.productWise ? apdSplitByTab(F.s.groups) : [];
        F.s.groups = F.s.productWise ? F.pwGroups : F.allGroups;
        F.tab = (F.pwGroups[0] && F.pwGroups[0].tab) || TABS[0].k;
        // Policy Based Approver (corporate only): several sets of approvers are edited, one at a time. Set 0 is "All policies";
        // the others name their policies. F.s, F.allGroups, F.pwGroups and F.tab are always those of the set on screen (F.set).
        var PI = apPolicyInfo();
        F.byPolicy = o.scope === 'Corporate' && PI.on && !!(o.own && o.own.policySets && o.own.policySets.length);   // only a set-up that already has them; new ones: paRender
        F.pol = 0;   // the policy tab open (0: All policies)
        F.set = 0;
        F.sets = [{ ids: [], s: F.s, all: F.allGroups, pw: F.pwGroups, tab: F.tab }];
        /** A set of approvers for some policies, from what is stored (empty when nothing is). */
        function polSet(ids, from) {
            var s = apdFromSetup(from || null);
            var c = {
                ids: ids, s: s,
                all: s.productWise ? [{ products: [], bookType: '', approvers: clone(s.groups[0].approvers) }] : s.groups.slice(0, 1),
                pw: s.productWise ? apdSplitByTab(s.groups) : []
            };
            s.groups = s.productWise ? c.pw : c.all;
            c.tab = (c.pw[0] && c.pw[0].tab) || TABS[0].k;
            return c;
        }
        if (F.byPolicy) ((o.own && o.own.policySets) || []).forEach(function (p) { F.sets.push(polSet(p.policyIds.slice(), p)); });
        function showSet(i) {
            F.sets[F.set].tab = F.tab;
            var c = F.sets[i];
            F.set = i; F.s = c.s; F.allGroups = c.all; F.pwGroups = c.pw; F.tab = c.tab;
        }
        /** Nothing was entered in the set: it is not saved, and its policies follow "All policies". */
        function setBlank(c) { return c.pw.every(blank) && (!c.all[0] || c.all[0].approvers.every(function (l) { return !l.employeeId; })); }
        function setOf(pid) { for (var i = 1; i < F.sets.length; i++) if (F.sets[i].ids.indexOf(pid) >= 0) return i; return -1; }
        /** The set of a policy once it has approvers, or null. */
        function usedSet(pid) { var i = setOf(pid); return i > 0 && !setBlank(F.sets[i]) ? F.sets[i] : null; }
        function openPolicy(pid) {
            var i = pid ? setOf(pid) : 0;
            if (i < 0) { F.sets.push(polSet([pid])); i = F.sets.length - 1; }
            showSet(i);
            F.pol = pid; F.pick = null; F.q = ''; F.results = null;
        }
        S.apf = F;
        var ov = document.createElement('div');
        ov.className = 'overlay top';
        var m = document.createElement('div');
        m.className = 'modal exc-modal ap-modal apd-modal';
        m.setAttribute('data-top', '1');
        m.setAttribute('role', 'dialog');
        m.setAttribute('aria-label', 'Approvers for ' + o.title);
        LAYER.appendChild(ov);
        LAYER.appendChild(m);
        F.ov = ov; F.el = m;

        function requestClose() {
            if (!F.dirty) return closeApproverForm();
            confirmBox({ title: 'Discard these changes?', html: 'The approvers have not been saved.', ok: 'Discard', danger: true }).then(function (ok) { if (ok) closeApproverForm(); });
        }
        F.onKey = function (e) { if (e.key === 'Escape' && !LAYER.querySelector('.modal:not(.ap-modal)')) { e.stopPropagation(); if (F.pick) { F.pick = null; F.q = ''; draw(); } else requestClose(); } };
        document.addEventListener('keydown', F.onKey, true);
        ov.addEventListener('click', requestClose);

        var groupId = S.c[A.corpId].groupId;
        var search = debounce(function () {
            var text = F.q.trim(), my = ++F.seq;
            if (text.length < 2) return;
            api('Employees?' + qs({ groupId: groupId, q: text, pageSize: 8 })).then(function (res) {
                if (S.apf !== F || my !== F.seq) return;
                res.items.forEach(function (p) { S.people[p.id] = p; });
                F.results = res.items; draw();
            }).catch(function (e) { toast(e.message, 'err'); });
        }, 220);

        /** The groups shown: all of them when product-wise, else the first. */
        function groups() { return F.s.productWise ? F.s.groups : F.s.groups.slice(0, 1); }
        /** Product code → index of the group that has it. */
        function owners() {
            var own = {};
            groups().forEach(function (g, gi) { if (F.s.productWise) g.products.forEach(function (c) { own[c] = gi; }); });
            return own;
        }
        function freeCodes() { var own = owners(); return CAT.codes.filter(function (c) { return own[c] === undefined; }); }
        function tabDef(k) { return TABS.filter(function (t) { return t.k === k; })[0] || TABS[0]; }
        /** Indexes (in F.s.groups) of the sets of a product tab. */
        function tabGroups(k) { var out = []; F.pwGroups.forEach(function (g, gi) { if (g.tab === k) out.push(gi); }); return out; }
        function tabFree(k) { var own = owners(); return tabDef(k).codes.filter(function (c) { return own[c] === undefined; }); }
        /** A set nothing was entered in (no book type, no approver chosen): not saved, and not counted. */
        function blank(g) { return !g.bookType && g.approvers.every(function (l) { return !l.employeeId; }); }
        /** Product tabs shown: Air and Hotel, plus any other product that already has approvers (so nothing is hidden). */
        function shownTabs() {
            return TABS.filter(function (t) {
                return t.k === 'air' || t.k === 'hotel' || tabGroups(t.k).some(function (gi) { return !blank(F.pwGroups[gi]); });
            });
        }
        /** Opening a product shows its approver form straight away (an empty set covering the whole product). */
        function ensureTab(k) {
            // Nothing is ticked: the user picks what the set applies to (Domestic, International, GDS…).
            if (!tabGroups(k).length) F.pwGroups.push({ tab: k, products: [], bookType: '', approvers: [apdLine()] });
        }
        function canAddGroup() {
            if (!F.s.productWise) return false;
            var mine = tabGroups(F.tab), last = mine.length ? F.s.groups[mine[mine.length - 1]] : null;
            return tabFree(F.tab).length > 0 && (!last || last.products.length > 0);
        }
        function bad(key) { return F.err && F.err.key === key; }
        function parseKey(k) { var mm = /^g(\d+)a(\d+)([eb])?$/.exec(k || ''); return mm ? { g: +mm[1], a: +mm[2], f: mm[3] } : null; }
        function lineOf(k) { var p = parseKey(k); return p ? F.s.groups[p.g].approvers[p.a] : null; }

        // ---- person picker (approver or behalf of), with search results under it
        function pickResults(key) {
            if (F.pick !== key || F.q.trim().length < 2) return '';
            if (!F.results) return apSearching();
            var p = parseKey(key), g = F.s.groups[p.g], line = g.approvers[p.a];
            return '<div class="ap-results">' + (F.results.length ? F.results.map(function (e) {
                var self = o.scope === 'Employee' && o.ids.indexOf(e.id) >= 0;
                var used = p.f === 'e'
                    ? g.approvers.some(function (l, i) { return i !== p.a && l.employeeId === e.id; }) || line.behalfOf === e.id
                    : line.employeeId === e.id;
                var why = self ? 'Traveller' : used ? (p.f === 'e' ? 'Listed' : 'Approver') : 'Select';
                return '<div class="exc-row">' + avatar(e.name) + '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + esc(e.name) + '</div><div class="cell-sub ellipsis">' + esc(e.code) + ' · ' + esc(e.designation || e.levelName) + (e.email ? ' · ' + esc(e.email) : '') + '</div></div>' +
                    '<button type="button" class="btn btn-sm" data-x="pick" data-k="' + key + '" data-id="' + e.id + '"' + (self || used ? ' disabled' : '') + '>' + why + '</button></div>';
            }).join('') : '<div class="small muted" style="padding:10px 4px">No employees match.</div>') + '</div>';
        }
        function personPicker(key, id, placeholder, disabled) {
            if (disabled) return '<div class="tag-input disabled"><input type="text" disabled placeholder="' + esc(placeholder) + '"/></div>';
            if (id) {
                var p = S.people[id] || {};
                return '<div class="apd-person">' + avatar(personName(id)) + '<div class="grow" style="min-width:0"><div class="strong ellipsis">' + esc(personName(id)) + '</div>' +
                    '<div class="cell-sub ellipsis">' + esc([p.code, p.email].filter(Boolean).join(' · ')) + '</div></div>' +
                    '<button type="button" class="icon-btn" data-x="unpick" data-k="' + key + '" title="Change" aria-label="Change ' + esc(personName(id)) + '">' + svg('x') + '</button></div>';
            }
            return '<div class="tag-input"><input type="text" data-fk="' + key + '" data-pick="' + key + '" autocomplete="off" placeholder="' + esc(placeholder) + '" value="' + (F.pick === key ? esc(F.q) : '') + '"/></div>' + pickResults(key);
        }

        // ---- Policy Based Approver: "All policies", then every policy; under it, the other policies that share the approvers
        function policyHtml() {
            if (!F.byPolicy) return '';
            var bar = '<div class="r-products apd-tabs"><span class="r-products-label">' + icon('shield') + 'Policy</span><div class="seg">' +
                '<button type="button" class="' + (F.pol ? '' : 'on') + '" data-x="pset" data-v="0">All policies</button>' +
                PI.policies.map(function (p) {
                    var u = usedSet(p.id);
                    return '<button type="button" class="' + (F.pol === p.id ? 'on' : '') + '" data-x="pset" data-v="' + p.id + '" title="' + esc(p.mappedAt.length ? 'Assigned in this corporate: ' + p.mappedAt.join(', ') : 'Not assigned in this corporate yet') + '">' + esc(p.name) +
                        (u ? '<span class="n">Own approvers</span>' : '') + '</button>';
                }).join('') + '</div></div>';
            if (!PI.policies.length) return bar + '<div class="info-note" style="margin-bottom:10px">' + icon('info') + '<div>There are no policies yet. Create one on the Policies screen to give it its own approvers.</div></div>';
            if (!F.pol) return bar + '<div class="cell-sub" style="margin:-6px 0 10px">These approvers apply to every policy without its own approvers. Choose a policy to give it its own.</div>';
            var cur = F.sets[F.set], others = PI.policies.filter(function (p) { return p.id !== F.pol; });
            var free = others.filter(function (p) { return cur.ids.indexOf(p.id) >= 0 || !usedSet(p.id); });
            var all = free.length > 0 && free.every(function (p) { return cur.ids.indexOf(p.id) >= 0; });
            var html = bar;
            if (setBlank(cur)) html += '<div class="info-note" style="margin-bottom:10px">' + icon('info') + '<div>' + (setBlank(F.sets[0])
                ? '<b>' + esc(apPolicyName(F.pol)) + '</b> has no approvers yet.' : 'Until you choose approvers here, <b>' + esc(apPolicyName(F.pol)) + '</b> uses the <b>All policies</b> approvers.') + '</div></div>';
            if (others.length) html += '<div class="apd-pol" style="margin-bottom:12px"><span class="field-label">Also use these approvers for</span><div class="apd-chips">' +
                (free.length > 1 ? '<button type="button" class="apd-chip all' + (all ? ' on' : '') + '" aria-pressed="' + all + '" data-x="pshare-all">' + svg('check') + 'Select all</button>' : '') +
                others.map(function (p) {
                    var on = cur.ids.indexOf(p.id) >= 0, locked = !on && !!usedSet(p.id);
                    return '<button type="button" class="apd-chip' + (on ? ' on' : '') + (locked ? ' locked' : '') + '" aria-pressed="' + on + '" data-x="pshare" data-v="' + p.id + '"' + (locked ? ' disabled title="Has its own approvers"' : '') + '>' + svg('check') + esc(p.name) + '</button>';
                }).join('') + '</div></div>';
            if (!setBlank(cur)) html += '<button type="button" class="btn btn-sm btn-ghost btn-danger" style="margin-bottom:10px" data-x="pclear">' + icon('trash') + 'Remove own approvers of ' + esc(apPolicyName(F.pol)) + '</button>';
            return html;
        }
        /** Tick / untick a policy that shares the approvers on screen. */
        function sharePolicy(pid, on) {
            var cur = F.sets[F.set], i = cur.ids.indexOf(pid);
            if (!on) { if (i >= 0) cur.ids.splice(i, 1); return; }
            if (i >= 0 || usedSet(pid)) return;
            var old = setOf(pid);   // an empty set opened earlier
            if (old > 0) F.sets[old].ids = F.sets[old].ids.filter(function (x) { return x !== pid; });
            cur.ids.push(pid);
        }

        // ---- one approver row
        function lineHtml(g, gi, l, ai) {
            var n = g.approvers.length, k = 'g' + gi + 'a' + ai, intim = l.type === 'Intimation';
            var allPol = CAT.policies.every(function (p) { return l.policies.indexOf(p.key) >= 0; });
            var title = ai === 0 ? 'First approver' : ordinal(ai + 1) + ' approver';
            return '<div class="apd-line' + (bad(k) ? ' invalid' : '') + '">' +
                '<div class="apd-line-head"><span class="serial-n">' + (ai + 1) + '</span><div class="grow" style="min-width:0"><div class="strong">' + title + '</div>' +
                '<div class="cell-sub">' + (intim ? 'Informed only — does not approve.'
                    : ai === 0 ? (l.serial ? 'Serial approver — approves first, the next serial approver waits.' : 'Approves first.')
                    : l.serial ? 'Serial approver — approves after the ' + (ai === 1 ? 'first' : ordinal(ai)) + ' approver.' : 'Approves alongside the approvers above.') + '</div></div>' +
                '<div class="seg apd-type" role="radiogroup" aria-label="Type">' + CAT.types.map(function (t) {
                    return '<button type="button" role="radio" aria-checked="' + (l.type === t) + '" class="' + (l.type === t ? 'on' : '') + '" data-x="type" data-k="' + k + '" data-v="' + t + '">' + t + '</button>';
                }).join('') + '</div>' +
                '<button type="button" class="apd-switch' + (l.serial ? ' on' : '') + '" role="switch" aria-checked="' + l.serial + '" data-x="serial" data-k="' + k + '"' + (intim ? ' disabled title="An intimation is not part of the approval order"' : ' title="Serial approver: approves in order, one after another"') + '><span class="apd-knob"></span>Serial</button>' +
                '<span class="apd-tools">' +
                '<button type="button" class="icon-btn move-btn" data-x="move" data-k="' + k + '" data-d="-1"' + (ai === 0 ? ' disabled' : '') + ' title="Move up" aria-label="Move up">' + svg('arrowUp') + '</button>' +
                '<button type="button" class="icon-btn move-btn" data-x="move" data-k="' + k + '" data-d="1"' + (ai === n - 1 ? ' disabled' : '') + ' title="Move down" aria-label="Move down">' + svg('arrowDown') + '</button>' +
                '<button type="button" class="icon-btn" data-x="del-line" data-k="' + k + '"' + (n === 1 ? ' disabled' : '') + ' title="Remove approver" aria-label="Remove approver">' + svg('trash') + '</button></span></div>' +
                '<div class="apd-line-grid">' +
                '<div class="field"><span class="field-label">Approver</span>' + personPicker(k + 'e', l.employeeId, 'Search name, employee ID or email…') + '</div>' +
                '<div class="field"><span class="field-label row" style="gap:8px;justify-content:space-between">Behalf of <button type="button" class="apd-switch sm' + (l.behalfOn ? ' on' : '') + '" role="switch" aria-checked="' + l.behalfOn + '" data-x="behalfOn" data-k="' + k + '"><span class="apd-knob"></span>' + (l.behalfOn ? 'On' : 'Off') + '</button></span>' +
                personPicker(k + 'b', l.behalfOf, l.behalfOn ? 'Search who they approve for…' : 'Switch on to choose an employee', !l.behalfOn) + '</div></div>' +
                '<div class="apd-pol"><span class="field-label">Policies</span><div class="apd-chips">' +
                '<button type="button" class="apd-chip all' + (allPol ? ' on' : '') + '" aria-pressed="' + allPol + '" data-x="pol-all" data-k="' + k + '">' + svg('check') + 'All policies</button>' +
                CAT.policies.map(function (p) {
                    var on = l.policies.indexOf(p.key) >= 0;
                    return '<button type="button" class="apd-chip' + (on ? ' on' : '') + '" aria-pressed="' + on + '" data-x="pol" data-k="' + k + '" data-v="' + p.key + '">' + svg('check') + esc(p.name) + '</button>';
                }).join('') + '</div></div></div>';
        }

        // ---- what a set of a product tab covers (Domestic / International…); codes in another set of the tab are locked
        // Design: "Corporate rates · Domestic / International" rows become one card with a matrix (types × Domestic /
        // International); rows without a Domestic / International split (Air, Offline) become checkbox tiles.
        // Card, column and row headings select everything under them.
        function productsHtml(g, gi) {
            var own = owners(), t = tabDef(g.tab), mine = tabGroups(g.tab);
            var setNo = function (idx) { return mine.indexOf(idx) + 1; };
            var free = function (c) { return own[c] === undefined || own[c] === gi; };
            var avail = t.codes.filter(free);
            var state = function (codes) {
                var a = codes.filter(free), n = a.filter(function (c) { return own[c] === gi; }).length;
                return { cls: a.length && n === a.length ? ' on' : n ? ' some' : '', n: n, dis: !a.length };
            };
            var boxAll = function (codes, label) {
                var s = state(codes);
                return '<button type="button" class="apd-check' + s.cls + '" data-x="codes-all" data-g="' + gi + '" data-codes="' + codes.join(',') + '"' + (s.dis ? ' disabled' : '') + ' title="Select all: ' + esc(label) + '" aria-label="Select all ' + esc(label) + '">' + svg('check') + '</button>';
            };
            var cell = function (it, withName) {
                var o2 = own[it.key], on = o2 === gi, locked = o2 !== undefined && o2 !== gi;
                return '<button type="button" class="' + (withName ? 'apd-tile' : 'apd-cell') + (on ? ' on' : '') + (locked ? ' locked' : '') + '" aria-pressed="' + on + '" data-x="prod" data-g="' + gi + '" data-v="' + it.key + '"' +
                    (locked ? ' disabled title="Already in set ' + setNo(o2) + '"' : ' title="' + esc(it.name) + '"') + '><span class="apd-check' + (on ? ' on' : '') + '">' + svg('check') + '</span>' +
                    (withName ? '<span class="grow">' + esc(it.name) + '</span>' : '') + (locked ? '<span class="apd-in">S' + setNo(o2) + '</span>' : '') + '</button>';
            };

            // Group the rows: "<name> · Domestic|International" into a matrix card, anything else into a tile card.
            var blocks = [], byName = {};
            t.rows.forEach(function (r) {
                var mm = /^(.*) · (Domestic|International)$/.exec(r.label || '');
                if (!mm) { blocks.push({ name: r.label || t.label, items: r.items }); return; }
                var b = byName[mm[1]];
                if (!b) { b = byName[mm[1]] = { name: mm[1], cols: [], types: [], cell: {} }; blocks.push(b); }
                b.cols.push(mm[2]);
                r.items.forEach(function (it) {
                    if (b.types.indexOf(it.name) < 0) b.types.push(it.name);
                    b.cell[it.name + '|' + mm[2]] = it;
                });
            });
            var codesOf = function (list) { return list.filter(Boolean).map(function (it) { return it.key; }); };

            var cards = blocks.map(function (b) {
                if (b.items) {
                    var codes = codesOf(b.items), s = state(codes);
                    return '<div class="apd-card tiles' + (s.n ? ' has' : '') + '"><div class="apd-card-head">' + boxAll(codes, b.name) +
                        '<span class="strong grow">' + esc(b.name) + '</span><span class="apd-count">' + s.n + '/' + codes.length + '</span></div>' +
                        '<div class="apd-tiles">' + b.items.map(function (it) { return cell(it, true); }).join('') + '</div></div>';
                }
                var all = [];
                b.types.forEach(function (ty) { b.cols.forEach(function (c) { var it = b.cell[ty + '|' + c]; if (it) all.push(it.key); }); });
                var s2 = state(all);
                return '<div class="apd-card' + (s2.n ? ' has' : '') + '"><div class="apd-card-head">' + boxAll(all, b.name) +
                    '<span class="strong grow">' + esc(b.name) + '</span><span class="apd-count">' + s2.n + '/' + all.length + '</span></div>' +
                    '<table class="apd-mx"><thead><tr><th></th>' + b.cols.map(function (c) {
                        var cc = codesOf(b.types.map(function (ty) { return b.cell[ty + '|' + c]; }));
                        return '<th><span class="apd-mx-col">' + boxAll(cc, b.name + ' ' + c) + esc(c) + '</span></th>';
                    }).join('') + '</tr></thead><tbody>' + b.types.map(function (ty) {
                        var rc = codesOf(b.cols.map(function (c) { return b.cell[ty + '|' + c]; }));
                        return '<tr><th><span class="apd-mx-row">' + boxAll(rc, ty) + esc(ty) + '</span></th>' + b.cols.map(function (c) {
                            var it = b.cell[ty + '|' + c];
                            return '<td>' + (it ? cell(it, false) : '<span class="muted">—</span>') + '</td>';
                        }).join('') + '</tr>';
                    }).join('') + '</tbody></table></div>';
            }).join('');

            return '<div class="apd-apply"><div class="apd-apply-head">' + boxAll(t.codes, 'everything') +
                '<span class="strong grow">Applies to</span><span class="apd-count">' + g.products.length + ' of ' + t.codes.length + ' selected</span>' +
                (g.products.length ? '<button type="button" class="btn btn-sm btn-ghost" data-x="codes-none" data-g="' + gi + '">Clear</button>' : '') + '</div>' +
                '<div class="apd-cards">' + cards + '</div></div>';
        }

        function groupHtml(g, gi) {
            var pw = F.s.productWise;
            var book = CAT.bookTypes.filter(function (b) { return b.key === g.bookType; })[0];
            var t = pw ? tabDef(g.tab) : null, mine = pw ? tabGroups(g.tab) : [], n = mine.indexOf(gi) + 1;
            var head = pw
                ? '<div class="apd-group-head"><span class="apd-gnum">' + n + '</span><div class="grow" style="min-width:0"><div class="strong">' + esc(t.label) + (mine.length > 1 ? ' · set ' + n : '') + '</div>' +
                '<div class="cell-sub">' + (t.codes.length > 1 ? (g.products.length ? plural(g.products.length, 'product') + ' of ' + t.codes.length : 'No products yet') + ' · ' : '') + (book ? esc(book.name) + ' · ' : '') + plural(g.approvers.length, 'approver') + '</div></div>' +
                (mine.length > 1 || !blank(g) ? '<button type="button" class="btn btn-sm btn-ghost btn-danger" data-x="del-group" data-g="' + gi + '">' + icon('trash') + (mine.length > 1 ? 'Remove' : 'Clear') + '</button>' : '') + '</div>'
                : '';
            return '<section class="apd-group' + (pw ? '' : ' plain') + '">' + head +
                (pw && t.codes.length > 1 ? '<div class="apd-block' + (bad('g' + gi + 'p') ? ' invalid' : '') + '"><div class="apd-label">Products <span class="muted">(' + g.products.length + ' selected)</span></div>' + productsHtml(g, gi) + '</div>' : '') +
                '<div class="apd-block"><div class="apd-label">Approver details <span class="muted">(' + g.approvers.length + ' of ' + CAT.maxApprovers + ')</span></div>' +
                '<div class="apd-lines">' + g.approvers.map(function (l, ai) { return lineHtml(g, gi, l, ai); }).join('') + '</div>' +
                (g.approvers.length < CAT.maxApprovers ? '<button type="button" class="btn btn-sm apd-add-line" data-x="add-line" data-g="' + gi + '">' + icon('plus') + 'Add ' + ordinal(g.approvers.length + 1) + ' approver</button>' : '') +
                '</div>' +
                // Book type comes after the approver details.
                (pw ? '<div class="apd-block' + (bad('g' + gi + 'b') ? ' invalid' : '') + '"><div class="apd-label">Book type <span class="req">*</span></div><div class="seg apd-book" role="radiogroup" aria-label="Book type">' +
                    CAT.bookTypes.map(function (b) {
                        return '<button type="button" role="radio" aria-checked="' + (g.bookType === b.key) + '" class="' + (g.bookType === b.key ? 'on' : '') + '" data-x="book" data-g="' + gi + '" data-v="' + b.key + '">' + esc(b.name) + '</button>';
                    }).join('') + '</div></div>' : '') +
                '</section>';
        }

        function draw() {
            var s = F.s, pw = s.productWise, gs = groups();
            var focus = document.activeElement && m.contains(document.activeElement) ? document.activeElement.getAttribute('data-fk') : null;
            var body = m.querySelector('.exc-body'), scroll = body ? body.scrollTop : 0;
            var notes = '';
            if (o.ids.length > 1) notes += '<div class="info-note" style="margin-bottom:10px">' + icon('info') + '<div>The same approvers will be set for <b>' + plural(o.ids.length, scopeLabel(o.scope).toLowerCase()) + '</b>, replacing what they have.</div></div>';
            if (!o.own && o.base && o.ids.length === 1) notes += '<div class="info-note" style="margin-bottom:10px">' + icon('inherit') + '<div>Starting from the approvers that apply now (' + esc(o.baseFrom) + '). Saving gives ' + (o.scope === 'Employee' ? 'this employee their' : o.scope === 'Level' ? 'this level its' : 'this hierarchy its') + ' own approvers.</div></div>';
            if (F.legacy) notes += '<div class="warn-note" style="margin-bottom:10px">' + icon('alert') + '<div>This was set up with the old “' + esc(F.legacy) + '” flow. Choose the approvers below to switch it to approver details.</div></div>';
            // Product wise: a tab bar of products (like General Rights); the chosen product's approver sets below it.
            // One tab bar, like General Rights: "All" (one set of approvers for every product), then Air, Hotel…
            // (each product's own approvers). If any product has its own approvers, those are what is saved.
            var shown = shownTabs(), pwUsed = F.pwGroups.some(function (g) { return !blank(g); });
            if (pw) {
                if (!shown.some(function (t) { return t.k === F.tab; })) F.tab = shown[0].k;
                ensureTab(F.tab);
            }
            var own = {};
            F.pwGroups.forEach(function (g, gi) { if (!blank(g)) g.products.forEach(function (c) { own[c] = gi; }); });
            var allBlank = !F.allGroups[0] || F.allGroups[0].approvers.every(function (l) { return !l.employeeId; });
            var tabsBar = '<div class="r-products apd-tabs"><span class="r-products-label">' + icon('layers') + 'Product</span><div class="seg">' +
                '<button type="button" class="' + (pw ? '' : 'on') + '" data-x="tab" data-v="all">' + icon('layers') + 'All' +
                (pwUsed ? '' : allBlank ? '' : '<span class="n">' + plural(F.allGroups[0].approvers.length, 'approver') + '</span>') + '</button>' +
                shown.map(function (t) {
                    var covered = t.codes.filter(function (c) { return own[c] !== undefined; }).length;
                    var hasErr = F.err && F.err.tab === t.k;
                    return '<button type="button" class="' + (pw && F.tab === t.k ? 'on' : '') + '" data-x="tab" data-v="' + t.k + '">' + icon(t.ic) + esc(t.label) +
                        '<span class="n">' + covered + '/' + t.codes.length + '</span>' + (hasErr ? '<span class="r-dirty-dot" title="Needs attention"></span>' : '') + '</button>';
                }).join('') + '</div></div>';
            var tabBody = '';
            if (!pw && pwUsed) notes += '<div class="warn-note" style="margin-bottom:10px">' + icon('alert') + '<div>' +
                esc(shown.filter(function (t) { return t.codes.some(function (c) { return own[c] !== undefined; }); }).map(function (t) { return t.label; }).join(' and ')) +
                ' ' + (shown.filter(function (t) { return t.codes.some(function (c) { return own[c] !== undefined; }); }).length === 1 ? 'has its' : 'have their') +
                ' own approvers, so those are saved instead of these. Clear them to use one set of approvers for every product.</div></div>';
            if (pw && !pwUsed && !allBlank) notes += '<div class="info-note" style="margin-bottom:10px">' + icon('info') + '<div>Until you set approvers here, the approvers on the <b>All</b> tab apply to every product.</div></div>';
            if (pw) {
                var cur = tabDef(F.tab), mine = tabGroups(F.tab), free = tabFree(F.tab).length;
                tabBody = mine.map(function (gi) { return groupHtml(F.s.groups[gi], gi); }).join('') +
                    (free && canAddGroup() ? '<div class="apd-add-group"><button type="button" class="btn" data-x="add-group">' + icon('plus') + 'Add another ' + esc(cur.label) + ' set</button>' +
                        '<span class="small muted">' + plural(free, cur.label + ' product') + ' without approvers here.</span></div>' : '');
            }

            m.innerHTML = '<div class="exc-head"><div class="modal-ico">' + svg('approval') + '</div><div class="grow" style="min-width:0"><h3 class="ellipsis">' + esc(o.title) + '</h3>' +
                '<p class="small">' + esc(o.sub) + '</p></div>' +
                '<button class="icon-btn" data-x="close" aria-label="Close">' + svg('x') + '</button></div>' +
                '<div class="exc-body">' + notes +
                '<div class="apd-top"><div><div class="exc-section" style="margin:0">Actions &amp; approvals</div><div class="cell-sub">' +
                (pw ? 'These approvers handle ' + esc(tabDef(F.tab).label) + ' only.' : 'These approvers handle every product.') + '</div></div></div>' +
                policyHtml() + tabsBar + (pw ? tabBody : gs.map(function (g, gi) { return groupHtml(g, gi); }).join('')) +
                (F.err ? '<div class="rule-error" role="alert" style="margin-top:14px">' + icon('alert') + '<span>' + esc(F.err.msg) + '</span></div>' : '') +
                '</div>' +
                '<div class="modal-foot">' + (o.own ? '<button class="btn btn-ghost btn-danger" data-x="remove" style="margin-right:auto">' + icon('trash') + 'Remove</button>' : '') +
                '<button class="btn" data-x="close">Cancel</button><button class="btn btn-primary" data-x="save"' + (F.busy ? ' disabled' : '') + '>' + icon('check') + 'Save approvers</button></div>';
            hydrateIcons(m);
            var nb = m.querySelector('.exc-body');
            nb.scrollTop = scroll;
            if (focus) {
                var fe = m.querySelector('[data-fk="' + focus + '"]');
                if (fe) { fe.focus(); if (fe.type === 'text') fe.setSelectionRange(fe.value.length, fe.value.length); }
            }
        }

        /** The same checks as the server, pointing at the group / row to fix. */
        function validate() {
            var gs = groups(), pw = F.s.productWise;
            if (pw && gs.every(blank)) return { key: null, msg: 'Set approvers for at least one product.' };
            for (var gi = 0; gi < gs.length; gi++) {
                var g = gs[gi], tab = pw ? g.tab : null, where = '';
                if (pw && blank(g)) continue;   // a product left empty is simply not saved
                if (pw) { var mine = tabGroups(tab); where = tabDef(tab).label + (mine.length > 1 ? ' set ' + (mine.indexOf(gi) + 1) : '') + ': '; }
                var err = function (key, msg) { return { key: key, msg: where + msg, tab: tab }; };
                if (pw && !g.products.length) return err('g' + gi + 'p', 'choose at least one product.');
                if (pw && !g.bookType) return err('g' + gi + 'b', 'choose the book type.');
                for (var ai = 0; ai < g.approvers.length; ai++) {
                    var l = g.approvers[ai], who = (ai === 0 ? 'first' : ordinal(ai + 1)) + ' approver — ', k = 'g' + gi + 'a' + ai;
                    if (!l.employeeId) return err(k, who + 'choose the approver.');
                    if (!l.type) return err(k, who + 'choose the type.');
                    if (!l.policies.length) return err(k, who + 'choose at least one policy.');
                    if (l.behalfOn && !l.behalfOf) return err(k, who + 'choose who they approve on behalf of, or switch Behalf of off.');
                }
            }
            return null;
        }

        function payload() {
            return {
                productWise: F.s.productWise,
                groups: groups().filter(function (g) { return !F.s.productWise || !blank(g); }).map(function (g) {
                    return {
                        products: F.s.productWise ? g.products.slice() : [], bookType: F.s.productWise ? g.bookType : null,
                        approvers: g.approvers.map(function (l, i) {
                            return { employeeId: l.employeeId, serial: l.type !== 'Intimation' && l.serial, behalfOf: l.behalfOn ? l.behalfOf : null, type: l.type, policies: l.policies.slice() };
                        })
                    };
                })
            };
        }

        /** What is saved of the set on screen: the products' own approvers if any product has them, else the "All" approvers. */
        function settle() {
            F.s.productWise = F.pwGroups.some(function (g) { return !blank(g); });
            F.s.groups = F.s.productWise ? F.pwGroups : F.allGroups;
            return validate();
        }

        function save() {
            var body;
            if (F.byPolicy) {
                // Every policy set with approvers is checked and saved; "All policies" may stay empty when a policy has its own.
                var was = F.set, used = F.sets.map(function (c, i) { return i; }).filter(function (i) { return i > 0 && F.sets[i].ids.length && !setBlank(F.sets[i]); });
                var sets = [], main = { productWise: false, groups: [] };
                F.err = null;
                if (!setBlank(F.sets[0]) || !used.length) used.unshift(0);
                for (var n = 0; n < used.length && !F.err; n++) {
                    showSet(used[n]);
                    F.err = settle();
                    if (F.err) { F.pol = used[n] ? (F.sets[used[n]].ids.indexOf(F.pol) >= 0 ? F.pol : F.sets[used[n]].ids[0]) : 0; break; }   // show the policy that needs fixing
                    var pl = payload();
                    if (used[n]) sets.push({ policyIds: F.sets[used[n]].ids.slice(), productWise: pl.productWise, groups: pl.groups }); else main = pl;
                }
                if (!F.err) { showSet(was); body = { productWise: main.productWise, groups: main.groups, policySets: sets }; }
            } else {
                F.err = settle();
                if (!F.err) body = payload();
            }
            if (F.err && F.err.tab) F.tab = F.err.tab;   // show the product that needs fixing
            if (F.err) { draw(); var el = m.querySelector('.invalid'); if (el && el.scrollIntoView) el.scrollIntoView({ block: 'center' }); return; }
            F.busy = true; draw();
            api('SaveApprover', { scope: o.scope, targetIds: o.ids, product: 'All', setup: body }).then(function () {
                closeApproverForm();
                toast('Approvers saved for ' + o.title);
                if (o.scope === 'Level') A.sel = {};
                return loadAp(A);
            }).catch(function (e) {
                F.busy = false;
                F.err = { key: null, msg: e.message };
                if (S.apf === F) draw();
            });
        }

        m.addEventListener('input', function (e) {
            var t = e.target;
            if (t.hasAttribute('data-pick')) {
                F.pick = t.getAttribute('data-pick'); F.q = t.value; F.results = null;
                draw(); search();
            }
        });
        m.addEventListener('focusin', function (e) {
            var t = e.target;
            if (t.hasAttribute && t.hasAttribute('data-pick') && F.pick !== t.getAttribute('data-pick')) { F.pick = t.getAttribute('data-pick'); F.q = ''; F.results = null; }
        });
        m.addEventListener('click', function (e) {
            var b = e.target.closest('[data-x]');
            if (!b || b.disabled) return;
            var x = b.getAttribute('data-x'), k = b.getAttribute('data-k'), v = b.getAttribute('data-v');
            var gi = +b.getAttribute('data-g'), g = F.s.groups[gi], l = lineOf(k), p = parseKey(k);
            switch (x) {
                case 'close': requestClose(); return;
                case 'save': save(); return;
                case 'remove': { var label = o.title; closeApproverForm(); deleteApprovers(o.scope, o.ids, label); return; }
                case 'pset': F.err = null; openPolicy(+v); draw(); return;   // only the view changes
                case 'pshare': sharePolicy(+v, F.sets[F.set].ids.indexOf(+v) < 0); break;
                case 'pshare-all': {
                    var ps = PI.policies.filter(function (q) { return q.id !== F.pol && (F.sets[F.set].ids.indexOf(q.id) >= 0 || !usedSet(q.id)); });
                    var allIn = ps.every(function (q) { return F.sets[F.set].ids.indexOf(q.id) >= 0; });
                    ps.forEach(function (q) { sharePolicy(q.id, !allIn); });
                    break;
                }
                case 'pclear': {
                    // The policy follows "All policies" again; policies that shared its approvers keep them.
                    var pid = F.pol;
                    sharePolicy(pid, false);
                    F.err = null;
                    openPolicy(pid);
                    break;
                }
                case 'tab':
                    // "All" shows the approvers for every product; a product tab shows that product's own approvers.
                    F.s.productWise = v !== 'all';
                    F.s.groups = F.s.productWise ? F.pwGroups : F.allGroups;
                    if (v !== 'all') F.tab = v;
                    F.pick = null; F.q = ''; F.results = null;
                    draw();
                    return;   // only the view changes
                case 'prod': {
                    var i = g.products.indexOf(v);
                    if (i >= 0) g.products.splice(i, 1); else g.products.push(v);
                    break;
                }
                case 'sec-all': {
                    var own = owners(), codes = tabDef(g.tab).codes.filter(function (c) { return own[c] === undefined || own[c] === gi; });
                    var allOn = codes.every(function (c) { return g.products.indexOf(c) >= 0; });
                    g.products = allOn ? [] : codes;
                    break;
                }
                case 'codes-all': {
                    // A card, column or row heading: select all of it that is free, or clear it when all are selected.
                    var own2 = owners(), list2 = (b.getAttribute('data-codes') || '').split(',').filter(function (c) { return c && (own2[c] === undefined || own2[c] === gi); });
                    var every2 = list2.every(function (c) { return g.products.indexOf(c) >= 0; });
                    g.products = g.products.filter(function (c) { return list2.indexOf(c) < 0; });
                    if (!every2) g.products = g.products.concat(list2);
                    break;
                }
                case 'codes-none': g.products = []; break;
                case 'book': g.bookType = v; break;
                case 'add-group': {
                    if (!canAddGroup()) return;
                    // A new set starts with nothing ticked: pick what it applies to.
                    F.s.groups.push({ tab: F.tab, products: [], bookType: '', approvers: [apdLine()] });
                    break;
                }
                case 'del-group':
                    // The only set of a product is cleared (the form stays open); a further set is removed.
                    if (tabGroups(g.tab).length > 1) F.s.groups.splice(gi, 1);
                    else F.s.groups[gi] = { tab: g.tab, products: [], bookType: '', approvers: [apdLine()] };
                    F.pick = null; F.q = ''; F.results = null;
                    break;
                case 'add-line':
                    if (g.approvers.length >= CAT.maxApprovers) return;
                    g.approvers.push(apdLine());
                    break;
                case 'del-line':
                    F.s.groups[p.g].approvers.splice(p.a, 1);
                    break;
                case 'move': {
                    var list = F.s.groups[p.g].approvers, j = p.a + (+b.getAttribute('data-d'));
                    if (j < 0 || j >= list.length) return;
                    var tmp = list[p.a]; list[p.a] = list[j]; list[j] = tmp;
                    break;
                }
                case 'type':
                    l.type = v;
                    if (v === 'Intimation') l.serial = false;
                    break;
                case 'serial': l.serial = !l.serial; break;
                case 'behalfOn':
                    l.behalfOn = !l.behalfOn;
                    if (!l.behalfOn) l.behalfOf = null;
                    F.pick = null; F.q = ''; F.results = null;
                    break;
                case 'pol': {
                    var pi = l.policies.indexOf(v);
                    if (pi >= 0) l.policies.splice(pi, 1); else l.policies.push(v);
                    break;
                }
                case 'pol-all': {
                    var every = CAT.policies.every(function (q2) { return l.policies.indexOf(q2.key) >= 0; });
                    l.policies = every ? [] : CAT.policies.map(function (q2) { return q2.key; });
                    break;
                }
                case 'pick': {
                    var tl = lineOf(k), id = +b.getAttribute('data-id'), pk = parseKey(k);
                    if (pk.f === 'e') tl.employeeId = id; else tl.behalfOf = id;
                    F.pick = null; F.q = ''; F.results = null;
                    break;
                }
                case 'unpick': {
                    var ul = lineOf(k), uk = parseKey(k);
                    if (uk.f === 'e') ul.employeeId = 0; else ul.behalfOf = null;
                    F.pick = k; F.q = ''; F.results = null;
                    break;
                }
                default: return;
            }
            F.dirty = true;
            // Once an error is showing, keep it in step with the form (or clear it) as things are fixed.
            if (F.err) F.err = validate();
            draw();
            if (x === 'unpick') { var inp = m.querySelector('[data-pick="' + k + '"]'); if (inp) inp.focus(); }
        });

        draw();
    }

    // ================================================================== COMMAND PALETTE

    function openPalette() {
        if (S.limited) return;   // master screens only: the pages it lists are not available
        closePop();
        if (document.getElementById('palette')) return;
        var ov = document.createElement('div');
        ov.className = 'overlay top';
        var el = document.createElement('div');
        el.className = 'palette';
        el.id = 'palette';
        el.setAttribute('data-top', '1');
        el.innerHTML = '<div class="palette-input">' + svg('search').replace('<svg', '<svg style="width:20px;height:20px;color:var(--text-3)"') +
            '<input placeholder="Jump to a group, corporate, employee or policy…" aria-label="Search"/><kbd>Esc</kbd></div><div class="palette-list"></div>';
        LAYER.appendChild(ov);
        LAYER.appendChild(el);
        var input = el.querySelector('input'), list = el.querySelector('.palette-list');
        var results = [], hl = 0, emp = null, seq = 0;

        function close() { ov.remove(); el.remove(); }
        ov.addEventListener('click', close);

        function build() {
            var q = input.value.trim();
            results = [];
            var add = function (head, arr) { if (arr.length) { results.push({ head: head }); results.push.apply(results, arr); } };
            var pages = [
                { label: 'Overview', icon: 'home', go: '#/overview' },
                { label: 'Policies', icon: 'shield', go: '#/policies' },
                { label: 'Create a new policy', icon: 'plus', run: function () { openEditor(null, 0); } },
                { label: 'Assignments', icon: 'layers', go: '#/assign' },
                { label: 'Approvers', icon: 'approval', go: '#/approvers' },
                { label: 'General Rights', icon: 'toggle', go: '#/rights' }
            ].filter(function (x) { return matches(q, x.label); });
            add('Pages', pages.slice(0, q ? 5 : 5));
            if (q) {
                add('Policies', sortedPolicies().filter(function (p) { return matches(q, p.name); }).slice(0, 5).map(function (p) {
                    return { chipPid: p.id, label: p.name, sub: plural(ruleCount(p), 'rule'), run: function () { openEditor(p.id, 0); } };
                }));
                add('Groups', S.boot.groups.filter(function (g) { return matches(q, g.name + ' ' + g.code); }).slice(0, 4).map(function (g) {
                    return { icon: 'group', label: g.name, sub: plural(g.corporateCount, 'corporate'), go: '#/assign/g/' + g.id };
                }));
                add('Corporates', S.boot.corporates.filter(function (c) { return matches(q, c.name + ' ' + c.code + ' ' + c.city); }).slice(0, 6).map(function (c) {
                    return { icon: 'building', label: c.name, sub: S.g[c.groupId].name + ' · ' + c.city, go: '#/assign/c/' + c.id };
                }));
                if (emp && emp.q === q) {
                    add('Employees', emp.items.map(function (e) {
                        return { icon: 'user', label: e.name, sub: e.code + ' · ' + e.corporateName, run: function () { S.asgH = { corpId: e.corporateId, pick: {}, mode: 'emp', combo: null, q: '', hd: {}, empId: e.id, empCode: e.code }; location.hash = '#/assign/c/' + e.corporateId; } };
                    }));
                } else if (q.length >= 2) {
                    results.push({ head: 'Employees' });
                    results.push({ loading: true });
                }
            }
            draw();
        }

        function draw() {
            var idx = -1;
            list.innerHTML = results.map(function (r, i) {
                if (r.head) return '<div class="pop-head">' + esc(r.head) + '</div>';
                if (r.loading) return '<div class="row small muted" style="padding:8px 12px"><span class="spinner" style="width:14px;height:14px;border-width:2px"></span>Searching employees…</div>';
                idx++;
                r.idx = idx;
                return '<button type="button" class="pop-item' + (idx === hl ? ' hl' : '') + '" data-i="' + i + '">' + (r.chipPid ? chip(r.chipPid) : icon(r.icon) + '<span class="grow"><div class="ellipsis">' + esc(r.label) + '</div></span>') +
                    '<span class="sub" style="margin-left:auto">' + esc(r.sub || '') + '</span></button>';
            }).join('') || '<div class="muted small" style="padding:16px">No results</div>';
            var h = list.querySelector('.hl');
            if (h) h.scrollIntoView({ block: 'nearest' });
        }

        function pick(r) {
            close();
            if (r.go) location.hash = r.go;
            if (r.run) r.run();
        }

        var searchEmp = debounce(function () {
            var q = input.value.trim(), my = ++seq;
            if (q.length < 2) return;
            api('Employees?' + qs({ q: q, pageSize: 6 })).then(function (d) {
                if (my !== seq) return;
                emp = { q: q, items: d.items };
                build();
            });
        }, 200);

        input.addEventListener('input', function () { hl = 0; build(); searchEmp(); });
        input.addEventListener('keydown', function (e) {
            var sel = results.filter(function (r) { return !r.head && !r.loading; });
            if (e.key === 'ArrowDown') { e.preventDefault(); hl = Math.min(sel.length - 1, hl + 1); draw(); }
            else if (e.key === 'ArrowUp') { e.preventDefault(); hl = Math.max(0, hl - 1); draw(); }
            else if (e.key === 'Enter') { e.preventDefault(); if (sel[hl]) pick(sel[hl]); }
            else if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); close(); }
        });
        list.addEventListener('click', function (e) {
            var b = e.target.closest('.pop-item');
            if (b) pick(results[+b.getAttribute('data-i')]);
        });
        build();
        input.focus();
    }

    // ================================================================== GLOBAL EVENTS

    // Dropdowns and text boxes in the inline settings panels (checkboxes go through the click handler below).
    document.addEventListener('change', function (e) {
        var t = e.target;
        if (!t || !t.getAttribute || !S.r || t.type === 'checkbox') return;
        if (t.getAttribute('data-rf')) rFieldChange(t);
        else if (t.getAttribute('data-hr')) hotelRateChange(t);        // corporate code of a hotel type
        else if (t.getAttribute('data-ht')) hotelTabChange(t);         // availability tab name / display order
    });

    document.addEventListener('click', function (e) {
        // popover: close when clicking outside
        if (S.pop && !S.pop.el.contains(e.target) && !S.pop.anchor.contains(e.target)) closePop();

        var row = e.target.closest('tr[data-href]');
        if (row && !e.target.closest('button, a, input')) { location.hash = row.getAttribute('data-href'); return; }

        var el = e.target.closest('[data-action]');
        if (!el) return;
        var a = el.getAttribute('data-action');
        var id = el.getAttribute('data-id') != null ? +el.getAttribute('data-id') : null;
        var v = el.getAttribute('data-v');

        // Clicking the switch inside a rule head should only toggle the checkbox.
        if (a === 'ed-rulehead' && e.target.closest('[data-stop]')) return;
        if (el.closest('#editor') || a === 'editor-close') { if (editorAction(a, el)) { if (el.tagName === 'A') e.preventDefault(); return; } }

        switch (a) {
            case 'go': location.hash = el.getAttribute('data-href'); break;
            case 'ov-corp': e.stopPropagation(); pickOverviewCorp(el); break;
            case 'ov-group': e.stopPropagation(); pickOverviewGroup(el); break;
            case 'ov-tab': S.ovTab = v; renderOverview(true); break;
            case 'ov-ap-emp':   // Quick action: the Approvers screen's Employee-wise view
                S.apViewNext = 'emp';
                if (S.ap) S.ap.mode = 'emp';
                location.hash = el.getAttribute('data-href');
                break;
            case 'ov-map-kind': S.ovMap.kind = v; renderOverview(true); break;
            case 'ov-map-edit': e.stopPropagation(); ovMapEdit(el); break;
            case 'ov-map-del': ovMapDelete(el); break;
            case 'ov-apmap-kind': S.ovApMap.kind = v; renderOverview(true); break;
            case 'ov-apmap-edit': e.stopPropagation(); ovApMapEdit(el); break;
            case 'ov-apmap-del': ovApMapDelete(el); break;
            case 'toggle-theme': {
                var dark = document.documentElement.getAttribute('data-theme') !== 'dark';
                document.documentElement.setAttribute('data-theme', dark ? 'dark' : 'light');
                try { localStorage.setItem('rp-theme', dark ? 'dark' : 'light'); } catch (x) { /* ignore */ }
                el.querySelector('.ico').innerHTML = svg(dark ? 'sun' : 'moon');
                break;
            }
            case 'open-sidebar': APP.classList.add('nav-open'); break;
            case 'close-sidebar': APP.classList.remove('nav-open'); break;
            case 'open-palette': openPalette(); break;
            case 'new-policy': openEditor(null, 0); break;
            case 'edit-policy':
                if (e.target.closest('[data-action="policy-menu"]')) break;
                openEditor(id, 0); break;
            case 'policy-menu': e.stopPropagation(); policyMenu(el, id); break;
            case 'pol-status': S.pol.status = v; renderPolicies(); break;
            case 'pol-product': S.pol.product = v; renderPolicies(); break;
            case 'reset-demo':
                confirmBox({ title: 'Reset demo data?', html: 'All policies, assignments and right switches return to the original demo set. Your changes will be lost.', ok: 'Reset everything', danger: true }).then(function (ok) {
                    if (!ok) return;
                    api('ResetDemo', {}).then(function () { S.r = null; S.emp = null; S.ap = null; toast('Demo data restored'); return refresh(); })
                        .catch(function (err) { toast('Could not reset the demo data: ' + err.message, 'err'); });
                });
                break;

            // tree
            case 'tree-corp': orgOpenCorp(id); break;
            case 'org-open': document.getElementById('org-panel').classList.add('open'); break;
            case 'org-close': document.getElementById('org-panel').classList.remove('open'); break;

            // pickers
            case 'pick': e.stopPropagation(); openPicker(el); break;

            // department cards (Assignments › corporate)
            case 'dept-toggle': {
                var tc = +el.getAttribute('data-cid'), list = S.c[tc].departments, idx = list.map(function (x) { return x.id; }).indexOf(id);
                (S.deptOpen[tc] || (S.deptOpen[tc] = {}))[id] = !deptIsOpen(tc, id, idx);
                renderDeptTab(tc, direct('Group', S.c[tc].groupId), direct('Corporate', tc));
                break;
            }
            case 'asg-pick-emp': if (S.asgH) { var pc = S.c[S.asgH.corpId]; asgLoadEmp(S.asgH, pc, id); renderDeptTab(pc.id, direct('Group', pc.groupId), direct('Corporate', pc.id)); } break;
            case 'asg-hmode': if (S.asgH) { S.asgH.mode = v; var ac = S.c[S.asgH.corpId]; renderDeptTab(ac.id, direct('Group', ac.groupId), direct('Corporate', ac.id)); } break;
            case 'dept-all': {
                var ac = +el.getAttribute('data-cid'), m = S.deptOpen[ac] = {};
                S.c[ac].departments.forEach(function (x) { m[x.id] = v === '1'; });
                renderDeptTab(ac, direct('Group', S.c[ac].groupId), direct('Corporate', ac));
                break;
            }

            // group corporates selection
            case 'gc-sel': if (el.checked) S.gsel.ids[id] = true; else delete S.gsel.ids[id]; renderGroupCorpTable(); break;
            case 'gc-all':
                corpsOf(S.gsel.groupId).filter(function (c) { return matches(S.gsel.q, c.name + ' ' + c.code + ' ' + c.city); }).forEach(function (c) {
                    if (el.checked) S.gsel.ids[c.id] = true; else delete S.gsel.ids[c.id];
                });
                renderGroupCorpTable(); break;
            case 'gc-clear': S.gsel.ids = {}; renderGroupCorpTable(); break;
            case 'gc-bulk-assign':
                openPop(el, policyItems(null, null, null, { create: false }), function (pid) {
                    var ids = Object.keys(S.gsel.ids).map(Number);
                    S.gsel.ids = {};
                    assign('Corporate', ids, pid, plural(ids.length, 'corporate'));
                });
                break;
            case 'gc-bulk-inherit': {
                var ids2 = Object.keys(S.gsel.ids).map(Number);
                S.gsel.ids = {};
                assign('Corporate', ids2, null, plural(ids2.length, 'corporate'));
                break;
            }

            // employees
            case 'emp-sel': if (el.checked) S.emp.sel[id] = true; else delete S.emp.sel[id]; renderEmpTable(); break;
            case 'emp-page':
                if (S.emp.all) { S.emp.all = false; S.emp.sel = {}; }
                else S.emp.data.items.forEach(function (x) { if (el.checked) S.emp.sel[x.id] = true; else delete S.emp.sel[x.id]; });
                renderEmpTable(); break;
            case 'emp-all': S.emp.all = true; renderEmpTable(); break;
            case 'emp-clear': S.emp.all = false; S.emp.sel = {}; renderEmpTable(); break;
            case 'emp-pg': S.emp.page = +v; loadEmployees(); break;
            case 'emp-browse': S.emp.browse = true; S.emp.page = 1; loadEmployees(); break;
            case 'emp-bulk-assign':
                openPop(el, policyItems(null, null, null, { create: false }), function (pid) { bulkEmployees(pid); });
                break;
            case 'emp-bulk-inherit': bulkEmployees(null); break;

            // rights
            case 'r-scope': {
                // Switch scope, keeping the corporate / hierarchy / level you are on where possible.
                var r = S.r;
                if (v === r.scope && r.via == null) break;
                var ctx = S.rctx || {};
                var corpId = ctx.corpId && S.c[ctx.corpId] ? ctx.corpId : null;
                if (!corpId && r.scope === 'Group') { var own = corpsOf(r.id); corpId = own.length ? own[0].id : null; if (!own.length) toast(S.g[r.id].name + ' has no corporates — showing another'); }
                if (!corpId) { var any = S.boot.corporates.slice().sort(byName)[0]; corpId = any ? any.id : null; }
                if (v === 'Group') { location.hash = '#/rights/g/' + (corpId ? S.c[corpId].groupId : S.boot.groups[0].id); break; }
                if (!corpId) { toast('There are no corporates yet', 'err'); break; }
                if (v === 'Corporate') { location.hash = '#/rights/c/' + corpId; break; }
                if (v === 'Combo') {
                    // Open the combination you were on in this corporate, else the dropdowns with everything at ALL.
                    var keep = r.via ? r.via : r.scope === 'Combo' && r.id ? r.id : null;
                    S.rctx = { corpId: corpId, pick: keep ? comboPick(S.combo[keep]) : {} };
                    if (keep) location.hash = '#/rights/x/' + keep;
                    else if (location.hash === '#/rights/x') renderRights(); else location.hash = '#/rights/x';
                    break;
                }
                var cc = S.c[corpId];
                var deptId = ctx.deptId && S.dp[ctx.deptId] && S.dp[ctx.deptId].corp.id === corpId ? ctx.deptId : (cc.departments[0] || {}).id;
                if (v === 'Department') { if (!deptId) { toast(cc.name + ' has no hierarchies', 'err'); break; } location.hash = '#/rights/d/' + deptId; break; }
                if (v === 'Level') {
                    var lid = ctx.levelId && S.lv[ctx.levelId] && S.lv[ctx.levelId].dept.id === deptId ? ctx.levelId : (deptId && S.dp[deptId].dept.levels[0] ? S.dp[deptId].dept.levels[0].id : null);
                    if (!lid) { toast('There are no levels here', 'err'); break; }
                    location.hash = '#/rights/l/' + lid; break;
                }
                // Employee: keep the hierarchy / level as search filters; pick the employee from the search box.
                S.rctx = { corpId: corpId, deptId: ctx.deptId || null, levelId: ctx.levelId || null };
                if (ctx.empId) location.hash = '#/rights/e/' + ctx.empId;
                else if (location.hash === '#/rights/e') renderRights(); else location.hash = '#/rights/e';
                break;
            }
            case 'r-hmode': {
                var hr = S.r;
                if ((S.rMode || 'all') === v) break;
                if (rightsDirty() && !confirm('Discard your unsaved changes?')) break;
                S.rMode = v;
                if (v === 'all' && hr && hr.via != null) { location.hash = hr.via ? '#/rights/x/' + hr.via : '#/rights/x'; break; }
                if (hr) { hr.pending = {}; hr.pendingSet = {}; }
                renderRights();
                break;
            }
            case 'r-corp-pick':
                pickTarget(el, 'Corporate', function (cid) {
                    var nc = S.c[cid], nd = nc.departments[0];
                    if (S.r.scope === 'Department') { if (nd) location.hash = '#/rights/d/' + nd.id; else toast(nc.name + ' has no hierarchies', 'err'); }
                    else if (S.r.scope === 'Level') { if (nd && nd.levels[0]) location.hash = '#/rights/l/' + nd.levels[0].id; else toast('There are no levels in ' + nc.name, 'err'); }
                    else if (S.r.scope === 'Combo' || S.r.via != null) {
                        S.rctx = { corpId: cid, pick: {} };
                        if (location.hash === '#/rights/x') { S.r = null; renderRights(); } else location.hash = '#/rights/x';
                    }
                    else {
                        S.rctx = { corpId: cid }; S.r.empQ = ''; S.r.empResults = null;
                        if (location.hash === '#/rights/e') renderRights(); else location.hash = '#/rights/e';
                    }
                }, S.rctx && S.rctx.corpId);
                break;
            case 'r-emp-pick': S.r.empQ = ''; location.hash = '#/rights/e/' + id; break;
            case 'r-target':
                pickTarget(el, S.r.scope, function (tid) { location.hash = '#/rights/' + (S.r.scope === 'Group' ? 'g/' : 'c/') + tid; }, S.r.id);
                break;
            case 'r-more': e.stopPropagation(); rightsMore(el); break;
            case 'r-toggle': setRight(el.getAttribute('data-key'), el.checked); renderRightsBody(); break;
            case 'r-reset': resetRight(el.getAttribute('data-key')); renderRightsBody(); break;
            case 'r-catall': {
                var cat = el.getAttribute('data-cat'), want = v === '1';
                var catSub = (rTab() ? rTab().subs : []).filter(function (s) { return s.code === cat; })[0];
                subDefs(catSub).forEach(function (d) { if (rightVisible(d)) setRight(d.key, want); });
                renderRightsBody(); break;
            }
            case 'r-filter': S.r.filter = v; renderRightsBody(); break;
            case 'r-cat': {
                S.r.cat = v;
                S.r.q = '';
                renderRightsBody();
                var body = document.getElementById('r-body');
                if (body && body.getBoundingClientRect().top < 0) body.scrollIntoView({ behavior: 'smooth', block: 'start' });
                break;
            }
            case 'r-exc': openRightExceptions(el.getAttribute('data-key')); break;
            case 'r-retry': S.r.data = null; renderRights(); break;
            case 'r-discard': S.r.pending = {}; S.r.pendingSet = {}; renderRightsBody(); break;
            case 'r-settings': editRightSettings(el.getAttribute('data-key')); break;
            case 'r-trf': trfChange(el); break;
            case 'r-fld': rFieldChange(el); break;
            case 'r-hr': hotelRateChange(el); break;
            case 'r-trv': openTrvProviders(el.getAttribute('data-key'), el.getAttribute('data-hr')); break;
            case 'r-ht': hotelTabChange(el); break;
            case 'r-pm': payModeChange(el); break;
            case 'r-fld-all': rFieldChange(el, v === '1'); break;
            case 'r-farerules': openFareRules(el.getAttribute('data-key')); break;
            case 'r-rbd': openRbdBlocks(el.getAttribute('data-key')); break;
            case 'r-fcmp': openFareCompare(el.getAttribute('data-key')); break;
            case 'r-xfare': openExcludeFares(el.getAttribute('data-key')); break;
            case 'r-trip': S.trip = v; renderRightsBody(); break;
            case 'r-product': S.r.tab = v; S.r.cat = null; S.r.q = ''; renderRightsBody(); break;
            case 'r-save': saveRights(); break;

            // approvers
            case 'ap-target':
                pickTarget(el, 'Corporate', function (tid) { location.hash = '#/approvers/c/' + tid; }, S.ap ? S.ap.corpId : null);
                break;
            case 'ap-prod': S.ap.product = v; S.ap.sel = {}; renderApBody(); break;
            case 'ap-retry': S.ap.data = null; renderApprovers(); break;
            case 'ap-sel': if (el.checked) S.ap.sel[id] = true; else delete S.ap.sel[id]; renderApBody(); break;
            case 'ap-all': {
                var dd = +el.getAttribute('data-dept');
                S.ap.data.levels.forEach(function (l) {
                    if (l.departmentId !== dd) return;
                    if (el.checked) S.ap.sel[l.id] = true; else delete S.ap.sel[l.id];
                });
                renderApBody(); break;
            }
            case 'ap-dept-toggle': {
                var idx2 = S.ap.data.departments.map(function (x) { return x.id; }).indexOf(id);
                var cur2 = S.ap.open[id] === undefined ? idx2 === 0 : S.ap.open[id];
                S.ap.open[id] = !cur2;
                renderApBody(); break;
            }
            case 'ap-edit-dept': openDeptApprovers(id); break;
            case 'ap-edit-corp': openCorpApprovers(id); break;
            case 'ap-del-corp': deleteApprovers('Corporate', [id], S.c[id] ? S.c[id].name : 'the corporate'); break;
            case 'ap-edit-combo': openComboApprovers(id); break;
            case 'ap-del-combo': { var dc = (S.ap.data.combos || []).filter(function (x) { return x.id === id; })[0]; deleteApprovers('Combo', [id], dc ? dc.label : 'this hierarchy'); break; }
            case 'ap-show-combo': { var sc = S.combo[id]; if (!sc) break; S.ap.pick = comboPick(sc); S.ap.combo = id; renderApBody(); window.scrollTo({ top: 0, behavior: 'smooth' }); break; }
            case 'ap-del-dept': deleteApprovers('Department', [id], S.dp[id] ? S.dp[id].dept.name : 'hierarchy'); break;
            case 'ap-clear': S.ap.sel = {}; renderApBody(); break;
            case 'ap-edit-level': openLevelApprovers([id]); break;
            case 'ap-bulk-set': openLevelApprovers(Object.keys(S.ap.sel).map(Number)); break;
            case 'ap-del-level': deleteApprovers('Level', [id], levelPath(id)); break;
            case 'ap-bulk-del': {
                var withOwn = Object.keys(S.ap.sel).map(Number).filter(function (x) { return S.ap.map[apKey('Level', x, S.ap.product)]; });
                deleteApprovers('Level', withOwn, plural(withOwn.length, 'level'));
                break;
            }
            case 'ap-edit-emp': openEmployeeApprovers(id); break;
            case 'ap-hmode': S.ap.mode = v; renderApBody(); break;
            case 'ap-scope':   // Corporate-wise (the hierarchy's approvers) or Employee-wise (one person's)
                if (!S.ap) { S.apMode0 = v; renderApprovers(); break; }   // no corporate chosen yet
                if ((S.ap.mode || 'corp') === v) break;
                S.ap.mode = v; if (v !== 'emp') { S.ap.hEmpId = null; S.ap.hq = ''; S.ap.hres = null; }
                renderApprovers();
                if (v === 'emp') { var hq0 = document.getElementById('ap-hq'); if (hq0) hq0.focus(); }
                break;
            case 'ap-hpick-emp': S.ap.hEmpId = id; S.ap.hq = ''; renderApBody(); break;
            case 'ap-pick-emp': apPickEmployee(id); break;
            case 'ap-view':
                if (S.ap.view === v) break;
                S.ap.view = v; S.ap.sel = {}; S.ap.comboOpen = false;
                renderApBody();
                if (v === 'emp') { var sq = document.getElementById('ap-q'); if (sq) sq.focus(); }
                break;
            case 'ap-del-emp': deleteApprovers('Employee', [id], personName(id)); break;
            case 'ap-check-pick': S.ap.check = S.people[id]; renderApCheck(); break;
        }
    });

    document.addEventListener('keydown', function (e) {
        if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') { e.preventDefault(); openPalette(); return; }
        if (e.key === 'Escape') {
            if (S.pop) { closePop(); return; }
            if (document.getElementById('palette')) return;
            if (S.editor && !LAYER.querySelector('.modal')) { closeEditor(); return; }
            var panel = document.getElementById('org-panel');
            if (panel && panel.classList.contains('open')) panel.classList.remove('open');
            APP.classList.remove('nav-open');
        }
        if (e.key === 'Enter' && e.target.classList && e.target.classList.contains('pcard')) {
            openEditor(+e.target.getAttribute('data-id'), 0);
        }
    });

    window.addEventListener('resize', closePop);
    window.addEventListener('resize', debounce(function () { fitRightsLayout(); }, 100));
    document.addEventListener('scroll', function (e) {
        if (S.pop && !S.pop.el.contains(e.target)) closePop();
    }, true);
    window.addEventListener('beforeunload', function (e) {
        var sc = S.route && SCREENS[S.route.name];
        if (rightsDirty() || (S.editor && S.editor.dirty) || (S.apf && S.apf.dirty) || (S.pa && S.pa.dirty) || (sc && sc.dirty && sc.dirty())) { e.preventDefault(); e.returnValue = ''; }
    });
    window.addEventListener('hashchange', onHashChange);

    // ------------------------------------------------------------------ boot

    // Row actions, the same on every screen (css/rp-row-actions.css): the Edit icon, then the Delete icon, on the right.
    // edit / del: the attributes of the button as a string (data-action="…" data-id="…"), or null to leave it out; o: { editTitle, delTitle,
    // editDisabled, delDisabled }. attribute/js/core/rowActions.js writes the same buttons for the attribute screens: keep the icon paths in step.
    var ROW_EDIT_SVG = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 20h4L19 9a2.8 2.8 0 0 0-4-4L4 16v4Z"/><path d="m13.5 6.5 4 4"/></svg>';
    var ROW_DEL_SVG = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 7h16M10 11v6M14 11v6"/><path d="M6 7l1 12a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-12M9 7V4h6v3"/></svg>';
    function rowActions(edit, del, o) {
        o = o || {};
        var b = function (attrs, cls, title, off, svgHtml) {
            return '<button type="button" class="rp-act ' + cls + '" ' + attrs + ' title="' + esc(title) + '" aria-label="' + esc(title) + '"' + (off ? ' disabled' : '') + '>' + svgHtml + '</button>';
        };
        return '<div class="rp-row-actions">' +
            (edit ? b(edit, 'rp-act-edit', o.editTitle || 'Edit', o.editDisabled, ROW_EDIT_SVG) : '') +
            (del ? b(del, 'rp-act-del', o.delTitle || 'Delete', o.delDisabled, ROW_DEL_SVG) : '') + '</div>';
    }
    // Get and Clear, the same on every screen (css/rp-get-clear.css): Get first, then Clear. attrs: the button's own attributes as a string
    // (data-hx="get" …); label: another text if needed. attribute/js/core/getClear.js writes the same buttons: keep the icon paths in step.
    var GET_SVG = '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/></svg>';
    var CLEAR_SVG = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/></svg>';
    function getButton(attrs, label) { return '<button type="button" class="btn rp-get" ' + (attrs || '') + '>' + GET_SVG + esc(label || 'Get') + '</button>'; }
    function clearButton(attrs, label) { return '<button type="button" class="btn rp-clear" ' + (attrs || '') + '>' + CLEAR_SVG + esc(label || 'Clear') + '</button>'; }
    // Shared with screens in other scripts (Scripts/rp-hierarchy.js), which register in RP.screens before the first route.
    window.RP = {
        api: api, esc: esc, svg: svg, icon: icon, icons: P, toast: toast, confirmBox: confirmBox, emptyState: emptyState, setCrumbs: setCrumbs,
        fmt: fmt, plural: plural, debounce: debounce, qs: qs, ago: ago, matches: matches, markMatch: markMatch,
        openPop: openPop, closePop: closePop, dirCombo: dirCombo, dirPage: dirPage, hydrateIcons: hydrateIcons, rowActions: rowActions, getButton: getButton, clearButton: clearButton,
        state: S, view: VIEW, layer: LAYER, screens: SCREENS, renderNav: renderNav
    };

    hydrateIcons(document);
    if (document.documentElement.getAttribute('data-theme') === 'dark') {
        var t = document.querySelector('[data-action="toggle-theme"] .ico');
        if (t) t.innerHTML = svg('sun');
    }
    loadBoot().then(route).then(function () {
        // The search in the Employee pages' top bar (js/rp-nav.js) opens the console and asks for the search palette.
        var ask = false; try { ask = sessionStorage.getItem('rp-open-palette') === '1'; sessionStorage.removeItem('rp-open-palette'); } catch (x) { /* ignore */ }
        if (ask) openPalette();
    }).catch(function (e) {
        VIEW.innerHTML = emptyState('alert', 'Could not load the workspace', e.message);
    });
})();
