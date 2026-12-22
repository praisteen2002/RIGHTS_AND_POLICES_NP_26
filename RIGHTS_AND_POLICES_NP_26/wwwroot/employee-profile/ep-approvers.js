/*! Employee profile — Actions & approvals: the employee's own approver details.
 *  The same workflow, checks and stored form as the Rights & Policies Approvers screen ("Normal approver" form, rp-app.js
 *  openApproverForm): an "All" tab with one set of approvers for every product, or product tabs (Air, Hotel, ...) with sets that
 *  each cover chosen products and one book type; up to 6 approvers a set (Approval / Intimation, Serial, Behalf of, policies).
 *  If any product has its own approvers, those are saved instead of the "All" ones.
 *
 *  Saving writes the rows the Approvers screen keeps in T_M_APPROVER_DETAILS (ApproverRules.RowsOf): product ALL or the product
 *  codes, serial numbers (a Serial approver takes the next number, the others share it), policy codes, the set's book type.
 *  The server reads them back and checks them with the Approvers screen's rules (EmployeeApproverRules).
 *  No inline script or style (strict CSP); every value is HTML-escaped before it is drawn.
 */
(function () {
  'use strict';
  var host = document.getElementById('epApprovers'), dlg = document.getElementById('epApDialog');
  if (!host || !dlg || !window.EpPeople) return;
  var root = document.getElementById('ep');
  var body = document.getElementById('epApBody'), footMsg = document.getElementById('epApFootMsg');
  var fields = document.getElementById('epApFields'), summary = document.getElementById('epApSummary');
  var openBtn = host.querySelector('[data-ap-open]');
  var ALL = 'ALL', APPROVAL = 'Approval', INTIMATION = 'Intimation', MIN_TERM = window.EpPeople.MIN_TERM;

  /* ------------------------------------------------------------------ helpers */
  function $$(sel, scope) { return Array.prototype.slice.call((scope || document).querySelectorAll(sel)); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return '&#' + c.charCodeAt(0) + ';'; }); }
  function icon(id) { return '<svg class="ep-icon" aria-hidden="true"><use href="#' + id + '"></use></svg>'; }
  function ordinal(n) { var s = ['th', 'st', 'nd', 'rd'], v = n % 100; return n + (s[(v - 20) % 10] || s[v] || s[0]); }
  function plural(n, w) { return n + ' ' + w + (n === 1 ? '' : 's'); }
  function clone(o) { return JSON.parse(JSON.stringify(o)); }
  var People = window.EpPeople, initials = People.initials, samePerson = People.same;
  function corpId() { var c = document.getElementById('CorporateId'); return c ? c.value : ''; }

  /* --------------------------------------------------------------------- catalog */
  // The Approvers screen's catalog (ApproverRules): product sections and codes, policies, book types, types, at most 6 approvers.
  var CAT = null, catState = 'idle', TABS = [];
  var TAB_ICON = { air: 'i-plane', hotel: 'i-bed' }, TAB_ORDER = ['air', 'hotel', 'CARD', 'BUSD', 'TRND', 'INSD', 'VISAD', 'FOREXD'];
  var SHORT = { air: 'Airline', other: '', ccr: 'Corporate rates', rcr: 'Riya rates' };
  function loadCatalog() {
    catState = 'busy';
    return fetch(host.dataset.urlCatalog, { credentials: 'same-origin' })
      .then(function (r) { if (!r.ok) throw r; return r.json(); })
      .then(function (c) {
        CAT = { sections: c.sections || [], policies: c.policies || [], bookTypes: c.bookTypes || [], types: c.types || [APPROVAL, INTIMATION], maxApprovers: c.maxApprovers || 6, codes: [] };
        CAT.sections.forEach(function (s) { s.rows.forEach(function (r) { r.items.forEach(function (it) { CAT.codes.push(it.key); }); }); });
        TABS = makeTabs();
        catState = 'ok'; fromFields(); renderSummary();
      })
      .catch(function () { catState = 'error'; renderSummary(); if (dlg.open) draw(); });
  }
  /* Product tabs, as on the Approvers screen: Air, Hotel (corporate and Riya rates, offline hotel), then each other product. */
  function makeTabs() {
    var tabs = [], hotel = { k: 'hotel', label: 'Hotel', rows: [], codes: [] }, offline = [];
    CAT.sections.forEach(function (s) {
      if (s.key === 'other') {
        s.rows.forEach(function (r) {
          r.items.forEach(function (it) {
            if (it.key === 'OFFH') { offline.push(it); return; }
            tabs.push({ k: it.key, label: it.name, rows: [{ label: null, items: [it] }], codes: [it.key] });
          });
        });
      } else if (s.key === 'ccr' || s.key === 'rcr') {
        s.rows.forEach(function (r) {
          hotel.rows.push({ label: (SHORT[s.key] || s.name) + (r.label ? ' · ' + r.label : ''), items: r.items });
          r.items.forEach(function (it) { hotel.codes.push(it.key); });
        });
      } else {
        var codes = [];
        s.rows.forEach(function (r) { r.items.forEach(function (it) { codes.push(it.key); }); });
        tabs.push({ k: s.key, label: s.key === 'air' ? 'Air' : s.name, rows: s.rows, codes: codes });
      }
    });
    if (offline.length) { hotel.rows.push({ label: 'Offline', items: offline }); offline.forEach(function (it) { hotel.codes.push(it.key); }); }
    if (hotel.codes.length) tabs.push(hotel);
    var rank = function (t) { var i = TAB_ORDER.indexOf(t.k); return i < 0 ? 99 : i; };
    return tabs.sort(function (a, b) { return rank(a) - rank(b); });
  }
  function tabDef(k) { return TABS.filter(function (t) { return t.k === k; })[0] || TABS[0]; }
  function tabOfCode(c) { var t = TABS.filter(function (x) { return x.codes.indexOf(c) >= 0; })[0]; return t ? t.k : null; }
  function itemName(c) { var n = c; CAT.sections.forEach(function (s) { s.rows.forEach(function (r) { r.items.forEach(function (it) { if (it.key === c) n = it.name; }); }); }); return n; }
  function bookName(k) { var b = CAT.bookTypes.filter(function (x) { return x.key === k; })[0]; return b ? b.name : k; }
  function allPolicies() { return CAT.policies.map(function (p) { return p.key; }); }
  /* "Airline · Bus, Car · Corporate rates 3/8": the products of a set in a few words (the Approvers screen's summary). */
  function productsShort(codes) {
    var parts = [];
    CAT.sections.forEach(function (s) {
      var items = [];
      s.rows.forEach(function (r) { r.items.forEach(function (it) { items.push(it); }); });
      var mine = items.filter(function (it) { return codes.indexOf(it.key) >= 0; });
      if (!mine.length) return;
      if (s.key === 'other') parts.push(mine.map(function (it) { return it.name; }).join(', '));
      else if (mine.length === items.length) parts.push(SHORT[s.key] || s.name);
      else if (s.key === 'air') parts.push('Airline ' + mine.map(function (it) { return it.name; }).join(', '));
      else parts.push((SHORT[s.key] || s.name) + ' ' + mine.length + '/' + items.length);
    });
    return parts.join(' · ');
  }

  /* ---------------------------------------------------------- set-up <-> rows */
  // S: the saved approver details { productWise, groups: [{ products, bookType, approvers: [line] }] }.
  // A line: { emp, serial, behalfOn, behalf, type, policies } where emp / behalf are people { id, name, code, email }.
  var S = { productWise: false, groups: [] };
  function newLine() { return { emp: null, serial: false, behalfOn: false, behalf: null, type: APPROVAL, policies: [] }; }
  function person(email) { return { id: '', name: email, code: '', email: email }; }

  /* The Approvals fields as rows. */
  function readRows() {
    var byIndex = {}, out = [];
    $$('input[name^="Approvals["]', fields).forEach(function (inp) {
      var m = /^Approvals\[(\d+)\]\.(\w+)$/.exec(inp.name); if (m) (byIndex[m[1]] = byIndex[m[1]] || {})[m[2]] = inp.value;
    });
    Object.keys(byIndex).sort(function (a, b) { return a - b; }).forEach(function (i) {
      var r = byIndex[i];
      if (r.Approver) { out.push({ product: r.Product || '', approver: r.Approver, behalfOf: r.BehalfOf || '', type: r.Type || 'APPROVAL', serial: +r.Serial || 1, policies: r.Policies || '', bookingType: r.BookTypes || '' }); return; }
      // an older on-device draft: Level1 / Level2 per product
      [r.Level1, r.Level2].forEach(function (e, n) { if (e) out.push({ product: r.Product === 'Air' ? 'AIR' : r.Product === 'Hotel' ? 'HTL' : r.Product, approver: e, behalfOf: '', type: 'APPROVAL', serial: n + 1, policies: '', bookingType: '' }); });
    });
    return out;
  }
  /* Rows of the older per-product format (AIR / HTL / BUS / CAR) become the product's codes (ApproverRules.UpgradeRows). */
  var OLD = { AIR: 'air', HTL: 'hotel', BUS: 'BUSD', CAR: 'CARD' };
  function upgradeRows(rows) {
    var out = [];
    rows.forEach(function (r) {
      var t = OLD[String(r.product).toUpperCase()];
      if (!t || CAT.codes.indexOf(r.product) >= 0) { out.push(r); return; }
      var codes = t === 'BUSD' || t === 'CARD' ? [t] : tabDef(t).codes;
      var book = String(r.bookingType || '').split(',').map(function (x) { return x.trim(); }).filter(function (x) { return CAT.bookTypes.some(function (b) { return b.key === x; }); })[0] || '';
      codes.forEach(function (c) { out.push({ product: c, approver: r.approver, behalfOf: r.behalfOf, type: r.type, serial: r.serial, policies: r.policies, bookingType: book }); });
    });
    return out;
  }
  /* Rows -> approver details (ApproverRules.SetupOf). */
  function setupOf(rows) {
    var linesOf = function (list) {
      var lines = [], prev = null;
      list.slice().sort(function (a, b) { return a.serial - b.serial; }).forEach(function (r) {
        if (!r.approver || lines.some(function (l) { return l.emp.email.toLowerCase() === r.approver.toLowerCase(); })) return;
        var type = String(r.type).toUpperCase() === 'INTIMATION' ? INTIMATION : APPROVAL;
        var pol = !r.policies || String(r.policies).toUpperCase() === ALL ? allPolicies()
          : String(r.policies).split(',').map(function (x) { return x.trim().toUpperCase(); }).filter(function (x, i, a) { return allPolicies().indexOf(x) >= 0 && a.indexOf(x) === i; });
        var behalf = r.behalfOf && r.behalfOf.indexOf('@') > 0 && r.behalfOf.toLowerCase() !== r.approver.toLowerCase() ? person(r.behalfOf) : null;
        lines.push({ emp: person(r.approver), type: type, policies: pol, behalfOn: !!behalf, behalf: behalf, serial: prev !== null && r.serial > prev && type === APPROVAL });
        prev = r.serial;
      });
      return lines.slice(0, CAT.maxApprovers);
    };
    var s = { productWise: false, groups: [] };
    var all = rows.filter(function (r) { return String(r.product).toUpperCase() === ALL; });
    if (all.length) {
      var lines = linesOf(all);
      if (lines.length) s.groups.push({ products: [], bookType: '', approvers: lines });
      return s;
    }
    s.productWise = true;
    var per = [];
    CAT.codes.forEach(function (c) {
      var mine = rows.filter(function (r) { return r.product === c; });
      if (!mine.length) return;
      var lines2 = linesOf(mine);
      if (lines2.length) per.push({ product: c, bookType: (mine.filter(function (r) { return r.bookingType; })[0] || {}).bookingType || 'EB', lines: lines2 });
    });
    // products with the same book type and the same approvers make one set
    var sig = function (x) { return x.bookType + '#' + x.lines.map(function (l) { return [l.emp.email.toLowerCase(), l.type, l.serial, l.behalf ? l.behalf.email.toLowerCase() : '', l.policies.join('+')].join(','); }).join(';'); };
    var bySig = {};
    per.forEach(function (x) {
      var k = sig(x);
      if (!bySig[k]) { bySig[k] = { products: [], bookType: x.bookType, approvers: x.lines }; s.groups.push(bySig[k]); }
      bySig[k].products.push(x.product);
    });
    return s;
  }
  /* Approver details -> rows (ApproverRules.RowsOf). */
  function rowsOf(s) {
    var rows = [];
    (s.productWise ? s.groups : s.groups.slice(0, 1)).forEach(function (g) {
      var products = s.productWise ? g.products : [ALL], serial = 1;
      var placed = g.approvers.map(function (l, i) { if (i > 0 && l.serial) serial++; return { l: l, s: Math.min(serial, 9) }; });
      products.forEach(function (p) {
        placed.forEach(function (x) {
          var l = x.l; if (!l.emp) return;
          var behalf = l.behalfOn && l.behalf ? l.behalf.email : '';
          rows.push({ Product: p, Approver: l.emp.email, Type: l.type === INTIMATION ? 'INTIMATION' : 'APPROVAL', Serial: x.s,
            BehalfOf: behalf.toLowerCase() === l.emp.email.toLowerCase() ? '' : behalf, Policies: l.policies.join(','), BookTypes: s.productWise ? (g.bookType || '') : '' });
        });
      });
    });
    return rows;
  }
  function fromFields() {
    if (!CAT) return;
    S = setupOf(upgradeRows(readRows()));
    named();
  }
  function writeFields() {
    var rows = rowsOf(S);
    fields.innerHTML = '<input type="hidden" data-ap-ping />' + rows.map(function (r, i) {
      return ['Product', 'Approver', 'Type', 'Serial', 'BehalfOf', 'Policies', 'BookTypes'].map(function (k) {
        return '<input type="hidden" name="Approvals[' + i + '].' + k + '" value="' + esc(r[k]) + '" />';
      }).join('');
    }).join('');
    // Tell ep.js the form changed (marks it unsaved and keeps the on-device draft current).
    fields.querySelector('[data-ap-ping]').dispatchEvent(new Event('input', { bubbles: true }));
  }
  function eachPerson(s, fn) { s.groups.forEach(function (g) { g.approvers.forEach(function (l) { [l.emp, l.behalf].forEach(function (p) { if (p) fn(p); }); }); }); }
  /* Saved approvers are only emails: look each one up once to show the name and employee code. */
  function named() {
    var people = [];
    eachPerson(S, function (p) { if (!p.code) people.push(p); });
    people.map(function (p) { return p.email.toLowerCase(); }).filter(function (e, i, a) { return a.indexOf(e) === i; }).forEach(function (email) {
      People.byEmail(email)
        .then(function (hit) {
          if (!hit) return;
          people.forEach(function (p) { if (p.email.toLowerCase() === email) { p.id = hit.id; p.name = hit.name; p.code = hit.code; } });
          if (W) eachPerson({ groups: W.allGroups.concat(W.pwGroups) }, function (p) { if (p.email.toLowerCase() === email) { p.id = hit.id; p.name = hit.name; p.code = hit.code; } });
          renderSummary();
          if (dlg.open) draw();
        })
        .catch(function () { /* keep showing the email */ });
    });
  }

  /* ------------------------------------------------------------- page summary */
  function renderSummary() {
    var c = !!corpId();
    openBtn.disabled = !c || !CAT;
    var has = S.groups.length > 0;
    openBtn.querySelector('span').textContent = has ? 'Edit approvers' : 'Set approvers';
    if (!c) { summary.innerHTML = '<p class="ep-hint ep-m0">Select a corporate in Corporate information first.</p>'; sectionStatus(0); return; }
    if (catState === 'error') { summary.innerHTML = '<p class="ep-hint ep-m0 ep-ap-bad">Could not load the approval products. <button type="button" class="ep-btn-link" data-ap-retry>Try again</button></p>'; return; }
    if (!CAT) { summary.innerHTML = '<p class="ep-hint ep-m0">Loading…</p>'; return; }
    var rows = (S.productWise ? S.groups : S.groups.slice(0, 1)).map(function (g) {
      var chain = g.approvers.filter(function (l) { return l.emp; }).map(function (l, i) {
        return (i ? '<span class="ep-ap-arrow" aria-label="' + (l.serial ? 'then' : 'and') + '">' + (l.serial ? '→' : '·') + '</span>' : '') + '<span>' + esc(l.emp.name) +
          (l.type === INTIMATION ? ' <span class="ep-ap-tag">Intimation</span>' : '') + (l.behalfOn && l.behalf ? ' <span class="ep-ap-tag">for ' + esc(l.behalf.name) + '</span>' : '') + '</span>';
      }).join('');
      var label = S.productWise ? g.products.map(tabOfCode).filter(function (k, i, a) { return k && a.indexOf(k) === i; }).map(function (k) { return tabDef(k).label; }).join(', ') : 'All';
      var scope = S.productWise ? productsShort(g.products) + (g.bookType ? ' · ' + esc(bookName(g.bookType)) : '') : 'Every product';
      return '<div class="ep-ap-sum-row"><span class="ep-ap-sum-prod">' + esc(label) + '</span><span class="ep-ap-sum-text"><span class="ep-ap-sum-chain">' + chain + '</span>' +
        '<span class="ep-ap-sum-meta">' + esc(scope) + '</span></span></div>';
    });
    summary.innerHTML = rows.length ? rows.join('') : '<p class="ep-hint ep-m0">No approvers set.</p>';
    sectionStatus(rows.length);
  }
  /* The section header badge (ep.js draws it from these, like every other optional section). */
  function sectionStatus(n) {
    var sec = host.closest('[data-sec]'); if (!sec) return;
    sec.dataset.optionalText = n ? 'Approvers set' : 'Not set';
    sec.dataset.optionalState = n ? 'done' : 'optional';
    var st = sec.querySelector('.ep-sec-status');
    if (st && (st.dataset.state === 'optional' || st.dataset.state === 'done' || !st.dataset.state)) { st.dataset.state = sec.dataset.optionalState; st.textContent = sec.dataset.optionalText; }
  }

  /* ------------------------------------------------------------------ the form */
  // W: the form while it is open. "All" edits W.allGroups[0]; a product tab edits its sets in W.pwGroups (each { tab, products,
  // bookType, approvers }). Both are kept while switching; W.pw = a product tab is shown.
  var W = null, err = null, confirmOpen = false;
  function splitByTab(groups) {
    var out = [];
    groups.forEach(function (g) {
      TABS.forEach(function (t) {
        var p = g.products.filter(function (c) { return t.codes.indexOf(c) >= 0; });
        if (p.length) out.push({ tab: t.k, products: p, bookType: g.bookType || '', approvers: clone(g.approvers) });
      });
    });
    return out;
  }
  function blank(g) { return !g.bookType && g.approvers.every(function (l) { return !l.emp; }); }
  function tabGroups(k) { var out = []; W.pwGroups.forEach(function (g, gi) { if (g.tab === k) out.push(gi); }); return out; }
  function owners() { var own = {}; W.pwGroups.forEach(function (g, gi) { g.products.forEach(function (c) { own[c] = gi; }); }); return own; }
  function tabFree(k) { var own = owners(); return tabDef(k).codes.filter(function (c) { return own[c] === undefined; }); }
  /* Product tabs shown: Air and Hotel, plus any other product that already has approvers (so nothing is hidden). */
  function shownTabs() { return TABS.filter(function (t) { return t.k === 'air' || t.k === 'hotel' || tabGroups(t.k).some(function (gi) { return !blank(W.pwGroups[gi]); }); }); }
  function ensureTab(k) { if (!tabGroups(k).length) W.pwGroups.push({ tab: k, products: [], bookType: '', approvers: [newLine()] }); }
  function canAddGroup() {
    var mine = tabGroups(W.tab), last = mine.length ? W.pwGroups[mine[mine.length - 1]] : null;
    return tabFree(W.tab).length > 0 && (!last || last.products.length > 0);
  }
  /* A set: 'a' = the All set, else its index in W.pwGroups. */
  function groupOf(g) { return g === 'a' ? W.allGroups[0] : W.pwGroups[+g]; }
  function bad(key) { return err && err.key === key; }

  function draw() {
    var scroll = body.scrollTop, active = document.activeElement, fk = active && body.contains(active) ? active.getAttribute('data-fk') : null;
    if (catState === 'busy' || (!CAT && catState !== 'error')) { body.innerHTML = '<div class="ep-ap-state"><span class="ep-spin"></span> Loading products…</div>'; return; }
    if (catState === 'error') { body.innerHTML = '<div class="ep-ap-state ep-ap-bad">Could not load the approval products. <button type="button" class="ep-btn ep-btn-sm" data-ap="reload">Try again</button></div>'; return; }
    var shown = shownTabs();
    if (W.pw) { if (!shown.some(function (t) { return t.k === W.tab; })) W.tab = shown[0].k; ensureTab(W.tab); }
    var own = {};
    W.pwGroups.forEach(function (g, gi) { if (!blank(g)) g.products.forEach(function (c) { own[c] = gi; }); });
    var pwUsed = W.pwGroups.some(function (g) { return !blank(g); }), allBlank = W.allGroups[0].approvers.every(function (l) { return !l.emp; });
    var html = '<div class="ep-ap-prodbar"><span class="ep-ap-prodlabel">' + icon('i-layers') + 'Product</span><div class="ep-ap-tabs" role="tablist" aria-label="Product">' +
      tabBtn('all', 'All', !W.pw, pwUsed || allBlank ? '' : plural(W.allGroups[0].approvers.length, 'approver'), false) +
      shown.map(function (t) {
        var covered = t.codes.filter(function (c) { return own[c] !== undefined; }).length;
        return tabBtn(t.k, t.label, W.pw && W.tab === t.k, covered + '/' + t.codes.length, err && err.tab === t.k);
      }).join('') + '</div></div>';
    var withOwn = shown.filter(function (t) { return t.codes.some(function (c) { return own[c] !== undefined; }); }).map(function (t) { return t.label; });
    if (!W.pw && pwUsed) html += '<div class="ep-ap-note">' + esc(withOwn.join(' and ')) + ' ' + (withOwn.length === 1 ? 'has its' : 'have their') + ' own approvers, so those are saved instead of these. Clear them to use one set of approvers for every product.</div>';
    if (W.pw && !pwUsed && !allBlank) html += '<div class="ep-ap-note">Until you set approvers here, the approvers on the <b>All</b> tab apply to every product.</div>';
    html += '<p class="ep-ap-sub">' + (W.pw ? 'These approvers handle ' + esc(tabDef(W.tab).label) + ' only.' : 'These approvers handle every product.') + '</p>';
    if (W.pw) {
      var cur = tabDef(W.tab), free = tabFree(W.tab).length;
      html += tabGroups(W.tab).map(function (gi) { return groupHtml(W.pwGroups[gi], String(gi)); }).join('');
      if (free && canAddGroup()) html += '<div class="ep-ap-block"><button type="button" class="ep-btn ep-btn-sm" data-ap="add-group">' + icon('i-plus') + 'Add another ' + esc(cur.label) + ' set</button> ' +
        '<span class="ep-ap-muted">' + plural(free, cur.label + ' product') + ' without approvers here.</span></div>';
    } else html += groupHtml(W.allGroups[0], 'a');
    if (err) html += '<p class="ep-ap-err" role="alert">' + esc(err.msg) + '</p>';
    body.innerHTML = html;
    body.scrollTop = scroll;
    if (fk) { var f = body.querySelector('[data-fk="' + fk + '"]'); if (f) f.focus(); }
  }
  function tabBtn(k, label, on, n, dirty) {
    var t = k === 'all' ? null : tabDef(k);
    return '<button type="button" role="tab" aria-selected="' + on + '" tabindex="' + (on ? 0 : -1) + '" class="ep-ap-tab' + (on ? ' on' : '') + '" data-ap="tab" data-v="' + esc(k) + '" data-fk="tab-' + esc(k) + '">' +
      icon(t ? TAB_ICON[k] || 'i-layers' : 'i-layers') + esc(label) + (n ? ' <span class="ep-ap-count">' + esc(n) + '</span>' : '') + (dirty ? ' <span class="ep-ap-tag">!</span>' : '') + '</button>';
  }

  function groupHtml(g, gk) {
    var pw = gk !== 'a', t = pw ? tabDef(g.tab) : null, mine = pw ? tabGroups(g.tab) : [], n = mine.indexOf(+gk) + 1;
    var head = pw ? '<div class="ep-ap-group-head"><span class="ep-ap-gnum">' + n + '</span><div class="ep-ap-grow"><div class="ep-ap-strong">' + esc(t.label) + (mine.length > 1 ? ' · set ' + n : '') + '</div>' +
      '<div class="ep-ap-sub">' + (t.codes.length > 1 ? (g.products.length ? plural(g.products.length, 'product') + ' of ' + t.codes.length : 'No products yet') + ' · ' : '') +
      (g.bookType ? esc(bookName(g.bookType)) + ' · ' : '') + plural(g.approvers.length, 'approver') + '</div></div>' +
      (mine.length > 1 || !blank(g) ? '<button type="button" class="ep-btn ep-btn-sm ep-btn-ghost" data-ap="del-group" data-g="' + gk + '">' + icon('i-trash') + (mine.length > 1 ? 'Remove' : 'Clear') + '</button>' : '') + '</div>' : '';
    return '<section class="ep-ap-group">' + head +
      (pw && t.codes.length > 1 ? '<div class="ep-ap-block' + (bad('g' + gk + 'p') ? ' invalid' : '') + '"><div class="ep-ap-label">Products <span class="ep-ap-muted">(' + g.products.length + ' selected)</span></div>' + productsHtml(g, +gk) + '</div>' : '') +
      '<div class="ep-ap-block"><div class="ep-ap-label">Approver details <span class="ep-ap-muted">(' + g.approvers.length + ' of ' + CAT.maxApprovers + ')</span></div>' +
      '<div class="ep-ap-lines">' + g.approvers.map(function (l, i) { return lineHtml(g, gk, l, i); }).join('') + '</div>' +
      (g.approvers.length < CAT.maxApprovers ? '<button type="button" class="ep-btn ep-btn-sm ep-ap-add" data-ap="add" data-g="' + gk + '">' + icon('i-plus') + 'Add ' + ordinal(g.approvers.length + 1) + ' approver</button>' : '') + '</div>' +
      (pw ? '<div class="ep-ap-block' + (bad('g' + gk + 'b') ? ' invalid' : '') + '"><div class="ep-ap-label" id="epApBook' + gk + '">Book type <span class="ep-req">*</span></div>' +
        '<div class="ep-seg ep-seg-lg" role="radiogroup" aria-labelledby="epApBook' + gk + '">' + CAT.bookTypes.map(function (b) {
          return '<label><input type="radio" name="epApBook' + gk + '" data-ap="book" data-g="' + gk + '" value="' + esc(b.key) + '"' + (g.bookType === b.key ? ' checked' : '') + ' /><span>' + esc(b.name) + '</span></label>';
        }).join('') + '</div></div>' : '') +
      '</section>';
  }

  /* What a set of a product tab covers; codes in another set of the tab are locked. */
  function productsHtml(g, gi) {
    var own = owners(), t = tabDef(g.tab), mine = tabGroups(g.tab);
    var free = function (c) { return own[c] === undefined || own[c] === gi; };
    var allBox = function (codes, label) {
      var a = codes.filter(free), on = a.length && a.every(function (c) { return g.products.indexOf(c) >= 0; });
      return '<label class="ep-ap-cb"><input type="checkbox" data-ap="codes-all" data-g="' + gi + '" data-codes="' + esc(codes.join(',')) + '"' + (on ? ' checked' : '') + (a.length ? '' : ' disabled') + ' /><span class="ep-ap-strong">' + esc(label) + '</span></label>';
    };
    var cards = t.rows.map(function (r) {
      var codes = r.items.map(function (it) { return it.key; }), n = codes.filter(function (c) { return g.products.indexOf(c) >= 0; }).length;
      return '<div class="ep-ap-card' + (n ? ' has' : '') + '"><div class="ep-ap-card-head">' + allBox(codes, r.label || t.label) + '<span class="ep-ap-count">' + n + '/' + codes.length + '</span></div>' +
        '<div class="ep-ap-tiles">' + r.items.map(function (it) {
          var o = own[it.key], on = o === gi, locked = o !== undefined && o !== gi;
          return '<label class="ep-ap-tile' + (on ? ' on' : '') + '"' + (locked ? ' title="Already in set ' + (mine.indexOf(o) + 1) + '"' : '') + '><input type="checkbox" data-ap="prod" data-g="' + gi + '" value="' + esc(it.key) + '"' +
            (on ? ' checked' : '') + (locked ? ' disabled' : '') + ' /><span class="ep-ap-grow">' + esc(it.name) + '</span>' + (locked ? '<span class="ep-ap-tag">S' + (mine.indexOf(o) + 1) + '</span>' : '') + '</label>';
        }).join('') + '</div></div>';
    }).join('');
    return '<div class="ep-ap-apply"><div class="ep-ap-apply-head">' + allBox(t.codes, 'Applies to') + '<span class="ep-ap-count">' + g.products.length + ' of ' + t.codes.length + ' selected</span>' +
      (g.products.length ? '<button type="button" class="ep-btn ep-btn-sm ep-btn-ghost" data-ap="codes-none" data-g="' + gi + '">Clear</button>' : '') + '</div><div class="ep-ap-cards">' + cards + '</div></div>';
  }

  function lineHtml(g, gk, l, i) {
    var n = g.approvers.length, intim = l.type === INTIMATION, key = 'g' + gk + 'a' + i;
    var t = i === 0 ? 'First approver' : ordinal(i + 1) + ' approver';
    var desc = intim ? 'Informed only — does not approve.'
      : i === 0 ? (l.serial ? 'Serial approver — approves first, the next serial approver waits.' : 'Approves first.')
      : l.serial ? 'Serial approver — approves after the ' + (i === 1 ? 'first' : ordinal(i)) + ' approver.' : 'Approves alongside the approvers above.';
    var allPol = CAT.policies.every(function (p) { return l.policies.indexOf(p.key) >= 0; });
    var d = ' data-g="' + gk + '" data-i="' + i + '"';
    return '<div class="ep-ap-line' + (bad(key) ? ' invalid' : '') + '">' +
      '<div class="ep-ap-line-head"><span class="ep-ap-num">' + (i + 1) + '</span><div class="ep-ap-grow"><div class="ep-ap-strong">' + t + '</div><div class="ep-ap-sub">' + desc + '</div></div>' +
      '<div class="ep-ap-seg" role="radiogroup" aria-label="' + t + ': type">' + CAT.types.map(function (x) {
        var on = l.type === x;
        return '<button type="button" role="radio" aria-checked="' + on + '" class="' + (on ? 'on' : '') + '" data-ap="type"' + d + ' data-v="' + esc(x) + '">' + esc(x) + '</button>';
      }).join('') + '</div>' +
      '<button type="button" class="ep-ap-switch' + (l.serial ? ' on' : '') + '" role="switch" aria-checked="' + l.serial + '" aria-label="' + t + ': serial" data-ap="serial"' + d +
      (intim ? ' disabled title="An intimation is not part of the approval order"' : ' title="Serial approver: approves in order, one after another"') + '><span class="ep-ap-knob"></span>Serial</button>' +
      '<span class="ep-ap-tools">' +
      '<button type="button" class="ep-ap-icon" data-ap="move"' + d + ' data-d="-1" aria-label="Move up"' + (i === 0 ? ' disabled' : '') + '>' + icon('i-arrow-up') + '</button>' +
      '<button type="button" class="ep-ap-icon" data-ap="move"' + d + ' data-d="1" aria-label="Move down"' + (i === n - 1 ? ' disabled' : '') + '>' + icon('i-arrow-down') + '</button>' +
      '<button type="button" class="ep-ap-icon" data-ap="del"' + d + ' aria-label="Remove approver"' + (n === 1 ? ' disabled' : '') + '>' + icon('i-trash') + '</button></span></div>' +
      '<div class="ep-ap-line-grid">' +
      '<div class="ep-ap-field"><span class="ep-ap-flabel">Approver</span>' + picker(gk, 'e', i, l.emp, 'Search name, employee ID or email…', false) + '</div>' +
      '<div class="ep-ap-field"><span class="ep-ap-flabel ep-ap-flabel-row"><span>Behalf of</span>' +
      '<button type="button" class="ep-ap-switch sm' + (l.behalfOn ? ' on' : '') + '" role="switch" aria-checked="' + l.behalfOn + '" aria-label="' + t + ': behalf of" data-ap="behalf-on"' + d + '>' +
      '<span class="ep-ap-knob"></span>' + (l.behalfOn ? 'On' : 'Off') + '</button></span>' +
      picker(gk, 'b', i, l.behalfOn ? l.behalf : null, l.behalfOn ? 'Search who they approve for…' : 'Switch on to choose an employee', !l.behalfOn) + '</div></div>' +
      '<div class="ep-ap-pol"><span class="ep-ap-flabel">Policies</span><div class="ep-ap-chips" role="group" aria-label="' + t + ': policies">' +
      '<button type="button" class="ep-ap-chip all' + (allPol ? ' on' : '') + '" aria-pressed="' + allPol + '" data-ap="pol-all"' + d + '>' + icon('i-check') + 'All policies</button>' +
      CAT.policies.map(function (p) {
        var on = l.policies.indexOf(p.key) >= 0;
        return '<button type="button" class="ep-ap-chip' + (on ? ' on' : '') + '" aria-pressed="' + on + '" data-ap="pol"' + d + ' data-v="' + esc(p.key) + '">' + icon('i-check') + esc(p.name) + '</button>';
      }).join('') + '</div></div></div>';
  }

  /* person picker: chosen person, or a search box (combobox) with its results */
  function picker(gk, f, i, p, placeholder, disabled) {
    var id = gk + f + i;
    if (p) {
      return '<div class="ep-ap-person"><span class="ep-ap-avatar" aria-hidden="true">' + esc(initials(p.name)) + '</span><div class="ep-ap-grow">' +
        '<div class="ep-ap-strong ep-ap-ellipsis">' + esc(p.name) + '</div><div class="ep-ap-sub ep-ap-ellipsis">' + esc([p.code, p.email !== p.name ? p.email : ''].filter(Boolean).join(' · ')) + '</div></div>' +
        '<button type="button" class="ep-ap-icon" data-ap="unpick" data-g="' + gk + '" data-f="' + f + '" data-i="' + i + '" data-fk="un' + id + '" aria-label="Change ' + esc(p.name) + '">' + icon('i-x') + '</button></div>';
    }
    var open = Q && Q.g === gk && Q.f === f && Q.i === i;
    return '<div class="ep-ap-search"><input type="text" class="ep-input" role="combobox" aria-autocomplete="list" aria-expanded="' + open + '" aria-controls="epApRes' + id + '"' +
      ' aria-label="' + (f === 'e' ? 'Approver' : 'Behalf of') + '" autocomplete="off" data-ap-q data-g="' + gk + '" data-f="' + f + '" data-i="' + i + '" data-fk="q' + id + '" placeholder="' + esc(placeholder) + '"' +
      (disabled ? ' disabled' : '') + ' value="' + (open ? esc(Q.term) : '') + '" />' +
      '<div class="ep-ap-results" id="epApRes' + id + '" role="listbox"' + (open ? '' : ' hidden') + '>' + (open ? resultsHtml() : '') + '</div></div>';
  }

  /* ------------------------------------------------------------- employee search */
  // Shared employee search (ep-people.js), scoped to the selected corporate. Approvers are employees, as on the Approvers screen.
  var Q = null, qTimer = 0, qCtl = null;
  function qid() { return Q.g + Q.f + Q.i; }
  function resultsHtml() {
    if (Q.term.trim().length < MIN_TERM) return '<div class="ep-ap-res-msg">Type at least ' + MIN_TERM + ' letters.</div>';
    if (Q.state === 'busy') return '<div class="ep-ap-res-msg"><span class="ep-spin"></span> Searching…</div>';
    if (Q.state === 'error') return '<div class="ep-ap-res-msg ep-ap-bad">Could not search employees. <button type="button" class="ep-btn-link" data-ap="retry">Try again</button></div>';
    if (!Q.items.length) return '<div class="ep-ap-res-msg">No employees match.</div>';
    return Q.items.map(function (e, n) {
      return '<div role="option" id="epApOpt' + qid() + '-' + n + '" aria-selected="' + (n === Q.active) + '" aria-disabled="' + !!e.why + '"' +
        ' class="ep-ap-opt' + (n === Q.active ? ' active' : '') + (e.why ? ' disabled' : '') + '" data-ap="pick" data-n="' + n + '">' +
        '<span class="ep-ap-avatar" aria-hidden="true">' + esc(initials(e.name)) + '</span><span class="ep-ap-grow"><span class="ep-ap-strong ep-ap-ellipsis">' + esc(e.name) + '</span>' +
        '<span class="ep-ap-sub ep-ap-ellipsis">' + esc([e.code, e.email].filter(Boolean).join(' · ')) + '</span></span>' +
        (e.why ? '<span class="ep-ap-why">' + esc(e.why) + '</span>' : '') + '</div>';
    }).join('');
  }
  function paintResults() {
    var box = body.querySelector('#epApRes' + qid()), inp = body.querySelector('[data-fk="q' + qid() + '"]');
    if (!box || !inp) return;
    box.hidden = false; box.innerHTML = resultsHtml();
    inp.setAttribute('aria-expanded', 'true');
    if (Q.active >= 0) inp.setAttribute('aria-activedescendant', 'epApOpt' + qid() + '-' + Q.active); else inp.removeAttribute('aria-activedescendant');
  }
  function closeResults() {
    if (!Q) return;
    var box = body.querySelector('#epApRes' + qid()), inp = body.querySelector('[data-fk="q' + qid() + '"]');
    if (box) { box.hidden = true; box.innerHTML = ''; }
    if (inp) { inp.setAttribute('aria-expanded', 'false'); inp.removeAttribute('aria-activedescendant'); }
    if (qCtl) qCtl.abort();
    clearTimeout(qTimer); Q = null;
  }
  function search() {
    if (qCtl) qCtl.abort();
    var term = Q.term.trim(), q = Q;
    if (term.length < MIN_TERM) { q.items = []; paintResults(); return; }
    q.state = 'busy'; paintResults();
    qCtl = new AbortController();
    People.search(term, corpId(), qCtl.signal)
      .then(function (list) {
        if (Q !== q) return;
        var g = groupOf(q.g), line = g.approvers[q.i];
        // the Approvers screen: not the traveller; an approver once a set; behalf of not the approver themselves
        q.items = list.filter(function (e) { return e.email; }).map(function (e) {
          if (People.isSelf(e)) e.why = 'Traveller';
          else if (q.f === 'e' && (g.approvers.some(function (l, j) { return j !== q.i && l.emp && samePerson(l.emp, e); }) || (line.behalf && samePerson(line.behalf, e)))) e.why = 'Listed';
          else if (q.f === 'b' && line.emp && samePerson(line.emp, e)) e.why = 'Approver';
          return e;
        });
        q.state = 'done'; q.active = q.items.findIndex(function (e) { return !e.why; });
        paintResults();
      })
      .catch(function (e) { if (e && e.name === 'AbortError') return; if (Q === q) { q.state = 'error'; paintResults(); } });
  }
  function pick(n) {
    var e = Q && Q.items[n]; if (!e || e.why) return;
    var l = groupOf(Q.g).approvers[Q.i], f = Q.f, id = qid();
    var p = { id: e.id, name: e.name, code: e.code, email: e.email };
    if (f === 'e') l.emp = p; else l.behalf = p;
    closeResults(); changed();
    var un = body.querySelector('[data-fk="un' + id + '"]'); if (un) un.focus();
  }

  /* ------------------------------------------------------------------ editing */
  function changed() {
    footMsg.textContent = ''; confirmOpen = false;
    if (err) err = validate(view());   // once an error is showing, keep it in step with the form (or clear it)
    draw();
  }
  function act(t) {
    var gk = t.dataset.g, g = gk != null ? groupOf(gk) : null, i = +t.dataset.i, l = g && g.approvers[i];
    switch (t.dataset.ap) {
      case 'tab':
        // "All" shows the approvers for every product; a product tab shows that product's own approvers (only the view changes)
        closeResults(); W.pw = t.dataset.v !== 'all'; if (W.pw) W.tab = t.dataset.v; draw();
        var b = body.querySelector('.ep-ap-tab.on'); if (b) b.focus();
        return;
      case 'reload': loadCatalog().then(draw); draw(); return;
      case 'add-group': if (!canAddGroup()) return; W.pwGroups.push({ tab: W.tab, products: [], bookType: '', approvers: [newLine()] }); break;
      case 'del-group':
        // the only set of a product is cleared (the form stays open); a further set is removed
        closeResults();
        if (tabGroups(g.tab).length > 1) W.pwGroups.splice(+gk, 1);
        else W.pwGroups[+gk] = { tab: g.tab, products: [], bookType: '', approvers: [newLine()] };
        break;
      case 'codes-none': g.products = []; break;
      case 'add': if (g.approvers.length < CAT.maxApprovers) g.approvers.push(newLine()); changed(); focusLast(gk); return;
      case 'del': if (g.approvers.length > 1) { closeResults(); g.approvers.splice(i, 1); } break;
      case 'move': {
        var j = i + (+t.dataset.d); if (j < 0 || j >= g.approvers.length) return;
        closeResults(); g.approvers.splice(j, 0, g.approvers.splice(i, 1)[0]); changed();
        var mb = body.querySelector('[data-ap="move"][data-g="' + gk + '"][data-i="' + j + '"][data-d="' + t.dataset.d + '"]') || body.querySelector('[data-ap="move"][data-g="' + gk + '"][data-i="' + j + '"]'); if (mb) mb.focus();
        return;
      }
      case 'type': l.type = t.dataset.v; if (l.type === INTIMATION) l.serial = false; break;
      case 'serial': l.serial = !l.serial; break;
      case 'behalf-on': closeResults(); l.behalfOn = !l.behalfOn; if (!l.behalfOn) l.behalf = null; break;
      case 'unpick': if (t.dataset.f === 'e') l.emp = null; else l.behalf = null; changed(); focusQ(gk + t.dataset.f + i); return;
      case 'pol': { var pi = l.policies.indexOf(t.dataset.v); if (pi >= 0) l.policies.splice(pi, 1); else l.policies.push(t.dataset.v); break; }
      case 'pol-all': l.policies = CAT.policies.every(function (p) { return l.policies.indexOf(p.key) >= 0; }) ? [] : allPolicies(); break;
      case 'pick': pick(+t.dataset.n); return;
      case 'retry': if (Q) search(); return;
      default: return;
    }
    changed();
    var again = body.querySelector('[data-ap="' + t.dataset.ap + '"]' + (gk != null ? '[data-g="' + gk + '"]' : '') + (t.dataset.i != null ? '[data-i="' + t.dataset.i + '"]' : '') + (t.dataset.v ? '[data-v="' + t.dataset.v + '"]' : ''));
    if (again) again.focus();
  }
  function focusLast(gk) { var q = $$('[data-ap-q][data-f="e"][data-g="' + gk + '"]', body).pop(); if (q) q.focus(); }
  function focusQ(id) { var q = body.querySelector('[data-fk="q' + id + '"]'); if (q) q.focus(); }

  body.addEventListener('click', function (e) {
    var t = e.target.closest('[data-ap]'); if (!t || !body.contains(t) || t.disabled || t.tagName === 'INPUT') return;
    if (t.getAttribute('aria-disabled') === 'true') return;
    act(t);
  });
  // pick on mousedown so the search box's blur does not close the list first
  body.addEventListener('mousedown', function (e) { var o = e.target.closest('.ep-ap-opt'); if (o) e.preventDefault(); });
  body.addEventListener('change', function (e) {
    var t = e.target, gk = t.dataset.g; if (gk == null) return;
    var g = groupOf(gk), gi = +gk, own = owners();
    if (t.dataset.ap === 'book') g.bookType = t.value;
    else if (t.dataset.ap === 'prod') { var k = g.products.indexOf(t.value); if (k >= 0) g.products.splice(k, 1); else g.products.push(t.value); }
    else if (t.dataset.ap === 'codes-all') {
      // a heading: select all of it that is free, or clear it when all are selected
      var list = (t.dataset.codes || '').split(',').filter(function (c) { return c && (own[c] === undefined || own[c] === gi); });
      var every = list.every(function (c) { return g.products.indexOf(c) >= 0; });
      g.products = g.products.filter(function (c) { return list.indexOf(c) < 0; });
      if (!every) g.products = g.products.concat(list);
    } else return;
    var sel = t.dataset.ap === 'prod' ? '[data-ap="prod"][data-g="' + gk + '"][value="' + t.value + '"]' : t.dataset.ap === 'book' ? '[data-ap="book"][data-g="' + gk + '"][value="' + t.value + '"]' : '[data-ap="codes-all"][data-g="' + gk + '"][data-codes="' + t.dataset.codes + '"]';
    changed();
    var again = body.querySelector(sel); if (again) again.focus();
  });
  body.addEventListener('input', function (e) {
    var t = e.target; if (!t.hasAttribute('data-ap-q')) return;
    var gk = t.dataset.g, f = t.dataset.f, i = +t.dataset.i;
    if (!Q || Q.g !== gk || Q.f !== f || Q.i !== i) Q = { g: gk, f: f, i: i, term: '', items: [], state: 'idle', active: -1 };
    Q.term = t.value; Q.active = -1;
    clearTimeout(qTimer); paintResults();
    qTimer = setTimeout(search, 250);
  });
  body.addEventListener('keydown', function (e) {
    var t = e.target;
    if (t.getAttribute('role') === 'tab' && (e.key === 'ArrowRight' || e.key === 'ArrowLeft')) {
      var keys = ['all'].concat(shownTabs().map(function (x) { return x.k; })), n = keys.indexOf(t.dataset.v) + (e.key === 'ArrowRight' ? 1 : -1);
      if (n >= 0 && n < keys.length) { e.preventDefault(); act({ dataset: { ap: 'tab', v: keys[n] } }); }
      return;
    }
    if (!t.hasAttribute('data-ap-q') || !Q) return;
    var items = Q.items, step = function (d) {
      if (!items.length) return;
      var n2 = Q.active;
      do { n2 = (n2 + d + items.length) % items.length; } while (items[n2].why && n2 !== Q.active);
      Q.active = n2; paintResults();
      var o = body.querySelector('#epApOpt' + qid() + '-' + n2); if (o) o.scrollIntoView({ block: 'nearest' });
    };
    if (e.key === 'ArrowDown') { e.preventDefault(); step(1); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); step(-1); }
    else if (e.key === 'Enter') { e.preventDefault(); if (Q.active >= 0) pick(Q.active); }
    else if (e.key === 'Escape' && !body.querySelector('#epApRes' + qid()).hidden) { e.preventDefault(); e.stopPropagation(); closeResults(); }
  });
  body.addEventListener('focusout', function (e) {
    var t = e.target;
    if (t.hasAttribute && t.hasAttribute('data-ap-q') && Q && Q.g === t.dataset.g && Q.f === t.dataset.f && Q.i === +t.dataset.i) setTimeout(function () {
      if (Q && document.activeElement !== t) closeResults();
    }, 0);
  });
  // The modal's own typing and ticking is not the profile form: keep it away from ep.js (dirty flag, field checks).
  ['input', 'change'].forEach(function (t) { dlg.addEventListener(t, function (e) { e.stopPropagation(); }); });

  /* -------------------------------------------------------------- validation */
  /* What is saved: the products' own approvers if any product has them, else the "All" approvers. */
  function view() {
    var pw = W.pwGroups.some(function (g) { return !blank(g); });
    return { productWise: pw, groups: pw ? W.pwGroups : W.allGroups.slice(0, 1) };
  }
  /* The Approvers screen's checks, pointing at the set / row to fix (the server checks the same). */
  function validate(v) {
    var gs = v.groups, pw = v.productWise;
    for (var n = 0; n < gs.length; n++) {
      var g = gs[n], gk = pw ? String(W.pwGroups.indexOf(g)) : 'a', tab = pw ? g.tab : null, where = '';
      if (pw && blank(g)) continue;   // a product left empty is simply not saved
      if (pw) { var mine = tabGroups(tab); where = tabDef(tab).label + (mine.length > 1 ? ' set ' + (mine.indexOf(+gk) + 1) : '') + ': '; }
      var e = function (key, msg) { return { key: key, msg: where + msg, tab: tab }; };
      if (pw && !g.products.length) return e('g' + gk + 'p', 'choose at least one product.');
      if (pw && !g.bookType) return e('g' + gk + 'b', 'choose the book type.');
      for (var i = 0; i < g.approvers.length; i++) {
        var l = g.approvers[i], who = (i === 0 ? 'first' : ordinal(i + 1)) + ' approver — ', k = 'g' + gk + 'a' + i;
        if (!l.emp) return e(k, who + 'choose the approver.');
        if (!l.type) return e(k, who + 'choose the type.');
        if (!l.policies.length) return e(k, who + 'choose at least one policy.');
        if (l.behalfOn && !l.behalf) return e(k, who + 'choose who they approve on behalf of, or switch Behalf of off.');
      }
    }
    return null;
  }

  /* ------------------------------------------------------------- open / close */
  function open() {
    if (!corpId() || !CAT) return;
    W = {
      allGroups: S.groups.length ? [{ products: [], bookType: '', approvers: clone(S.groups[0].approvers) }] : [{ products: [], bookType: '', approvers: [newLine()] }],
      pwGroups: S.productWise ? splitByTab(clone(S.groups)) : [],
      pw: S.productWise, tab: null
    };
    W.tab = (W.pwGroups[0] && W.pwGroups[0].tab) || TABS[0].k;
    W.start = canon();
    err = null; Q = null; confirmOpen = false; footMsg.textContent = '';
    draw();
    dlg.showModal();
    var b = body.querySelector('.ep-ap-tab.on'); if (b) b.focus();
  }
  function close() { closeResults(); dlg.close(); W = null; openBtn.focus(); }
  function canon() { var v = view(); return JSON.stringify({ pw: v.productWise, groups: v.groups.filter(function (g) { return !v.productWise || !blank(g); }) }); }
  function dirty() { return !!W && canon() !== W.start; }
  function cancel() {
    if (!dirty() || confirmOpen) { close(); return; }
    confirmOpen = true;
    footMsg.innerHTML = '<span>Discard these changes? The approvers have not been saved.</span> <button type="button" class="ep-btn ep-btn-sm" data-ap="keep">Keep editing</button>' +
      '<button type="button" class="ep-btn ep-btn-sm ep-btn-danger" data-ap="discard">Discard</button>';
    footMsg.querySelector('[data-ap="keep"]').focus();
  }
  function save() {
    closeResults();
    var v = view();
    // nothing entered anywhere: the employee has no approvers of their own (the Approvers screen's Remove)
    var none = !v.productWise && v.groups[0].approvers.every(function (l) { return !l.emp; }) && v.groups[0].approvers.length === 1;
    err = none ? null : validate(v);
    if (err) {
      if (err.tab) { W.pw = true; W.tab = err.tab; } else W.pw = false;   // show the product that needs fixing
      draw();
      var first = body.querySelector('.invalid');
      if (first) { first.scrollIntoView({ block: 'center', behavior: 'smooth' }); var f = first.querySelector('[data-ap-q]:not([disabled])') || first.querySelector('input:not([disabled]),button:not([disabled])'); if (f) f.focus({ preventScroll: true }); }
      return;
    }
    S = none ? { productWise: false, groups: [] } : {
      productWise: v.productWise,
      groups: v.groups.filter(function (g) { return !v.productWise || !blank(g); }).map(function (g) {
        return {
          products: v.productWise ? g.products.slice().sort(function (a, b) { return CAT.codes.indexOf(a) - CAT.codes.indexOf(b); }) : [], bookType: v.productWise ? g.bookType : '',
          approvers: g.approvers.map(function (l) { return { emp: l.emp, serial: l.type !== INTIMATION && l.serial, behalfOn: !!(l.behalfOn && l.behalf), behalf: l.behalfOn ? l.behalf : null, type: l.type, policies: CAT.policies.map(function (p) { return p.key; }).filter(function (k) { return l.policies.indexOf(k) >= 0; }) }; })
        };
      })
    };
    writeFields(); renderSummary();
    close();
  }
  dlg.addEventListener('click', function (e) {
    var t = e.target.closest('[data-ap]'); if (!t || body.contains(t)) return;
    if (t.dataset.ap === 'cancel') cancel();
    else if (t.dataset.ap === 'save') save();
    else if (t.dataset.ap === 'keep') { confirmOpen = false; footMsg.textContent = ''; }
    else if (t.dataset.ap === 'discard') { confirmOpen = false; close(); }
  });
  dlg.addEventListener('cancel', function (e) { e.preventDefault(); cancel(); });   // Esc asks first when there are changes

  /* ----------------------------------------------------------------- wiring */
  openBtn.addEventListener('click', open);
  summary.addEventListener('click', function (e) { if (e.target.closest('[data-ap-retry]')) { loadCatalog(); renderSummary(); } });
  // A new corporate has other people: start over, as the old approvals block did.
  root.addEventListener('ep:change', function (e) {
    if (!e.target || e.target.id !== 'epCorpCombo') return;
    if (S.groups.length) { S = { productWise: false, groups: [] }; fields.innerHTML = ''; }
    renderSummary();
  });
  // A restored on-device draft carries the Approvals fields: rebuild from them.
  root.addEventListener('ep:restore', function (e) {
    var d = (e.detail || {}), names = Object.keys(d).filter(function (n) { return /^Approvals\[\d+\]\.\w+$/.test(n); });
    fields.innerHTML = names.map(function (n) { return '<input type="hidden" name="' + esc(n) + '" value="' + esc(d[n]) + '" />'; }).join('');
    fromFields(); renderSummary();
  });

  renderSummary();
  loadCatalog();
})();
