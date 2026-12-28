-- รายละเอียด movement รับเข้า/จ่ายออก FG SKU <SKU> วันที่ YYYY-MM-DD
-- ยอดยกมารวม movement ก่อนวันเริ่ม และ ADJUST ที่หมายเหตุ 'ตั้งยอดยกมา'
-- หากไม่มี movement ก่อนวันเริ่ม ยอดยกมาจะเป็น 0; ไม่ได้กำหนดยอดคงเหลือไว้ล่วงหน้า
-- รับเข้า = RECEIVE + RECEIVE_CANCEL + RETURN_IN (สุทธิ)
-- จ่ายออก = LOAD (ยืนยันส่งจริง); ไม่รวมการย้าย/ปรับยอดภายใน
-- ผลลัพธ์ชุดที่ 1 เป็นสรุปทั้ง SKU ทุกคลัง; ชุดที่ 2 เป็นรายการรายละเอียด
-- ยอดสะสมในชุดรายละเอียดเป็นยอดรวม SKU; QtyAfter ที่บันทึกไว้เป็นยอดระดับ Location

SET NOCOUNT ON;

DECLARE @StartDate date = DATEADD(day, -30, CAST(GETDATE() AS date));
DECLARE @EndDate   date = CAST(GETDATE() AS date);
DECLARE @Sku nvarchar(100) = NULL; -- ระบุรหัส SKU
DECLARE @OpeningBalance decimal(18,2) = 0.00;
DECLARE @OpeningAdjustment decimal(18,2) = 0.00;
DECLARE @EndExclusive datetime2(0) = DATEADD(day, 1, CONVERT(datetime2(0), @EndDate));

IF @StartDate IS NULL OR @EndDate IS NULL OR @StartDate > @EndDate
    THROW 51000, N'กรุณาระบุวันที่เริ่มต้นและวันที่สิ้นสุดให้ถูกต้อง', 1;

SELECT @OpeningAdjustment = COALESCE(SUM(t.QtyChange), 0)
FROM dbWMS.dbo.tblStockT999000048s AS t
INNER JOIN dbMaster.dbo.T999000093 AS p ON p.ProductId = t.ProductId
INNER JOIN dbMaster.dbo.T999000088 AS c ON c.CategoryId = p.CategoryId
WHERE p.ProductCode = @Sku
  AND c.CategoryCode = 'FG'
  AND t.CreatedAt < @EndExclusive
  AND t.T999000047 = 'ADJUST'
  AND t.Remark = N'ตั้งยอดยกมา'
  AND NOT EXISTS
  (
      SELECT 1 FROM dbWMS.dbo.tblStockT999000048s AS prior
      WHERE prior.ProductId = t.ProductId
        AND prior.T999000047 IN ('RECEIVE', 'RECEIVE_CANCEL', 'RETURN_IN', 'LOAD')
        AND prior.CreatedAt < t.CreatedAt
  );

SELECT @OpeningBalance = @OpeningAdjustment + COALESCE(SUM(t.QtyChange), 0)
FROM dbWMS.dbo.tblStockT999000048s AS t
INNER JOIN dbMaster.dbo.T999000093 AS p ON p.ProductId = t.ProductId
INNER JOIN dbMaster.dbo.T999000088 AS c ON c.CategoryId = p.CategoryId
WHERE p.ProductCode = @Sku
  AND c.CategoryCode = 'FG'
  AND t.CreatedAt < CONVERT(datetime2(0), @StartDate)
  AND t.T999000047 IN ('RECEIVE', 'RECEIVE_CANCEL', 'RETURN_IN', 'LOAD');

;WITH TxnAll AS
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
        t.CreatedAt
    FROM dbWMS.dbo.tblStockT999000048s AS t
    INNER JOIN dbMaster.dbo.T999000093 AS p
        ON p.ProductId = t.ProductId
    INNER JOIN dbMaster.dbo.T999000088 AS c
        ON c.CategoryId = p.CategoryId
    WHERE p.ProductCode = @Sku
      AND c.CategoryCode = 'FG'
      AND t.CreatedAt < @EndExclusive
      AND t.T999000047 IN ('RECEIVE', 'RECEIVE_CANCEL', 'RETURN_IN', 'LOAD')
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
    FROM TxnAll AS e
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
    INNER JOIN TxnAll AS t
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
    r.AnaNo,
    r.LotNo
INTO #Movement
FROM TxnAll AS t
LEFT JOIN ReceiveLotMap AS r
    ON r.TransId = t.TransId
