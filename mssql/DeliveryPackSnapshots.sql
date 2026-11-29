USE dbWMS;
GO
IF OBJECT_ID(N'dbo.DeliveryLines',N'U') IS NULL
 THROW 51000,N'Install DeliveryOrders.sql before DeliveryPackSnapshots.sql.',1;
IF COL_LENGTH(N'dbo.DeliveryLines',N'PackVersionId') IS NULL ALTER TABLE dbo.DeliveryLines ADD PackVersionId INT NULL;
IF COL_LENGTH(N'dbo.DeliveryLines',N'PackUnit') IS NULL ALTER TABLE dbo.DeliveryLines ADD PackUnit NVARCHAR(30) NULL;
IF COL_LENGTH(N'dbo.DeliveryLines',N'UnitsPerPack') IS NULL ALTER TABLE dbo.DeliveryLines ADD UnitsPerPack DECIMAL(18,6) NULL;
IF COL_LENGTH(N'dbo.DeliveryLines',N'StockUnitLabel') IS NULL ALTER TABLE dbo.DeliveryLines ADD StockUnitLabel NVARCHAR(30) NULL;
IF COL_LENGTH(N'dbo.DeliveryLines',N'InnerPackUnit') IS NULL ALTER TABLE dbo.DeliveryLines ADD InnerPackUnit NVARCHAR(30) NULL;
IF COL_LENGTH(N'dbo.DeliveryLines',N'UnitsPerInnerPack') IS NULL ALTER TABLE dbo.DeliveryLines ADD UnitsPerInnerPack DECIMAL(18,6) NULL;
IF COL_LENGTH(N'dbo.DeliveryLines',N'OuterPackUnit') IS NULL ALTER TABLE dbo.DeliveryLines ADD OuterPackUnit NVARCHAR(30) NULL;
IF COL_LENGTH(N'dbo.DeliveryLines',N'PacksPerOuter') IS NULL ALTER TABLE dbo.DeliveryLines ADD PacksPerOuter INT NULL;
GO
