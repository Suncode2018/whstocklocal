USE dbWMS;
IF OBJECT_ID('dbo.DeliveryOrders','U') IS NULL
CREATE TABLE dbo.DeliveryOrders (
 DeliveryId INT IDENTITY PRIMARY KEY, RequestId UNIQUEIDENTIFIER NOT NULL UNIQUE, DeliveryNo NVARCHAR(40) NOT NULL UNIQUE,
 DeliveryType VARCHAR(12) NOT NULL CHECK(DeliveryType IN('CUSTOMER','CLINIC','FULFILLMENT')),
 Ownership VARCHAR(8) NOT NULL CHECK(Ownership IN('CUSTOMER','COMPANY')), WhId INT NOT NULL,
 DestinationName NVARCHAR(150) NOT NULL, BranchName NVARCHAR(100) NULL, TaxId VARCHAR(13) NULL,
 BillingAddress NVARCHAR(500) NULL, ShippingAddress NVARCHAR(500) NOT NULL, ContactName NVARCHAR(100) NOT NULL, Phone NVARCHAR(50) NOT NULL,
 DeliveryDate DATE NOT NULL, PoNo NVARCHAR(60) NULL, SoNo NVARCHAR(255) NULL, Note NVARCHAR(500) NULL,
 Status VARCHAR(10) NOT NULL DEFAULT 'DRAFT' CHECK(Status IN('DRAFT','SENT','RECEIVED','CANCELLED')),
 Carrier NVARCHAR(100) NULL, TrackingNo NVARCHAR(100) NULL, VehicleNo NVARCHAR(30) NULL, Cartons INT NULL,
 CreatedBy NVARCHAR(50) NOT NULL, CreatedAt DATETIME2 NOT NULL DEFAULT SYSDATETIME(), SentBy NVARCHAR(50) NULL, SentAt DATETIME2 NULL,
 ReceivedBy NVARCHAR(100) NULL, ReceivedAt DATETIME2 NULL,
 CONSTRAINT CK_DeliveryOrders_Ownership CHECK((DeliveryType='CUSTOMER' AND Ownership='CUSTOMER') OR (DeliveryType='FULFILLMENT' AND Ownership='COMPANY') OR DeliveryType='CLINIC')
);
IF COL_LENGTH('dbo.DeliveryOrders','SoNo') IS NOT NULL AND COL_LENGTH('dbo.DeliveryOrders','SoNo')<510
 ALTER TABLE dbo.DeliveryOrders ALTER COLUMN SoNo NVARCHAR(255) NULL;
IF OBJECT_ID('dbo.DeliveryLines','U') IS NULL
CREATE TABLE dbo.DeliveryLines (
 LineId INT IDENTITY PRIMARY KEY, DeliveryId INT NOT NULL REFERENCES dbo.DeliveryOrders(DeliveryId), ProductId INT NOT NULL,
 LocationCode NVARCHAR(50) NOT NULL, Quantity DECIMAL(18,2) NOT NULL CHECK(Quantity>0),
 ProductCode NVARCHAR(100) NOT NULL, ProductName NVARCHAR(500) NOT NULL, UOM NVARCHAR(100) NULL,
 CONSTRAINT UQ_DeliveryLines UNIQUE(DeliveryId,ProductId,LocationCode)
);
-- Packaging ratios are snapshotted per line so reprints keep their original meaning.
IF COL_LENGTH('dbo.DeliveryLines','PackVersionId') IS NULL ALTER TABLE dbo.DeliveryLines ADD PackVersionId INT NULL;
IF COL_LENGTH('dbo.DeliveryLines','PackUnit') IS NULL ALTER TABLE dbo.DeliveryLines ADD PackUnit NVARCHAR(30) NULL;
IF COL_LENGTH('dbo.DeliveryLines','UnitsPerPack') IS NULL ALTER TABLE dbo.DeliveryLines ADD UnitsPerPack DECIMAL(18,6) NULL;
IF COL_LENGTH('dbo.DeliveryLines','StockUnitLabel') IS NULL ALTER TABLE dbo.DeliveryLines ADD StockUnitLabel NVARCHAR(30) NULL;
IF COL_LENGTH('dbo.DeliveryLines','InnerPackUnit') IS NULL ALTER TABLE dbo.DeliveryLines ADD InnerPackUnit NVARCHAR(30) NULL;
IF COL_LENGTH('dbo.DeliveryLines','UnitsPerInnerPack') IS NULL ALTER TABLE dbo.DeliveryLines ADD UnitsPerInnerPack DECIMAL(18,6) NULL;
IF COL_LENGTH('dbo.DeliveryLines','OuterPackUnit') IS NULL ALTER TABLE dbo.DeliveryLines ADD OuterPackUnit NVARCHAR(30) NULL;
IF COL_LENGTH('dbo.DeliveryLines','PacksPerOuter') IS NULL ALTER TABLE dbo.DeliveryLines ADD PacksPerOuter INT NULL;
IF OBJECT_ID('dbo.DeliveryCustody','U') IS NULL
CREATE TABLE dbo.DeliveryCustody (
 LineId INT PRIMARY KEY REFERENCES dbo.DeliveryLines(LineId), Quantity DECIMAL(18,2) NOT NULL,
 Status VARCHAR(14) NOT NULL CHECK(Status IN('IN_TRANSIT','AT_DESTINATION')),
 SentAt DATETIME2 NOT NULL DEFAULT SYSDATETIME(), ReceivedAt DATETIME2 NULL
);
