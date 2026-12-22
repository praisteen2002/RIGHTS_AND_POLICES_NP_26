/* The Rights & Policies menu on the Employee Management pages.
   Scripts/rp-app.js keeps its rendered menu in localStorage ("rp-nav") each time it draws it; this shows that same menu here,
   so its Master Menu modules, order and counts match the console. Its "#/..." links point back to the console ("/#/...");
   Employees opens the Create page and is marked on every employee page. Without a saved menu the layout's own short menu stays. */
(function () {
    'use strict';
    // The shared top bar's search (and Ctrl+K, js/site.js): the console's search palette. It lives in the console, so open the
    // console and ask it (one-time sessionStorage flag, read by Scripts/rp-app.js) to open the palette once it has loaded.
    var finder = document.querySelector('[data-open-palette]');
    if (finder) finder.addEventListener('click', function () {
        try { sessionStorage.setItem('rp-open-palette', '1'); } catch (e) { /* private mode: the console just opens */ }
        location.href = '/';
    });

    var nav = document.querySelector('[data-rp-nav]');
    if (!nav) return;

    var saved = null;
    try { saved = JSON.parse(localStorage.getItem('rp-nav') || 'null'); } catch (e) { saved = null; }
    if (saved && typeof saved.html === 'string' && saved.html.indexOf('nav-item') >= 0) {
        var t = document.createElement('template');
        t.innerHTML = saved.html;                          // parsed only: scripts in a template never run
        t.content.querySelectorAll('script, iframe, object, embed').forEach(function (el) { el.remove(); });
        t.content.querySelectorAll('*').forEach(function (el) {
            Array.prototype.slice.call(el.attributes).forEach(function (a) {
                if (/^on/i.test(a.name) || (a.name === 'href' && /^\s*javascript:/i.test(a.value))) el.removeAttribute(a.name);
            });
        });
        nav.replaceChildren(t.content);
    }

    var path = location.pathname.toLowerCase();
    var isEmployees = path.indexOf('/employees') === 0 || path.indexOf('/employeeprofile') === 0;
    nav.querySelectorAll('a.nav-item').forEach(function (a) {
        var href = a.getAttribute('href') || '';
        if (href.charAt(0) === '#') a.setAttribute('href', '/' + href);   // a console screen: open it in the console
        var key = href.toLowerCase();
        if (key === '/employees') { key = '/employeeprofile/create'; a.setAttribute('href', '/EmployeeProfile/Create'); }   // a menu saved before Employees opened Create
        if (key === '/userroleaccess' && a.lastElementChild) a.lastElementChild.textContent = 'Employee Role Access';   // a menu saved under its old name
        var on = (key === '/employeeprofile/create' && isEmployees) || (key === '/userroleaccess' && path.indexOf(key) === 0) ||
            (key.indexOf('/employeeoperations/') === 0 && path.indexOf('/employeeoperations/') === 0);   // Employee Operations: all four tab pages
        a.classList.toggle('active', on);
        if (on) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current');
    });
})();
