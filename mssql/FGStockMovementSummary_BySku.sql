-- สรุปความเคลื่อนไหวสินค้า FG เฉพาะ SKU <SKU> ตามช่วงวันที่
-- อ่านอย่างเดียว: dbWMS.dbo.tblStockT999000048s และ dbMaster.dbo.T999000093/T999000088
-- วันที่สิ้นสุดเป็นวันรวม (inclusive); @WhId = NULL หมายถึงรวมทุกคลัง
-- ยอดเข้า/ออกคำนวณจากเครื่องหมายของ QtyChange; การย้าย location จึงมีทั้งออกและเข้า
-- ยอดยกมาเริ่มจาก QtyAfter - QtyChange ของรายการแรกในแต่ละคลัง/สินค้า/location
-- หากสินค้าไม่มีประวัติ ledger ก่อนช่วงวันที่ ยอดยกมาอาจไม่ครบ ต้องตรวจสอบยอดตั้งต้น

SET NOCOUNT ON;

DECLARE @StartDate date = DATEADD(day, -30, CAST(GETDATE() AS date));
DECLARE @EndDate   date = CAST(GETDATE() AS date);
DECLARE @WhId int = NULL; -- เช่น 1; NULL = ทุกคลัง
DECLARE @Sku nvarchar(100) = NULL; -- ระบุรหัส SKU
DECLARE @EndExclusive datetime2(0) = DATEADD(day, 1, CONVERT(datetime2(0), @EndDate));

IF @StartDate IS NULL OR @EndDate IS NULL OR @StartDate > @EndDate
    THROW 51000, N'กรุณาระบุวันที่เริ่มต้นและวันที่สิ้นสุดให้ถูกต้อง', 1;

;WITH Ledger AS
(
    SELECT
        t.whid,
        t.ProductId,
        t.LocationCode,
        t.TransId,
        t.CreatedAt,
        t.QtyChange,
        t.QtyAfter,
        ROW_NUMBER() OVER
        (
            PARTITION BY t.whid, t.ProductId, t.LocationCode
            ORDER BY t.CreatedAt, t.TransId
        ) AS EventNo
    FROM dbWMS.dbo.tblStockT999000048s AS t
    INNER JOIN dbMaster.dbo.T999000093 AS p
        ON p.ProductId = t.ProductId
    INNER JOIN dbMaster.dbo.T999000088 AS c
        ON c.CategoryId = p.CategoryId
    WHERE c.CategoryCode = 'FG'
      AND p.ProductCode = @Sku
      AND t.CreatedAt < @EndExclusive
      AND (@WhId IS NULL OR t.whid = @WhId)
),
ByLocation AS
(
    SELECT
        whid,
        ProductId,
        LocationCode,
        SUM(CASE WHEN EventNo = 1
                 THEN COALESCE(QtyAfter, 0) - COALESCE(QtyChange, 0)
                 ELSE 0 END)
        + SUM(CASE WHEN CreatedAt < CONVERT(datetime2(0), @StartDate)
                   THEN COALESCE(QtyChange, 0)
                   ELSE 0 END) AS OpeningQuantity,
        SUM(CASE WHEN CreatedAt >= CONVERT(datetime2(0), @StartDate)
                       AND CreatedAt < @EndExclusive
                       AND QtyChange > 0
                 THEN QtyChange ELSE 0 END) AS InQuantity,
        SUM(CASE WHEN CreatedAt >= CONVERT(datetime2(0), @StartDate)
                       AND CreatedAt < @EndExclusive
                       AND QtyChange < 0
                 THEN -QtyChange ELSE 0 END) AS OutQuantity,
        SUM(CASE WHEN CreatedAt >= CONVERT(datetime2(0), @StartDate)
                       AND CreatedAt < @EndExclusive
                 THEN 1 ELSE 0 END) AS MovementCount
    FROM Ledger
    GROUP BY whid, ProductId, LocationCode
),
ByProduct AS
(
    SELECT
        ProductId,
        SUM(OpeningQuantity) AS OpeningQuantity,
        SUM(InQuantity) AS InQuantity,
        SUM(OutQuantity) AS OutQuantity,
        SUM(MovementCount) AS MovementCount
    FROM ByLocation
    GROUP BY ProductId
)
SELECT
    @StartDate AS [วันที่เริ่มต้น],
    @EndDate AS [วันที่สิ้นสุด],
    p.ProductCode AS [SKU],
    p.ProductName AS [ชื่อสินค้า],
    N'FG' AS [FG],
    b.OpeningQuantity AS [ยอดยกมา],
    b.InQuantity AS [ยอดรับเข้า],
    b.OutQuantity AS [ยอดจ่ายออก],
    b.OpeningQuantity + b.InQuantity - b.OutQuantity AS [ยอดยกไป]
FROM ByProduct AS b
INNER JOIN dbMaster.dbo.T999000093 AS p
    ON p.ProductId = b.ProductId
WHERE b.MovementCount > 0
ORDER BY p.ProductCode;
