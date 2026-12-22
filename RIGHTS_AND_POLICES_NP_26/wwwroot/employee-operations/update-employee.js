/*! Update Employee (legacy UT mode, Update): each type maps to its server upload category. Ported from ProfileCreationRBT update-employee.js.
 *  Employee With Hierarchy / Employee Only = UEH / UE: updates of existing employees (never created, blank cells keep the saved value).
 *  Hierarchy Only / Hierarchy Wise Approver = the existing H / HWA uploads. Active/Inactive, Allow Login = UES (legacy FLAG S).
 *  Product Wise Approver is not an Update type (legacy): it stays in Employee Bulk Upload only. Default = Employee With Hierarchy (legacy).
 */
(() => {
    'use strict';
    const root = document.querySelector('[data-eop-module="update"]');
    if (!root || !window.EmployeeOps) return;
    window.EmployeeOps.createModule(root, {
        label: 'Update Employee',
        defaultType: 'EH',
        types: {
            EH: { sheet: 'Employee with Hierarchy', required: ['Email ID'], category: 'UEH' },
            E: { sheet: 'Employee', required: ['Email ID'], category: 'UE' },
            H: { sheet: 'Hierarchy', required: ['Email ID'], hierarchy: true, category: 'H' },
            S: { sheet: 'Active Inactive AllowLogin', required: ['Email ID', 'Employee Status', 'Allow Login'], category: 'UES' },
            HWA: { sheet: 'Hierarchywiseapprover', required: ['Level Code', 'Product'], category: 'HWA' }
        },
        // The sample is the Update workbook for every type (legacy UT workbook; H / HWA sheets are the bulk upload's).
        params: () => ({ module: 'update' })
    });
})();
