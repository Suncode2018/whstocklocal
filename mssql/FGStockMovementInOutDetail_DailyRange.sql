-- รายละเอียด movement รับเข้า/จ่ายออก FG SKU <SKU> แยกรายวัน YYYY-MM-DD ถึง YYYY-MM-DD
-- ยอดยกมารวม movement ก่อนช่วง; ADJUST ทุกหมายเหตุแสดงเป็นรายการแยกและรวมในยอดสุทธิ
-- หากไม่มี movement ก่อนวันเริ่ม ยอดยกมาจะเป็น 0; วันถัดไปใช้ยอดยกไปของวันก่อน
-- รับเข้า = RECEIVE + RECEIVE_CANCEL + RETURN_IN (สุทธิ)
-- จ่ายออก = LOAD ภายนอก; LOAD ที่มี SHIP_RECEIVE อ้างอิงเอกสารเดียวกันเป็นโอนคลัง จึงไม่นับเป็นจ่ายออกสุทธิ
-- ผลลัพธ์ชุดที่ 1 เป็นสรุปทั้ง SKU ทุกคลัง; ชุดที่ 2 เป็นรายการรายละเอียด
-- รูปแบบตัวเลข: FG ไม่เติมศูนย์ทศนิยมท้าย; RM แสดงทศนิยม 4 ตำแหน่ง
-- ยอดสะสมในชุดรายละเอียดเป็นยอดสุทธิ SKU โดยไม่นับ LOAD ของเอกสารโอนคลังซ้ำเป็นยอดจ่ายออก
-- QtyAfter ที่บันทึกไว้เป็นยอดระดับ Location

SET NOCOUNT ON;

DECLARE @StartDate date = DATEADD(day, -30, CAST(GETDATE() AS date));
DECLARE @EndDate   date = CAST(GETDATE() AS date);
DECLARE @Sku nvarchar(100) = NULL; -- ระบุรหัส SKU
DECLARE @CategoryCode varchar(4);
DECLARE @OpeningBalance decimal(18,2) = 0.00;
DECLARE @OpeningAdjustment decimal(18,2) = 0.00;
DECLARE @EndExclusive datetime2(0) = DATEADD(day, 1, CONVERT(datetime2(0), @EndDate));

SELECT @CategoryCode = c.CategoryCode
FROM dbMaster.dbo.T999000093 AS p
INNER JOIN dbMaster.dbo.T999000088 AS c ON c.CategoryId = p.CategoryId
WHERE p.ProductCode = @Sku;

IF @CategoryCode IS NULL
    THROW 51000, N'ไม่พบ SKU ที่ระบุ', 1;

IF @StartDate IS NULL OR @EndDate IS NULL OR @StartDate > @EndDate
    THROW 51000, N'กรุณาระบุวันที่เริ่มต้นและวันที่สิ้นสุดให้ถูกต้อง', 1;

SELECT @OpeningAdjustment = COALESCE(SUM(t.QtyChange), 0)
FROM dbWMS.dbo.tblStockT999000048s AS t
INNER JOIN dbMaster.dbo.T999000093 AS p ON p.ProductId = t.ProductId
INNER JOIN dbMaster.dbo.T999000088 AS c ON c.CategoryId = p.CategoryId
WHERE p.ProductCode = @Sku
  AND c.CategoryCode = @CategoryCode
  AND t.CreatedAt < CONVERT(datetime2(0), @StartDate)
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
  AND c.CategoryCode = @CategoryCode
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
        CASE WHEN t.T999000047 = 'LOAD' AND EXISTS
        (
            SELECT 1
            FROM dbWMS.dbo.tblStockT999000048s AS T999000162
            WHERE T999000162.ProductId = t.ProductId
              AND T999000162.RefDocNo = t.RefDocNo
              AND T999000162.T999000047 = 'SHIP_RECEIVE'
        ) THEN 1 ELSE 0 END AS IsWarehouseTransfer,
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
      AND c.CategoryCode = @CategoryCode
      AND t.CreatedAt < @EndExclusive
      AND (t.T999000047 IN ('RECEIVE', 'RECEIVE_CANCEL', 'RETURN_IN', 'LOAD') OR t.T999000047 = 'ADJUST')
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
    t.IsWarehouseTransfer,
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

