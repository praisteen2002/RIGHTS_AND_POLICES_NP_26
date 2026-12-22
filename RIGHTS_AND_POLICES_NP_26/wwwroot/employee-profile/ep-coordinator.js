/*! Employee Profile Studio — ep-coordinator.js
 *  Travel co-ordinator and API user → "Assign corporate" (Views/EmployeeProfile/_CoordinatorScope.cshtml, once per type):
 *    Groups      multi-select dropdown
 *    Corporates  multi-select dropdown, only the corporates of the chosen groups; disabled until a group is chosen
 *  Only corporates are posted (name="AssignedCorporates" / "ApiCorporates"); each picker works on its own .ep-cs. A corporate of an unchosen group is unticked and disabled,
 *  so it is never posted. Choosing a group ticks all its corporates (untick single ones after). When the list loads
 *  with saved corporates ticked (Edit, restored draft) their groups are ticked to match.
 *  ep.js loads the partial and fires "ep:lazyloaded" on its container; no inline script (strict CSP).
 */
(function () {
  'use strict';

  function $$(s, c) { return Array.prototype.slice.call((c || document).querySelectorAll(s)); }
  function boxes(scope, kind) { return $$('input[data-cs="' + kind + '"]', scope); }
  function live(list) { return list.filter(function (b) { return !b.disabled; }); }
  function fire(el) { if (el) el.dispatchEvent(new Event('change', { bubbles: true })); }   // ep.js: unsaved-changes banner

  /* ------------------------------------------------------------ state → screen */
  function refresh(scope) {
    var chosen = {}; boxes(scope, 'group').forEach(function (g) { if (g.checked) chosen[g.value] = 1; });
    boxes(scope, 'corp').forEach(function (c) {
      var on = !!chosen[c.closest('.ep-ms-opt').dataset.group];
      c.closest('.ep-ms-opt').hidden = !on; c.disabled = !on; if (!on) c.checked = false;
    });
    $$('.ep-ms-head', scope).forEach(function (h) { h.hidden = !chosen[h.dataset.group]; });

    $$('.ep-ms', scope).forEach(function (ms) {
      var kind = ms.dataset.ms, all = live(boxes(ms, kind)), on = all.filter(function (b) { return b.checked; });
      var btn = ms.querySelector('.ep-ms-btn'), val = ms.querySelector('[data-ms-value]'), badge = ms.querySelector('[data-ms-badge]');
      var usable = all.length > 0;
      btn.disabled = !usable; if (!usable) close(ms);
      val.classList.toggle('is-placeholder', !on.length);
      val.textContent = on.length ? on.map(function (b) { return b.dataset.label; }).join(', ')
                                  : (!usable && val.dataset.placeholderOff) || val.dataset.placeholder;
      badge.hidden = on.length < 2; badge.textContent = on.length + ' / ' + all.length;
      filter(ms);
    });

    var summary = scope.parentNode && scope.parentNode.querySelector('[data-cs-summary]');
    if (summary) {
      var n = live(boxes(scope, 'corp')).filter(function (c) { return c.checked; }).length;
      summary.textContent = n ? n + (n === 1 ? ' corporate' : ' corporates') + ' assigned.' : 'No corporate assigned yet.';
    }
  }

  /* search box: hides options (and empty group headings) that do not match */
  function filter(ms) {
    var q = (ms.querySelector('[data-ms-search]').value || '').trim().toLowerCase(), any = false;
    $$('.ep-ms-opt', ms).forEach(function (o) {
      var box = o.querySelector('input'); if (box.disabled) return;               // not offered at all
      var hit = !q || o.textContent.toLowerCase().indexOf(q) >= 0;
      o.classList.toggle('is-filtered', !hit); if (hit) any = true;
    });
    $$('.ep-ms-head', ms).forEach(function (h) {
      if (h.hidden) return;
      var shown = $$('.ep-ms-opt[data-group="' + h.dataset.group + '"]', ms).some(function (o) { return !o.hidden && !o.classList.contains('is-filtered'); });
      h.classList.toggle('is-filtered', !shown);
    });
    var none = ms.querySelector('[data-ms-nomatch]'); if (none) none.hidden = any || !q;
  }

  /* saved corporates arrive ticked: tick their groups so they stay offered */
  function restore(scope) {
    var saved = boxes(scope, 'corp').filter(function (c) { return c.checked; }).map(function (c) { return c.value; });
    var groups = {};
    boxes(scope, 'corp').forEach(function (c) { if (c.checked) groups[c.closest('.ep-ms-opt').dataset.group] = 1; });
    boxes(scope, 'group').forEach(function (g) { g.checked = !!groups[g.value]; });
    refresh(scope);
    var keep = {}; saved.forEach(function (v) { keep[v] = 1; });
    live(boxes(scope, 'corp')).forEach(function (c) { c.checked = !!keep[c.value]; });
    refresh(scope);
  }

  /* --------------------------------------------------------------- dropdown */
  function open(ms) {
    $$('.ep-ms.is-open').forEach(function (o) { if (o !== ms) close(o); });
    ms.classList.add('is-open'); ms.querySelector('[data-ms-pop]').hidden = false;
    ms.querySelector('.ep-ms-btn').setAttribute('aria-expanded', 'true');
    var s = ms.querySelector('[data-ms-search]'); s.value = ''; filter(ms); s.focus();
  }
  function close(ms, focusBtn) {
    if (!ms.classList.contains('is-open')) return;
    ms.classList.remove('is-open'); ms.querySelector('[data-ms-pop]').hidden = true;
    var b = ms.querySelector('.ep-ms-btn'); b.setAttribute('aria-expanded', 'false'); if (focusBtn) b.focus();
  }

  function setAll(ms, on) {
    var scope = ms.closest('.ep-cs'), kind = ms.dataset.ms;
    var shown = live(boxes(ms, kind)).filter(function (b) { return !b.closest('.ep-ms-opt').classList.contains('is-filtered'); });
    shown.forEach(function (b) { b.checked = on; });
    if (kind === 'group') {
      var before = {}; live(boxes(scope, 'corp')).forEach(function (c) { before[c.value] = 1; });
      refresh(scope);
      if (on) live(boxes(scope, 'corp')).forEach(function (c) { if (!before[c.value]) c.checked = true; });
    }
    refresh(scope); fire(shown[0]);
  }

  document.addEventListener('click', function (e) {
    var t = e.target;
    var btn = t.closest && t.closest('.ep-ms-btn');
    if (btn) { var ms = btn.closest('.ep-ms'); if (ms.classList.contains('is-open')) close(ms); else open(ms); return; }
    var all = t.closest && t.closest('[data-ms-all]'); if (all) { setAll(all.closest('.ep-ms'), true); return; }
    var none = t.closest && t.closest('[data-ms-none]'); if (none) { setAll(none.closest('.ep-ms'), false); return; }
    if (!(t.closest && t.closest('.ep-ms'))) $$('.ep-ms.is-open').forEach(function (o) { close(o); });   // click outside
  });

  document.addEventListener('change', function (e) {
    var t = e.target; if (!t.matches || !t.matches('input[data-cs]')) return;
    var scope = t.closest('.ep-cs'); if (!scope) return;
    if (t.dataset.cs === 'group') {
      var before = {}; live(boxes(scope, 'corp')).forEach(function (c) { before[c.value] = 1; });
      refresh(scope);
      if (t.checked)    // a newly chosen group brings all its corporates ticked
        live(boxes(scope, 'corp')).forEach(function (c) { if (!before[c.value] && c.closest('.ep-ms-opt').dataset.group === t.value) c.checked = true; });
    }
    refresh(scope);
  });

  document.addEventListener('input', function (e) {
    if (e.target.matches && e.target.matches('[data-ms-search]')) filter(e.target.closest('.ep-ms'));
  });

  document.addEventListener('keydown', function (e) {
    var ms = e.target.closest && e.target.closest('.ep-ms'); if (!ms) return;
    if (e.key === 'Escape' && ms.classList.contains('is-open')) { e.preventDefault(); close(ms, true); }
    else if (e.key === 'Enter' && e.target.matches('[data-ms-search]')) e.preventDefault();       // never submits the form
    else if (e.key === 'ArrowDown' && e.target.matches('.ep-ms-btn') && !ms.classList.contains('is-open')) { e.preventDefault(); open(ms); }
  });

  document.addEventListener('ep:lazyloaded', function (e) {
    var scope = e.target.querySelector && e.target.querySelector('.ep-cs');
    if (scope) restore(scope);
  });
})();
