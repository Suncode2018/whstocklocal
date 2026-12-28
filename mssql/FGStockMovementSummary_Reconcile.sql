-- สรุป/ตรวจยอดเคลื่อนไหว FG SKU <SKU> วันที่ YYYY-MM-DD
-- อ่านอย่างเดียว; วันที่สิ้นสุดนับรวม และ @WhId = NULL หมายถึงรวมทุกคลัง
-- ยอดรับเข้า = RECEIVE + RECEIVE_CANCEL + RETURN_IN (สุทธิ)
-- ยอดจ่ายออก = LOAD ซึ่งเป็นการยืนยันส่งจริง; ไม่รวมการย้ายภายใน
-- ยอดยกมา/ยกไปคำนวณรวมทุก location จาก stock ledger

SET NOCOUNT ON;

DECLARE @StartDate date = DATEADD(day, -30, CAST(GETDATE() AS date));
DECLARE @EndDate   date = CAST(GETDATE() AS date);
DECLARE @WhId int = NULL; -- ระบุ whid หากต้องการดูเฉพาะคลัง
DECLARE @Sku nvarchar(100) = NULL; -- ระบุรหัส SKU
DECLARE @EndExclusive datetime2(0) = DATEADD(day, 1, CONVERT(datetime2(0), @EndDate));

DECLARE @ExpectedOpening decimal(18,2) = NULL;
DECLARE @ExpectedIn decimal(18,2) = NULL;
DECLARE @ExpectedOut decimal(18,2) = NULL;
DECLARE @ExpectedClosing decimal(18,2) = NULL;

IF @StartDate IS NULL OR @EndDate IS NULL OR @StartDate > @EndDate
    THROW 51000, N'กรุณาระบุวันที่เริ่มต้นและวันที่สิ้นสุดให้ถูกต้อง', 1;

;WITH Ledger AS
(
    SELECT
        t.whid,
        t.ProductId,
        t.LocationCode,
        t.TransId,
        t.T999000047,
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
    WHERE p.ProductCode = @Sku
      AND c.CategoryCode = 'FG'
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
                       AND T999000047 IN ('RECEIVE', 'RECEIVE_CANCEL', 'RETURN_IN')
                 THEN COALESCE(QtyChange, 0) ELSE 0 END) AS InQuantity,
        SUM(CASE WHEN CreatedAt >= CONVERT(datetime2(0), @StartDate)
                       AND CreatedAt < @EndExclusive
                       AND T999000047 = 'LOAD' AND QtyChange < 0
                 THEN -QtyChange ELSE 0 END) AS OutQuantity,
        SUM(CASE WHEN CreatedAt >= CONVERT(datetime2(0), @StartDate)
                       AND CreatedAt < @EndExclusive
                 THEN COALESCE(QtyChange, 0) ELSE 0 END) AS AllMovementNetChange,
        SUM(CASE WHEN CreatedAt >= CONVERT(datetime2(0), @StartDate)
                       AND CreatedAt < @EndExclusive
                 THEN 1 ELSE 0 END) AS MovementCount
    FROM Ledger
    GROUP BY whid, ProductId, LocationCode
),
Totals AS
(
    SELECT
        ProductId,
        SUM(OpeningQuantity) AS OpeningQuantity,
        SUM(InQuantity) AS InQuantity,
        SUM(OutQuantity) AS OutQuantity,
        SUM(AllMovementNetChange) AS AllMovementNetChange,
        SUM(MovementCount) AS MovementCount
    FROM ByLocation
    GROUP BY ProductId
)
SELECT
    @StartDate AS [วันที่เริ่มต้น],
    @EndDate AS [วันที่สิ้นสุด],
    p.ProductCode AS [SKU],
    p.ProductName AS [ชื่อสินค้า],
    N'FG' AS [หมวดสินค้า],
    COALESCE(t.OpeningQuantity, 0) AS [ยอดยกมา],
    COALESCE(t.InQuantity, 0) AS [ยอดรับเข้า],
    COALESCE(t.OutQuantity, 0) AS [ยอดจ่ายออก],
    COALESCE(t.OpeningQuantity, 0)
        + COALESCE(t.InQuantity, 0)
        - COALESCE(t.OutQuantity, 0) AS [ยอดยกไปตามรับเข้า-จ่ายออก],
    COALESCE(t.OpeningQuantity, 0)
        + COALESCE(t.AllMovementNetChange, 0) AS [ยอดยกไปตาม Ledger ทุกประเภท],
    @ExpectedOpening AS [ยอดยกมาตามที่ระบุ],
    @ExpectedIn AS [ยอดรับเข้าตามที่ระบุ],
    @ExpectedOut AS [ยอดจ่ายออกตามที่ระบุ],
    @ExpectedClosing AS [ยอดยกไปตามที่ระบุ],
    CASE WHEN t.ProductId IS NULL THEN N'ไม่พบ movement ในช่วงวันที่'
         WHEN ABS(COALESCE(t.OpeningQuantity, 0) - @ExpectedOpening) < 0.01
          AND ABS(COALESCE(t.InQuantity, 0) - @ExpectedIn) < 0.01
          AND ABS(COALESCE(t.OutQuantity, 0) - @ExpectedOut) < 0.01
          AND ABS(COALESCE(t.OpeningQuantity, 0) + COALESCE(t.InQuantity, 0)
                  - COALESCE(t.OutQuantity, 0) - @ExpectedClosing) < 0.01
          AND ABS(COALESCE(t.OpeningQuantity, 0)
                  + COALESCE(t.AllMovementNetChange, 0) - @ExpectedClosing) < 0.01
         THEN N'ยอดตรงกับที่ระบุ'
         ELSE N'ยอดจริงต่างจากที่ระบุ กรุณาตรวจรายการ movement' END AS [ผลตรวจ]
FROM dbMaster.dbo.T999000093 AS p
INNER JOIN dbMaster.dbo.T999000088 AS c
    ON c.CategoryId = p.CategoryId
LEFT JOIN Totals AS t
    ON t.ProductId = p.ProductId
WHERE p.ProductCode = @Sku
  AND c.CategoryCode = 'FG';
