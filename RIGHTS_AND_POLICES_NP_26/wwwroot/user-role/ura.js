/*! Employee Role Access — ura.js (Views/UserRoleAccess/Index.cshtml)
 *  Create / edit a role in a dialog: name, status, remarks and, per screen, an On / Off switch (on = access "F").
 *  A module switch turns every screen of that module on or off. Saved as JSON to UserRoleAccess/Save.
 *  No inline script or style (strict CSP).
 */
(function () {
  'use strict';
  var cfg = JSON.parse(document.getElementById('uraData').textContent);
  var dlg = document.getElementById('uraDialog'), form = document.getElementById('uraForm');
  if (!dlg || !form) return;

  function $$(s, c) { return Array.prototype.slice.call((c || document).querySelectorAll(s)); }
  function screens() { return $$('[data-screen]', form); }
  function token() { return form.querySelector('input[name="__RequestVerificationToken"]').value; }
  var dirty = false, busy = false;

  /* ----------------------------------------------------------- screen rows */
  function setScreen(li, on) {
    li.querySelector('[data-ura-on]').checked = on;
    li.querySelector('.ura-onoff').textContent = on ? 'On' : 'Off';
    li.classList.toggle('is-on', on);
  }

  function refresh() {
    var total = 0;
    $$('[data-module]', form).forEach(function (m) {
      var rows = $$('[data-screen]', m), on = rows.filter(function (li) { return li.querySelector('[data-ura-on]').checked; }).length;
      total += on;
      var sw = m.querySelector('[data-ura-module]');
      sw.checked = on > 0 && on === rows.length; sw.indeterminate = on > 0 && on < rows.length;
      m.querySelector('[data-ura-count]').textContent = on === 0 ? 'No screens' : on === rows.length ? 'All ' + on + ' screens' : on + ' of ' + rows.length + ' screens';
      m.classList.toggle('has-on', on > 0);
    });
    form.querySelector('[data-ura-total]').textContent = total === 0 ? 'No screens yet' : total + (total === 1 ? ' screen on' : ' screens on');
  }

  function find() {
    var q = (form.querySelector('[data-ura-find]').value || '').trim().toLowerCase(), any = false;
    $$('[data-module]', form).forEach(function (m) {
      var shown = 0;
      $$('[data-screen]', m).forEach(function (li) { var hit = !q || li.dataset.name.indexOf(q) >= 0; li.hidden = !hit; if (hit) shown++; });
      $$('[data-section]', m).forEach(function (h) {            // a heading shows when a screen under it does
        var n = h.nextElementSibling, has = false;
        while (n && !n.hasAttribute('data-section')) { if (!n.hidden) has = true; n = n.nextElementSibling; }
        h.hidden = !has;
      });
      m.hidden = shown === 0; if (shown) any = true;
    });
    form.querySelector('[data-ura-nomatch]').hidden = any;
  }

  /* ----------------------------------------------------------- dialog */
  function errors(raw) {
    var map = null;                                           // the server's JSON may camel-case the keys: Name / name
    if (raw) { map = {}; Object.keys(raw).forEach(function (k) { map[k.charAt(0).toUpperCase() + k.slice(1)] = raw[k]; }); }
    $$('[data-err]', form).forEach(function (e) { e.textContent = (map && map[e.dataset.err]) || ''; });
    var name = form.elements.name; name.setAttribute('aria-invalid', map && map.Name ? 'true' : 'false');
    return map;
  }
  function alertMsg(text) { var a = form.querySelector('[data-ura-alert]'); a.textContent = text || ''; a.hidden = !text; }
  function status() { form.querySelector('[data-ura-status-text]').textContent = form.elements.active.checked ? 'On' : 'Off'; }

  function fill(role) {
    form.elements.id.value = role ? role.id : '';
    form.elements.version.value = role ? role.version : '';
    form.elements.name.value = role ? role.name : '';
    form.elements.remarks.value = role && role.remarks ? role.remarks : '';
    form.elements.active.checked = role ? role.active : true;
    var rights = {}; (role ? role.rights : []).forEach(function (r) { rights[r.screen] = true; });   // any saved access (F, or an older V) is On
    screens().forEach(function (li) { setScreen(li, !!rights[li.dataset.screen]); });
    form.querySelector('[data-ura-find]').value = ''; find();
    document.getElementById('uraDialogTitle').textContent = role ? 'Edit role' : 'Create role';
    form.querySelector('[data-ura-submit]').textContent = role ? 'Save changes' : 'Create role';
    errors(null); alertMsg(''); status(); refresh(); dirty = false;
  }

  function open(role) { fill(role); dlg.showModal(); form.elements.name.focus(); }
  function close() {
    if (dirty && !window.confirm('Close without saving your changes?')) return;
    dlg.close();
  }

  document.addEventListener('click', function (e) {
    var t = e.target.closest ? e.target : e.target.parentElement;
    if (t.closest('[data-ura-create]')) { open(null); return; }
    var edit = t.closest('[data-ura-edit]');
    if (edit) {
      edit.disabled = true;
      fetch(cfg.roleUrl + '?id=' + encodeURIComponent(edit.dataset.uraEdit), { credentials: 'same-origin', headers: { 'X-Requested-With': 'XMLHttpRequest' } })
        .then(function (r) { return r.json(); })
        .then(function (d) { if (d.ok) open(d); else { window.alert(d.message); window.location.reload(); } })
        .catch(function () { window.alert('The role could not be opened. Check your connection and try again.'); })
        .then(function () { edit.disabled = false; });
      return;
    }
    if (!dlg.open) return;
    if (t.closest('[data-ura-close]')) { close(); return; }
    var every = t.closest('[data-ura-every]');
    if (every) { screens().filter(function (li) { return !li.hidden; }).forEach(function (li) { setScreen(li, every.dataset.uraEvery === 'on'); }); refresh(); dirty = true; return; }
    if (t.closest('[data-ura-clear]')) {
      var id = form.elements.id.value, ver = form.elements.version.value;
      fill(null); form.elements.id.value = id; form.elements.version.value = ver;      // an edited role stays the same role
      if (id) { document.getElementById('uraDialogTitle').textContent = 'Edit role'; form.querySelector('[data-ura-submit]').textContent = 'Save changes'; }
      dirty = true; form.elements.name.focus();
    }
  });

  dlg.addEventListener('click', function (e) { if (e.target === dlg) close(); });            // the backdrop
  dlg.addEventListener('cancel', function (e) { e.preventDefault(); close(); });             // Esc

  form.addEventListener('change', function (e) {
    var t = e.target; dirty = true;
    if (t.matches('[data-ura-on]')) setScreen(t.closest('[data-screen]'), t.checked);
    else if (t.matches('[data-ura-module]')) $$('[data-screen]', t.closest('[data-module]')).forEach(function (li) { setScreen(li, t.checked); });
    else if (t.name === 'active') status();
    refresh();
  });
  form.addEventListener('input', function (e) {
    dirty = true;
    if (e.target.matches('[data-ura-find]')) find();
    if (e.target.name === 'name' || e.target.name === 'remarks') errors(null);
  });
  form.addEventListener('keydown', function (e) { if (e.key === 'Enter' && e.target.matches('[data-ura-find]')) e.preventDefault(); });

  /* ----------------------------------------------------------- save */
  form.addEventListener('submit', function (e) {
    e.preventDefault();
    if (busy) return;
    var name = form.elements.name.value.trim();
    if (!name) { errors({ Name: 'Enter the role name.' }); form.elements.name.focus(); return; }
    var body = {
      id: form.elements.id.value || null, version: form.elements.version.value || null,
      name: name, isActive: form.elements.active.checked, remarks: form.elements.remarks.value.trim() || null,
      rights: screens().filter(function (li) { return li.querySelector('[data-ura-on]').checked; })
        .map(function (li) { return { screen: li.dataset.screen, access: 'F' }; })
    };
    var btn = form.querySelector('[data-ura-submit]'), label = btn.textContent;
    busy = true; btn.disabled = true; btn.textContent = 'Saving…'; alertMsg('');
    fetch(cfg.saveUrl, {
      method: 'POST', credentials: 'same-origin',
      headers: { 'Content-Type': 'application/json', 'X-Requested-With': 'XMLHttpRequest', 'RequestVerificationToken': token() },
      body: JSON.stringify(body)
    })
      .then(function (r) { return r.json().catch(function () { return { ok: false, message: 'The role could not be saved. Reload the page and try again.' }; }); })
      .then(function (d) {
        if (d.ok) { dirty = false; window.location.href = d.redirectUrl; return; }
        var map = errors(d.errors); alertMsg(map ? '' : d.message);
        if (map && map.Name) form.elements.name.focus();
      })
      .catch(function () { alertMsg('The role could not be saved. Check your connection and try again.'); })
      .then(function () { busy = false; btn.disabled = false; btn.textContent = label; });
  });

  /* ----------------------------------------------------------- list: confirm delete */
  document.addEventListener('submit', function (e) {
    var msg = e.target.getAttribute && e.target.getAttribute('data-confirm');
    if (msg && !window.confirm(msg)) e.preventDefault();
  });
})();
