/* =====================================================================
   Hierarchy Config (#/hierarchy-config): the landing screen of HIERARCHY_CONFIG_NP6 (app/js/pages/landing.js),
   same markup and look (Content/rp-hierarchy-config.css). One card per module this app serves; each opens the
   module's screen in Scripts/rp-hierarchy.js, which reads and saves through the CBT service.
   Load after rp-app.js and before rp-hierarchy.js, so the item comes first in the Hierarchy menu section.
   ===================================================================== */
(function () {
    'use strict';

    var RP = window.RP;
    if (!RP) return;
    var esc = RP.esc;

    // Icons of the source (app/js/core/dom.js), drawn as it draws them (stroke 1.8).
    var I = {
        grid: '<rect x="3.5" y="3.5" width="7" height="7" rx="1.8"/><rect x="13.5" y="3.5" width="7" height="7" rx="1.8"/><rect x="3.5" y="13.5" width="7" height="7" rx="1.8"/><rect x="13.5" y="13.5" width="7" height="7" rx="1.8"/>',
        layers: '<path d="m12 3 9 5-9 5-9-5 9-5Z"/><path d="m3 13 9 5 9-5"/><path d="m3 17.5 9 5 9-5" opacity=".5"/>',
        branch: '<circle cx="6" cy="5" r="2.2"/><circle cx="6" cy="19" r="2.2"/><circle cx="18" cy="7.5" r="2.2"/><path d="M6 7.2v9.6"/><path d="M18 9.7c0 4.3-6 3.3-11 7.3"/>',
        sliders: '<path d="M4 6h10M18 6h2M4 12h4M12 12h8M4 18h12M20 18h0"/><circle cx="16" cy="6" r="2"/><circle cx="10" cy="12" r="2"/><circle cx="18" cy="18" r="2"/>',
        'folder-tree': '<path d="M3 4.5h5l1.5 1.8H14a1 1 0 0 1 1 1V10a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V4.5Z"/><path d="M6 11v7.5h4"/><rect x="10" y="15.5" width="11" height="6" rx="1.3"/><path d="M6 14.5h4" opacity=".6"/>',
        'arrow-right': '<path d="M5 12h14M13 6l6 6-6 6"/>'
    };
    function ic(name, size) {
        return '<svg viewBox="0 0 24 24" width="' + size + '" height="' + size + '" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + I[name] + '</svg>';
    }
    RP.icons.hcgrid = I.grid;   // the menu item's icon (the source's Hierarchy Config item)

    // The modules of the source's registry (app/js/core/modules.js) that this app has: Hierarchy and Attribute Grouping (Scripts/rp-grouping.js),
    // Hierarchy Master, Hierarchy Creation and Dynamic Attribute Management (Scripts/rp-attribute.js).
    var MODULES = [
        {
            key: 'HIERARCHY_ATTRIBUTE_GROUPING', title: 'Hierarchy and Attribute Grouping', route: '#/hierarchy-attribute-grouping', icon: 'folder-tree', tone: 'navy',
            description: 'Manage hierarchy grouping and attribute grouping configurations.',
            action: 'Open Hierarchy and Attribute Grouping', features: ['Hierarchy & attribute types', 'Drag to reorder']
        },
        {
            key: 'HIERARCHY_MASTER', title: 'Hierarchy Master', route: '#/hierarchy-master', icon: 'layers', tone: 'royal',
            description: 'Manage hierarchy master records, single insertion, bulk insertion, and grouping assignments.',
            action: 'Open Hierarchy Master', features: ['Single & bulk insert', 'Grouping assignment']
        },
        {
            key: 'HIERARCHY_CREATION', title: 'Hierarchy Creation', route: '#/hierarchy-creation', icon: 'branch', tone: 'indigo',
            description: 'Create and manage group-wise and corporate-wise hierarchies, levels, and bulk uploads.',
            action: 'Open Hierarchy Creation', features: ['Group & corporate', 'Bulk upload']
        },
        {
            key: 'ATTRIBUTE_CREATION', title: 'Dynamic Attribute Management', route: '#/attribute-management', icon: 'sliders', tone: 'cyan',
            description: 'Create dynamic attributes with 8 control types and map them per corporate by app, booking, product and airport type.',
            action: 'Open Attribute Management', features: ['8 attribute types', 'Corporate mapping grid']
        }
    ];

    function pad(n) { return String(n).padStart(2, '0'); }

    function moduleCard(m, i) {
        var k = m.key.toLowerCase();
        return '<li class="mc-item">' +
            '<a class="module-card tone-' + m.tone + '" href="' + m.route + '" data-module="' + m.key + '" aria-labelledby="mc-title-' + k + '" aria-describedby="mc-desc-' + k + '">' +
            '<div class="mc-glow" aria-hidden="true"></div>' +
            '<div class="mc-top"><div class="mc-icon" aria-hidden="true">' + ic(m.icon, 26) + '</div><span class="mc-index" aria-hidden="true">' + pad(i + 1) + '</span></div>' +
            '<h3 class="mc-title" id="mc-title-' + k + '">' + esc(m.title) + '</h3>' +
            '<p class="mc-desc" id="mc-desc-' + k + '">' + esc(m.description) + '</p>' +
            '<ul class="mc-tags" aria-hidden="true">' + m.features.map(function (f) { return '<li>' + esc(f) + '</li>'; }).join('') + '</ul>' +
            '<div class="mc-foot"><span class="mc-action">' + esc(m.action) + '</span><span class="mc-arrow" aria-hidden="true">' + ic('arrow-right', 18) + '</span></div>' +
            '</a></li>';
    }

    function render() {
        RP.setCrumbs([{ label: 'Hierarchy', href: '#/hierarchy-config' }, { label: 'Hierarchy & Attribute Config' }]);
        document.title = 'Hierarchy & Attribute Config · Rights & Policies';
        var count = MODULES.length;
        RP.view.innerHTML =
            // the title row shared by all three modules (css/rp-header.css), outside .hcfg so the module's own colours do not apply to it
            '<div class="page-head"><div><h1 class="page-title">Hierarchy &amp; Attribute Config</h1>' +
            '<p class="page-sub">Choose a module to manage hierarchy masters and build group and corporate hierarchies.</p></div>' +
            '<span class="page-meta"><b>' + count + '</b>' + (count === 1 ? 'module available' : 'modules available') + '</span></div>' +
            '<div class="hcfg">' +
            '<ul class="module-grid count-' + count + '" aria-label="Hierarchy &amp; Attribute Config modules">' + MODULES.map(moduleCard).join('') + '</ul>' +
            '</div>';
        window.scrollTo(0, 0);
    }

    RP.screens['hierarchy-config'] = { label: 'Hierarchy & Attribute Config', icon: 'hcgrid', section: 'Hierarchy', render: render };
})();
