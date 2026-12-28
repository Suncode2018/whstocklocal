/* Independent FG-to-PKG usage configuration. This does not read or modify BOM. */
USE dbMaster;
GO

IF OBJECT_ID(N'dbo.tblFGPackageUsage', N'U') IS NULL
BEGIN
  CREATE TABLE dbo.tblFGPackageUsage
  (
    UsageId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_tblFGPackageUsage PRIMARY KEY,
    FGProductId INT NOT NULL,
    PKGProductId INT NOT NULL,
    FGUnitId INT NOT NULL,
    PKGUnitId INT NOT NULL,
    FGQuantity DECIMAL(18,6) NOT NULL,
    PKGQuantity DECIMAL(18,6) NOT NULL,
    Note NVARCHAR(500) NULL,
    IsActive BIT NOT NULL CONSTRAINT DF_tblFGPackageUsage_IsActive DEFAULT(1),
    Revision INT NOT NULL CONSTRAINT DF_tblFGPackageUsage_Revision DEFAULT(1),
    CreatedBy NVARCHAR(100) NOT NULL,
    CreatedAt DATETIME2(3) NOT NULL CONSTRAINT DF_tblFGPackageUsage_CreatedAt DEFAULT(SYSDATETIME()),
    UpdatedBy NVARCHAR(100) NOT NULL,
    UpdatedAt DATETIME2(3) NOT NULL CONSTRAINT DF_tblFGPackageUsage_UpdatedAt DEFAULT(SYSDATETIME()),
    CONSTRAINT FK_tblFGPackageUsage_FG FOREIGN KEY(FGProductId) REFERENCES dbo.T999000093(ProductId),
    CONSTRAINT FK_tblFGPackageUsage_PKG FOREIGN KEY(PKGProductId) REFERENCES dbo.T999000093(ProductId),
    CONSTRAINT FK_tblFGPackageUsage_FGUnit FOREIGN KEY(FGUnitId) REFERENCES dbo.tblUnits(UnitId),
    CONSTRAINT FK_tblFGPackageUsage_PKGUnit FOREIGN KEY(PKGUnitId) REFERENCES dbo.tblUnits(UnitId),
    CONSTRAINT CK_tblFGPackageUsage_Quantities CHECK(FGQuantity > 0 AND PKGQuantity > 0),
    CONSTRAINT CK_tblFGPackageUsage_DifferentProducts CHECK(FGProductId <> PKGProductId),
    CONSTRAINT UQ_tblFGPackageUsage_FG_PKG UNIQUE(FGProductId, PKGProductId)
  );
END;
GO

IF OBJECT_ID(N'dbo.tblFGPackageUsageAudit', N'U') IS NULL
BEGIN
  CREATE TABLE dbo.tblFGPackageUsageAudit
  (
    AuditId BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_tblFGPackageUsageAudit PRIMARY KEY,
    UsageId INT NOT NULL,
    ActionCode VARCHAR(20) NOT NULL,
    Actor NVARCHAR(100) NOT NULL,
    BeforeJson NVARCHAR(MAX) NULL,
    AfterJson NVARCHAR(MAX) NULL,
    CreatedAt DATETIME2(3) NOT NULL CONSTRAINT DF_tblFGPackageUsageAudit_CreatedAt DEFAULT(SYSDATETIME()),
    CONSTRAINT FK_tblFGPackageUsageAudit_Usage FOREIGN KEY(UsageId) REFERENCES dbo.tblFGPackageUsage(UsageId)
  );
  CREATE INDEX IX_tblFGPackageUsageAudit_Usage_CreatedAt ON dbo.tblFGPackageUsageAudit(UsageId, CreatedAt DESC, AuditId DESC);
END;
GO
