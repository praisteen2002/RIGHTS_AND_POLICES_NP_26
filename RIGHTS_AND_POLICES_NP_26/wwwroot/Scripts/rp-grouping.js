/* =====================================================================
   Hierarchy and Attribute Grouping (#/hierarchy-attribute-grouping): the "Screen 4" of HIERARCHY_CONFIG_NP6 (pages/grouping.js), ported as
   the same kind of isolated mini-app as the Attribute screen (Scripts/rp-attribute.js): the source's ES modules live in wwwroot/attribute/js
   (this screen is pages/grouping.js, mounted through attribute/js/host.js with the page name 'grouping'), its design system in
   wwwroot/attribute/attribute.css (every rule scoped to .attr-app). This file only registers the route and mounts the page:
     - render() creates <div class="attr-app"> in the console's view and one <div class="attr-app attr-layer"> in the body (the overlay
       root for modals, toasts, select panels), then loads attribute/js/host.js and mounts the page;
     - leaving the screen (any other route) disposes the page and removes the overlay root;
     - unsaved grouping changes use the console's leave guard (dirty / discard), like the Attribute screen and Hierarchy Creation.
   Server: Data/Groupings (list) and Data/GroupingsSave (one-transaction save); the page's api.js maps the source's /api/groupings URLs to them.
   Opens from the Hierarchy Config cards.
   ===================================================================== */
(function () {
    'use strict';

    var RP = window.RP;
    if (!RP) return;

    var ROUTE = 'hierarchy-attribute-grouping';
    var TITLE = 'Hierarchy and Attribute Grouping';
    var VERSION = '33';   // the ?v= of attribute/js/host.js, as in Scripts/rp-attribute.js (both screens must load the same module instances)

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
        RP.setCrumbs([{ label: 'Hierarchy & Attribute Config', href: '#/hierarchy-config' }, { label: TITLE }]);
        document.title = TITLE + ' · Rights & Policies';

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
            }, 'grouping');
        }).catch(function (e) {
            console.error(e);
            if (inst !== st) return;
            root.innerHTML = RP.emptyState('alert', 'Could not load the ' + TITLE + ' screen', (e && e.message) || 'Reload the page and try again.');
        });
    }

    // Any route other than this one: the page is gone from the view, so stop it (the console's handler has already rendered the next screen).
    window.addEventListener('hashchange', function () {
        if (inst && !(RP.state.route && RP.state.route.name === ROUTE)) teardown();
    });

    // Opens from the Hierarchy Config screen (parent), not from the menu: the menu marks Hierarchy Config while it is open.
    RP.screens[ROUTE] = {
        label: TITLE, icon: 'sitemap', section: 'Hierarchy', parent: 'hierarchy-config', render: render,
        dirty: function () { return inst && inst.page && !inst.discarded ? (inst.page.pending() || null) : null; },
        discard: function () { if (inst) inst.discarded = true; }
    };
})();
