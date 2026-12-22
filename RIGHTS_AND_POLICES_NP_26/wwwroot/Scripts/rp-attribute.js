/* =====================================================================
   Attribute Management (#/attribute-management): the "Dynamic Attribute Management" screen of HIERARCHY_CONFIG_NP6
   (Create tab + Mapping tab), ported as an isolated mini-app: the source's ES modules live in wwwroot/attribute/js, its design
   system in wwwroot/attribute/attribute.css (every rule scoped to .attr-app). This file only registers the route and mounts the page:
     - render() creates <div class="attr-app"> in the console's view and one <div class="attr-app attr-layer"> in the body (the overlay
       root for modals, toasts, select panels), then loads attribute/js/host.js and mounts the page;
     - leaving the screen (any other route) disposes the page and removes the overlay root;
     - unsaved mapping changes use the console's leave guard (dirty / discard), like Hierarchy Creation.
   Server: Data/Attribute* (the page's api.js maps the source's /api/... URLs to them). Opens from the Hierarchy Config cards.
   ===================================================================== */
(function () {
    'use strict';

    var RP = window.RP;
    if (!RP) return;

    var ROUTE = 'attribute-management';
    var VERSION = '38';   // bump together with the ?v= of the imports in attribute/js (modules are cached by URL)

    // wwwroot/attribute is served beside Data/: take the app's base path from the same attribute Scripts/rp-app.js reads
    var APP = document.getElementById('app');
    var BASE = ((APP && APP.getAttribute('data-api')) || '/Data/').replace(/Data\/?$/, '');

    var inst = null;   // the screen that is open: { root, layer, page, discarded }

    function teardown() {
        var st = inst;
        inst = null;
        if (!st) return;
        try { if (st.page) st.page.dispose(); } catch (e) { console.error(e); }
        if (st.layer.parentNode) st.layer.parentNode.removeChild(st.layer);
    }

    function render() {
        teardown();   // rendered again while open (e.g. the route was re-entered): start clean
        RP.setCrumbs([{ label: 'Hierarchy & Attribute Config', href: '#/hierarchy-config' }, { label: 'Attribute Management' }]);
        document.title = 'Attribute Management · Rights & Policies';

        var root = document.createElement('div');
        root.className = 'attr-app';
        root.innerHTML = '<div class="loading-screen"><div class="spinner"></div></div>';
        RP.view.innerHTML = '';
        RP.view.appendChild(root);
        window.scrollTo(0, 0);

        var layer = document.createElement('div');
        layer.className = 'attr-app attr-layer';
        document.body.appendChild(layer);
        var st = inst = { root: root, layer: layer, page: null, discarded: false };

        import(BASE + 'attribute/js/host.js?v=' + VERSION).then(function (mod) {
            if (inst !== st) return;   // the user already left
            root.innerHTML = '';
            st.page = mod.mount(root, layer, {
                navigate: function (route) { location.hash = '#' + route; },
                // The console asks before leaving (dirty / discard below); the page's own guard is not needed.
                setLeaveGuard: function () { }
            });
        }).catch(function (e) {
            console.error(e);
            if (inst !== st) return;
            root.innerHTML = RP.emptyState('alert', 'Could not load the Attribute screen', (e && e.message) || 'Reload the page and try again.');
        });
    }

    // Any route other than this one: the page is gone from the view, so stop it (the console's handler has already rendered the next screen).
    window.addEventListener('hashchange', function () {
        if (inst && !(RP.state.route && RP.state.route.name === ROUTE)) teardown();
    });

    // Opens from the Hierarchy Config screen (parent), not from the menu: the menu marks Hierarchy Config while it is open.
    RP.screens[ROUTE] = {
        label: 'Attribute Management', icon: 'sliders', section: 'Hierarchy', parent: 'hierarchy-config', render: render,
        dirty: function () { return inst && inst.page && !inst.discarded ? (inst.page.pending() || null) : null; },
        discard: function () { if (inst) inst.discarded = true; }
    };
})();
