/* =====================================================================================================
   Every table the Rights & Policies app uses (TENANT_APP_DEV).
   The app has no SQL of its own: it calls the CBT service, whose procedures read and write these tables
   (Rights_Policies, Attribute/Grouping Configuration, Employee Operations, Employee Bulk Upload,
   Employee V1 CRUD and Corporate Hierarchy procedure scripts).
   Read-only: SELECT TOP 10 ... (NOLOCK). Remove TOP 10 to see all rows.
   ===================================================================================================== */

-- ---------------------------------------------------------------- Tenant, group and corporate
SELECT TOP 10 * FROM T_M_TENANT                       (NOLOCK)
SELECT TOP 10 * FROM T_M_TENANT_PRODUCT               (NOLOCK)
SELECT TOP 10 * FROM T_M_PRODUCT                      (NOLOCK)
SELECT TOP 10 * FROM T_M_USER_PRODUCT                 (NOLOCK)
SELECT TOP 10 * FROM T_M_CLIENT_GROUP                 (NOLOCK)
SELECT TOP 10 * FROM T_M_CLIENT                       (NOLOCK)

-- ---------------------------------------------------------------- Rights & Policies
SELECT TOP 10 * FROM T_M_CORPORATE_RIGHTS             (NOLOCK)
SELECT TOP 10 * FROM T_M_RP_POLICY                    (NOLOCK)
SELECT TOP 10 * FROM T_M_RP_MASTER_MENU               (NOLOCK)
SELECT TOP 10 * FROM T_L_RP_ACTIVITY                  (NOLOCK)

-- ---------------------------------------------------------------- Hierarchy (Hierarchy Master / Creation)
SELECT TOP 10 * FROM T_M_HIERARCHY_MASTER                 (NOLOCK)
SELECT TOP 10 * FROM T_M_LEVEL                        (NOLOCK)
SELECT TOP 10 * FROM T_M_LEVEL_MAPPING                (NOLOCK)
SELECT TOP 10 * FROM T_M_ORG_UNIT                     (NOLOCK)

-- ---------------------------------------------------------------- Attribute & Grouping configuration
SELECT TOP 10 * FROM T_M_ATTRIBUTE          (NOLOCK)
SELECT TOP 10 * FROM T_M_HIERARCHY_ATTRIBUTE_GROUPING    (NOLOCK)
SELECT TOP 10 * FROM T_M_ATTRIBUTE_MAPPING  (NOLOCK)

-- ---------------------------------------------------------------- Employee
SELECT TOP 10 * FROM T_M_EMPLOYEE                     (NOLOCK)
SELECT TOP 10 * FROM T_M_EMPLOYEE_DETAILS_V1          (NOLOCK)
SELECT TOP 10 * FROM T_M_APPROVER_DETAILS             (NOLOCK)
SELECT TOP 10 * FROM T_M_FFN                          (NOLOCK)
SELECT TOP 10 * FROM T_M_TRAVELLER_DOCUMENT           (NOLOCK)
SELECT TOP 10 * FROM T_M_EMPLOYEE_GRADE               (NOLOCK)

-- ---------------------------------------------------------------- Employee bulk upload & invitations
SELECT TOP 10 * FROM T_EBU_BATCH                      (NOLOCK)
SELECT TOP 10 * FROM T_EBU_EMPLOYEE_STAGING           (NOLOCK)
SELECT TOP 10 * FROM T_EBU_INVITATION                 (NOLOCK)
SELECT TOP 10 * FROM T_EBU_INVITATION_STAGING         (NOLOCK)

-- ---------------------------------------------------------------- Lookups
SELECT TOP 10 * FROM T_M_LOOKUP_CODES                 (NOLOCK)
SELECT TOP 10 * FROM T_M_COUNTRY_MASTER               (NOLOCK)
SELECT TOP 10 * FROM T_M_REFERENCE_SEQUENCE           (NOLOCK)
