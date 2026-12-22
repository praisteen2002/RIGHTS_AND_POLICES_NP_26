/*! Transfer Employee (legacy UT mode, Transfer): the five legacy Transfer types, default Employee With Hierarchy (legacy).
 *  Ported from ProfileCreationRBT transfer-employee.js.
 *  Employee With Hierarchy / Employee Only / Hierarchy Only = TEH / TE / TH: the employee moves from the selected corporate to the destination
 *  corporate (same tenant). Legacy sheets: A From Corporate, B To Corporate, C Email ID; hierarchy from AI (Hierarchy sheet: from D).
 *  Active/Inactive, Allow Login and Hierarchy Wise Approver = the Update uploads UES / HWA of the SOURCE corporate: in the legacy Transfer
 *  mode they never moved an employee. The destination is still selected (legacy enabled the upload only after it) and names the transfer
 *  workbook; the server checks the route and then does not use it for these uploads (module=transfer).
 */
(() => {
    'use strict';
    const root = document.querySelector('[data-eop-module="transfer"]');
    if (!root || !window.EmployeeOps) return;
    const q = role => root.querySelector(`[data-eop="${role}"]`);
    const notes = {
        S: 'Active/Inactive, Allow Login changes the status and login access of employees of the source (From) corporate. Nobody is transferred.',
        HWA: 'Hierarchy Wise Approver sets the level approvers of the source (From) corporate. Nobody is transferred.'
    };
    let getDest = () => null;

    // How to Upload / Excel Code Reference: only the steps and code tables of the selected type (an empty data-eop-for = every type).
    const showType = type => {
        root.querySelectorAll('[data-eop-for]').forEach(el => {
            const forTypes = el.dataset.eopFor;
            el.hidden = !!forTypes && !forTypes.split(',').includes(type);
        });
        const note = q('type-note');
        note.classList.toggle('d-none', !notes[type]);
        note.querySelector('span').textContent = notes[type] ?? '';
    };

    window.EmployeeOps.createModule(root, {
        label: 'Transfer Employee',
        defaultType: 'EH',
        types: {
            EH: { sheet: 'Employee with Hierarchy', required: ['From Corporate', 'To Corporate', 'Email ID'], category: 'TEH' },
            E: { sheet: 'Employee', required: ['From Corporate', 'To Corporate', 'Email ID'], category: 'TE' },
            H: { sheet: 'Hierarchy', required: ['From Corporate', 'To Corporate', 'Email ID'], hierarchy: true, category: 'TH' },
            S: { sheet: 'Active Inactive AllowLogin', required: ['Email ID', 'Employee Status', 'Allow Login'], category: 'UES' },
            HWA: { sheet: 'Hierarchywiseapprover', required: ['Level Code', 'Product'], category: 'HWA' }
        },
        init: (_, refresh, cascade) => {
            getDest = cascade(q('dest-group'), q('dest-corporate'), q('dest-loading'), q('dest-info'), refresh);
            // The guide follows the selected card at once, also before any corporate is chosen.
            const types = q('types');
            const sync = () => showType(types.querySelector('[aria-checked="true"]')?.dataset.type ?? 'EH');
            new MutationObserver(sync).observe(types, { subtree: true, attributeFilter: ['aria-checked'] });
            sync();
        },
        extra: () => ({ dest: getDest() }),
        // The sample is always the transfer workbook of the selected route.
        params: () => ({ module: 'transfer', destinationClientCode: getDest()?.code }),
        ready: s => {
            const same = !!(s.corporate && s.dest && s.corporate.code === s.dest.code);
            q('route-error').classList.toggle('d-none', !same);
            root.querySelector('.eop-route').classList.toggle('is-invalid', same);
            if (!s.dest) return 'Select the destination corporate.';
            if (same) return 'Choose a different destination corporate.';
            return null;
        }
    });
})();