-- Result set 1: สรุปแยกวัน โดยยกยอดปิดของวันก่อนมาเป็นยอดเปิดวันถัดไป
;WITH DateSeries AS
(
    SELECT @StartDate AS MovementDate
    UNION ALL
    SELECT DATEADD(day, 1, MovementDate)
    FROM DateSeries
    WHERE MovementDate < @EndDate
),
DailyMovement AS
(
    SELECT
        CONVERT(date, m.CreatedAt) AS MovementDate,
        SUM(CASE WHEN m.T999000047 IN ('RECEIVE', 'RECEIVE_CANCEL', 'RETURN_IN')
                 THEN COALESCE(m.QtyChange, 0) ELSE 0 END) AS InQuantity,
        SUM(CASE WHEN m.T999000047 = 'LOAD' AND m.QtyChange < 0 AND m.IsWarehouseTransfer = 0
                 THEN -m.QtyChange ELSE 0 END) AS OutQuantity,
        SUM(CASE WHEN m.T999000047 = 'ADJUST'
                 THEN COALESCE(m.QtyChange, 0) ELSE 0 END) AS AdjustmentQuantity
    FROM #Movement AS m
    GROUP BY CONVERT(date, m.CreatedAt)
),
Daily AS
(
    SELECT
        d.MovementDate,
        COALESCE(m.InQuantity, 0) AS InQuantity,
        COALESCE(m.OutQuantity, 0) AS OutQuantity,
        COALESCE(m.AdjustmentQuantity, 0) AS AdjustmentQuantity
    FROM DateSeries AS d
    LEFT JOIN DailyMovement AS m
        ON m.MovementDate = d.MovementDate
),
WithOpening AS
(
    SELECT
        d.*,
        @OpeningBalance + COALESCE
        (
            SUM(d.InQuantity - d.OutQuantity + d.AdjustmentQuantity) OVER
            (
                ORDER BY d.MovementDate
                ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
            ),
            0
        ) AS OpeningBalance,
        d.AdjustmentQuantity AS OpeningAdjustment
    FROM Daily AS d
)
SELECT
    d.MovementDate AS [วันที่เริ่มต้น],
    d.MovementDate AS [วันที่สิ้นสุด],
    p.ProductCode AS [SKU],
    p.ProductName AS [ชื่อสินค้า],
    @CategoryCode AS [หมวดสินค้า],
    CASE WHEN @CategoryCode = 'FG' THEN FORMAT(d.OpeningBalance, '0.####', 'en-US') ELSE FORMAT(d.OpeningBalance, '0.0000', 'en-US') END AS [ยอดยกมา],
    CASE WHEN @CategoryCode = 'FG' THEN FORMAT(d.OpeningAdjustment, '0.####', 'en-US') ELSE FORMAT(d.OpeningAdjustment, '0.0000', 'en-US') END AS [ADJUST ในวัน],
    CASE WHEN @CategoryCode = 'FG' THEN FORMAT(d.InQuantity, '0.####', 'en-US') ELSE FORMAT(d.InQuantity, '0.0000', 'en-US') END AS [ยอดรับเข้า],
    CASE WHEN @CategoryCode = 'FG' THEN FORMAT(d.OutQuantity, '0.####', 'en-US') ELSE FORMAT(d.OutQuantity, '0.0000', 'en-US') END AS [ยอดจ่ายออก],
    CASE WHEN @CategoryCode = 'FG' THEN FORMAT(d.OpeningBalance + d.InQuantity - d.OutQuantity + d.AdjustmentQuantity, '0.####', 'en-US') ELSE FORMAT(d.OpeningBalance + d.InQuantity - d.OutQuantity + d.AdjustmentQuantity, '0.0000', 'en-US') END AS [ยอดยกไป]
FROM WithOpening AS d
INNER JOIN dbMaster.dbo.T999000093 AS p
    ON p.ProductCode = @Sku
