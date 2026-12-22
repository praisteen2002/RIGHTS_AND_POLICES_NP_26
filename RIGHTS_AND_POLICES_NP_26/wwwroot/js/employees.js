/*! Employee directory — progressive enhancement for Views/Employees/Index.
 *  Without JS the page is plain GET forms and links. With JS: search on the button or Enter,
 *  in-place paging, one request in flight (older ones are aborted), identical requests skipped,
 *  browser back/forward kept in step with the URL. Server returns Razor-encoded partial HTML.
 */
(function () {
  'use strict';
  var form = document.getElementById('empSearch');
  var host = document.getElementById('empResults');
  if (!form || !host) return;

  var q = form.querySelector('#q'), corp = form.querySelector('#corp');
  var pick = corp && window.CorpPick ? window.CorpPick(corp) : null;   // js/corp-pick.js
  var ctrl = null, current = location.pathname + location.search;

  var auto = false;   // the corporate shown was loaded from the employee found, not chosen by the user
  var FULL_EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s.]{2,}$/;

  function urlFromForm() {
    var p = new URLSearchParams();
    var anyCorp = auto && FULL_EMAIL.test(q.value.trim());   // a loaded corporate does not limit the next email search
    if (q.value.trim()) p.set('q', q.value.trim());
    if (corp && corp.value && !anyCorp) p.set('corp', corp.value);
    var s = p.toString();
    return form.getAttribute('action') + (s ? '?' + s : '');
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

  // Search runs on the Search button or Enter; emptying the box shows the whole list again.
  q.addEventListener('input', function () { if (!q.value.trim()) load(urlFromForm(), false); });
  if (corp) corp.addEventListener('change', function () {
    auto = false;
    if (!corp.value && q.value.indexOf('@') < 0) q.value = '';   // a name or code cannot be searched without a corporate
    load(urlFromForm(), false);
  });
  form.addEventListener('submit', function (e) { e.preventDefault(); load(urlFromForm(), false); });

  // paging / clear-filter links inside the results (one delegated listener; results are replaced wholesale)
  host.addEventListener('click', function (e) {
    var a = e.target.closest('a[data-page]');
    if (!a || e.ctrlKey || e.metaKey || e.shiftKey || e.button !== 0) return;
    e.preventDefault();
    var u = new URL(a.href, location.href);
    if (!u.searchParams.has('q')) q.value = '';
    if (corp && !u.searchParams.has('corp')) corp.value = '';
    load(u.pathname + u.search, true);
    form.scrollIntoView({ block: 'start' });
  });

  window.addEventListener('popstate', function () {
    var u = new URL(location.href);
    q.value = u.searchParams.get('q') || '';
    if (corp) corp.value = u.searchParams.get('corp') || '';
    auto = false;
    load(u.pathname + u.search, false);
  });

  // "/" jumps to search (unless already typing somewhere)
  document.addEventListener('keydown', function (e) {
    if (e.key !== '/' || e.ctrlKey || e.metaKey || e.altKey) return;
    var t = e.target; if (t && (t.isContentEditable || /^(INPUT|SELECT|TEXTAREA)$/.test(t.tagName))) return;
    e.preventDefault();
    q.focus(); q.select();
  });

  // Reset button of a row: only a message until employees have a login password.
  var rdlg = document.getElementById('empResetDlg');
  if (rdlg) {
    host.addEventListener('click', function (e) {
      var b = e.target.closest('[data-emp-reset]');
      if (!b) return;
      rdlg.querySelector('[data-name]').textContent = b.getAttribute('data-emp-reset');
      rdlg.showModal();
    });
    rdlg.addEventListener('click', function (e) { if (e.target === rdlg || e.target.closest('[data-close]')) rdlg.close(); });
  }

  // Action button of a row: Active / Inactive / Blocked in one dialog; saving returns to the same list.
  var dlg = document.getElementById('empStatusDlg');
  if (dlg) {
    var sf = dlg.querySelector('form');
    host.addEventListener('click', function (e) {
      var b = e.target.closest('[data-emp-status]');
      if (!b) return;
      var u = new URL(current, location.href);
      dlg.querySelector('[data-name]').textContent = b.getAttribute('data-emp-name');
      sf.elements.id.value = b.getAttribute('data-emp-id');
      ['q', 'corp', 'page'].forEach(function (n) { sf.elements[n].value = u.searchParams.get(n) || ''; });
      sf.elements.status.value = b.getAttribute('data-emp-status');
      dlg.showModal();
    });
    dlg.addEventListener('click', function (e) { if (e.target === dlg || e.target.closest('[data-close]')) dlg.close(); });
  }

  // confirmation for destructive buttons (e.g. discard draft) without inline script
  document.addEventListener('submit', function (e) {
    var f = e.target, msg = f.getAttribute && f.getAttribute('data-confirm');
    if (msg && !window.confirm(msg)) e.preventDefault();
  });
})();
