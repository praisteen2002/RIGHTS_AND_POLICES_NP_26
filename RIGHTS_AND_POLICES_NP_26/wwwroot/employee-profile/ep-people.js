/*! Employee profile — shared employee search (Actions & approvals, Email notifications).
 *  Reuses the Employees page search (same results and access rules: only corporates the user may manage).
 *  TODO(backend): switch to a JSON employee-search endpoint when one exists; this reads the results table.
 */
(function () {
  'use strict';
  var root = document.getElementById('ep');
  if (!root) return;
  var URL_PEOPLE = root.dataset.urlPeople;

  function readRow(tr) {
    var a = tr.querySelector('a[href*="/Edit/"]'), m = a ? /\/Edit\/(\d+)/.exec(a.getAttribute('href')) : null;
    var nm = tr.querySelector('.app-person-text strong'), em = tr.querySelector('.app-person-text .app-muted'), cd = tr.querySelector('td[data-label="Code"] code');
    return { id: m ? m[1] : '', name: nm ? nm.textContent.trim() : '', email: em ? em.textContent.trim() : '', code: cd ? cd.textContent.trim() : '' };
  }
  function query(term, corp, signal) {
    var url = URL_PEOPLE + '?q=' + encodeURIComponent(term) + (corp ? '&corp=' + encodeURIComponent(corp) : '');
    return fetch(url, { credentials: 'same-origin', headers: { 'X-Requested-With': 'XMLHttpRequest' }, signal: signal })
      .then(function (r) { if (!r.ok) throw r; return r.text(); })
      .then(function (html) {
        var doc = new DOMParser().parseFromString(html, 'text/html');
        return Array.prototype.map.call(doc.querySelectorAll('tbody tr'), readRow).filter(function (e) { return e.name; });
      });
  }

  window.EpPeople = {
    MIN_TERM: 2,
    /** Up to 8 employees matching name, employee code or email; optionally only one corporate's. */
    search: function (term, corp, signal) { return query(term, corp, signal).then(function (l) { return l.slice(0, 8); }); },
    /** The employee with exactly this email, or null. */
    byEmail: function (email) {
      var e = String(email || '').toLowerCase();
      return query(e).then(function (l) { return l.filter(function (p) { return p.email.toLowerCase() === e; })[0] || null; });
    },
    same: function (a, b) { return !!a && !!b && ((a.id && a.id === b.id) || (a.email && b.email && a.email.toLowerCase() === b.email.toLowerCase())); },
    /** True for the employee whose profile is open (an employee is never their own approver or recipient). */
    isSelf: function (p) {
      var me = String(root.dataset.employeeId || ''), mail = document.getElementById('Email');
      return (!!me && p.id === me) || (!!mail && !!mail.value.trim() && p.email.toLowerCase() === mail.value.trim().toLowerCase());
    },
    initials: function (n) { return (String(n || '?').replace(/[^A-Za-z ]/g, ' ').trim().split(/\s+/).slice(0, 2).map(function (w) { return w.charAt(0); }).join('') || '?').toUpperCase(); }
  };
})();
