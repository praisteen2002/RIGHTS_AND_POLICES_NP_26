/* =====================================================================================================
   Rights & Policies - policy rules and approver catalogue seed (run after 05_Approvers.sql)
   Generated from the application's catalogue (Models/Catalog.cs, Models/ApproverRules.cs).
   ===================================================================================================== */
SET NOCOUNT ON;
SET XACT_ABORT ON;

-- Safe to run again: when the catalogue is already loaded, nothing is changed.
IF EXISTS (SELECT 1 FROM rp.PolicyAction)
BEGIN
    PRINT 'The policy and approver catalogue is already loaded (rp.PolicyAction has rows). Nothing to do.';
    SET NOEXEC ON;
END

BEGIN TRAN;

INSERT rp.PolicyAction (ActionId, ActionName, SortOrder) VALUES
    (1, N'Exceptional Approval', 1),
    (2, N'Outside Policy', 2),
    (3, N'Display Restriction', 3),
    (4, N'Booking Restriction', 4),
    (5, N'Travel Desk', 5)
;

INSERT rp.PolicyStage (StageId, StageName, SortOrder) VALUES
    (1, N'Search', 1),
    (2, N'Availability', 2),
    (3, N'Approval', 3),
    (4, N'Booking', 4)
;

INSERT rp.PolicyRuleCategory (CategoryId, CategoryName, SortOrder) VALUES
    (1, N'Fare controls', 1),
    (2, N'Booking window', 2),
    (3, N'Hotel controls', 3),
    (4, N'Products & search', 4)
;

INSERT rp.PolicyRuleDef (RuleId, RuleCode, CategoryId, RuleName, Description, HasAction, AllModules, SortOrder) VALUES
    (1, 'basedOnAmount', 1, N'Based on Amount', N'Approval flow based on fare amount (between, lesser, greater).', 1, 0, 1),
    (2, 'basedOnL1', 1, N'Based on L1 (Lowest Fare)', N'Approval flow based on the lowest fare shown in availability.', 1, 0, 2),
    (3, 'fareType', 1, N'Based on Fare Type', N'Approval flow based on fare type.', 1, 0, 3),
    (4, 'fareDescription', 1, N'Based on Fare Description', N'Approval flow based on keywords in the fare description.', 1, 0, 4),
    (5, 'timeWindow', 1, N'Based on Time Window', N'Approval flow based on flight departure time.', 1, 0, 5),
    (6, 'compliantFare', 1, N'Compliant / Non-Compliant', N'Marks fares compliant or non-compliant using hour and amount filters.', 1, 0, 6),
    (7, 'fareComparison', 1, N'Fare Comparison', N'Compares the selected fare with lower fares and shows a suggestion.', 0, 0, 7),
    (8, 'blockRbd', 1, N'Block RBD', N'Restrict specific booking classes (RBD) for specific airlines.', 0, 0, 8),
    (9, 'upgradeClass', 1, N'Upgrade Class', N'Changes the cabin class based on journey hours.', 0, 0, 9),
    (10, 'bookingRestrictionDays', 2, N'Booking Restriction Days', N'Restriction based on days before travel.', 0, 1, 10),
    (11, 'travelDays', 2, N'Based on Travel Days', N'Approval flow based on days to travel.', 1, 0, 11),
    (12, 'travelDatePolicies', 2, N'Travel Date Policies', N'Alert, and route to the travel desk, based on travel days.', 0, 0, 12),
    (13, 'hotelChain', 3, N'Based on Hotel Chain / Name', N'Approval flow based on hotel chain or hotel name.', 1, 0, 13),
    (14, 'cappingLimit', 3, N'Capping Limit (Hotel)', N'Approval flow based on the city capping limit.', 1, 0, 14),
    (15, 'chooseProduct', 4, N'Choose Product', N'Alert based on the product chosen.', 0, 1, 15),
    (16, 'searchProduct', 4, N'Search Product', N'Alert, restriction or approval based on sector or city.', 0, 1, 16),
    (17, 'documentUpload', 4, N'Document Upload', N'Document upload, product wise.', 0, 1, 17)
;

INSERT rp.PolicyRuleDefModule (RuleId, ModuleId) VALUES
    (1, 2),
    (1, 3),
    (2, 2),
    (2, 3),
    (3, 2),
    (4, 2),
    (5, 2),
    (6, 2),
    (7, 2),
    (8, 2),
    (9, 2),
    (11, 2),
    (11, 3),
    (12, 2),
    (12, 3),
    (13, 3),
    (14, 3)
;

