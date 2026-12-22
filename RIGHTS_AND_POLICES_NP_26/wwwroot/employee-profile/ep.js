/*! Employee Profile Studio — ep.js
 *  No dependencies (works alongside jQuery but does not need it).
 *  ~1 delegated listener per event type; DOM is updated in a single
 *  requestAnimationFrame pass, so typing never triggers layout thrash.
 *
 *  Server contract (all POST, same-origin, anti-forgery token in header
 *  "RequestVerificationToken" or form field "__RequestVerificationToken"):
 *    data-url-check-email   {value}                 -> {available, message}
 *    data-url-check-code    {value, corporateId}    -> {available, message}
 *    data-url-lookup        {type, term}            -> {items:[{value,label,sub}]}
 *    data-url-attributes    {corporateId}           -> {fields:[{key,label,required,type,options}]}
 *    data-url-upload        multipart {file, kind}  -> {token, name, size}
 *    data-url-partial       {name, corporateId}     -> text/html (server-encoded partial)
 *    data-url-countries     GET (static, cacheable) -> [[iso2, name, dialCode], ...]
 *    form action            multipart (whole form)  -> {ok, message, errors:{name:msg}, redirectUrl, draftId}
 */
(function () {
  'use strict';

  var root = document.getElementById('ep');
  if (!root) return;
  var form = document.getElementById('epForm');
  var D = root.dataset;
  /* One form, two modes. Edit mode: existing employee (Update), no drafts, no email auto-fill. */
  var EDIT = D.mode === 'edit';
  var EMPLOYEE_ID = EDIT && D.employeeId ? +D.employeeId : null;
  var EMAIL_DEBOUNCE = 600;   // ms after the last keystroke before the email lookup runs (paste runs at once)

  /* ------------------------------------------------------------------ utils */
  function $(s, c) { return (c || root).querySelector(s); }
  function $$(s, c) { return Array.prototype.slice.call((c || root).querySelectorAll(s)); }
  function byId(id) { return document.getElementById(id); }
  function debounce(fn, ms) { var t; return function () { var a = arguments, s = this; clearTimeout(t); t = setTimeout(function () { fn.apply(s, a); }, ms); }; }
  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function isoDate(d) { return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }
  function parseIso(s) { var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(s || ''); return m ? new Date(+m[1], +m[2] - 1, +m[3]) : null; }
  function daysUntil(s) { var d = parseIso(s); if (!d) return null; var t = parseIso(TODAY); return Math.round((d - t) / 864e5); }
  function fmtDate(s) { var d = parseIso(s); return d ? d.toLocaleDateString(undefined, { day: '2-digit', month: 'short', year: 'numeric' }) : ''; }
  function fmtSize(b) { return b > 1048576 ? (b / 1048576).toFixed(1) + ' MB' : Math.max(1, Math.round(b / 1024)) + ' KB'; }
  function lc(s) { return /^[A-Z]{2}/.test(s) ? s : s.charAt(0).toLowerCase() + s.slice(1); }
  function el(tag, cls, text) { var e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }
  function normName(s) { return (s || '').toUpperCase().replace(/[^A-Z]/g, ''); }
  function raf(fn) { var q = false; return function () { if (q) return; q = true; requestAnimationFrame(function () { q = false; fn(); }); }; }
  var idle = window.requestIdleCallback || function (fn) { return setTimeout(fn, 200); };
  var TODAY = isoDate(new Date());
  var EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

  /* -------------------------------------------------------------- transport */
  function token() { var t = form.querySelector('input[name="__RequestVerificationToken"]'); return t ? t.value : ''; }
  function okJson(r) {
    return r.json().catch(function () { return {}; }).then(function (d) {
      if (!r.ok) { d = d || {}; d.status = r.status; throw d; }
      return d;
    });
  }
  var http = window.EP_TRANSPORT || {
    json: function (url, body, signal) {
      return fetch(url, {
        method: 'POST', credentials: 'same-origin', signal: signal,
        headers: { 'Content-Type': 'application/json', 'X-Requested-With': 'XMLHttpRequest', 'RequestVerificationToken': token() },
        body: JSON.stringify(body || {})
      }).then(okJson);
    },
    form: function (url, fd) {
      return fetch(url, { method: 'POST', credentials: 'same-origin', headers: { 'X-Requested-With': 'XMLHttpRequest' }, body: fd }).then(okJson);
    },
    get: function (url) {
      return fetch(url, { credentials: 'same-origin' }).then(okJson);
    },
    html: function (url, body) {
      return fetch(url, {
        method: 'POST', credentials: 'same-origin',
        headers: { 'Content-Type': 'application/json', 'X-Requested-With': 'XMLHttpRequest', 'RequestVerificationToken': token() },
        body: JSON.stringify(body || {})
      }).then(function (r) { if (!r.ok) throw { status: r.status }; return r.text(); });
    },
    upload: function (url, fd, onProgress) {
      return new Promise(function (resolve, reject) {
        var x = new XMLHttpRequest();
        x.open('POST', url);
        x.setRequestHeader('X-Requested-With', 'XMLHttpRequest');
        x.setRequestHeader('RequestVerificationToken', token());
        x.upload.onprogress = function (e) { if (e.lengthComputable) onProgress(e.loaded / e.total); };
        x.onload = function () {
          var d; try { d = JSON.parse(x.responseText); } catch (e) { d = { message: 'Upload failed. Please try again.' }; }
          if (x.status >= 200 && x.status < 300) resolve(d); else { d.status = x.status; reject(d); }
        };
        x.onerror = function () { reject({ message: 'Network error during upload. Please try again.' }); };
        x.send(fd);
      });
    }
  };
  function netError(e, fallback) {
    if (e && (e.status === 401 || e.status === 403)) return 'Your session has expired or you do not have access. Your work is kept as a local draft — please sign in again.';
    return (e && e.message) || fallback || 'Something went wrong. Please try again.';
  }

  /* -------------------------------------------------------- toasts / dialog */
  var toastHost = byId('epToasts');
  function toast(msg, tone) {
    var t = el('div', 'ep-toast', msg); t.setAttribute('role', tone === 'err' ? 'alert' : 'status');
    if (tone) t.dataset.tone = tone;
    toastHost.appendChild(t);
    setTimeout(function () { t.remove(); }, tone === 'err' ? 7000 : 4000);
  }
  var dlg = byId('epDialog');
  function confirmDialog(title, text, okText) {
    return new Promise(function (resolve) {
      if (!dlg || !dlg.showModal) { resolve(window.confirm(title + '\n\n' + text)); return; }
      byId('epDialogTitle').textContent = title;
      byId('epDialogText').textContent = text;
      byId('epDialogOk').textContent = okText || 'Confirm';
      dlg.returnValue = '';
      dlg.showModal();
      dlg.addEventListener('close', function h() { dlg.removeEventListener('close', h); resolve(dlg.returnValue === 'ok'); });
    });
  }

  /* ---------------------------------------------------------- field helpers */
  function wrap(c) { return c.closest('.ep-f'); }
  function labelOf(c) {
    if (c.dataset.label) return c.dataset.label;
    var f = wrap(c), l = f && f.querySelector('.ep-label');
    return l ? l.childNodes[0].textContent.trim() : 'This field';
  }
  function comboHidden(c) { var b = c.closest('.ep-combo'); return b ? b.querySelector('input[type=hidden]') : null; }
  function val(c) {
    if (c.type === 'radio') { var r = root.querySelector('input[type=radio][name="' + c.name + '"]:checked'); return r ? r.value : ''; }
    if (c.type === 'checkbox') return c.checked ? 'on' : '';
    if (c.hasAttribute('data-combo-input')) { var h = comboHidden(c); return h ? h.value : ''; }
    return (c.value || '').trim();
  }
  function condMet(expr) {
    var p = expr.split('=');
    if (p.length === 2) { var r = root.querySelector('input[name="' + p[0] + '"]:checked'); return !!r && r.value === p[1]; }
    var e = byId(expr); return !!e && e.checked;
  }
  function hiddenUp(c) { return !!c.closest('[hidden]'); }
  function isRequired(c) {
    if (c.disabled || hiddenUp(c)) return false;
    if (c.hasAttribute('required') || c.hasAttribute('data-required')) return true;
    if (c.dataset.reqIf) return condMet(c.dataset.reqIf);
    var pair = c.closest('[data-pair]');
    if (pair) return $$('[data-n]', pair).some(function (x) { return x !== c && !x.disabled && !hiddenUp(x) && x.type !== 'hidden' && val(x) !== ''; });
    return false;
  }
  function check(c, draft, skipAsync) {
    var v = val(c), lab = labelOf(c);
    if (c.hasAttribute('data-combo-input') && !v && (c.value || '').trim()) return 'Choose ' + lc(lab) + ' from the list.';
    if (!v) {
      if (!draft && isRequired(c)) return c.dataset.msgRequired || ((c.tagName === 'SELECT' || c.type === 'radio' || c.hasAttribute('data-combo-input')) ? 'Please select ' : 'Please enter ') + lc(lab) + '.';
      return '';
    }
    if (c.type === 'email' && !EMAIL.test(v)) return 'Enter a valid email address, for example name@company.com.';
    if (c.maxLength > 0 && v.length > c.maxLength) return lab + ' can be at most ' + c.maxLength + ' characters.';
    if (c.pattern && !new RegExp('^(?:' + c.pattern + ')$').test(v)) return c.dataset.msgPattern || 'Please check the format of ' + lc(lab) + '.';
    if (c.type === 'date') {
      if (!parseIso(v)) return 'Enter a valid date.';
      if (c.dataset.date === 'past' && v > TODAY) return lab + ' cannot be in the future.';
      if (c.dataset.after) {
        var o = byId(c.dataset.after);
        if (o && o.value && v <= o.value) return c.dataset.msgAfter || lab + ' must be after ' + lc(labelOf(o)) + '.';
      }
    }
    if (c.dataset.notSame) {                         // e.g. emergency phone vs. the employee's own mobile (dial code + number)
      var o2 = byId(c.dataset.notSame);
      if (o2 && val(o2) === v && dialOf(o2) === dialOf(c)) return c.dataset.msgNotSame || lab + ' must be different from ' + lc(labelOf(o2)) + '.';
    }
    if (!skipAsync && c.dataset.async && c.dataset.asyncState === 'taken') return c.dataset.asyncMsg;
    return '';
  }
  function dialOf(c) { var s = wrap(c) && wrap(c).querySelector('select[data-dial]'); return s ? s.value : ''; }
  function show(c, msg) {
    var f = wrap(c); if (!f) return;
    var e = f.querySelector('.ep-err');
    f.classList.toggle('is-invalid', !!msg);
    if (e) e.textContent = msg || '';
    c.setAttribute('aria-invalid', msg ? 'true' : 'false');
  }
  function controls(scope) {
    var seen = {};
    return $$('input,select,textarea', scope).filter(function (c) {
      if (c.type === 'hidden' || c.type === 'submit' || c.type === 'button' || !wrap(c)) return false;
      if (c.hasAttribute('data-novalidate')) return false;
      var s = c.closest('[data-scope]');
      if (s && s !== scope) return false;
      if (c.type === 'radio') { if (seen[c.name]) return false; seen[c.name] = 1; }
      return true;
    });
  }
  function validateScope(scope, draft) {
    var bad = [];
    controls(scope).forEach(function (c) {
      var m = (c.disabled || hiddenUp(c)) ? '' : check(c, draft);
      show(c, m);
      if (m) bad.push(c);
    });
    schedule();
    return bad;
  }
  function focusFirst(bad) {
    var c = bad[0]; if (!c) return;
    var d = c.closest('details'); while (d) { d.open = true; d = d.parentElement && d.parentElement.closest('details'); }
    requestAnimationFrame(function () {
      c.scrollIntoView({ block: 'center', behavior: 'smooth' });
      try { c.focus({ preventScroll: true }); } catch (e) { c.focus(); }
    });
  }
  /* a11y wiring for every field wrapper (also used for dynamically added rows) */
  function wire(scope) {
    $$('.ep-f', scope).forEach(function (f) {
      var e = f.querySelector('.ep-err'); if (!e) { e = el('p', 'ep-err'); f.appendChild(e); }
      var c = f.querySelector('input:not([type=hidden]),select,textarea'); if (!c) return;
      if (!c.id) c.id = 'ep' + Math.random().toString(36).slice(2, 9);
      e.id = c.id + '-err'; e.setAttribute('aria-live', 'polite');
      var h = f.querySelector('.ep-hint'); if (h && !h.id) h.id = c.id + '-hint';
      $$('input:not([type=hidden]),select,textarea', f).forEach(function (x) {
        x.setAttribute('aria-describedby', (h ? h.id + ' ' : '') + e.id);
      });
    });
  }

  /* ------------------------------------------------- conditional show/enable */
  function applyConditions() {
    $$('[data-show-if]').forEach(function (n) {
      var on = condMet(n.dataset.showIf);
      if (n.hidden === !on) return;
      n.hidden = !on;
      $$('input,select,textarea', n).forEach(function (c) {
        if (!on) { if (!c.disabled) { c.disabled = true; c.dataset.hidDis = '1'; } show(c, ''); }
        else if (c.dataset.hidDis) { c.disabled = false; delete c.dataset.hidDis; }
      });
      // lazy lists inside a block that just became visible (page load with the box already ticked, a restored draft,
      // email prefill) load now: before, they were only loaded by a click on the checkbox and stayed on "Loading…"
      if (on) loadLazyIn(n);
    });
    $$('[data-enable-if]').forEach(function (c) {
      var on = condMet(c.dataset.enableIf);
      if (c.disabled === !on) return;
      c.disabled = !on;
      if (!on) show(c, '');
    });
  }

  /* -------------------------------------------------------------- combobox */
  var countriesP = null;
  function countries() {
    if (!countriesP) countriesP = http.get(D.urlCountries).then(function (rows) {
      return rows.map(function (r) { return { value: r[0], label: r[1], dial: r[2] }; });
    }).catch(function () { countriesP = null; return []; });
    return countriesP;
  }
  function countryName(code) {
    return countries().then(function (l) { for (var i = 0; i < l.length; i++) if (l[i].value === code) return l[i].label; return code; });
  }
  /* Corporates: the user's whole list is loaded once when the page opens (one request per page), then filtered here. */
  var corpList = null, corpListP = null;
  function corporates() {
    if (!corpListP) {
      var box = byId('epCorpCombo'); if (box) box.dataset.loading = '1';
      corpListP = http.get(D.urlCorporates).then(function (r) { corpList = (r && r.items) || []; return corpList; })
        .catch(function (e) { corpListP = null; throw e; })              // not cached: the next open tries again
        .finally(function () { if (box) delete box.dataset.loading; });
    }
    return corpListP;
  }
  var lookupCache = {}, lookupAbort = {}, peopleAbort = null;
  var providers = {
    /* Employees of the chosen corporate (shared search, ep-people.js); the value is their email. */
    people: function (q) {
      var P = window.EpPeople;
      if (!P) return Promise.resolve({ items: [], empty: 'Employee search is unavailable right now.' });
      if (!corpId()) return Promise.resolve({ items: [], empty: 'Select a corporate first.' });
      if (q.length < P.MIN_TERM) return Promise.resolve({ items: [], empty: 'Type at least ' + P.MIN_TERM + ' letters of a name, employee ID or email' });
      if (peopleAbort) peopleAbort.abort();
      peopleAbort = new AbortController();
      return P.search(q, corpId(), peopleAbort.signal).then(function (list) {
        return {
          items: list.filter(function (p) { return p.email && !P.isSelf(p); })
            .map(function (p) { return { value: p.email, label: p.email, sub: p.name }; }),
          empty: 'No employees match'
        };
      }).catch(function (e) { if (e && e.name === 'AbortError') return null; return { items: [], empty: netError(e, 'Could not search employees.') }; });
    },
    list: function (q) {
      return corporates().then(function (list) {
        if (!list.length) return { items: [], empty: 'No corporates are available for your account.' };
        q = q.toLowerCase();
        var a = [], b = [];
        list.forEach(function (c) {
          var n = c.label.toLowerCase(), code = c.value.toLowerCase();
          if (!q || n.indexOf(q) === 0 || code.indexOf(q) === 0) a.push(c); else if (n.indexOf(q) > 0) b.push(c);
        });
        var hits = a.concat(b);
        return { items: hits.slice(0, 100), empty: 'No corporate matches "' + q + '"', more: hits.length > 100 ? hits.length - 100 : 0 };
      }, function (e) { return { items: [], empty: netError(e, 'Could not load corporates. Click the field to try again.') }; });
    },
    country: function (q) {
      return countries().then(function (list) {
        q = q.toLowerCase();
        if (!q) return { items: list.slice(0, 60) };
        var a = [], b = [];
        list.forEach(function (c) {
          var n = c.label.toLowerCase();
          if (n.indexOf(q) === 0 || c.value.toLowerCase() === q) a.push(c); else if (n.indexOf(q) > 0) b.push(c);
        });
        return { items: a.concat(b).slice(0, 60).map(function (c) { return { value: c.value, label: c.label, sub: c.value }; }) };
      });
    },
    remote: function (q, box) {
      var type = box.dataset.source, min = +(box.dataset.min || 2);
      if (q.length < min) return Promise.resolve({ items: [], empty: 'Type at least ' + min + ' characters to search' });
      var key = type + '|' + q.toLowerCase();
      if (lookupCache[key]) return Promise.resolve(lookupCache[key]);
      if (lookupAbort[type]) lookupAbort[type].abort();
      var ac = window.AbortController ? new AbortController() : null; lookupAbort[type] = ac;
      return http.json(D.urlLookup, { type: type, term: q }, ac && ac.signal).then(function (r) {
        lookupCache[key] = r; return r;
      }).catch(function (e) { if (e && e.name === 'AbortError') return null; return { items: [], empty: netError(e, 'Search is unavailable right now.') }; });
    }
  };
  function initCombo(box) {
    if (box.dataset.ready) return; box.dataset.ready = '1';
    var input = box.querySelector('[data-combo-input]'), hidden = box.querySelector('input[type=hidden]');
    var list = el('ul', 'ep-combo-list'), items = [], idx = -1, seq = 0, kind = box.dataset.combo;
    list.id = input.id + '-list'; list.setAttribute('role', 'listbox'); list.hidden = true; box.appendChild(list);
    input.setAttribute('role', 'combobox'); input.setAttribute('aria-autocomplete', 'list');
    input.setAttribute('aria-expanded', 'false'); input.setAttribute('aria-controls', list.id); input.autocomplete = 'off';
    var provider = providers[kind === 'remote' || kind === 'list' || kind === 'people' ? kind : 'country'];
    var run = debounce(function () {
      if (input.readOnly) return;                                   // fixed value (Edit mode, corporate-admin login)
      var my = ++seq, q = input.value.trim();
      if (kind === 'list' && hidden.value) q = '';                  // a corporate is chosen: opening the list shows them all, to pick another
      if (kind === 'list' && !corpList) render({ items: [], empty: 'Loading corporates…', busy: true }, q);
      provider(q, box).then(function (r) { if (r && my === seq && document.activeElement === input) render(r, q); });
    }, kind === 'remote' || kind === 'people' ? 250 : 60);
    function render(r, q) {
      items = r.items || []; idx = items.length ? 0 : -1; list.textContent = '';
      if (!items.length) {
        var msg = el('li', 'ep-combo-empty' + (r.busy ? ' is-busy' : ''), r.empty || 'No matches found');
        if (r.busy) msg.insertBefore(el('span', 'ep-spin'), msg.firstChild);
        list.appendChild(msg);
      }
      list.setAttribute('aria-busy', r.busy ? 'true' : 'false');
      items.forEach(function (it, i) {
        var li = el('li', 'ep-combo-opt'); li.setAttribute('role', 'option'); li.id = list.id + '-' + i; li.dataset.i = i;
        var span = el('span'), lab = it.label, at = q ? lab.toLowerCase().indexOf(q.toLowerCase()) : -1;
        if (at >= 0) { span.appendChild(document.createTextNode(lab.slice(0, at))); span.appendChild(el('mark', null, lab.slice(at, at + q.length))); span.appendChild(document.createTextNode(lab.slice(at + q.length))); }
        else span.textContent = lab;
        li.appendChild(span); if (it.sub) li.appendChild(el('small', null, it.sub));
        list.appendChild(li);
      });
      if (r.more) list.appendChild(el('li', 'ep-combo-empty', r.more + ' more — type to narrow the list'));
      list.hidden = false; input.setAttribute('aria-expanded', 'true'); mark();
    }
    function mark() {
      $$('.ep-combo-opt', list).forEach(function (li, i) { li.setAttribute('aria-selected', i === idx ? 'true' : 'false'); });
      var cur = byId(list.id + '-' + idx);
      if (cur) { input.setAttribute('aria-activedescendant', cur.id); cur.scrollIntoView({ block: 'nearest' }); } else input.removeAttribute('aria-activedescendant');
    }
    function close() { list.hidden = true; input.setAttribute('aria-expanded', 'false'); input.removeAttribute('aria-activedescendant'); }
    function pick(i) {
      var it = items[i]; if (!it) return;
      var changed = hidden.value !== it.value;
      hidden.value = it.value; input.value = it.label; close(); show(input, ''); syncClear();
      if (changed) box.dispatchEvent(new CustomEvent('ep:change', { bubbles: true, detail: it }));
      markDirty(); schedule();
    }
    // Optional "remove" (×) button ([data-combo-clear], e.g. the Corporate picker): clears the choice so another can be picked.
    var clearBtn = box.querySelector('[data-combo-clear]');
    function syncClear() { box.classList.toggle('has-value', !!hidden.value || !!input.value); }
    if (clearBtn) clearBtn.addEventListener('click', function () {
      if (input.readOnly) return;
      var had = !!hidden.value;
      hidden.value = ''; input.value = ''; syncClear(); show(input, '');
      if (had) box.dispatchEvent(new CustomEvent('ep:change', { bubbles: true, detail: null }));
      markDirty(); schedule();
      input.focus();                                                // opens the full list
    });
    input.addEventListener('input', function () {
      if (hidden.value) { hidden.value = ''; box.dispatchEvent(new CustomEvent('ep:change', { bubbles: true, detail: null })); }
      syncClear();
      run();
    });
    input.addEventListener('focus', function () { if ((kind !== 'remote' && kind !== 'people') || input.value.trim().length >= 2) run(); });
    if (kind === 'list') input.addEventListener('click', function () { if (list.hidden) run(); });   // reopen after a pick without leaving the field
    input.addEventListener('blur', function () { close(); });
    input.addEventListener('keydown', function (e) {
      var open = !list.hidden;
      if (e.key === 'ArrowDown') { e.preventDefault(); if (!open) run(); else { idx = Math.min(items.length - 1, idx + 1); mark(); } }
      else if (e.key === 'ArrowUp') { e.preventDefault(); idx = Math.max(0, idx - 1); mark(); }
      else if (e.key === 'Enter') { if (open && idx >= 0) { e.preventDefault(); pick(idx); } }
      else if (e.key === 'Escape') { if (open) { e.preventDefault(); close(); } }
      else if (e.key === 'Tab') { if (open && idx >= 0 && !hidden.value && input.value.trim()) pick(idx); }
    });
    list.addEventListener('mousedown', function (e) { e.preventDefault(); var li = e.target.closest('[data-i]'); if (li) pick(+li.dataset.i); });
    box.epSet = function (value, label) { hidden.value = value || ''; input.value = label || ''; syncClear(); };
    syncClear();
  }

  /* ---------------------------------------------------- dial-code (lazy) */
  function fillDialCodes() {
    countries().then(function (list) {
      $$('select[data-dial]').forEach(function (s) {
        if (s.dataset.filled) return; s.dataset.filled = '1';
        var cur = s.value, frag = document.createDocumentFragment(), seen = {};
        list.slice().sort(function (a, b) { return a.label.localeCompare(b.label); }).forEach(function (c) {
          if (!c.dial) return;
          var v = '+' + c.dial, o = el('option', null, c.value + '  ' + v); o.value = v;
          o.title = c.label;
          if (v === cur && !seen.cur) { o.selected = true; seen.cur = 1; }
          frag.appendChild(o);
        });
        s.textContent = ''; s.appendChild(frag);
        if (!s.value) s.value = cur;
      });
    });
  }

  /* ------------------------------------------------------- employee address
     State depends on Country: a list for countries in states.json (loaded once), free text for the rest.
     Only the active State control is enabled, so only it is posted / validated / kept in the draft.
     PIN code: 6 digits for India, a general postal-code format elsewhere. */
  var addr = byId('epAddress'), statesP = null;
  function states() {
    if (!statesP) statesP = http.get(addr.dataset.urlStates).catch(function () { statesP = null; return {}; });
    return statesP;
  }
  function addrSync(keep) {
    if (!addr) return;
    var country = byId('AddressCountry').value, sel = byId('AddressStateSelect'), txt = byId('AddressStateText'), pin = byId('AddressPin');
    var prev = keep ? (txt.value || sel.value) : '';
    var india = country === 'IN';
    pin.pattern = india ? '[1-9][0-9]{5}' : '[A-Za-z0-9][A-Za-z0-9 \\-]{1,9}';
    pin.maxLength = india ? 6 : 10; pin.inputMode = india ? 'numeric' : 'text';
    pin.dataset.msgPattern = india ? 'Enter the 6-digit PIN code.' : 'Use letters, numbers, space or hyphen (2–10 characters).';
    if (!keep) { sel.value = ''; txt.value = ''; show(sel, ''); show(pin, pin.value ? check(pin) : ''); }
    return states().then(function (all) {
      if (byId('AddressCountry').value !== country) return;          // changed again meanwhile
      var list = all[country] || [];
      sel.textContent = ''; sel.appendChild(new Option('Select', ''));
      list.forEach(function (s) { sel.appendChild(new Option(s, s)); });
      var useList = list.length > 0;
      sel.hidden = sel.disabled = !useList; txt.hidden = txt.disabled = useList;
      sel.toggleAttribute('data-novalidate', !useList); txt.toggleAttribute('data-novalidate', useList);   // they share one error line
      byId('AddressStateLabel').htmlFor = useList ? sel.id : txt.id;
      (useList ? sel : txt).value = prev;
      if (useList && sel.value !== prev) sel.value = '';             // a typed state that is not in the list
      schedule();
    });
  }
  if (addr) {
    byId('epAddrCountry').addEventListener('ep:change', function () { addrSync(false); });
    root.addEventListener('ep:restore', function () { addrSync(true); });
    addrSync(true);
  }

  /* ----------------------------------------------- async uniqueness checks + email lookup
   * Guarantees (both kinds):
   *  • format is validated first: an invalid value never reaches the server
   *  • one request per value: answers are cached, and a request already in flight for the same value is reused
   *  • only the latest value counts: a newer request aborts the older one, and every answer is checked against
   *    a per-kind sequence number AND the field's current value before it is applied (no stale overwrite)
   * Email (Create mode) also returns the existing employee's basic details, which fill the form (see emailFound). */
  var asyncCache = {}, asyncAbort = {}, asyncPending = {}, asyncSeq = {};
  function corpId() { var h = byId('CorporateId'); return h ? h.value : ''; }
  function asyncCheck(c) {
    var kind = c.dataset.async, v = val(c), f = wrap(c);
    var url = kind === 'email' ? D.urlCheckEmail : D.urlCheckCode;
    var isEmail = kind === 'email';
    if (!url || !v || check(c, true, true)) {
      asyncSeq[kind] = (asyncSeq[kind] || 0) + 1;                    // anything still in flight is now stale
      if (asyncAbort[kind]) { asyncAbort[kind].ctl && asyncAbort[kind].ctl.abort(); asyncAbort[kind] = null; }
      f.dataset.async = '';
      if (isEmail) emailNotFound(v ? 'invalid' : '');
      return Promise.resolve();
    }
    if (kind === 'empcode' && !corpId()) { f.dataset.async = ''; return Promise.resolve(); }
    var key = kind + '|' + (kind === 'empcode' ? corpId() + '|' : '') + v.toLowerCase();
    if (asyncAbort[kind] && asyncAbort[kind].key === key && asyncPending[kind]) return asyncPending[kind];   // same question already asked
    var seq = asyncSeq[kind] = (asyncSeq[kind] || 0) + 1;
    function apply(res) {
      if (seq !== asyncSeq[kind]) return;                                  // a newer lookup has started since
      if (val(c).toLowerCase() !== v.toLowerCase()) return;               // the field changed meanwhile
      c.dataset.asyncState = res.ok ? 'ok' : 'taken';
      c.dataset.asyncMsg = res.msg || (isEmail ? 'This email is already registered to another employee.' : 'This employee code already exists in the selected corporate.');
      f.dataset.async = res.ok ? 'ok' : '';
      show(c, check(c));
      if (isEmail) { if (res.employee) emailFound(res.employee, v); else emailNotFound(res.ok ? 'new' : 'taken'); }
      schedule();
    }
    if (asyncCache[key]) { apply(asyncCache[key]); return Promise.resolve(); }
    if (asyncAbort[kind] && asyncAbort[kind].ctl) asyncAbort[kind].ctl.abort();
    var ac = window.AbortController ? new AbortController() : null; asyncAbort[kind] = { key: key, ctl: ac };
    f.dataset.async = 'busy';
    if (isEmail) lookupStatus('busy', 'Looking up employee…', v);
    var body = { value: v, corporateId: corpId() };
    if (isEmail && EMPLOYEE_ID) body.employeeId = EMPLOYEE_ID;
    var p = http.json(url, body, ac && ac.signal).then(function (r) {
      var res = { ok: !!r.available, msg: r.message, employee: (!EDIT && r.employee) || null };
      if (!r.invalid) asyncCache[key] = res;
      apply(res);
    }).catch(function (e) {
      if ((e && e.name === 'AbortError') || seq !== asyncSeq[kind]) return;
      f.dataset.async = ''; c.dataset.asyncState = '';   // fail open on the client; the server re-checks on save
      if (isEmail) lookupStatus('error',
        e && e.status === 429 ? 'Too many lookups in a short time.' : 'Could not check this email right now.',
        e && (e.status === 401 || e.status === 403) ? netError(e) : 'You can keep filling in the profile — the email is checked again when you save.');
      schedule();
    }).then(function () { if (asyncPending[kind] === p) { delete asyncPending[kind]; asyncAbort[kind] = null; } });
    asyncPending[kind] = p;
    return p;
  }
  var asyncDebounced = {};
  function queueAsync(c) {
    var k = c.dataset.async;
    c.dataset.asyncState = ''; wrap(c).dataset.async = '';
    if (k === 'email') lookupStatus('', '');                            // no stale "found"/"new" while typing
    if (!asyncDebounced[k]) asyncDebounced[k] = debounce(asyncCheck, k === 'email' ? EMAIL_DEBOUNCE : 450);
    asyncDebounced[k](c);
  }

  /* ---------------------------------------------- email lookup: status + auto-fill (Create mode) */
  var lookupBox = byId('epEmailLookup');
  function lookupStatus(state, title, meta, action) {
    if (!lookupBox) return;
    if (EDIT && state !== 'error') state = '';                          // Edit mode: inline field messages are enough
    lookupBox.textContent = '';
    lookupBox.hidden = !state;
    if (!state) { delete lookupBox.dataset.state; return; }
    lookupBox.dataset.state = state;
    var icon = el('span', 'ep-lookup-icon', { found: '✓', new: '+', taken: '!', error: '!' }[state] || '');
    icon.setAttribute('aria-hidden', 'true');
    var body = el('div', 'ep-lookup-body');
    body.appendChild(el('span', 'ep-lookup-title', title));
    if (meta) body.appendChild(el('span', 'ep-lookup-meta', meta));
    if (action) { var acts = el('div', 'ep-lookup-actions'); acts.appendChild(action); body.appendChild(acts); }
    lookupBox.appendChild(icon); lookupBox.appendChild(body);
  }
  function emailNotFound(state) {
    revertAutofill();
    if (state === 'new') lookupStatus('new', 'New employee', 'No profile uses this email yet. Continue filling in the details and click Save.');
    else if (state === 'taken') lookupStatus('taken', 'Email not available', 'This email is registered to an employee you cannot manage. Use a different email.');
    else lookupStatus('', '');
  }
  /* Existing employee found: show who it is, fill the basic fields that are still empty or were filled by an
     earlier lookup (never what the user typed), and offer Edit, which loads the complete profile. */
  var autofilledFor = '';
  function emailFound(emp, email) {
    if (autofilledFor && autofilledFor !== email.toLowerCase()) revertAutofill();
    var filled = autofill(emp);
    autofilledFor = email.toLowerCase();
    var name = [emp.title, emp.firstName, emp.middleName, emp.lastName].filter(Boolean).join(' ');
    var meta = [emp.employeeCode ? 'Employee code ' + emp.employeeCode : '', emp.corporateName || emp.corporateId].filter(Boolean).join(' · ');
    meta += filled ? ' — ' + filled + ' field' + (filled > 1 ? 's' : '') + ' filled in below.' : ' — fields you already typed were kept.';
    var a = el('a', 'ep-btn ep-btn-sm ep-btn-primary', 'Edit this employee');
    a.href = emp.editUrl; a.dataset.openEdit = '1';
    lookupStatus('found', 'Existing employee: ' + (name || email), meta, a);
    announce('Existing employee found. ' + (filled ? filled + ' fields filled in.' : ''));
  }
  function setField(c, value) {
    if (!c || value == null || value === '') return false;
    value = String(value);
    if (c.dataset.touched && val(c) !== '' && c.dataset.autofill == null) return false;   // the user's own input wins
    var prev = c.value;
    if (c.tagName === 'SELECT' && !Array.prototype.some.call(c.options, function (o) { return o.value === value; })) {
      if (!c.hasAttribute('data-dial')) return false;                   // unknown option: leave the dropdown alone
      c.appendChild(new Option(value, value));                           // dial codes load lazily; add the stored one
    }
    c.value = value;
    if (c.value !== value) { c.value = prev; return false; }
    c.dataset.autofill = value;
    if (c.dataset.autofillPrev == null) c.dataset.autofillPrev = prev;
    var f = wrap(c); if (f) f.classList.add('is-autofilled');
    show(c, '');
    return true;
  }
  function autofill(emp) {
    var n = 0;
    function put(id, v) { if (setField(byId(id), v)) n++; }
    // company code (corporate) — only when not chosen by the user / not fixed for this login
    var corpBox = byId('epCorpCombo'), corpIn = byId('CorporateSearch'), corpH = byId('CorporateId');
    if (corpBox && emp.corporateId && !corpIn.readOnly && (!corpH.value || corpH.dataset.autofill != null) && corpH.value !== emp.corporateId) {
      if (corpH.dataset.autofillPrev == null) corpH.dataset.autofillPrev = corpH.value + '|' + corpIn.value;
      corpBox.epSet(emp.corporateId, emp.corporateName || emp.corporateId);
      corpH.dataset.autofill = emp.corporateId; wrap(corpIn).classList.add('is-autofilled'); show(corpIn, '');
      corpBox.dispatchEvent(new CustomEvent('ep:change', { bubbles: true, detail: { value: emp.corporateId, auto: true } }));
      n++;
    }
    put('Title', emp.title);
    put('FirstName', emp.firstName);
    put('LastName', emp.lastName);
    put('DateOfBirth', emp.dateOfBirth);
    put('PassengerType', emp.passengerType);
    if (emp.mobileNumber) { setField(form.querySelector('select[name="MobileCountryCode"]'), emp.mobileCountryCode); put('MobileNumber', emp.mobileNumber); }
    applyConditions(); schedule();
    return n;
  }
  /* Undo a previous auto-fill (email changed to another / unknown address): only values the user has not changed. */
  function revertAutofill() {
    if (!autofilledFor) return;
    autofilledFor = '';
    $$('[data-autofill]', form).forEach(function (c) {
      var mine = c.type === 'checkbox' ? c.checked : c.value === c.dataset.autofill;
      if (mine) {
        if (c.type === 'checkbox') c.checked = false;
        else if (c.id === 'CorporateId') {
          var p = (c.dataset.autofillPrev || '|').split('|'), box = c.closest('.ep-combo');
          box.epSet(p[0], p.slice(1).join('|'));
          box.dispatchEvent(new CustomEvent('ep:change', { bubbles: true, detail: { value: p[0], auto: true } }));
        }
        else c.value = c.dataset.autofillPrev != null ? c.dataset.autofillPrev : '';
      }
      delete c.dataset.autofill; delete c.dataset.autofillPrev;
    });
    $$('.ep-f.is-autofilled', form).forEach(function (f) { f.classList.remove('is-autofilled'); });
    applyConditions(); schedule();
  }

  /* ----------------------------------------------------------- repeatables */
  function reindex(host) {
    var base = host.dataset.name, kind = host.dataset.repeat;
    Array.prototype.forEach.call(host.children, function (row, i) {
      $$('[data-n]', row).forEach(function (c) {
        c.name = base + '[' + i + '].' + c.dataset.n;
        if (c.type !== 'hidden') {
          c.id = kind + i + c.dataset.n;
          var f = wrap(c), l = f && f.querySelector('label');
          if (l) l.htmlFor = c.id;
        }
      });
      var vis = row.querySelector('[data-combo-input]');
      if (vis) { vis.id = kind + i + 'Search'; var vl = wrap(vis).querySelector('label'); if (vl) vl.htmlFor = vis.id; }
      wire(row);
    });
    var add = $('[data-add="' + kind + '"]');
    if (add) add.disabled = host.children.length >= +(host.dataset.max || 10);
  }
  function addRow(kind, data) {
    var host = $('[data-repeat="' + kind + '"]'), tpl = byId('tpl-' + kind);
    if (!host || !tpl) return null;
    if (host.children.length >= +(host.dataset.max || 10)) { toast('You can add up to ' + host.dataset.max + ' entries.'); return null; }
    var row = tpl.content.firstElementChild.cloneNode(true);
    host.appendChild(row); reindex(host);
    $$('.ep-combo', row).forEach(initCombo);
    if (data) Object.keys(data).forEach(function (k) {
      var c = row.querySelector('[data-n="' + k + '"]'); if (c && data[k] != null) c.value = data[k];
    });
    // saved rows (Edit mode / server re-render): show the chosen airline, chain or country, not an empty search box
    if (data) $$('.ep-combo', row).forEach(function (b) {
      var h = b.querySelector('input[type=hidden]'), inp = b.querySelector('[data-combo-input]');
      if (!h.value || inp.value) return;
      inp.value = data.Label || h.value;
      if (b.dataset.combo === 'country') countryName(h.value).then(function (n) { if (inp.value === h.value) inp.value = n; });
    });
    return row;
  }

  /* -------------------------------------------------------------- uploads */
  var SNIFF = { jpg: [0xFF, 0xD8, 0xFF], jpeg: [0xFF, 0xD8, 0xFF], png: [0x89, 0x50, 0x4E, 0x47] };
  function sniff(file, ext) {
    var sig = SNIFF[ext]; if (!sig || !file.slice) return Promise.resolve(true);
    return new Promise(function (res) {
      var fr = new FileReader();
      fr.onload = function () { var b = new Uint8Array(fr.result); res(sig.every(function (x, i) { return b[i] === x; })); };
      fr.onerror = function () { res(false); };
      fr.readAsArrayBuffer(file.slice(0, 8));
    });
  }
  function initUpload(u) {
    if (u.dataset.ready) return; u.dataset.ready = '1';
    var input = u.querySelector('input[type=file]'), tokenEl = u.querySelector('[data-token]'), nameEl = u.querySelector('[data-docname]');
    var drop = u.querySelector('.ep-drop'), thumb = u.querySelector('.ep-thumb'), fname = u.querySelector('.ep-file-name');
    var sub = u.querySelector('.ep-file-sub'), bar = u.querySelector('.ep-bar i');
    var exts = (u.dataset.accept || 'jpg,jpeg,png').split(','), max = +(u.dataset.max || 512000), url = null;
    function reset() {
      if (url) URL.revokeObjectURL(url); url = null;
      u.classList.remove('has-file', 'is-done'); tokenEl.value = ''; if (nameEl) nameEl.value = ''; input.value = '';
      thumb.removeAttribute('src'); bar.style.width = '0';
    }
    function fail(msg) { reset(); show(input, msg); }
    function handle(file) {
      if (!file) return;
      show(input, '');
      var ext = (file.name.split('.').pop() || '').toLowerCase();
      if (exts.indexOf(ext) < 0) return fail('Only ' + exts.join(', ').toUpperCase() + ' files are allowed.');
      if (file.type && !/^image\/(jpeg|png)$/.test(file.type)) return fail('This file type is not allowed.');
      if (file.size > max) return fail('File is ' + fmtSize(file.size) + '. Maximum allowed size is ' + fmtSize(max) + '.');
      if (file.size === 0) return fail('The file is empty.');
      sniff(file, ext).then(function (ok) {
        if (!ok) return fail('The file content does not match its extension.');
        url = URL.createObjectURL(file);
        var kindTxt = ext.replace('jpeg', 'jpg').toUpperCase() + ' · ' + fmtSize(file.size);
        thumb.src = url; fname.textContent = file.name; sub.textContent = 'Uploading… ' + kindTxt;
        u.classList.add('has-file'); u.classList.remove('is-done'); bar.style.width = '0';
        var fd = new FormData(); fd.append('file', file); fd.append('kind', u.dataset.upload); fd.append('__RequestVerificationToken', token());
        http.upload(D.urlUpload, fd, function (p) { bar.style.width = Math.round(p * 100) + '%'; }).then(function (r) {
          tokenEl.value = r.token; if (nameEl) nameEl.value = r.name || file.name;
          u.classList.add('is-done'); sub.textContent = kindTxt + ' · Uploaded';
          markDirty(); schedule();
        }).catch(function (e) { fail(netError(e, 'Upload failed. Please try again.')); });
      });
    }
    input.addEventListener('change', function () { handle(input.files[0]); });
    drop.addEventListener('dragover', function (e) { e.preventDefault(); drop.classList.add('is-over'); });
    drop.addEventListener('dragleave', function () { drop.classList.remove('is-over'); });
    drop.addEventListener('drop', function (e) { e.preventDefault(); drop.classList.remove('is-over'); handle(e.dataTransfer.files[0]); });
    u.addEventListener('click', function (e) {
      if (e.target.closest('[data-file-remove]')) {
        confirmDialog('Remove this file?', (fname.textContent || 'The file') + ' will be removed. You can upload another one.', 'Remove').then(function (ok) {
          if (ok) { reset(); markDirty(); schedule(); }
        });
      }
      if (e.target.closest('[data-file-replace]')) input.click();     // same checks as a first upload
      if (e.target.closest('[data-file-view]') && thumb.src) window.open(thumb.src, '_blank', 'noopener');
    });
    u.epReset = reset;
    // tok = a new upload; name without tok = the stored document (Edit mode), kept unless removed
    u.epSet = function (tok, name, viewUrl) {
      if (!tok && !name) { reset(); return; }
      tokenEl.value = tok; if (nameEl) nameEl.value = name || '';
      var ext = /\.(jpe?g|png)$/i.exec(name || '');
      fname.textContent = name || 'Document';
      sub.textContent = (ext ? ext[1].replace(/jpeg/i, 'jpg').toUpperCase() + ' · ' : '') + (tok ? 'Uploaded' : 'Saved document');
      if (viewUrl) thumb.src = viewUrl; else thumb.removeAttribute('src');
      u.classList.add('has-file', 'is-done');
    };
    if (u.dataset.existingName) u.epSet('', u.dataset.existingName, u.dataset.existingUrl);
  }

  /* ------------------------------------------------------ travel documents */
  /* One flat list on screen; every document has the same fields: type, number, expiry date (and the issuing country when
     the type does not say it). It is posted as the existing fields (Passport*, Visas[i].*, Proofs[i].*). */
  var docList = byId('epDocList'), docHidden = byId('epDocHidden'), docDlg = byId('epDocDialog'), docBody = byId('epDocBody');
  var docType = byId('dType'), docTypeMenu = byId('dTypeList');
  function jsonData(n, k) { try { return JSON.parse(n.dataset[k] || 'null'); } catch (e) { return null; } }
  var PFIELDS = ['PassportNumber', 'PassportIssuingCountry', 'PassportIssueDate', 'PassportPlaceOfIssue', 'PassportExpiryDate', 'PassportExpiryAlert', 'PassportAlertDays',
    'PassportFirstName', 'PassportMiddleName', 'PassportLastName', 'PassportAddress', 'PassportDocumentToken', 'PassportDocumentName'];
  var VFIELDS = ['Id', 'CountryCode', 'CountryName', 'VisaNumber', 'Category', 'VisaType', 'Entry', 'IssueDate', 'ExpiryDate', 'DurationDays', 'Address', 'ExpiryAlert', 'AlertDays', 'DocumentToken', 'DocumentName'];
  /* kind: how it is posted · ask: the country has to be chosen · number rules are the same ones the server applies */
  var ALNUM15 = { p: '[A-Za-z0-9]{1,15}', m: 15, msg: 'Use letters and numbers only (max 15, no spaces).' };
  var PASSPORT_NO = { p: '[A-Za-z0-9]+', m: 30, msg: 'Use letters and numbers only, without spaces.' };
  var DOC_TYPES = [
    { v: 'passport', label: 'Passport · India', kind: 'passport', rule: PASSPORT_NO },
    { v: 'passport-other', label: 'Passport · Other country', kind: 'passport', ask: true, rule: PASSPORT_NO },
    { v: 'visa', label: 'Visa', kind: 'visa', ask: true, rule: { p: '[A-Za-z0-9\\-]+', m: 30, msg: 'Use letters, numbers or hyphen only.' } },
    { v: 'PAN Card', label: 'PAN card', kind: 'id', rule: { p: '[A-Za-z]{5}[0-9]{4}[A-Za-z]', m: 10, msg: 'PAN must look like ABCDE1234F.' } },
    { v: 'National ID', label: 'National ID', kind: 'id', ask: true, rule: ALNUM15 },
    { v: 'Aadhar ID', label: 'Aadhar ID', kind: 'id', rule: { p: '[0-9]{12}', m: 12, msg: 'Aadhar ID must be exactly 12 digits.', mode: 'numeric' } },
    { v: 'Voter ID', label: 'Voter ID', kind: 'id', rule: ALNUM15 },
    { v: 'Driving License Number', label: 'Driving licence', kind: 'id', rule: ALNUM15 },
    { v: 'KTN Number', label: 'Known Traveler Number', kind: 'id', rule: ALNUM15 },
    { v: 'TSA Number', label: 'TSA number', kind: 'id', rule: ALNUM15 }
  ];
  var DOC_ICON = { passport: 'i-badge', visa: 'i-landing', id: 'i-card' };
  function typeOf(value) { return DOC_TYPES.filter(function (t) { return t.v === value; })[0]; }

  /* docs: { type, number, country, countryName, expiry, src } — src = the loaded record, so details no longer on screen are kept */
  var docs = [], docEdit = -1;                                  // docEdit: index of the document being edited, -1 = a new one
  var passport = null, visas = [];                             // posted shape, rebuilt by renderDocs; also read by the smart checks
  (function () {
    var p = jsonData(docList, 'passport');
    if (p) docs.push({ type: !p.PassportIssuingCountry || p.PassportIssuingCountry === 'IN' ? 'passport' : 'passport-other', number: p.PassportNumber,
      country: p.PassportIssuingCountry, countryName: p.PassportIssuingCountryName, expiry: p.PassportExpiryDate, src: p });
    (jsonData(docList, 'visas') || []).forEach(function (x) { docs.push({ type: 'visa', number: x.VisaNumber, country: x.CountryCode, countryName: x.CountryName, expiry: x.ExpiryDate, src: x }); });
    (jsonData(docList, 'proofs') || []).forEach(function (x) { docs.push({ type: x.ProofType, number: x.ProofNumber, country: x.ProofCountry, expiry: x.ExpiryDate, src: x }); });
  })();
  docs = docs.filter(function (d) { return typeOf(d.type); });

  function mask(s, type) {
    s = s || ''; if (s.length <= 4) return s;
    if (type === 'Aadhar ID') return '••••' + s.slice(-4);
    return s.slice(0, s.length < 8 ? 2 : 4) + '••' + s.slice(-2);
  }
  /* Valid: expires more than 6 months from today · Expiring soon: within 6 months · Expired: before today. */
  function docStatus(iso) {
    var d = parseIso(iso), t = parseIso(TODAY); if (!d || !t) return null;
    var soon = new Date(t.getTime()); soon.setMonth(soon.getMonth() + 6);
    if (d < t) return { tone: 'err', text: 'Expired' };
    if (d <= soon) return { tone: 'warn', text: 'Expiring soon' };
    return { tone: 'ok', text: 'Valid' };
  }
  function docDate(iso) { var d = parseIso(iso); return d ? d.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' }) : ''; }
  function svgIcon(id) {
    var s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'), u = document.createElementNS('http://www.w3.org/2000/svg', 'use');
    s.setAttribute('class', 'ep-icon'); s.setAttribute('aria-hidden', 'true'); u.setAttribute('href', '#' + id); s.appendChild(u); return s;
  }
  function iconBtn(icon, label, key, value, cls) {
    var b = el('button', 'ep-td-iconbtn' + (cls ? ' ' + cls : '')); b.type = 'button'; b.title = label; b.setAttribute('aria-label', label);
    b.dataset[key] = value; b.appendChild(svgIcon(icon)); return b;
  }
  function pill(text, tone) { var p = el('span', 'ep-pill', text); p.dataset.tone = tone; return p; }
  function docName(d) {
    var t = typeOf(d.type), base = t.kind === 'passport' ? 'Passport' : t.label, c = d.countryName || d.country;
    return c && (t.kind === 'passport' || t.ask) ? base + ' · ' + c : base;
  }

  /* one document: icon · name and number · expiry (or what it is used for) · status · edit / delete */
  function tdCard(d, i) {
    var t = typeOf(d.type), card = el('article', 'ep-td-card'); card.dataset.kind = t.kind;
    var ic = el('span', 'ep-td-card__icon'); ic.appendChild(svgIcon(DOC_ICON[t.kind])); card.appendChild(ic);
    var main = el('div', 'ep-td-card__main'), h = el('h4', 'ep-td-card__title', docName(d)); main.appendChild(h);
    if (d.country && !d.countryName) countryName(d.country).then(function (n) { d.countryName = n; h.textContent = docName(d); });
    var entry = t.kind === 'visa' && d.src && d.src.Entry ? d.src.Entry + ' entry · ' : '';
    main.appendChild(el('div', 'ep-td-card__sub', d.number ? entry + mask(d.number, d.type) : 'Number not entered'));
    card.appendChild(main);

    var st = docStatus(d.expiry), noDate = !d.expiry && t.kind === 'id', ex = el('div', 'ep-td-card__expiry');
    ex.appendChild(el('span', 'ep-td-card__k', noDate ? 'Used for' : 'Expires'));
    ex.appendChild(el('b', null, noDate ? (d.type === 'PAN Card' ? 'International bookings' : /^(KTN|TSA) /.test(d.type) ? 'Airport screening' : 'Identification') : docDate(d.expiry) || 'Not entered'));
    card.appendChild(ex);
    var stat = el('div', 'ep-td-card__status');
    stat.appendChild(st ? pill(st.text, st.tone) : noDate ? pill('No expiry', 'ok') : pill('Incomplete', 'warn'));
    card.appendChild(stat);
    var act = el('div', 'ep-td-card__acts');
    act.appendChild(iconBtn('i-edit', 'Edit ' + docName(d), 'docEdit', i));
    act.appendChild(iconBtn('i-trash', 'Delete ' + docName(d), 'docDel', i, 'is-danger'));
    card.appendChild(act);
    return card;
  }
  function putHidden(name, value) {
    if (value == null || value === '') return;
    var h = el('input'); h.type = 'hidden'; h.name = name; h.value = value; docHidden.appendChild(h);
  }
  function renderDocs() {
    docList.textContent = ''; docHidden.textContent = '';
    var order = { passport: 0, visa: 1, id: 2 };
    docs.sort(function (a, b) { return order[typeOf(a.type).kind] - order[typeOf(b.type).kind]; });   // stable: added order within a kind
    docs.forEach(function (d, i) { docList.appendChild(tdCard(d, i)); });
    if (!docs.length) {
      var slot = el('div', 'ep-td-slot'), si = el('span', 'ep-td-slot__icon'); si.appendChild(svgIcon('i-badge')); slot.appendChild(si);
      slot.appendChild(el('span', null, 'No documents yet. A passport is needed for every international booking.')); docList.appendChild(slot);
    }
    passport = null; visas = []; var ids = 0;
    docs.forEach(function (d) {
      var kind = typeOf(d.type).kind;
      if (kind === 'passport') {
        passport = Object.assign({}, d.src, { PassportNumber: d.number, PassportIssuingCountry: d.country, PassportIssuingCountryName: d.countryName, PassportExpiryDate: d.expiry });
        PFIELDS.forEach(function (k) { putHidden(k, passport[k]); });
      } else if (kind === 'visa') {
        var x = Object.assign({}, d.src, { VisaNumber: d.number, CountryCode: d.country, CountryName: d.countryName, ExpiryDate: d.expiry });
        VFIELDS.forEach(function (k) { putHidden('Visas[' + visas.length + '].' + k, x[k]); });
        visas.push(x);
      } else {
        var n = 'Proofs[' + ids++ + '].';
        putHidden(n + 'ProofType', d.type); putHidden(n + 'ProofCountry', typeOf(d.type).ask ? d.country : ''); putHidden(n + 'ProofNumber', d.number); putHidden(n + 'ExpiryDate', d.expiry);
      }
    });
    schedule();
  }

  /* document type: a listbox (button + menu) that keeps its value in data-value */
  function typeTaken(t) {                                       // one passport and one card of each ID type per employee; visas up to 20
    var others = docs.filter(function (d, i) { return i !== docEdit && (t.kind === 'id' ? d.type === t.v : typeOf(d.type).kind === t.kind); }).length;
    return others >= (t.kind === 'visa' ? 20 : 1);
  }
  var typeIdx = -1;
  function typeOpts() { return $$('.ep-select-opt', docTypeMenu); }
  function setType(value) {
    var t = typeOf(value), country = byId('dCountrySearch'), num = byId('dNumber'), ex = byId('dExpiry');
    docType.dataset.value = value; byId('dTypeText').textContent = t.label; byId('dTypeIcon').setAttribute('href', '#' + DOC_ICON[t.kind]);
    byId('dCountryField').hidden = !t.ask; country.required = !!t.ask;
    num.pattern = t.rule.p; num.maxLength = t.rule.m; num.dataset.msgPattern = t.rule.msg; num.inputMode = t.rule.mode || 'text';
    ex.required = t.kind !== 'id'; byId('dExpiryOpt').hidden = t.kind !== 'id';
    $$('input', docBody).forEach(function (c) { show(c, ''); });
  }
  function markType(i) {
    typeIdx = i;
    typeOpts().forEach(function (o, n) { o.classList.toggle('is-active', n === i); });
    var o = typeOpts()[i]; if (o) { docType.setAttribute('aria-activedescendant', o.id); o.scrollIntoView({ block: 'nearest' }); }
  }
  function openTypes() {
    docTypeMenu.textContent = '';
    DOC_TYPES.forEach(function (t, i) {
      var sel = t.v === docType.dataset.value, taken = typeTaken(t), o = el('li', 'ep-select-opt'); o.id = 'dTypeOpt' + i;
      o.setAttribute('role', 'option'); o.setAttribute('aria-selected', sel ? 'true' : 'false'); if (taken) o.setAttribute('aria-disabled', 'true');
      o.appendChild(el('span', null, t.label));
      if (sel) o.appendChild(svgIcon('i-check')); else if (taken) o.appendChild(el('small', null, 'Already added'));
      docTypeMenu.appendChild(o);
    });
    docTypeMenu.hidden = false; docType.setAttribute('aria-expanded', 'true');
    // fixed to the window, so the dialog does not cut it off: below the field, or above when there is more room there
    var r = docType.getBoundingClientRect(), below = window.innerHeight - r.bottom - 14, above = r.top - 14, up = below < 200 && above > below, s = docTypeMenu.style;
    s.left = r.left + 'px'; s.width = r.width + 'px'; s.maxHeight = Math.min(300, up ? above : below) + 'px';
    s.top = up ? 'auto' : r.bottom + 6 + 'px'; s.bottom = up ? window.innerHeight - r.top + 6 + 'px' : 'auto';
    markType(DOC_TYPES.indexOf(typeOf(docType.dataset.value)));
  }
  function closeTypes() { docTypeMenu.hidden = true; docType.setAttribute('aria-expanded', 'false'); docType.removeAttribute('aria-activedescendant'); }
  function pickType(i) {
    var t = DOC_TYPES[i]; if (!t || typeTaken(t)) return;
    closeTypes(); if (t.v !== docType.dataset.value) setType(t.v);
  }
  function stepType(from, by) {
    for (var i = from + by; i >= 0 && i < DOC_TYPES.length; i += by) if (!typeTaken(DOC_TYPES[i])) { markType(i); return; }
  }
  docType.addEventListener('click', function () { if (docTypeMenu.hidden) openTypes(); else closeTypes(); });
  docType.addEventListener('blur', closeTypes);
  docType.addEventListener('keydown', function (e) {
    var open = !docTypeMenu.hidden, k = e.key;
    if (!open) { if (k === 'ArrowDown' || k === 'ArrowUp') { e.preventDefault(); openTypes(); } return; }
    if (k === 'ArrowDown') { e.preventDefault(); stepType(typeIdx, 1); }
    else if (k === 'ArrowUp') { e.preventDefault(); stepType(typeIdx, -1); }
    else if (k === 'Home') { e.preventDefault(); stepType(-1, 1); }
    else if (k === 'End') { e.preventDefault(); stepType(DOC_TYPES.length, -1); }
    else if (k === 'Enter' || k === ' ') { e.preventDefault(); pickType(typeIdx); }
    else if (k === 'Escape') { e.preventDefault(); e.stopPropagation(); closeTypes(); }
  });
  docTypeMenu.addEventListener('mousedown', function (e) { e.preventDefault(); });          // keep focus on the button
  docTypeMenu.addEventListener('click', function (e) { var o = e.target.closest('.ep-select-opt'); if (o) pickType(typeOpts().indexOf(o)); });
  docBody.addEventListener('scroll', closeTypes);
  window.addEventListener('resize', closeTypes);

  /* add / edit dialog */
  function setVal(id, value) { byId(id).value = value || ''; }
  // the expiry date reads "14 Mar 2031" (or the DD MMM YYYY hint) until the field has focus
  function syncDate() {
    var s = byId('dExpiryText'), t = docDate(byId('dExpiry').value);
    s.textContent = t || 'DD MMM YYYY'; s.classList.toggle('is-empty', !t);
  }
  function openDoc(i) {
    docEdit = i == null ? -1 : i;
    var d = docs[docEdit] || {}, free = DOC_TYPES.filter(function (t) { return !typeTaken(t); });
    if (docEdit < 0 && !free.length) { toast('Every document type has been added.', 'err'); return; }
    setVal('dNumber', d.number); setVal('dExpiry', d.expiry);
    byId('dCountryCombo').epSet(d.country || '', d.countryName || d.country || '');
    setType(d.type || free[0].v); syncDate();
    byId('epDocTitle').textContent = docEdit < 0 ? 'Add document' : 'Edit document';
    byId('epDocSave').textContent = docEdit < 0 ? 'Add document' : 'Save changes';
    docDlg.showModal(); docType.focus();
  }
  function closeDoc() { if (docDlg.open) docDlg.close(); }
  function saveDoc() {
    var bad = validateScope(docBody, false);
    if (bad.length) { focusFirst(bad); return; }
    var t = typeOf(docType.dataset.value), old = docs[docEdit], src = old && typeOf(old.type).kind === t.kind && t.kind !== 'id' ? old.src : null;
    var d = { type: t.v, number: v('dNumber').toUpperCase(), expiry: v('dExpiry'), src: src,
      country: t.ask ? v('dCountryCode') : t.v === 'passport' ? 'IN' : '', countryName: t.ask ? v('dCountrySearch') : t.v === 'passport' ? 'India' : '' };
    if (t.v === 'passport-other' && d.country === 'IN') d.type = 'passport';
    var issued = src && (src.PassportIssueDate || src.IssueDate);
    if (issued && d.expiry <= issued) { show(byId('dExpiry'), 'Expiry date must be after the issue date (' + docDate(issued) + ').'); byId('dExpiry').focus(); return; }
    if (t.kind === 'visa' && docs.some(function (o, j) { return j !== docEdit && o.type === 'visa' && o.country === d.country && (o.number || '').toUpperCase() === d.number; })) {
      show(byId('dNumber'), 'This visa is already in the list.'); byId('dNumber').focus(); return;
    }
    var added = docEdit < 0;
    if (added) docs.push(d); else docs[docEdit] = d;
    closeDoc(); renderDocs(); markDirty();
    toast(added ? 'Document added. Save the profile to keep it.' : 'Document updated. Save the profile to keep it.', 'ok');
  }
  function deleteDoc(i) {
    confirmDialog('Delete this document?', docName(docs[i]) + ' will be removed from this profile when you save.', 'Delete').then(function (ok) {
      if (!ok) return;
      docs.splice(i, 1); renderDocs(); markDirty(); toast('Document deleted.');
    });
  }
  docDlg.addEventListener('close', function () { docEdit = -1; closeTypes(); byId('epDocAdd').focus(); });
  docDlg.addEventListener('input', syncDate);
  docDlg.addEventListener('change', syncDate);
  // Enter saves the document (not inside the country search, where Enter picks the highlighted country)
  docDlg.addEventListener('keydown', function (e) {
    if (e.key === 'Enter' && e.target.matches('input:not([data-combo-input])')) { e.preventDefault(); saveDoc(); }
  });

  /* ------------------------------------------------ corporate attributes */
  var attrHost = byId('epAttrs'), pendingAttrValues = null;
  // saved hierarchy values by key (Edit mode / server re-render); dropped when the user picks another corporate
  var attrValues = null;
  try { attrValues = attrHost && attrHost.dataset.values ? JSON.parse(attrHost.dataset.values) : null; } catch (e) { attrValues = null; }
  function loadAttributes(id) {
    if (!attrHost) return;
    attrHost.textContent = '';
    var head = byId('epAttrsHead'); if (head) head.hidden = !id;       // nothing about hierarchy shows until a corporate is chosen
    if (!id) { schedule(); return; }
    var sk = el('div', 'ep-lazy', 'Loading hierarchy fields…'); sk.setAttribute('role', 'status'); sk.insertBefore(el('span', 'ep-spin'), sk.firstChild); attrHost.appendChild(sk);
    http.json(D.urlAttributes, { corporateId: id }).then(function (r) {
      if (corpId() !== id) return;
      attrHost.textContent = '';
      var fields = (r && r.fields) || [];
      if (!fields.length) { attrHost.appendChild(el('p', 'ep-hint', 'No hierarchy fields are mapped to this corporate.')); }
      fields.forEach(function (fd, i) {
        var f = el('div', 'ep-f s4' + (fd.required ? ' is-req' : ''));
        var id2 = 'attr' + i, lab = el('label', 'ep-label', fd.label + ' '); lab.htmlFor = id2;
        if (fd.required) { var rq = el('span', 'ep-req', '*'); rq.setAttribute('aria-hidden', 'true'); lab.appendChild(rq); }
        var k = el('input'); k.type = 'hidden'; k.name = 'Attributes[' + i + '].Key'; k.value = fd.key;
        var c;
        if (fd.options && fd.options.length) {
          c = el('select', 'ep-select'); c.appendChild(new Option('Select', ''));
          fd.options.forEach(function (o) { c.appendChild(new Option(o.label, o.value)); });
        } else { c = el('input', 'ep-input'); c.type = 'text'; c.maxLength = fd.maxLength || 100; }
        c.id = id2; c.name = 'Attributes[' + i + '].Value'; c.dataset.label = fd.label;
        if (fd.required) c.setAttribute('data-required', '');
        if (pendingAttrValues && pendingAttrValues[c.name] != null) c.value = pendingAttrValues[c.name];
        else if (attrValues && attrValues[fd.key] != null) c.value = attrValues[fd.key];
        f.appendChild(lab); f.appendChild(k); f.appendChild(c); f.appendChild(el('p', 'ep-err'));
        attrHost.appendChild(f);
      });
      pendingAttrValues = null;
      wire(attrHost); schedule();
    }).catch(function (e) {
      attrHost.textContent = '';
      var n = el('div', 'ep-note is-on', netError(e, 'Could not load hierarchy fields.')); n.dataset.tone = 'err';
      var retry = el('button', 'ep-btn-link', 'Retry'); retry.type = 'button'; retry.addEventListener('click', function () { loadAttributes(id); });
      n.appendChild(retry); attrHost.appendChild(n);
    });
  }

  /* ---------------------------------------------- lazy server partials */
  /* Saved selections (Edit mode) arrive as hidden inputs inside the lazy box, so they are posted even if the
     list is never opened. When the list loads they become ticked checkboxes; if it
     fails to load they are put back, so an update can never silently drop them. */
  function lazyKeep(n) {
    if (!n.epKeep) n.epKeep = $$('input[type=hidden][name]', n).map(function (i) { return [i.name, i.value]; });
    return n.epKeep;
  }
  function keepHidden(n) {
    lazyKeep(n).forEach(function (k) { var h = el('input'); h.type = 'hidden'; h.name = k[0]; h.value = k[1]; n.appendChild(h); });
  }
  function applyKeep(n) {
    var keep = lazyKeep(n); if (!keep.length) return;
    var has = {}; keep.forEach(function (k) { has[k[0] + '\n' + k[1]] = 1; });
    $$('input[type=checkbox]', n).forEach(function (cb) { cb.checked = !!has[cb.name + '\n' + cb.value]; });
  }
  function loadLazy(n, force) {
    if (!n || (n.dataset.loaded && !force)) return;
    lazyKeep(n);
    if (n.hasAttribute('data-needs-corp') && !corpId()) { n.classList.remove('is-loaded'); n.textContent = 'Select a corporate first.'; keepHidden(n); return; }
    n.dataset.loaded = '1'; n.classList.remove('is-loaded'); n.textContent = '';
    n.appendChild(el('span', 'ep-spin')); n.appendChild(el('span', 'ep-skel')); keepHidden(n);
    http.html(D.urlPartial, { name: n.dataset.lazy, corporateId: corpId() }).then(function (html) {
      // Trusted: same-origin Razor partial, HTML-encoded on the server.
      n.innerHTML = html; applyKeep(n); n.classList.add('is-loaded'); wire(n); $$('.ep-combo', n).forEach(initCombo); applyConditions();
      n.dispatchEvent(new CustomEvent('ep:lazyloaded', { bubbles: true }));   // ep-coordinator.js restores group / corporate ticks
      schedule();
    }).catch(function (e) {
      delete n.dataset.loaded; n.textContent = netError(e, 'Could not load this section.') + ' ';
      var b = el('button', 'ep-btn-link', 'Retry'); b.type = 'button'; b.addEventListener('click', function () { loadLazy(n, true); }); n.appendChild(b);
      keepHidden(n);
    });
  }
  // visible = not hidden and not inside any collapsed <details> (sections can nest sub-sections)
  function visibleNow(n) { return !hiddenUp(n) && !n.closest('details:not([open])'); }
  function loadLazyIn(scope) { $$('[data-lazy]', scope).forEach(function (n) { if (visibleNow(n)) loadLazy(n); }); }

  /* ----------------------------------------------------------- insights */
  function v(id) { var e = byId(id); return e ? (e.value || '').trim() : ''; }
  function pv(k) { return passport && passport[k] ? String(passport[k]).trim() : ''; }   // a value of the passport in Travel documents
  // Name parts that differ between the international name and the passport. Domestic and international names may differ on purpose.
  function nameCompare() {
    var rows = [
      { k: 'First name', vals: [v('NcIntlFirstName'), pv('PassportFirstName')] },
      { k: 'Last name', vals: [v('NcIntlLastName'), pv('PassportLastName')] }
    ];
    return rows.filter(function (r) {
      var vals = r.vals.filter(function (x) { return x; }).map(normName);
      return vals.some(function (x) { return x !== vals[0]; });
    }).map(function (r) { return r.k; });
  }
  function renderInsights(missing) {
    var host = byId('epInsights'); if (!host) return;
    var list = [];
    var pe = pv('PassportExpiryDate'), ps = docStatus(pe);
    if (ps) list.push(ps.tone === 'err' ? ['err', 'Passport expired on ' + fmtDate(pe) + '.']
      : ps.tone === 'warn' ? ['warn', 'Passport expires in ' + daysUntil(pe) + ' days. Many countries need 6 months validity.']
      : ['ok', 'Passport valid till ' + fmtDate(pe) + '.']);
    var exp = visas.filter(function (x) { var s = docStatus(x.ExpiryDate); return s && s.tone !== 'ok'; });
    if (exp.length) list.push(['warn', exp.length + ' visa' + (exp.length > 1 ? 's' : '') + ' expired or expiring soon.']);
    var issues = nameCompare();
    if (issues.length) list.push(['warn', 'Name differs between records: ' + issues.join(', ') + '. Check Name confirmation.']);
    else if (pv('PassportLastName') && v('LastName')) list.push(['ok', 'Employee and passport names match.']);
    var em = byId('Email');
    if (em && em.dataset.asyncState === 'taken') list.push(['err', 'Email is already registered.']);
    var ec = byId('EmployeeCode');
    if (ec && ec.dataset.asyncState === 'taken') list.push(['err', 'Employee code already exists.']);
    // Remaining required fields are shown by the completion bar, so they are not repeated here.
    host.textContent = '';
    host.hidden = !list.length;
    list.forEach(function (it) {
      var row = el('div', 'ep-insight'); if (it[0]) row.dataset.tone = it[0];
      row.appendChild(el('span', 'ep-insight-dot')); row.appendChild(el('span', null, it[1])); host.appendChild(row);
    });
  }

  /* ---------------------------------------------------- refresh (1 rAF) */
  var sections = $$('[data-sec]');
  var schedule = raf(function () {
    applyConditions();
    var total = 0, filled = 0;
    sections.forEach(function (sec) {
      var t = 0, ok = 0, bad = 0;
      controls(sec).forEach(function (c) {
        var f = wrap(c), req = isRequired(c);
        if (c.dataset.reqIf || c.closest('[data-pair]') || c.hasAttribute('data-required')) f.classList.toggle('is-req', req);
        if (req) { t++; if (val(c)) ok++; }
        if (f.classList.contains('is-invalid')) bad++;
      });
      total += t; filled += ok;
      sec.classList.toggle('has-req', t > 0);
      var st = sec.querySelector('.ep-sec-status'), state, text;
      if (bad) { state = 'error'; text = bad + ' to fix'; }
      else if (t) { state = ok === t ? 'done' : 'todo'; text = ok === t ? 'Complete' : ok + ' / ' + t + ' required'; }
      else { state = sec.dataset.optionalState || 'optional'; text = sec.dataset.optionalText || 'Optional'; }   // e.g. Actions & approvals sets its own
      if (st) { st.dataset.state = state; st.textContent = text; }
    });
    var pct = total ? Math.round(filled / total * 100) : 100, left = total - filled;
    byId('epProgressPct').textContent = pct + '%';
    var fill = byId('epProgressFill'); fill.style.width = pct + '%'; fill.classList.toggle('is-done', !left);
    byId('epProgressText').textContent = filled + ' of ' + total + ' required fields completed';
    var invalid = $$('.ep-f.is-invalid', form).filter(function (f) { return !f.closest('[data-scope]') && !hiddenUp(f); }).length;
    var stat = byId('epStatus');
    stat.textContent = '';
    if (invalid) {
      stat.appendChild(el('strong', null, invalid + ' field' + (invalid > 1 ? 's' : '') + ' need attention'));
      var go = el('button', 'ep-btn-link', 'Go to first'); go.type = 'button'; go.dataset.gofirst = '1'; stat.appendChild(go);
    } else if (left) { stat.appendChild(el('strong', null, left + ' required field' + (left > 1 ? 's' : '') + ' left')); }
    else stat.appendChild(el('strong', null, 'All required fields complete — ready to save'));
    renderInsights(left);
  });

  /* ---------------------------------------------------------- dirty/draft */
  var dirty = false, busy = false, leaving = false;
  var DKEY = 'ep-draft:' + (D.draftKey || 'default');
  var autosaveEl = byId('epAutosave');
  function setAutosave(text, state) { if (!autosaveEl) return; autosaveEl.textContent = text; autosaveEl.className = 'ep-autosave' + (state ? ' is-' + state : ''); }
  var saveLocal = debounce(function () {
    if (!dirty || EDIT) return;                 // Edit mode: nothing is kept on the device; the saved profile is the source of truth
    try {
      localStorage.setItem(DKEY, JSON.stringify({ t: Date.now(), d: collect() }));
      setAutosave('Draft saved on this device', 'saved');   // the draft's time is shown once, in the restore notification
    } catch (e) { setAutosave('Unsaved changes', 'dirty'); }
  }, 1500);
  function markDirty() { dirty = true; setAutosave(EDIT ? 'Unsaved changes — click Update to save' : 'Unsaved changes', 'dirty'); saveLocal(); }
  /* Sensitive values (passport / VISA / ID numbers, train key) are never written to the browser. */
  function collect() {
    var data = {};
    Array.prototype.forEach.call(form.elements, function (c) {
      if (!c.name || c.disabled || c.type === 'file' || c.type === 'submit' || c.type === 'button') return;
      if (c.hasAttribute('data-sensitive') || c.closest('[data-sensitive]')) return;
      if (/RequestVerificationToken|SubmissionId/.test(c.name)) return;
      if ((c.type === 'checkbox' || c.type === 'radio') && !c.checked) return;
      data[c.name] = c.value;
    });
    $$('.ep-combo', form).forEach(function (b) { var h = b.querySelector('input[type=hidden]'); if (h && h.name && h.value) data['~' + h.name] = b.querySelector('[data-combo-input]').value; });
    var cb = byId('CorporateId'); if (cb && cb.value) { data.CorporateId = cb.value; data['~CorporateId'] = byId('CorporateSearch').value; }
    return data;
  }
  function restore(data) {
    if (data.NameConfirmationType === 'International') {        // a draft from when there was one name plus a type
      ['Title', 'FirstName', 'LastName'].forEach(function (k) { data['NcIntl' + k] = data['Nc' + k] || ''; data['Nc' + k] = ''; });
    }
    ['ffn', 'hotels'].forEach(function (k) {
      var host = $('[data-repeat="' + k + '"]'); if (!host) return;
      var re = new RegExp('^' + host.dataset.name + '\\[(\\d+)\\]'), max = -1;
      Object.keys(data).forEach(function (n) { var m = re.exec(n); if (m) max = Math.max(max, +m[1]); });
      while (host.children.length <= max) addRow(k);
    });
    Object.keys(data).forEach(function (n) {
      if (n.charAt(0) === '~') return;
      var els = form.querySelectorAll('[name="' + n.replace(/"/g, '') + '"]');
      Array.prototype.forEach.call(els, function (c) {
        if (c.type === 'checkbox' || c.type === 'radio') c.checked = c.value === data[n] || (c.type === 'checkbox' && data[n] === 'true');
        else c.value = data[n];
      });
    });
    Object.keys(data).forEach(function (n) {
      if (n.charAt(0) !== '~') return;
      var h = form.querySelector('[name="' + n.slice(1) + '"]') || byId(n.slice(1));
      var b = h && h.closest('.ep-combo'); if (b) b.querySelector('[data-combo-input]').value = data[n];
    });
    if (data.CorporateId) {
      var cb = byId('CorporateId').closest('.ep-combo'); cb.epSet(data.CorporateId, data['~CorporateId']);
      pendingAttrValues = data; loadAttributes(data.CorporateId);
    }
    applyConditions(); schedule();
    root.dispatchEvent(new CustomEvent('ep:restore', { detail: data }));   // ep-approvers.js rebuilds its fields from the draft
  }
  function offerRestore() {
    if (D.hasServerDraft === 'true' || EDIT) return;
    var raw; try { raw = localStorage.getItem(DKEY); } catch (e) { return; }
    if (!raw) return;
    var saved; try { saved = JSON.parse(raw); } catch (e) { return; }
    if (!saved || !saved.d || Date.now() - saved.t > 7 * 864e5) { try { localStorage.removeItem(DKEY); } catch (e) { } return; }
    var b = byId('epRestore'); if (!b) return;
    byId('epRestoreTime').textContent = new Date(saved.t).toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' });
    b.hidden = false;
    b.addEventListener('click', function (e) {
      var a = e.target.closest('[data-restore]'); if (!a) return;
      if (a.dataset.restore === 'yes') { restore(saved.d); toast('Draft restored. Sensitive numbers were not stored and must be re-entered.', 'ok'); markDirty(); }
      else { try { localStorage.removeItem(DKEY); } catch (x) { } }
      b.hidden = true;
    });
  }
  function clearLocal() { try { localStorage.removeItem(DKEY); } catch (e) { } }

  /* ------------------------------------------------------------- submit */
  function setBusy(btn, on) {
    busy = on;
    $$('.ep-actions button').forEach(function (b) { b.disabled = on; });
    if (btn) { btn.classList.toggle('is-busy', on); btn.setAttribute('aria-busy', on ? 'true' : 'false'); }
  }
  function applyServerErrors(errors) {
    var bad = [];
    Object.keys(errors || {}).forEach(function (name) {
      var c = form.querySelector('[name="' + name.replace(/"/g, '') + '"]');
      if (c && c.type === 'hidden') { var b = c.closest('.ep-combo'); c = b ? b.querySelector('[data-combo-input]') : null; }
      if (!c && name === 'CorporateId') c = byId('CorporateSearch');
      if (c && wrap(c)) { show(c, errors[name]); bad.push(c); }
      else toast(errors[name], 'err');
    });
    schedule(); return bad;
  }
  function submit(mode, btn) {
    if (busy) return;                              // one submission at a time (the server also refuses repeats)
    if (EDIT) mode = 'save';                       // drafts exist for new profiles only
    var draft = mode === 'draft';
    var corp = byId('CorporateSearch'), bad = validateScope(form, draft);
    // a draft may be incomplete, but it still has to belong to a corporate
    if (draft && bad.indexOf(corp) < 0) { var cm = check(corp, false); show(corp, cm); if (cm) bad.unshift(corp); }
    if (bad.length) { focusFirst(bad); announce(bad.length + ' field' + (bad.length > 1 ? 's' : '') + ' need attention.'); return; }
    setBusy(btn, true);
    var waits = draft ? [] : Object.keys(asyncPending).map(function (k) { return asyncPending[k]; });
    Promise.all(waits).then(function () {
      if (!draft) { var b2 = validateScope(form, false); if (b2.length) { setBusy(btn, false); focusFirst(b2); return; } }
      var fd = new FormData(form); fd.set('Mode', mode);
      return http.form(form.action, fd).then(function (r) {
        if (r.ok) {
          if (r.draftId) { var di = byId('DraftId'); if (di) di.value = r.draftId; }
          if (r.submissionId) { var si = form.querySelector('[name="SubmissionId"]'); if (si) si.value = r.submissionId; }
          dirty = false; clearLocal();
          setAutosave(draft ? 'Draft saved' : EDIT ? 'Updated' : 'Saved', 'saved');
          toast(r.message || (draft ? 'Draft saved.' : EDIT ? 'Employee profile updated.' : 'Employee profile created.'), 'ok');
          if (!draft && r.redirectUrl) { leaving = true; setTimeout(function () { window.location.assign(r.redirectUrl); }, 700); return; }
          setBusy(btn, false);
        } else {
          setBusy(btn, false);
          var sb = applyServerErrors(r.errors);
          if (r.message) toast(r.message, 'err');
          focusFirst(sb);
        }
      });
    }).catch(function (e) {
      setBusy(btn, false);
      if (e && e.errors) { focusFirst(applyServerErrors(e.errors)); }
      toast(netError(e, EDIT ? 'Could not update. Your changes are kept — please try again.' : 'Could not save. Your changes are kept — please try again.'), 'err');
    });
  }
  var live = byId('epLive');
  function announce(t) { if (live) { live.textContent = ''; setTimeout(function () { live.textContent = t; }, 30); } }

  /* ------------------------------------------------------------- events */
  form.addEventListener('submit', function (e) {
    e.preventDefault();
    var btn = e.submitter || document.activeElement;
    submit(btn && btn.value === 'draft' ? 'draft' : 'save', btn && btn.closest('.ep-actions') ? btn : byId('epSave'));
  });
  // Enter never submits the whole profile by accident.
  form.addEventListener('keydown', function (e) {
    if (e.key !== 'Enter' || e.target.tagName === 'TEXTAREA' || e.target.tagName === 'BUTTON') return;
    if (e.target.matches('input:not([type=submit])')) e.preventDefault();
  });
  document.addEventListener('keydown', function (e) {
    if ((e.ctrlKey || e.metaKey) && (e.key === 's' || e.key === 'S')) { e.preventDefault(); if (!EDIT) submit('draft', byId('epDraft')); }
  });
  /* A field the user typed in / changed is "touched": an email lookup never overwrites it. Changing an
     auto-filled value makes it the user's own. */
  function touch(e) {
    var c = e.target;
    if (!e.isTrusted || !c.matches || !c.matches('input,select,textarea')) return;
    c.dataset.touched = '1';
    var owner = c.hasAttribute('data-combo-input') ? comboHidden(c) : c;
    if (owner && owner.dataset.autofill != null) {
      delete owner.dataset.autofill; delete owner.dataset.autofillPrev;
      var f = wrap(c); if (f) f.classList.remove('is-autofilled');
    }
  }
  root.addEventListener('input', touch, true);
  root.addEventListener('change', touch, true);
  /* Paste in the email field: look the employee up at once (no debounce). The debounced check that the same
     paste triggers is answered from the cache / the request in flight, so only one request is made. */
  root.addEventListener('paste', function (e) {
    var c = e.target;
    if (!c || c.id !== 'Email' || !c.dataset.async) return;
    setTimeout(function () {
      var t = c.value.replace(/\s+/g, '').toLowerCase();
      if (t !== c.value) c.value = t;
      if (!check(c, true, true)) asyncCheck(c);
    }, 0);
  });
  root.addEventListener('input', function (e) {
    var c = e.target;
    if (!c.matches('input,select,textarea') || c.type === 'file') return;
    markDirty();
    if (c.dataset.async) queueAsync(c);
    if (c.hasAttribute('data-combo-input')) show(c, '');           // re-checked on blur, not mid-search
    else if (wrap(c) && wrap(c).classList.contains('is-invalid')) show(c, check(c, false, true));
    schedule();
  });
  root.addEventListener('change', function (e) {
    var c = e.target;
    if (c.matches('input[type=radio],input[type=checkbox],select') && wrap(c)) show(c, check(c));
    if (c.matches('input[type=checkbox],input[type=radio]')) { markDirty(); applyConditions(); }
    if (c.dataset.after || $('[data-after="' + c.id + '"]')) { var dep = $('[data-after="' + c.id + '"]'); if (dep && dep.value) show(dep, check(dep)); }
    if (c.closest('.ep-phone')) $$('[data-not-same]').forEach(function (d) { if (d.value) show(d, check(d)); });   // either phone or its dial code changed
    schedule();
  });
  /* tidy typed text when leaving a field: stray spaces, email case, ALL-CAPS / all-lower names */
  function nameCase(s) {
    if (s !== s.toLowerCase() && s !== s.toUpperCase()) return s;          // mixed case is deliberate (McDonald, van der Berg)
    return s.toLowerCase().replace(/(^|[\s\-'.])([a-z])/g, function (m, p, ch) { return p + ch.toUpperCase(); });
  }
  function tidy(c) {
    if (c.hasAttribute('data-combo-input') || c.type === 'password' || !/^(text|email|tel|search|textarea)$/.test(c.type)) return;
    var before = c.value, after = c.type === 'textarea' ? before.trim() : before.replace(/\s+/g, ' ').trim();
    if (c.type === 'email') after = after.toLowerCase();
    if (c.hasAttribute('data-name-case')) after = nameCase(after);
    if (after !== before) { c.value = after; markDirty(); }
  }
  root.addEventListener('focusout', function (e) {
    var c = e.target;
    if (!c.matches || !c.matches('input,select,textarea') || c.type === 'file' || !wrap(c) || c.closest('.ep-seg')) return;
    tidy(c);
    setTimeout(function () {                       // let combobox picks land first
      // a known async answer (asyncState is reset on every edit) stays visible after blur
      if (val(c) || c.value || wrap(c).classList.contains('is-invalid')) show(c, check(c));
      if (c.dataset.async && val(c) && !check(c, true, true) && !c.dataset.asyncState) asyncCheck(c);
      schedule();
    }, 140);
  });
  root.addEventListener('click', function (e) {
    var t = e.target.closest('button,a'); if (!t) return;
    if (t.dataset.add) { var r = addRow(t.dataset.add); if (r) { var f = r.querySelector('select,input:not([type=hidden])'); if (f) f.focus(); markDirty(); } }
    else if (t.hasAttribute('data-remove')) { var row = t.closest('.ep-row'), host = row.parentElement; row.remove(); reindex(host); markDirty(); schedule(); }
    else if (t.id === 'epDocAdd') { e.preventDefault(); openDoc(); }          // inside the section header: do not fold the section
    else if (t.dataset.doc === 'save') saveDoc();
    else if (t.dataset.doc === 'cancel') closeDoc();
    else if (t.dataset.docEdit) openDoc(+t.dataset.docEdit);
    else if (t.dataset.docDel) deleteDoc(+t.dataset.docDel);
    else if (t.hasAttribute('data-expand')) {
      var open = t.getAttribute('aria-expanded') !== 'true';
      sections.forEach(function (s) { s.open = open; });
      t.setAttribute('aria-expanded', open ? 'true' : 'false'); t.querySelector('span').textContent = open ? 'Collapse all' : 'Expand all';
    }
    else if (t.hasAttribute('data-focus-mode')) {
      var on = t.getAttribute('aria-pressed') !== 'true';
      t.setAttribute('aria-pressed', on ? 'true' : 'false'); root.classList.toggle('is-focus', on);
      if (on) sections.forEach(function (s) { if (s.classList.contains('has-req')) s.open = true; });
    }
    else if (t.hasAttribute('data-cancel')) {
      e.preventDefault();
      var go = function () { leaving = true; clearLocal(); window.location.assign(D.cancelUrl || '/'); };
      if (!dirty) go(); else confirmDialog('Discard this profile?', 'You have unsaved changes. If you leave now they will be lost.', 'Discard changes').then(function (ok) { if (ok) go(); });
    }
    else if (t.dataset.openEdit) {
      // existing employee found by email: open the complete profile in Edit mode
      e.preventDefault();
      var href = t.getAttribute('href');
      var open = function () { leaving = true; clearLocal(); window.location.assign(href); };
      if (!dirty) open();
      else confirmDialog('Edit the existing employee?', 'Their complete profile opens for editing. Details you typed here for a new profile will be discarded.', 'Edit employee').then(function (ok) { if (ok) open(); });
    }
    else if (t.dataset.gofirst) focusFirst($$('.ep-f.is-invalid input:not([type=hidden]), .ep-f.is-invalid select, .ep-f.is-invalid textarea'));
  });
  // corporate context changes
  root.addEventListener('ep:change', function (e) {
    var box = e.target;
    if (box.id === 'epCorpCombo') {
      var id = corpId();
      attrValues = null;                                   // saved hierarchy values belonged to the previous corporate
      loadAttributes(id);
      $$('[data-lazy][data-needs-corp]').forEach(function (n) {
        n.epKeep = []; $$('input[type=hidden]', n).forEach(function (h) { h.remove(); });   // so did saved selections
        delete n.dataset.loaded; if (visibleNow(n)) loadLazy(n, true);
      });
      var ob = byId('epOnBehalfCombo'); if (ob && ob.epSet) { ob.epSet('', ''); show(byId('OnBehalfEmailSearch'), ''); }   // that employee belonged to the previous corporate
      var ec = byId('EmployeeCode'); if (ec && ec.value) { ec.dataset.asyncState = ''; asyncCheck(ec); }
    }
  });

  $$('details', root).forEach(function (s) { s.addEventListener('toggle', function () { if (s.open) loadLazyIn(s); }); });

  /* ------------------------------------------ section pill tabs (Template 1) */
  var tabBar = $('.ep-tabs');
  if (tabBar) {
    var tabs = $$('[data-tab]', tabBar), spyLock = 0;
    var setTab = function (id) {
      tabs.forEach(function (a) {
        var on = a.dataset.tab === id;
        a.classList.toggle('is-active', on);
        if (on) {
          a.setAttribute('aria-current', 'true');
          // keep the active pill visible inside the strip without moving the page
          var l = a.offsetLeft - tabBar.offsetLeft, r = l + a.offsetWidth;
          if (l < tabBar.scrollLeft || r > tabBar.scrollLeft + tabBar.clientWidth) tabBar.scrollTo({ left: l - (tabBar.clientWidth - a.offsetWidth) / 2, behavior: 'smooth' });
        } else a.removeAttribute('aria-current');
      });
    };
    tabBar.addEventListener('click', function (e) {
      var a = e.target.closest('[data-tab]'); if (!a) return;
      var sec = byId(a.dataset.tab); if (!sec) return;
      e.preventDefault();
      if (sec.tagName === 'DETAILS') sec.open = true;
      setTab(sec.id);
      pinTo(sec);
    });
    // Sections load some of their content lazily as they come into view, which shifts the page while (and just
    // after) it scrolls. So the clicked section stays "pinned" for a moment: whenever the scroll ends or the form
    // changes size, it is re-aligned under the tabs. Any input from the user releases the pin at once.
    var pinned = null, pinTimer = 0;
    var aligned = function (sec) {
      var off = sec.getBoundingClientRect().top - tabBar.getBoundingClientRect().bottom;
      var atBottom = window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 4;
      return atBottom || (off >= 0 && off <= 24);
    };
    var realign = function () { if (pinned && !aligned(pinned)) pinned.scrollIntoView({ behavior: 'auto', block: 'start' }); };
    var unpin = function () {
      if (!pinned) return;
      var sec = pinned; pinned = null; clearTimeout(pinTimer); spyLock = 0;
      setTab(sec.id);                                  // the next scroll by the user hands over to the spy
    };
    var pinTo = function (sec) {
      pinned = sec; spyLock = Infinity; clearTimeout(pinTimer);
      sec.scrollIntoView({ behavior: 'smooth', block: 'start' });   // scroll-margin-top clears the sticky bars
      pinTimer = setTimeout(function () { realign(); unpin(); }, 2500);
    };
    window.addEventListener('scrollend', function () { if (pinned) realign(); });
    if ('ResizeObserver' in window) new ResizeObserver(function () { if (pinned) realign(); }).observe(form);
    ['wheel', 'touchstart', 'keydown', 'mousedown'].forEach(function (t) { window.addEventListener(t, unpin, { passive: true }); });
    // active tab follows the section at the top of the viewport (below the sticky bars)
    var spy = raf(function () {
      if (Date.now() < spyLock) return;
      var line = tabBar.getBoundingClientRect().bottom + 24, cur = sections[0];
      var shown = sections.filter(function (s) { return !hiddenUp(s) && s.offsetParent; });
      shown.forEach(function (s) { if (s.getBoundingClientRect().top <= line) cur = s; });
      // at the very bottom the last sections can never reach the line: pick the last one
      if (shown.length && window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 4) cur = shown[shown.length - 1];
      if (cur) setTab(cur.id);
    });
    window.addEventListener('scroll', spy, { passive: true });
    window.addEventListener('resize', spy);
    spy();
  }
  // "View" (top right) opens the list of the corporate chosen in the form.
  var viewLink = byId('empViewLink');
  if (viewLink) viewLink.addEventListener('click', function () {
    var u = new URL(viewLink.href, location.href), c = corpId();
    if (c) u.searchParams.set('corp', c); else u.searchParams.delete('corp');
    viewLink.href = u.pathname + u.search;
  });

  window.addEventListener('beforeunload', function (e) {
    if (dirty && !leaving) { saveLocal(); e.preventDefault(); e.returnValue = ''; }
  });

  /* --------------------------------------------------------------- init */
  wire(root);
  $$('.ep-combo').forEach(initCombo);
  // load the corporate list straight away (not on first focus), unless the corporate is fixed
  var corpInput = byId('CorporateSearch');
  if (corpInput && !corpInput.readOnly && D.urlCorporates && byId('epCorpCombo').dataset.combo === 'list') corporates().catch(function () { /* shown when the list opens */ });
  $$('[data-upload]').forEach(initUpload);
  $$('[data-repeat]').forEach(function (h) {
    var initial = h.dataset.initial ? JSON.parse(h.dataset.initial) : [];
    initial.forEach(function (d) { addRow(h.dataset.repeat, d); });
    reindex(h);
  });
  $$('input[type=date][data-date="past"]').forEach(function (d) { if (!d.max) d.max = TODAY; });
  renderDocs();
  if (corpId()) loadAttributes(corpId()); else if (attrHost) loadAttributes('');
  sections.forEach(function (s) { if (s.open) loadLazyIn(s); });
  applyConditions();
  schedule();
  offerRestore();
  idle(function () { countries(); fillDialCodes(); });   // drafts / re-renders may arrive pre-filled
  $$('select[data-dial]').forEach(function (s) { s.addEventListener('focus', fillDialCodes, { once: true }); s.addEventListener('mousedown', fillDialCodes, { once: true }); });
  var serverErrors = D.serverErrors ? JSON.parse(D.serverErrors) : null;
  if (serverErrors && Object.keys(serverErrors).length) focusFirst(applyServerErrors(serverErrors));
  if (D.flash) toast(D.flash, 'ok');   // confirmation carried over from the previous save (TempData)
  setAutosave(EDIT ? 'No changes yet' : D.hasServerDraft === 'true' ? 'Editing saved draft' : 'Not saved yet', '');
})();
