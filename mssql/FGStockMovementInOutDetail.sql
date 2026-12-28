-- รายละเอียดเฉพาะรับเข้า/จ่ายออกสินค้า FG SKU <SKU> พร้อม ANA/LOT รับเข้า
-- อ่านอย่างเดียวจาก stock ledger; แสดงหนึ่งแถวต่อรายการ T999000147
-- วันที่สิ้นสุดเป็นวันรวม (inclusive); @WhId = NULL หมายถึงรวมทุกคลัง
-- ยอดยกมา/ยกไป และยอดก่อน/หลังรายการคำนวณแยกตามคลัง + SKU + location
-- ยอดยกมา/ยกไปเป็นยอดระดับ location จึงแสดงซ้ำในแต่ละแถว movement ของ location เดียวกัน
-- แสดง RECEIVE, RECEIVE_CANCEL, RETURN_IN และ LOAD; ไม่แสดงการย้าย/ปรับยอดภายใน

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
        ) AS CalculatedBalanceAfter,
        SUM(CASE WHEN e.EventNo = 1
                 THEN COALESCE(e.QtyAfter, 0) - COALESCE(e.QtyChange, 0)
                 ELSE 0 END) OVER
        (
            PARTITION BY e.whid, e.ProductId, e.LocationCode
        )
        + SUM(CASE WHEN e.CreatedAt < CONVERT(datetime2(0), @StartDate)
                   THEN COALESCE(e.QtyChange, 0)
                   ELSE 0 END) OVER
        (
            PARTITION BY e.whid, e.ProductId, e.LocationCode
        ) AS OpeningBalance,
        SUM(CASE WHEN e.CreatedAt >= CONVERT(datetime2(0), @StartDate)
                       AND e.CreatedAt < @EndExclusive
                 THEN COALESCE(e.QtyChange, 0)
                 ELSE 0 END) OVER
        (
            PARTITION BY e.whid, e.ProductId, e.LocationCode
        ) AS PeriodNetChange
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
),
ReceiveEvents AS
(
    SELECT
        e.TransId,
        ROW_NUMBER() OVER
        (
            PARTITION BY e.RefDocNo, e.whid, e.ProductId, e.LocationCode, e.QtyChange
            ORDER BY e.CreatedAt, e.TransId
        ) AS MatchNo
    FROM Events AS e
    WHERE e.T999000047 = 'RECEIVE'
),
ReceiveLots AS
(
    SELECT
        o.ReceiveNo,
        o.WhId,
        l.ProductId,
        r.LocationCode,
        r.Quantity,
        l.AnaNo,
        COALESCE(NULLIF(r.LotNo, N''), l.ProductionLotNo) AS LotNo,
        ROW_NUMBER() OVER
        (
            PARTITION BY o.ReceiveNo, o.WhId, l.ProductId, r.LocationCode, r.Quantity
            ORDER BY r.ReceivedAt, r.ReceiptId
        ) AS MatchNo
    FROM dbWMS.dbo.InboundReceipts AS r
    INNER JOIN dbWMS.dbo.InboundLines AS l
        ON l.LineId = r.LineId
    INNER JOIN dbWMS.dbo.InboundOrders AS o
        ON o.InboundId = l.InboundId
    WHERE l.ProductId IN
    (
        SELECT ProductId
        FROM dbMaster.dbo.T999000093
        WHERE ProductCode = @Sku
    )
      AND r.ReceivedAt < @EndExclusive
),
ReceiveLotMap AS
(
    SELECT e.TransId, r.AnaNo, r.LotNo
    FROM ReceiveEvents AS e
    INNER JOIN Events AS t
        ON t.TransId = e.TransId
    INNER JOIN ReceiveLots AS r
        ON r.ReceiveNo = t.RefDocNo
       AND r.WhId = t.whid
       AND r.ProductId = t.ProductId
       AND r.LocationCode = t.LocationCode
       AND r.Quantity = t.QtyChange
       AND r.MatchNo = e.MatchNo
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
    CASE d.T999000047
        WHEN 'RECEIVE' THEN N'รับเข้า'
        WHEN 'RECEIVE_CANCEL' THEN N'ยกเลิกรับเข้า'
        WHEN 'RETURN_IN' THEN N'รับคืนเข้า'
        WHEN 'LOAD' THEN N'จ่ายออก'
    END AS [ประเภทรับ/จ่าย],
    lot.AnaNo AS [AnaNo],
    lot.LotNo AS [LotNo],
    d.RefDocNo AS [เลขที่เอกสาร],
    d.OpeningBalance AS [ยอดยกมา],
    CASE WHEN d.QtyChange > 0 THEN d.QtyChange ELSE 0 END AS [จำนวนเข้า],
    CASE WHEN d.QtyChange < 0 THEN -d.QtyChange ELSE 0 END AS [จำนวนออก],
    d.QtyChange AS [เปลี่ยนแปลงสุทธิ],
    d.OpeningBalance + d.PeriodNetChange AS [ยอดยกไป],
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
LEFT JOIN ReceiveLotMap AS lot
    ON lot.TransId = d.TransId
WHERE d.CreatedAt >= CONVERT(datetime2(0), @StartDate)
  AND d.CreatedAt < @EndExclusive
  AND d.T999000047 IN ('RECEIVE', 'RECEIVE_CANCEL', 'RETURN_IN', 'LOAD')
ORDER BY d.CreatedAt, d.whid, d.LocationCode, d.TransId;