WHERE t.CreatedAt >= CONVERT(datetime2(0), @StartDate)
  AND t.CreatedAt < @EndExclusive;

-- Result set 1: สรุปยอดทั้ง SKU
SELECT
    @StartDate AS [วันที่เริ่มต้น],
    @EndDate AS [วันที่สิ้นสุด],
    p.ProductCode AS [SKU],
    p.ProductName AS [ชื่อสินค้า],
    N'FG' AS [หมวดสินค้า],
    @OpeningBalance AS [ยอดยกมา],
    @OpeningAdjustment AS [ADJUST ที่รวมในยอดยกมา],
    COALESCE(SUM(CASE WHEN m.T999000047 IN ('RECEIVE', 'RECEIVE_CANCEL', 'RETURN_IN')
                      THEN m.QtyChange ELSE 0 END), 0) AS [ยอดรับเข้า],
    COALESCE(SUM(CASE WHEN m.T999000047 = 'LOAD' AND m.QtyChange < 0
                      THEN -m.QtyChange ELSE 0 END), 0) AS [ยอดจ่ายออก],
    @OpeningBalance
      + COALESCE(SUM(CASE WHEN m.T999000047 IN ('RECEIVE', 'RECEIVE_CANCEL', 'RETURN_IN')
                          THEN m.QtyChange ELSE 0 END), 0)
      - COALESCE(SUM(CASE WHEN m.T999000047 = 'LOAD' AND m.QtyChange < 0
                          THEN -m.QtyChange ELSE 0 END), 0) AS [ยอดยกไป]
FROM dbMaster.dbo.T999000093 AS p
LEFT JOIN #Movement AS m
    ON m.ProductId = p.ProductId
WHERE p.ProductCode = @Sku
GROUP BY p.ProductCode, p.ProductName;

-- Result set 2: รายการรับเข้า/จ่ายออก เรียงตามเวลา; ยอดสะสมเริ่มจากยอดยกมาที่คำนวณได้
;WITH Running AS
(
    SELECT
        m.*,
        SUM(COALESCE(m.QtyChange, 0)) OVER
        (
            ORDER BY m.CreatedAt, m.TransId
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS NetChangeToDate
    FROM #Movement AS m
)
SELECT
    @StartDate AS [วันที่เริ่มต้น],
    @EndDate AS [วันที่สิ้นสุด],
    r.CreatedAt AS [วันเวลาเคลื่อนไหว],
    p.ProductCode AS [SKU],
    p.ProductName AS [ชื่อสินค้า],
    N'FG' AS [หมวดสินค้า],
    w.whname AS [คลัง],
    r.whid AS [รหัสคลัง],
    r.LocationCode AS [Location],
    r.T999000047 AS [ประเภทรายการ],
    CASE r.T999000047
        WHEN 'RECEIVE' THEN N'รับเข้า'
        WHEN 'RECEIVE_CANCEL' THEN N'ยกเลิกรับเข้า'
        WHEN 'RETURN_IN' THEN N'รับคืนเข้า'
        WHEN 'LOAD' THEN N'จ่ายออก'
    END AS [ประเภทรับ/จ่าย],
    r.AnaNo AS [AnaNo],
    r.LotNo AS [LotNo],
    r.RefDocNo AS [เลขที่เอกสาร],
    CASE WHEN r.QtyChange > 0 THEN r.QtyChange ELSE 0 END AS [จำนวนเข้า],
    CASE WHEN r.QtyChange < 0 THEN -r.QtyChange ELSE 0 END AS [จำนวนออก],
    r.QtyChange AS [เปลี่ยนแปลงสุทธิ],
    @OpeningBalance + r.NetChangeToDate - COALESCE(r.QtyChange, 0) AS [ยอดก่อนรายการ],
    @OpeningBalance + r.NetChangeToDate AS [ยอดสะสมหลังรายการ],
    r.QtyAfter AS [ยอดหลังรายการตาม Ledger (Location)],
    r.CreatedBy AS [ผู้ทำรายการ],
    r.Remark AS [หมายเหตุ],
    r.TransId AS [รหัสรายการ]
FROM Running AS r
INNER JOIN dbMaster.dbo.T999000093 AS p
    ON p.ProductId = r.ProductId
LEFT JOIN dbMaster.dbo.tblWH AS w
    ON w.whid = r.whid
ORDER BY r.CreatedAt, r.TransId;

DROP TABLE #Movement;
