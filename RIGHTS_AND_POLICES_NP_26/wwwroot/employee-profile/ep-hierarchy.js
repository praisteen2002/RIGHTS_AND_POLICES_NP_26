/* =====================================================================================
   Corporate dropdown + corporate-based hierarchy dropdowns (vanilla JS, no dependencies).
   NOT referenced by any page yet. The existing screen (ep.js, loadAttributes) already renders
   hierarchy fields from a { fields: [...] } response; this file is the stand-alone version that
   reads P_FETCH_EMP_CORPORATES / P_FETCH_EMP_CORPORATE_LEVELS output directly.

   Markup it expects:
     <select id="corpSelect"></select>
     <div id="hierBox" hidden>
       <h3>Corporate hierarchy</h3>
       <div id="hierFields"></div>
     </div>

   Usage:
     var h = EpHierarchy.init({
       corporateSelect: document.getElementById('corpSelect'),
       box: document.getElementById('hierBox'),
       host: document.getElementById('hierFields'),
       urls: { corporates: '/EmployeeProfile/HierarchyCorporates',     // TODO: endpoints to add (GET ?q=)
               levels: '/EmployeeProfile/HierarchyLevels' },           //       (GET ?corporateId=)
       saved: { corporateId: 'AA04C00002', values: { 'AA04000003': 'AA04000001' } }   // Edit mode (optional)
     });
     h.getSelections();   // -> { corporateId: 'AA04C00002', values: { levelMasterId: valueId, ... } }

   Response shapes:
     corporates: { items: [ { corporateId, corporateName } ] }
     levels:     { corporateId, levels: [ { levelMasterId, levelName, displayOrder, isCostCenter,
                                            values: [ { id, code, name } ] } ] }
   ===================================================================================== */
(function (global) {
  'use strict';

  function el(tag, cls, text) {
    var n = document.createElement(tag);
    if (cls) n.className = cls;
    if (text != null) n.textContent = text;     // always textContent: names come from the database
    return n;
  }

  function getJson(url, params) {
    var q = Object.keys(params || {}).filter(function (k) { return params[k] != null && params[k] !== ''; })
      .map(function (k) { return encodeURIComponent(k) + '=' + encodeURIComponent(params[k]); }).join('&');
    return fetch(url + (q ? '?' + q : ''), { headers: { Accept: 'application/json' }, credentials: 'same-origin' })
      .then(function (r) { if (!r.ok) throw new Error('HTTP ' + r.status); return r.json(); });
  }

  function init(opt) {
    var corp = opt.corporateSelect, box = opt.box, host = opt.host;
    var saved = opt.saved || {};
    var savedValues = saved.values || null;      // only for the corporate the record was saved with
    var request = 0;                              // guards against a slow response for a previous corporate

    // 1. Corporate dropdown first; hierarchy stays hidden until a corporate is chosen.
    box.hidden = true;
    corp.disabled = true;
    corp.appendChild(new Option('Loading corporates…', ''));
    getJson(opt.urls.corporates).then(function (r) {
      corp.textContent = '';
      corp.appendChild(new Option('Select corporate', ''));
      (r.items || []).forEach(function (c) { corp.appendChild(new Option(c.corporateName + ' (' + c.corporateId + ')', c.corporateId)); });
      corp.disabled = false;
      if (saved.corporateId) { corp.value = saved.corporateId; if (corp.value) load(corp.value); }
    }).catch(function () {
      corp.textContent = '';
      corp.appendChild(new Option('Could not load corporates', ''));
    });

    // 2. Changing the corporate clears and re-renders the hierarchy fields.
    corp.addEventListener('change', function () {
      if (corp.value !== saved.corporateId) savedValues = null;   // saved values belong to the old corporate
      load(corp.value);
    });

    function load(corporateId) {
      var mine = ++request;
      host.textContent = '';
      box.hidden = !corporateId;
      if (!corporateId) return;
      host.appendChild(el('p', 'hier-status', 'Loading hierarchy…'));
      getJson(opt.urls.levels, { corporateId: corporateId }).then(function (r) {
        if (mine !== request) return;           // the user has since picked another corporate
        render(r.levels || []);
      }).catch(function () {
        if (mine !== request) return;
        host.textContent = '';
        var p = el('p', 'hier-status hier-error', 'Could not load hierarchy fields. ');
        var retry = el('button', null, 'Retry'); retry.type = 'button';
        retry.addEventListener('click', function () { load(corporateId); });
        p.appendChild(retry); host.appendChild(p);
      });
    }

    // 3. One dropdown per mapped level, in display order.
    function render(levels) {
      host.textContent = '';
      if (!levels.length) { host.appendChild(el('p', 'hier-status', 'No hierarchy is mapped to this corporate.')); return; }
      levels.slice().sort(function (a, b) { return a.displayOrder - b.displayOrder; }).forEach(function (lv) {
        var id = 'hier_' + lv.levelMasterId;
        var f = el('div', 'hier-field');
        var lab = el('label', null, lv.levelName); lab.htmlFor = id;
        var sel = el('select');
        sel.id = id;
        sel.name = 'Hierarchy[' + lv.levelMasterId + ']';
        sel.dataset.levelMasterId = lv.levelMasterId;
        if (lv.isCostCenter) sel.dataset.costCenter = '1';
        // TODO mandatory: no "is mandatory" column exists, so no field is marked required here
        sel.appendChild(new Option('Select', ''));
        (lv.values || []).forEach(function (v) { sel.appendChild(new Option(v.name + (v.code ? ' (' + v.code + ')' : ''), v.id)); });
        if (savedValues && savedValues[lv.levelMasterId] != null) sel.value = savedValues[lv.levelMasterId];
        // TODO cascading: T_M_LEVEL has no parent column. If one is added, reload the next level's
        // values here on 'change' (P_FETCH_EMP_LEVEL_VALUES with @ParentId = sel.value).
        f.appendChild(lab); f.appendChild(sel); host.appendChild(f);
      });
    }

    // 4. What to save: the corporate (EMP_CLIENT_ID) and the chosen value per level master.
    function getSelections() {
      var values = {};
      Array.prototype.forEach.call(host.querySelectorAll('select[data-level-master-id]'), function (s) {
        if (s.value) values[s.dataset.levelMasterId] = s.value;
      });
      return { corporateId: corp.value || null, values: values };
    }

    return { getSelections: getSelections, reload: function () { load(corp.value); } };
  }

  global.EpHierarchy = { init: init };
})(window);
