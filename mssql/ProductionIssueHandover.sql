USE dbMaster;
GO

-- A dedicated, system-managed staging location is created once for each warehouse.
IF OBJECT_ID(N'dbo.Locations', N'U') IS NULL
  THROW 51000, 'dbMaster.dbo.Locations is required before ProductionIssueHandover.sql.', 1;

;WITH ExistingHold AS(
  SELECT LocationId,ROW_NUMBER() OVER(PARTITION BY whid ORDER BY IsActive DESC,LocationId) rn
  FROM dbo.Locations WHERE UPPER(Zone)=N'ISSUE-HOLD'
)
UPDATE l SET IsActive=CASE WHEN e.rn=1 THEN 1 ELSE l.IsActive END,
  Description=CASE WHEN e.rn=1 THEN N'พักของเบิกผลิต รอส่งมอบ' ELSE l.Description END
FROM dbo.Locations l JOIN ExistingHold e ON e.LocationId=l.LocationId;

INSERT dbo.Locations(whid,LocationCode,Zone,Description,IsActive)
SELECT w.whid,
       CONCAT(N'WH-',CONVERT(nvarchar(10),w.whid),N'-ISSUE-HOLD-01'),
       N'ISSUE-HOLD',N'พักของเบิกผลิต รอส่งมอบ',1
FROM dbo.tblWH w
WHERE NOT EXISTS(
  SELECT 1 FROM dbo.Locations l WHERE l.whid=w.whid AND UPPER(l.Zone)=N'ISSUE-HOLD'
);
GO

USE dbWMS;
GO

IF OBJECT_ID(N'dbo.ProductionIssueRequests',N'U') IS NULL OR OBJECT_ID(N'dbo.PickOperations',N'U') IS NULL
  THROW 51000, 'Run ProductionIssueRequests.sql and PickingFourTypes.sql before ProductionIssueHandover.sql.', 1;

DECLARE @drop nvarchar(max)=N'';
SELECT @drop=@drop+N'ALTER TABLE dbo.PickOperations DROP CONSTRAINT '+QUOTENAME(name)+N';'
FROM sys.check_constraints
WHERE parent_object_id=OBJECT_ID(N'dbo.PickOperations') AND definition LIKE N'%ToLocationCode%';
IF LEN(@drop)>0 EXEC sys.sp_executesql @drop;

ALTER TABLE dbo.PickOperations WITH CHECK ADD CONSTRAINT CK_PickOperations_Destination CHECK(
  (PickType='FG' AND ToLocationCode IS NOT NULL)
  OR (PickType IN('RM','PKG','SEMI') AND
      ((ReferenceNo LIKE N'PRD-ISS-%' AND ToLocationCode IS NOT NULL)
       OR (ReferenceNo NOT LIKE N'PRD-ISS-%' AND ToLocationCode IS NULL)))
);
GO

IF OBJECT_ID(N'dbo.ProductionIssueHandoverEvents',N'U') IS NULL
BEGIN
  CREATE TABLE dbo.ProductionIssueHandoverEvents(
    EventId bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_ProductionIssueHandoverEvents PRIMARY KEY,
    IssueId int NOT NULL CONSTRAINT FK_ProductionIssueHandoverEvents_Issue REFERENCES dbo.ProductionIssueRequests(IssueId),
    RequestId uniqueidentifier NOT NULL CONSTRAINT UQ_ProductionIssueHandoverEvents_Request UNIQUE,
    Receiver nvarchar(100) NOT NULL,
    ConfirmedBy nvarchar(100) NOT NULL,
    CreatedAt datetime2 NOT NULL CONSTRAINT DF_ProductionIssueHandoverEvents_CreatedAt DEFAULT SYSDATETIME()
  );
END;
GO

IF OBJECT_ID(N'dbo.ProductionIssueHandoverLines',N'U') IS NULL
BEGIN
  CREATE TABLE dbo.ProductionIssueHandoverLines(
    EventId bigint NOT NULL CONSTRAINT FK_ProductionIssueHandoverLines_Event REFERENCES dbo.ProductionIssueHandoverEvents(EventId),
    PickId int NOT NULL CONSTRAINT FK_ProductionIssueHandoverLines_Pick REFERENCES dbo.PickOperations(PickId),
    Quantity decimal(18,2) NOT NULL CONSTRAINT CK_ProductionIssueHandoverLines_Quantity CHECK(Quantity>0),
    CONSTRAINT PK_ProductionIssueHandoverLines PRIMARY KEY(EventId,PickId)
  );
END;
GO

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.ProductionIssueHandoverLines') AND name=N'IX_ProductionIssueHandoverLines_Pick')
  CREATE INDEX IX_ProductionIssueHandoverLines_Pick ON dbo.ProductionIssueHandoverLines(PickId) INCLUDE(Quantity);
GO

IF OBJECT_ID(N'dbo.RMContainers',N'U') IS NOT NULL
BEGIN
  DECLARE @rmChecks nvarchar(max)=N'';
  SELECT @rmChecks=@rmChecks+N'ALTER TABLE dbo.RMContainers DROP CONSTRAINT '+QUOTENAME(name)+N';'
  FROM sys.check_constraints
  WHERE parent_object_id=OBJECT_ID(N'dbo.RMContainers') AND definition LIKE N'%SEALED%ISSUED%';
  IF LEN(@rmChecks)>0 EXEC sys.sp_executesql @rmChecks;
  ALTER TABLE dbo.RMContainers WITH CHECK ADD CONSTRAINT CK_RMContainers_Status_Handover CHECK(Status IN('SEALED','OPEN','EMPTY','STAGED','ISSUED'));
END;
GO