INSERT rp.PolicyRuleDefStage (RuleId, StageId) VALUES
    (1, 2),
    (1, 3),
    (1, 4),
    (2, 2),
    (2, 3),
    (2, 4),
    (3, 2),
    (3, 3),
    (3, 4),
    (4, 2),
    (4, 3),
    (4, 4),
    (5, 2),
    (5, 3),
    (5, 4),
    (6, 2),
    (7, 2),
    (8, 2),
    (9, 2),
    (10, 1),
    (11, 2),
    (11, 3),
    (11, 4),
    (12, 1),
    (12, 4),
    (13, 2),
    (13, 3),
    (13, 4),
    (14, 2),
    (14, 3),
    (14, 4),
    (15, 1),
    (16, 1),
    (16, 2),
    (16, 3),
    (16, 4),
    (17, 4)
;

INSERT rp.PolicyRuleField (RuleId, FieldKey, Label, FieldType, OptionsJson, DefaultJson, Placeholder, Suffix, ShowIf, SortOrder) VALUES
    (1, 'operator', N'Condition', 'select', N'["Greater than","Less than","Between"]', N'"Greater than"', NULL, NULL, NULL, 1),
    (1, 'amount', N'Amount', 'number', NULL, N'10000', NULL, N'INR', NULL, 2),
    (1, 'amountTo', N'Upper amount', 'number', NULL, N'25000', NULL, N'INR', N'operator=Between', 3),
    (2, 'allowed', N'Allowed above lowest fare', 'number', NULL, N'10', NULL, NULL, NULL, 1),
    (2, 'unit', N'Unit', 'select', N'["%","INR"]', N'"%"', NULL, NULL, NULL, 2),
    (3, 'condition', N'Condition', 'select', N'["Allow only selected","Block selected"]', N'"Block selected"', NULL, NULL, NULL, 1),
    (3, 'fareTypes', N'Fare types', 'multi', N'["Regular","Corporate","SME","Flexi","Saver","Promo","Special Return"]', N'["Promo"]', NULL, NULL, NULL, 2),
    (4, 'keywords', N'Keywords', 'tags', NULL, N'[]', N'e.g. non-refundable, basic', NULL, NULL, 1),
    (5, 'from', N'Allowed from', 'time', NULL, N'"06:00"', NULL, NULL, NULL, 1),
    (5, 'to', N'Allowed until', 'time', NULL, N'"22:00"', NULL, NULL, NULL, 2),
    (6, 'hours', N'Fare window around selected departure', 'number', NULL, N'2', NULL, N'hours', NULL, 1),
    (6, 'tolerance', N'Amount tolerance', 'number', NULL, N'1000', NULL, N'INR', NULL, 2),
    (7, 'savings', N'Suggest when savings exceed', 'number', NULL, N'500', NULL, N'INR', NULL, 1),
    (8, 'airlines', N'Airlines', 'tags', NULL, N'[]', N'e.g. 6E, AI, UK', NULL, NULL, 1),
    (8, 'rbds', N'Blocked RBDs', 'tags', NULL, N'[]', N'e.g. Y, B, M', NULL, NULL, 2),
    (9, 'hours', N'When journey is longer than', 'number', NULL, N'6', NULL, N'hours', NULL, 1),
    (9, 'upgradeTo', N'Upgrade to', 'select', N'["Premium Economy","Business","First"]', N'"Business"', NULL, NULL, NULL, 2),
    (10, 'minDays', N'Minimum days before travel', 'number', NULL, N'3', NULL, N'days', NULL, 1),
    (10, 'mode', N'When breached', 'select', N'["Alert only","Restrict"]', N'"Alert only"', NULL, NULL, NULL, 2),
    (11, 'days', N'When booked within', 'number', NULL, N'7', NULL, N'days of travel', NULL, 1),
    (12, 'days', N'Days before travel', 'number', NULL, N'2', NULL, N'days', NULL, 1),
    (12, 'notify', N'Then', 'select', N'["Alert traveller","Route to travel desk","Both"]', N'"Alert traveller"', NULL, NULL, NULL, 2),
    (13, 'mode', N'List type', 'select', N'["Preferred","Blocked"]', N'"Preferred"', NULL, NULL, NULL, 1),
    (13, 'chains', N'Hotel chains / names', 'tags', NULL, N'[]', N'Type and press Enter', NULL, NULL, 2),
    (14, 'tier1', N'Tier 1 city', 'number', NULL, N'6000', NULL, N'INR / night', NULL, 1),
    (14, 'tier2', N'Tier 2 city', 'number', NULL, N'4500', NULL, N'INR / night', NULL, 2),
    (14, 'tier3', N'Tier 3 city', 'number', NULL, N'3000', NULL, N'INR / night', NULL, 3),
    (15, 'products', N'Alert for', 'multi', N'["Air","Hotel","Bus","Car"]', N'["Car"]', NULL, NULL, NULL, 1),
    (15, 'message', N'Alert message', 'text', NULL, N'""', N'Message shown to the traveller', NULL, NULL, 2),
    (16, 'sectors', N'Sectors / cities', 'tags', NULL, N'[]', N'e.g. BLR-DEL, International', NULL, NULL, 1),
    (16, 'response', N'Response', 'select', N'["Alert","Restrict","Requires approval"]', N'"Alert"', NULL, NULL, NULL, 2),
    (17, 'products', N'For products', 'multi', N'["Air","Hotel","Bus","Car"]', N'["Air"]', NULL, NULL, NULL, 1),
    (17, 'mandatory', N'Upload is mandatory', 'bool', NULL, N'false', NULL, NULL, NULL, 2)
