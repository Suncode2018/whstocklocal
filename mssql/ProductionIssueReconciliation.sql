USE dbWMS;
GO

IF OBJECT_ID(N'dbo.ProductionIssueRequests', N'U') IS NULL
  THROW 51000, 'Run ProductionIssueRequests.sql before ProductionIssueReconciliation.sql.', 1;
GO

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.ProductionIssueLines') AND name=N'UX_ProductionIssueLines_IssueLine')
  CREATE UNIQUE INDEX UX_ProductionIssueLines_IssueLine ON dbo.ProductionIssueLines(IssueId,IssueLineId);
GO

IF OBJECT_ID(N'dbo.ProductionIssueReconciliations', N'U') IS NULL
BEGIN
  CREATE TABLE dbo.ProductionIssueReconciliations(
    IssueId INT NOT NULL CONSTRAINT PK_ProductionIssueReconciliations PRIMARY KEY
      CONSTRAINT FK_ProductionIssueReconciliations_Issue REFERENCES dbo.ProductionIssueRequests(IssueId),
    Status VARCHAR(12) NOT NULL CONSTRAINT CK_ProductionIssueReconciliations_Status CHECK(Status IN('DRAFT','FINALIZED')),
    VersionNo INT NOT NULL CONSTRAINT CK_ProductionIssueReconciliations_Version CHECK(VersionNo>0),
    UpdatedBy NVARCHAR(100) NOT NULL,
    UpdatedAt DATETIME2 NOT NULL CONSTRAINT DF_ProductionIssueReconciliations_UpdatedAt DEFAULT SYSDATETIME(),
    FinalizedAt DATETIME2 NULL
  );
END;
GO

IF OBJECT_ID(N'dbo.ProductionIssueReconciliationLines', N'U') IS NULL
BEGIN
  CREATE TABLE dbo.ProductionIssueReconciliationLines(
    IssueId INT NOT NULL CONSTRAINT FK_ProductionIssueReconciliationLines_Header REFERENCES dbo.ProductionIssueReconciliations(IssueId),
    IssueLineId INT NOT NULL,
    UsedQuantity DECIMAL(18,2) NOT NULL CONSTRAINT CK_ProductionIssueReconciliationLines_Used CHECK(UsedQuantity>=0),
    ReturnQuantity DECIMAL(18,2) NOT NULL CONSTRAINT CK_ProductionIssueReconciliationLines_Return CHECK(ReturnQuantity>=0),
    DamagedQuantity DECIMAL(18,2) NOT NULL CONSTRAINT CK_ProductionIssueReconciliationLines_Damaged CHECK(DamagedQuantity>=0),
    DamageReason NVARCHAR(255) NULL,
    CONSTRAINT PK_ProductionIssueReconciliationLines PRIMARY KEY(IssueId,IssueLineId),
    CONSTRAINT FK_ProductionIssueReconciliationLines_Line FOREIGN KEY(IssueId,IssueLineId) REFERENCES dbo.ProductionIssueLines(IssueId,IssueLineId),
    CONSTRAINT CK_ProductionIssueReconciliationLines_Reason CHECK(DamagedQuantity=0 OR NULLIF(LTRIM(RTRIM(DamageReason)),N'') IS NOT NULL)
  );
END;
GO

IF OBJECT_ID(N'dbo.ProductionIssueReconciliationEvents', N'U') IS NULL
BEGIN
  CREATE TABLE dbo.ProductionIssueReconciliationEvents(
    EventId BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ProductionIssueReconciliationEvents PRIMARY KEY,
    IssueId INT NOT NULL CONSTRAINT FK_ProductionIssueReconciliationEvents_Header REFERENCES dbo.ProductionIssueReconciliations(IssueId),
    VersionNo INT NOT NULL,
    RequestId UNIQUEIDENTIFIER NOT NULL CONSTRAINT UQ_ProductionIssueReconciliationEvents_Request UNIQUE,
    Actor NVARCHAR(100) NOT NULL,
    DetailsJson NVARCHAR(MAX) NOT NULL CONSTRAINT CK_ProductionIssueReconciliationEvents_Json CHECK(ISJSON(DetailsJson)=1),
    CreatedAt DATETIME2 NOT NULL CONSTRAINT DF_ProductionIssueReconciliationEvents_CreatedAt DEFAULT SYSDATETIME(),
    CONSTRAINT UQ_ProductionIssueReconciliationEvents_Version UNIQUE(IssueId,VersionNo)
  );
END;
GO
