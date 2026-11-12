USE dbWMS;
SET XACT_ABORT ON;
BEGIN T999000014;
IF COL_LENGTH('dbo.StoragePlans','InboundReceiptId') IS NULL
 ALTER TABLE dbo.StoragePlans ADD InboundReceiptId int NULL REFERENCES dbo.InboundReceipts(ReceiptId);
COMMIT;