;

INSERT rp.ApprovalFlow (FlowId, FlowName, Description, NamedApprovers, IsLegacy) VALUES
    (1, N'Normal approver', N'The first approver approves the trip.', 1, 0),
    (2, N'Serial approval', N'Approvers approve one after another, in the order listed.', 1, 0),
    (3, N'Reporting hierarchy', N'The traveller''s reporting manager approves.', 0, 1),
    (4, N'Single-level approval', N'Any one of the chosen approvers approves.', 1, 1),
    (5, N'Two-level approval', N'A level 1 approver approves first, then a level 2 approver.', 1, 1),
    (6, N'Cost-center owner', N'The owner of the debit cost center approves.', 0, 1),
    (7, N'Project manager', N'The manager of the trip''s project approves.', 0, 1),
    (8, N'No approval', N'Trips are booked without approval.', 0, 1)
;

INSERT rp.ApproverProductSection (SectionId, SectionCode, SectionName, SortOrder) VALUES
    (1, 'air', N'Airline', 1),
    (2, 'other', N'Other products', 2),
    (3, 'ccr', N'Accommodation ' + NCHAR(8211) + N' Corporate Contracted Rates', 3),
    (4, 'rcr', N'Accommodation ' + NCHAR(8211) + N' Riya Contracted Rates', 4)
;

INSERT rp.ApproverProduct (ProductCode, SectionId, RowLabel, ProductName, ModuleId, SortOrder) VALUES
    ('AIRD', 1, NULL, N'Domestic', 2, 1),
    ('AIRI', 1, NULL, N'International', 2, 2),
    ('ANCI', 1, NULL, N'Ancillary Services', 2, 3),
    ('RES', 1, NULL, N'Reschedule', 2, 4),
    ('BUSD', 2, NULL, N'Bus', 5, 5),
    ('INSD', 2, NULL, N'Insurance', 7, 6),
    ('TRND', 2, NULL, N'Train', 6, 7),
    ('CARD', 2, NULL, N'Car', 4, 8),
    ('VISAD', 2, NULL, N'Visa', 8, 9),
    ('FOREXD', 2, NULL, N'Forex', NULL, 10),
    ('OFFH', 2, NULL, N'Offline Hotel', 3, 11),
    ('GCRD', 3, N'Domestic', N'GDS', 3, 12),
    ('CHOD', 3, N'Domestic', N'Hotel', 3, 13),
    ('CGHD', 3, N'Domestic', N'Guest House', 3, 14),
    ('CSAD', 3, N'Domestic', N'Service Apartments', 3, 15),
    ('GCRI', 3, N'International', N'GDS', 3, 16),
    ('CHOI', 3, N'International', N'Hotel', 3, 17),
    ('CGHI', 3, N'International', N'Guest House', 3, 18),
    ('CSAI', 3, N'International', N'Service Apartments', 3, 19),
    ('ONLINED', 4, N'Domestic', N'Online', 3, 20),
    ('GRRD', 4, N'Domestic', N'GDS', 3, 21),
    ('GRED', 4, N'Domestic', N'GDS Retail', 3, 22),
    ('RHOD', 4, N'Domestic', N'Hotel', 3, 23),
    ('RGHD', 4, N'Domestic', N'Guest House', 3, 24),
    ('RSAD', 4, N'Domestic', N'Service Apartments', 3, 25),
    ('ONLINEI', 4, N'International', N'Online', 3, 26),
    ('GRRI', 4, N'International', N'GDS', 3, 27),
    ('GREI', 4, N'International', N'GDS Retail', 3, 28),
    ('RHOI', 4, N'International', N'Hotel', 3, 29),
    ('RGHI', 4, N'International', N'Guest House', 3, 30),
    ('RSAI', 4, N'International', N'Service Apartments', 3, 31)
;

INSERT rp.ApproverPolicyCode (PolicyCode, CodeName, SortOrder) VALUES
    ('OP', N'Outside policy', 1),
    ('WP', N'Within policy', 2),
    ('CF', N'Compliant', 3),
    ('NC', N'Non-compliant', 4),
    ('EA', N'Exceptional / Deviation', 5),
    ('CS', N'Chargeable SSR', 6)
;

INSERT rp.BookType (BookTypeCode, BookTypeName, SortOrder) VALUES
    ('T', N'Self booking', 1),
    ('D', N'Travel desk', 2),
    ('C', N'Travel co-ordinator', 3)
;

COMMIT;
GO
SET NOEXEC OFF;
GO