ORDER BY d.MovementDate
OPTION (MAXRECURSION 0);
-- Result set 2: รายการเคลื่อนไหวเรียงตามเวลา; วันที่เริ่มต้น/สิ้นสุดเป็นวันที่ของแต่ละรายการเพื่อเทียบกับสรุปรายวัน
;WITH Running AS
(
    SELECT
        m.*,
        SUM(CASE
                WHEN m.T999000047 = 'LOAD' AND m.IsWarehouseTransfer = 1
                    THEN 0
                ELSE COALESCE(m.QtyChange, 0)
            END) OVER
        (
            ORDER BY m.CreatedAt, m.TransId
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS NetChangeToDate
    FROM #Movement AS m
)
SELECT
    CONVERT(date, r.CreatedAt) AS [วันที่เริ่มต้น],
    CONVERT(date, r.CreatedAt) AS [วันที่สิ้นสุด],
    r.CreatedAt AS [วันเวลาเคลื่อนไหว],
    p.ProductCode AS [SKU],
    p.ProductName AS [ชื่อสินค้า],
    @CategoryCode AS [หมวดสินค้า],
    w.whname AS [คลัง],
    r.whid AS [รหัสคลัง],
    r.LocationCode AS [Location],
    r.T999000047 AS [ประเภทรายการ],
    CASE r.T999000047
        WHEN 'RECEIVE' THEN N'รับเข้า'
        WHEN 'RECEIVE_CANCEL' THEN N'ยกเลิกรับเข้า'
        WHEN 'RETURN_IN' THEN N'รับคืนเข้า'
        WHEN 'LOAD' THEN CASE WHEN r.IsWarehouseTransfer = 1
                              THEN N'โอนออกไปคลังปลายทาง' ELSE N'จ่ายออก' END
        WHEN 'ADJUST' THEN COALESCE(NULLIF(r.Remark, N''), N'ปรับยอด')
    END AS [ประเภทรับ/จ่าย],
    r.AnaNo AS [AnaNo],
    r.LotNo AS [LotNo],
    r.RefDocNo AS [เลขที่เอกสาร],
    CASE WHEN @CategoryCode = 'FG' THEN FORMAT(CASE WHEN r.T999000047 IN ('RECEIVE', 'RECEIVE_CANCEL', 'RETURN_IN') AND r.QtyChange > 0 THEN r.QtyChange ELSE 0 END, '0.####', 'en-US') ELSE FORMAT(CASE WHEN r.T999000047 IN ('RECEIVE', 'RECEIVE_CANCEL', 'RETURN_IN') AND r.QtyChange > 0 THEN r.QtyChange ELSE 0 END, '0.0000', 'en-US') END AS [จำนวนเข้า],
    CASE WHEN @CategoryCode = 'FG' THEN FORMAT(CASE WHEN r.T999000047 = 'LOAD' AND r.QtyChange < 0 AND r.IsWarehouseTransfer = 0 THEN -r.QtyChange ELSE 0 END, '0.####', 'en-US') ELSE FORMAT(CASE WHEN r.T999000047 = 'LOAD' AND r.QtyChange < 0 AND r.IsWarehouseTransfer = 0 THEN -r.QtyChange ELSE 0 END, '0.0000', 'en-US') END AS [จำนวนออก],
    CASE WHEN @CategoryCode = 'FG' THEN FORMAT(CASE WHEN r.T999000047 = 'ADJUST' THEN r.QtyChange ELSE 0 END, '0.####', 'en-US') ELSE FORMAT(CASE WHEN r.T999000047 = 'ADJUST' THEN r.QtyChange ELSE 0 END, '0.0000', 'en-US') END AS [จำนวน ADJUST],
    CASE WHEN @CategoryCode = 'FG' THEN FORMAT(r.QtyChange, '0.####', 'en-US') ELSE FORMAT(r.QtyChange, '0.0000', 'en-US') END AS [เปลี่ยนแปลงสุทธิ],
    CASE WHEN @CategoryCode = 'FG' THEN FORMAT(@OpeningBalance + r.NetChangeToDate - COALESCE(r.QtyChange, 0), '0.####', 'en-US') ELSE FORMAT(@OpeningBalance + r.NetChangeToDate - COALESCE(r.QtyChange, 0), '0.0000', 'en-US') END AS [ยอดก่อนรายการ],
    CASE WHEN @CategoryCode = 'FG' THEN FORMAT(@OpeningBalance + r.NetChangeToDate, '0.####', 'en-US') ELSE FORMAT(@OpeningBalance + r.NetChangeToDate, '0.0000', 'en-US') END AS [ยอดสะสมหลังรายการ],
    CASE WHEN @CategoryCode = 'FG' THEN FORMAT(r.QtyAfter, '0.####', 'en-US') ELSE FORMAT(r.QtyAfter, '0.0000', 'en-US') END AS [ยอดหลังรายการตาม Ledger (Location)],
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
