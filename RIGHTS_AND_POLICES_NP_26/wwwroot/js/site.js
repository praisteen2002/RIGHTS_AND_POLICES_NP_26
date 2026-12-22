/*! App shell — theme, sidebar menu, mobile drawer and global search shortcut.
 *  Loaded in <head> without defer so the saved theme and menu state apply before the first paint
 *  (the CSP forbids inline script). Everything that touches the page waits for DOMContentLoaded.
 */
(function () {
  'use strict';
  var root = document.documentElement;
  // The Rights & Policies console's own theme setting (Scripts/rp-app.js), so both screens show the same theme.
  var THEME_KEY = 'rp-theme';

  function read(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }
  function write(k, v) { try { if (v == null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch (e) { /* private mode: not remembered */ } }

  // ---- before first paint
  if (read(THEME_KEY) === 'dark') root.setAttribute('data-theme', 'dark');

  document.addEventListener('DOMContentLoaded', function () {
    var app = document.getElementById('app');
    if (!app) return;

    // ---- theme toggle
    var themeBtn = document.querySelector('[data-toggle-theme]');
    function syncTheme() { if (themeBtn) themeBtn.setAttribute('aria-pressed', root.getAttribute('data-theme') === 'dark' ? 'true' : 'false'); }
    syncTheme();
    if (themeBtn) themeBtn.addEventListener('click', function () {
      var dark = root.getAttribute('data-theme') !== 'dark';
      root.setAttribute('data-theme', dark ? 'dark' : 'light');
      write(THEME_KEY, dark ? 'dark' : 'light');
      syncTheme();
    });

    // (The module's own expandable "Employee Management" menu group is gone: these pages use the Rights & Policies menu, js/rp-nav.js.)

    // ---- mobile drawer
    var opener = document.querySelector('[data-open-sidebar]');
    function setDrawer(open) {
      app.classList.toggle('nav-open', open);
      if (opener) opener.setAttribute('aria-expanded', open ? 'true' : 'false');
      if (open) { var first = document.querySelector('#sidebar a, #sidebar button'); if (first) first.focus(); }
    }
    if (opener) opener.addEventListener('click', function () { setDrawer(true); });
    var scrim = document.querySelector('[data-close-sidebar]');
    if (scrim) scrim.addEventListener('click', function () { setDrawer(false); });
    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape' && app.classList.contains('nav-open')) { setDrawer(false); if (opener) opener.focus(); }
    });
    window.addEventListener('pageshow', function () { setDrawer(false); });

    // ---- dismissible notices ("Draft discarded." etc.)
    document.addEventListener('click', function (e) {
      var btn = e.target.closest && e.target.closest('[data-dismiss-flash]');
      if (!btn) return;
      var box = btn.closest('[data-flash]');
      if (!box) return;
      box.classList.add('is-leaving');
      setTimeout(function () { box.remove(); }, 200);
    });

    // ---- single-key shortcuts, e.g. N = New employee (ignored while typing)
    document.addEventListener('keydown', function (e) {
      if (e.ctrlKey || e.metaKey || e.altKey || e.repeat) return;
      var t = e.target, tag = t && t.tagName;
      if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || (t && t.isContentEditable)) return;
      var link = document.querySelector('[data-shortcut="' + String(e.key).toLowerCase() + '"]');
      if (!link) return;
      e.preventDefault();
      link.click();
    });

    // ---- Ctrl+K / Cmd+K: the shared top bar's search, as in the console (js/rp-nav.js opens it)
    document.addEventListener('keydown', function (e) {
      if (!(e.ctrlKey || e.metaKey) || e.altKey || (e.key !== 'k' && e.key !== 'K')) return;
      var finder = document.querySelector('[data-open-palette]');
      if (!finder) return;
      e.preventDefault();
      finder.click();
    });
  });
})();
