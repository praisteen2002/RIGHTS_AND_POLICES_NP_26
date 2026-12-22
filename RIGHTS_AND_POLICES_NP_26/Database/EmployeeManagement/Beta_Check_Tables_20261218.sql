/* Read-only: run on the BETA database, then send the two result grids back (copy as text or a screenshot).
   It lists which employee / hierarchy tables exist there (new and old names) and their columns. Nothing is changed. */
SET NOCOUNT ON;

SELECT DB_NAME() AS database_name, @@SERVERNAME AS server_name, @@VERSION AS version;

SELECT n.name AS table_name,
       IIF(t.object_id IS NULL, 'MISSING', 'exists') AS state,
       (SELECT COUNT(*) FROM sys.columns c WHERE c.object_id = t.object_id) AS columns,
       (SELECT SUM(p.rows) FROM sys.partitions p WHERE p.object_id = t.object_id AND p.index_id IN (0, 1)) AS row_count
FROM (VALUES ('T_M_EMPLOYEE_DETAILS_V1'), ('T_M_EMPLOYEE_DETAILS'), ('T_M_EMPLOYEE'),
             ('T_M_HIERARCHY_MASTER'), ('T_M_LEVEL_MASTER'), ('T_M_LEVEL'), ('T_M_LEVEL_MAPPING'),
             ('T_M_LEVEL_DETAILS'), ('T_M_HIERARCHY_CONFIG'), ('T_M_APPROVER_DETAILS'), ('T_M_FFN'),
             ('T_M_LOOKUP_CODES'), ('T_M_CLIENT'), ('T_M_CLIENT_GROUP')) n(name)
LEFT JOIN sys.tables t ON t.name = n.name AND t.schema_id = SCHEMA_ID('dbo')
ORDER BY state DESC, n.name;

-- tables whose names look related (in case Beta uses other names)
SELECT t.name AS similar_table, (SELECT COUNT(*) FROM sys.columns c WHERE c.object_id = t.object_id) AS columns
FROM sys.tables t
WHERE t.name LIKE '%LEVEL%' OR t.name LIKE '%HIERARCH%' OR t.name LIKE 'T_M_EMPLOYEE%' OR t.name LIKE '%LOOKUP%'
ORDER BY t.name;

-- columns of the lookup table (its shape differs from Local)
SELECT c.column_id, c.name, TYPE_NAME(c.user_type_id) AS type, c.max_length
FROM sys.columns c WHERE c.object_id = OBJECT_ID('dbo.T_M_LOOKUP_CODES') ORDER BY c.column_id;
