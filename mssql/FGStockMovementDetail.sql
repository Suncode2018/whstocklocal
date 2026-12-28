-- รายละเอียดความเคลื่อนไหวสินค้า FG เฉพาะ SKU <SKU>
-- อ่านอย่างเดียวจาก stock ledger; แสดงหนึ่งแถวต่อรายการ T999000147
-- วันที่สิ้นสุดเป็นวันรวม (inclusive); @WhId = NULL หมายถึงรวมทุกคลัง
-- ยอดก่อน/หลังรายการและยอดสะสมคำนวณแยกตามคลัง + SKU + location
-- การย้าย location จะแสดงเป็นรายการออกจากต้นทางและรายการเข้าปลายทาง

SET NOCOUNT ON;

DECLARE @StartDate date = DATEADD(day, -30, CAST(GETDATE() AS date));
DECLARE @EndDate   date = CAST(GETDATE() AS date);
DECLARE @WhId int = NULL; -- เช่น 1; NULL = ทุกคลัง
DECLARE @Sku nvarchar(100) = NULL; -- ระบุรหัส SKU
DECLARE @EndExclusive datetime2(0) = DATEADD(day, 1, CONVERT(datetime2(0), @EndDate));

IF @StartDate IS NULL OR @EndDate IS NULL OR @StartDate > @EndDate
    THROW 51000, N'กรุณาระบุวันที่เริ่มต้นและวันที่สิ้นสุดให้ถูกต้อง', 1;

;WITH Events AS
(
    SELECT
        t.TransId,
        t.whid,
        t.ProductId,
        t.LocationCode,
        t.T999000047,
        t.QtyChange,
        t.QtyAfter,
        t.RefDocNo,
        t.Remark,
        t.CreatedBy,
        t.CreatedAt,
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
Balances AS
(
    SELECT
        e.*,
        SUM(CASE WHEN e.EventNo = 1
                 THEN COALESCE(e.QtyAfter, 0) - COALESCE(e.QtyChange, 0)
                 ELSE 0 END) OVER
        (
            PARTITION BY e.whid, e.ProductId, e.LocationCode
        )
        + SUM(COALESCE(e.QtyChange, 0)) OVER
        (
            PARTITION BY e.whid, e.ProductId, e.LocationCode
            ORDER BY e.CreatedAt, e.TransId
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS CalculatedBalanceAfter
    FROM Events AS e
),
Detailed AS
(
    SELECT
        b.*,
        LAG(b.CalculatedBalanceAfter) OVER
        (
            PARTITION BY b.whid, b.ProductId, b.LocationCode
            ORDER BY b.CreatedAt, b.TransId
        ) AS PreviousCalculatedBalance
    FROM Balances AS b
)
SELECT
    @StartDate AS [วันที่เริ่มต้น],
    @EndDate AS [วันที่สิ้นสุด],
    d.CreatedAt AS [วันเวลาเคลื่อนไหว],
    p.ProductCode AS [SKU],
    p.ProductName AS [ชื่อสินค้า],
    c.CategoryCode AS [หมวดสินค้า],
    w.whname AS [คลัง],
    d.whid AS [รหัสคลัง],
    d.LocationCode AS [Location],
    d.T999000047 AS [ประเภทรายการ],
    d.RefDocNo AS [เลขที่เอกสาร],
    CASE WHEN d.QtyChange > 0 THEN d.QtyChange ELSE 0 END AS [จำนวนเข้า],
    CASE WHEN d.QtyChange < 0 THEN -d.QtyChange ELSE 0 END AS [จำนวนออก],
    d.QtyChange AS [เปลี่ยนแปลงสุทธิ],
    COALESCE(d.PreviousCalculatedBalance,
             COALESCE(d.QtyAfter, 0) - COALESCE(d.QtyChange, 0)) AS [ยอดก่อนรายการ],
    d.CalculatedBalanceAfter AS [ยอดสะสมหลังรายการ],
    d.QtyAfter AS [ยอดหลังรายการตาม Ledger],
    d.CalculatedBalanceAfter - COALESCE(d.QtyAfter, 0) AS [ผลต่างยอดสะสมกับ Ledger],
    d.CreatedBy AS [ผู้ทำรายการ],
    d.Remark AS [หมายเหตุ],
    d.TransId AS [รหัสรายการ]
FROM Detailed AS d
INNER JOIN dbMaster.dbo.T999000093 AS p
    ON p.ProductId = d.ProductId
INNER JOIN dbMaster.dbo.T999000088 AS c
    ON c.CategoryId = p.CategoryId
LEFT JOIN dbMaster.dbo.tblWH AS w
    ON w.whid = d.whid
WHERE d.CreatedAt >= CONVERT(datetime2(0), @StartDate)
  AND d.CreatedAt < @EndExclusive
ORDER BY d.CreatedAt, d.whid, d.LocationCode, d.TransId;
