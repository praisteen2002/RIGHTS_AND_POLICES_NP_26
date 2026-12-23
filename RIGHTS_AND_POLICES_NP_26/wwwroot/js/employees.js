/*! Employee directory — progressive enhancement for Views/Employees/Index.
 *  Without JS the page is plain GET forms and links. With JS: search as you type (and on Enter), filters (booking type,
 *  status, with hierarchy) apply at once, in-place paging, one request in flight (older ones are aborted), identical
 *  requests skipped, browser back/forward kept in step with the URL, and the Excel link always carries the current
 *  filters. Server returns Razor-encoded partial HTML.
 */
(function () {
  'use strict';
  var form = document.getElementById('empSearch');
  var host = document.getElementById('empResults');
  if (!form || !host) return;

  var q = form.querySelector('#q'), corp = form.querySelector('#corp'), book = form.querySelector('#book'),
      status = form.querySelector('#fstatus'), hier = form.querySelector('#hier'),
      exportLink = document.getElementById('empExport'), reset = document.getElementById('empReset');
  var exportBase = exportLink ? exportLink.getAttribute('href').split('?')[0] : null;
  var pick = corp && window.CorpPick ? window.CorpPick(corp) : null;   // js/corp-pick.js
  var ctrl = null, current = location.pathname + location.search;
  Array.prototype.forEach.call(form.querySelectorAll('[data-nojs-only]'), function (b) { b.hidden = true; });   // Enter searches

  var auto = false;   // the corporate shown was loaded from the employee found, not chosen by the user
  var FULL_EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s.]{2,}$/;

  function params() {
    var p = new URLSearchParams();
    var anyCorp = auto && FULL_EMAIL.test(q.value.trim());   // a loaded corporate does not limit the next email search
    if (q.value.trim()) p.set('q', q.value.trim());
    if (corp && corp.value && !anyCorp) p.set('corp', corp.value);
    if (book && book.value) p.set('book', book.value);
    if (status && status.value) p.set('status', status.value);
    if (hier && hier.checked) p.set('hier', 'true');
    return p;
  }
  function urlFromForm() {
    var s = params().toString();
    return form.getAttribute('action') + (s ? '?' + s : '');
  }

  // the Excel link and Clear button follow the filters on screen; Excel needs a corporate
  function syncTools() {
    var p = params(), s = p.toString();
    if (exportLink) {
      exportLink.setAttribute('href', exportBase + (s ? '?' + s : ''));
      var noCorp = !!corp && !corp.value;
      exportLink.classList.toggle('is-disabled', noCorp);
      exportLink.setAttribute('aria-disabled', noCorp ? 'true' : 'false');
      exportLink.title = noCorp ? 'Choose a corporate to export its employees' : 'Download every employee matching these filters as an Excel file';
    }
    if (reset) { p.delete('corp'); reset.hidden = !p.toString(); }
  }

  // filters from a URL (paging links, status chips, back/forward)
  function fillForm(u) {
    q.value = u.searchParams.get('q') || '';
    if (corp) corp.value = u.searchParams.get('corp') || '';
    if (book) book.value = u.searchParams.get('book') || '';
    if (status) status.value = u.searchParams.get('status') || '';
    if (hier) hier.checked = u.searchParams.get('hier') === 'true';
    auto = false;
  }

  // "New employee" opens with the corporate picked here (EmployeeProfile/Create?corp=...)
  var newLink = document.getElementById('empNewLink');
  function syncNewLink() {
    if (!newLink || !corp) return;
    var u = new URL(newLink.href, location.href);
    if (corp.value) u.searchParams.set('corp', corp.value); else u.searchParams.delete('corp');
    newLink.href = u.pathname + u.search;
  }

  // Without a corporate only a full email ID can be searched (a login locked to one corporate always has one).
  function syncSearch() {
    if (pick) pick.sync();
    if (corp) q.placeholder = corp.value ? 'Enter email ID, name or employee code' : 'Enter the full email ID';
    syncTools();
  }
  syncSearch();   // also after the browser restored the form (back button)

  // An employee found by email without a corporate: show their corporate in the Corporate box.
  function showFoundCorp() {
    if (!corp) return;
    var head = host.querySelector('[data-found-corp]'), id = head ? head.getAttribute('data-found-corp') : '';
    if (id) { corp.value = id; auto = !!corp.value; }
    else if (auto && !/[?&]corp=/.test(current)) { corp.value = ''; auto = false; }   // the next email was not found
    else return;
    syncNewLink(); syncSearch();
  }
  showFoundCorp();

  function load(url, push) {
    syncNewLink();
    syncSearch();
    if (url === current) return;                        // nothing changed: no request
    if (ctrl) ctrl.abort();                                // only the latest search matters
    ctrl = new AbortController();
    host.setAttribute('aria-busy', 'true'); host.classList.add('is-loading');
    fetch(url, { credentials: 'same-origin', headers: { 'X-Requested-With': 'XMLHttpRequest' }, signal: ctrl.signal })
      .then(function (r) {
        if (r.status === 401) { location.href = url; throw { handled: true }; }   // session ended: full navigation reaches the login
        if (!r.ok) throw { status: r.status };
        return r.text();
      })
      .then(function (html) {
        host.innerHTML = html;                             // server-rendered + HTML-encoded by Razor
        current = url;
        history[push ? 'pushState' : 'replaceState'](null, '', url);
        showFoundCorp();
      })
      .catch(function (e) {
        if ((e && e.name === 'AbortError') || (e && e.handled)) return;
        host.textContent = '';
        var p = document.createElement('p'); p.className = 'app-error';
        p.textContent = e && e.status === 429 ? 'Too many searches in a short time. Wait a moment, then try again. ' : 'Could not load employees. ';
        var b = document.createElement('button'); b.type = 'button'; b.className = 'app-btn app-btn-sm'; b.textContent = 'Retry';
        b.addEventListener('click', function () { current = null; load(url, false); });
        p.appendChild(b); host.appendChild(p);
      })
      .then(function () { host.removeAttribute('aria-busy'); host.classList.remove('is-loading'); });
  }

  // Emptying the box shows the whole list again. Filters apply at once.
  // Search as you type (short pause first). Without a corporate only a complete email ID can be found, so a
  // half-typed one waits; with a corporate any start of an email, name or code filters at once.
  var timer;
  q.addEventListener('input', function () {
    clearTimeout(timer);
    var v = q.value.trim();
    if (v && corp && !corp.value && !FULL_EMAIL.test(v)) return;
    timer = setTimeout(function () { load(urlFromForm(), false); }, v ? 350 : 0);
  });
  if (corp) corp.addEventListener('change', function () {
    clearTimeout(timer);
    auto = false;
    if (!corp.value && q.value.indexOf('@') < 0) q.value = '';   // a name or code cannot be searched without a corporate
    load(urlFromForm(), false);
  });
  [book, status, hier].forEach(function (el) { if (el) el.addEventListener('change', function () { load(urlFromForm(), false); }); });
  form.addEventListener('submit', function (e) { e.preventDefault(); clearTimeout(timer); load(urlFromForm(), false); });
  if (reset) reset.addEventListener('click', function (e) {
    e.preventDefault();
    q.value = ''; if (book) book.value = ''; if (status) status.value = ''; if (hier) hier.checked = false;
    load(urlFromForm(), true); q.focus();
  });

  // paging / status chips / clear-filter links inside the results (one delegated listener; results are replaced wholesale)
  host.addEventListener('click', function (e) {
    var a = e.target.closest('a[data-page]');
    if (!a || e.ctrlKey || e.metaKey || e.shiftKey || e.button !== 0) return;
    e.preventDefault();
    var u = new URL(a.href, location.href);
    fillForm(u);
    load(u.pathname + u.search, true);
    form.scrollIntoView({ block: 'start' });
  });

  window.addEventListener('popstate', function () {
    var u = new URL(location.href);
    fillForm(u);
    load(u.pathname + u.search, false);
  });

  // Excel: needs a corporate; a large corporate takes a while to prepare — say so and block double clicks for a moment
  if (exportLink) exportLink.addEventListener('click', function (e) {
    if (exportLink.classList.contains('is-disabled')) { e.preventDefault(); if (pick && pick.focus) pick.focus(); else if (corp) corp.focus(); return; }
    if (exportLink.classList.contains('is-busy')) { e.preventDefault(); return; }
    var label = exportLink.querySelector('span'), text = label.textContent;
    exportLink.classList.add('is-busy'); label.textContent = 'Preparing Excel…';
    setTimeout(function () { exportLink.classList.remove('is-busy'); label.textContent = text; }, 8000);
  });

  // "/" jumps to search (unless already typing somewhere)
  document.addEventListener('keydown', function (e) {
    if (e.key !== '/' || e.ctrlKey || e.metaKey || e.altKey) return;
    var t = e.target; if (t && (t.isContentEditable || /^(INPUT|SELECT|TEXTAREA)$/.test(t.tagName))) return;
    e.preventDefault();
    q.focus(); q.select();
  });

  // confirmation for Inactivate / Activate / Delete and discard draft, without inline script
  // (the row forms post and come back to the same list: their returnUrl is rendered with the current filters and page)
  document.addEventListener('submit', function (e) {
    var f = e.target, msg = f.getAttribute && f.getAttribute('data-confirm');
    if (msg && !window.confirm(msg)) e.preventDefault();
  });
})();
