USE dbWMS;
GO

-- Run after ProductionIssueRequests.sql. Safe to rerun.
IF OBJECT_ID(N'dbo.ProductionIssueRequests', N'U') IS NULL
  THROW 51000, 'Run ProductionIssueRequests.sql before ProductionIssueDocumentFields.sql.', 1;
GO

IF COL_LENGTH(N'dbo.ProductionIssueRequests', N'MOReference') IS NULL
  ALTER TABLE dbo.ProductionIssueRequests ADD MOReference NVARCHAR(100) NULL;
GO

IF COL_LENGTH(N'dbo.ProductionIssueRequests', N'BatchLotNo') IS NULL
  ALTER TABLE dbo.ProductionIssueRequests ADD BatchLotNo NVARCHAR(100) NULL;
GO
