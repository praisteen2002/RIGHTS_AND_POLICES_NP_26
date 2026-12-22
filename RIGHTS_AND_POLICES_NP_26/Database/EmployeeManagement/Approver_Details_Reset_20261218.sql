/* ==========================================================================================================
   ONE-TIME (2026-12-18): sets every approver row that existed before the Rights & Policies approver mapping
   moved into dbo.T_M_APPROVER_DETAILS inactive (APD_STATUS 'I'). Nothing is deleted; a row can be made active again.
   Only rows created before 2026-12-18T15:16:57 are touched, so running it again changes nothing new.
   ========================================================================================================== */
SET NOCOUNT ON;
SELECT APD_STATUS, COUNT(*) AS Rows_Before FROM dbo.T_M_APPROVER_DETAILS GROUP BY APD_STATUS;
UPDATE dbo.T_M_APPROVER_DETAILS
SET APD_STATUS = 'I', APD_UPDATED_BY = 'Approver mapping reset 2026-12-18', APD_UPDATED_DATE = GETDATE()
WHERE APD_STATUS = 'A' AND (APD_CREATED_DATE IS NULL OR APD_CREATED_DATE < '2026-12-18T15:16:57');
PRINT CONCAT('Rows set inactive: ', @@ROWCOUNT);
SELECT APD_STATUS, COUNT(*) AS Rows_After FROM dbo.T_M_APPROVER_DETAILS GROUP BY APD_STATUS;
GO