-- ผลลัพธ์ชุดที่ 1: สรุปยอดรายวัน โดยนับใบส่งที่สร้าง/เตรียมในวันนั้น
-- ผลลัพธ์ชุดที่ 2: รายละเอียดใบส่ง พร้อมเทียบจำนวนตามเอกสารกับ LOAD ที่ยืนยันแล้ว
-- ยอดยกไป = ยอดจาก Ledger ทุกประเภท รวมทุก Location
-- ยอดคงเหลือโซนจัดเก็บ = ยอด ณ สิ้นวัน เฉพาะ Zone A/B/STORAGE; ไม่รวม OUT, RCV และ DAMAGE
-- ใบส่ง DRAFT ที่ Prepared=1 รวมเป็นยอดใบส่ง; ยอดค้างส่งแสดงแยกจาก LOAD ที่ตัดสต๊อกแล้ว
-- ตัวเลขจาก Ledger แยกตามคลัง + SKU + Location; อ่านอย่างเดียว

SET NOCOUNT ON;

-- Clean up temp tables left behind if a previous execution stopped with an error.
IF OBJECT_ID('tempdb..#Events') IS NOT NULL DROP TABLE #Events;

DECLARE @StartDate date = DATEADD(day, -30, CAST(GETDATE() AS date));
DECLARE @EndDate   date = CAST(GETDATE() AS date);
DECLARE @Sku nvarchar(100) = NULL; -- ระบุรหัส SKU
DECLARE @WhId int = NULL; -- เช่น 1; NULL = รวมทุกคลัง
DECLARE @EndExclusive datetime2(0) = DATEADD(day, 1, CONVERT(datetime2(0), @EndDate));
DECLARE @ProductId int;
DECLARE @CategoryCode varchar(4);
DECLARE @OpeningBalance decimal(18,6);

SELECT @ProductId=p.ProductId,@CategoryCode=c.CategoryCode
FROM dbMaster.dbo.T999000093 AS p
INNER JOIN dbMaster.dbo.T999000088 AS c ON c.CategoryId=p.CategoryId
WHERE p.ProductCode=@Sku;

IF @ProductId IS NULL
    THROW 51000, N'ไม่พบ SKU ที่ระบุ', 1;
IF @CategoryCode <> 'FG'
    THROW 51000, N'SKU ที่ระบุต้องเป็นสินค้า FG', 1;
IF @StartDate IS NULL OR @EndDate IS NULL OR @StartDate>@EndDate
    THROW 51000, N'กรุณาระบุวันที่เริ่มต้นและวันที่สิ้นสุดให้ถูกต้อง', 1;

SELECT
    t.whid,t.ProductId,t.LocationCode,t.TransId,t.T999000047,t.CreatedAt,t.RefDocNo,
    CASE WHEN t.T999000047='LOAD' AND EXISTS
    (
        SELECT 1 FROM dbWMS.dbo.DeliveryOrders AS delivery
        WHERE delivery.DeliveryNo=t.RefDocNo
    ) THEN
    (
        SELECT TOP (1) CONVERT(date,delivery.DeliveryDate)
        FROM dbWMS.dbo.DeliveryOrders AS delivery
        WHERE delivery.DeliveryNo=t.RefDocNo
        ORDER BY delivery.DeliveryId DESC
    ) END AS DeliveryDate,
    COALESCE(t.QtyChange,0) AS QtyChange,COALESCE(t.QtyAfter,0) AS QtyAfter,
    COALESCE(l.Zone,N'') AS Zone,
    CASE WHEN t.T999000047='LOAD' AND EXISTS
    (
        SELECT 1 FROM dbWMS.dbo.tblStockT999000048s AS T999000162
        WHERE T999000162.ProductId=t.ProductId
          AND T999000162.RefDocNo=t.RefDocNo
          AND T999000162.T999000047='SHIP_RECEIVE'
    ) THEN 1 ELSE 0 END AS IsWarehouseTransfer,
    ROW_NUMBER() OVER
    (
        PARTITION BY t.whid,t.ProductId,t.LocationCode
        ORDER BY t.CreatedAt,t.TransId
    ) AS EventNo
INTO #Events
FROM dbWMS.dbo.tblStockT999000048s AS t
LEFT JOIN dbMaster.dbo.Locations AS l
    ON l.whid=t.whid AND l.LocationCode=t.LocationCode
INNER JOIN dbMaster.dbo.T999000093 AS p ON p.ProductId=t.ProductId
WHERE t.ProductId=@ProductId
  AND t.CreatedAt<@EndExclusive
  AND (@WhId IS NULL OR t.whid=@WhId);

;WITH OpeningByLocation AS
(
    SELECT
        whid,ProductId,LocationCode,Zone,
        SUM(CASE WHEN EventNo=1 THEN QtyAfter-QtyChange ELSE 0 END)
        + SUM(CASE WHEN CreatedAt<CONVERT(datetime2(0),@StartDate) THEN QtyChange ELSE 0 END) AS OpeningQuantity
    FROM #Events
    GROUP BY whid,ProductId,LocationCode,Zone
)
SELECT @OpeningBalance=COALESCE(SUM(OpeningQuantity),0)
FROM OpeningByLocation;

-- Daily summary plus an end-of-day balance for configured storage zones.
;WITH DateSeries AS
(
    SELECT @StartDate AS MovementDate
    UNION ALL
    SELECT DATEADD(day,1,MovementDate) FROM DateSeries WHERE MovementDate<@EndDate
),
DailyLedgerMovement AS
(
    SELECT CONVERT(date,CreatedAt) AS MovementDate,
           SUM(CASE WHEN T999000047 IN('RECEIVE','RECEIVE_CANCEL','RETURN_IN') THEN QtyChange ELSE 0 END) AS InQuantity,
           SUM(CASE WHEN T999000047='LOAD' AND QtyChange<0 AND IsWarehouseTransfer=0 THEN -QtyChange ELSE 0 END) AS LedgerOutQuantity,
           SUM(CASE WHEN T999000047='ADJUST' THEN QtyChange ELSE 0 END) AS AdjustmentQuantity,
           SUM(QtyChange) AS LedgerNetChange
    FROM #Events
    WHERE CreatedAt>=CONVERT(datetime2(0),@StartDate) AND CreatedAt<@EndExclusive
    GROUP BY CONVERT(date,CreatedAt)
),
DailyDocumentOut AS
(
    -- Count sent/received documents plus prepared drafts on the date they were created.
    SELECT CONVERT(date,h.CreatedAt) AS MovementDate,
           COUNT(DISTINCT h.DeliveryId) AS DeliveryCount,
           SUM(l.Quantity) AS DocumentOutQuantity,
           SUM(COALESCE(x.LoadQuantity,0)) AS LoadQuantity,
           SUM(CASE WHEN h.Status='DRAFT' AND h.Prepared=1
                    THEN CASE WHEN l.Quantity>COALESCE(x.LoadQuantity,0)
                              THEN l.Quantity-COALESCE(x.LoadQuantity,0) ELSE 0 END
                    ELSE 0 END) AS PendingOutQuantity
    FROM dbWMS.dbo.DeliveryOrders AS h
    INNER JOIN dbWMS.dbo.DeliveryLines AS l ON l.DeliveryId=h.DeliveryId
    LEFT JOIN
    (
        SELECT whid,ProductId,LocationCode,RefDocNo,SUM(-QtyChange) AS LoadQuantity
        FROM #Events
        WHERE T999000047='LOAD' AND QtyChange<0
        GROUP BY whid,ProductId,LocationCode,RefDocNo
    ) AS x
      ON x.whid=h.WhId AND x.ProductId=l.ProductId
     AND x.LocationCode=l.LocationCode AND x.RefDocNo=h.DeliveryNo
    WHERE l.ProductId=@ProductId
      AND h.CreatedAt>=CONVERT(datetime2(0),@StartDate) AND h.CreatedAt<@EndExclusive
      AND h.DeliveryType<>'WAREHOUSE'
      AND (h.Status IN('SENT','RECEIVED') OR (h.Status='DRAFT' AND h.Prepared=1))
      AND (@WhId IS NULL OR h.WhId=@WhId)
    GROUP BY CONVERT(date,h.CreatedAt)
),
Daily AS
(
    SELECT d.MovementDate,COALESCE(m.InQuantity,0) InQuantity,
           COALESCE(o.DeliveryCount,0) DeliveryCount,
           COALESCE(o.DocumentOutQuantity,0) OutQuantity,
           COALESCE(o.LoadQuantity,0) DocumentLoadQuantity,
           COALESCE(o.PendingOutQuantity,0) PendingOutQuantity,
           COALESCE(m.LedgerOutQuantity,0) LedgerOutQuantity,
           COALESCE(m.AdjustmentQuantity,0) AdjustmentQuantity,
           COALESCE(m.LedgerNetChange,0) LedgerNetChange
    FROM DateSeries d
    LEFT JOIN DailyLedgerMovement m ON m.MovementDate=d.MovementDate
    LEFT JOIN DailyDocumentOut o ON o.MovementDate=d.MovementDate
),
DailyLocationChange AS
(
    SELECT whid,ProductId,LocationCode,CONVERT(date,CreatedAt) MovementDate,SUM(QtyChange) NetChange
    FROM #Events
    WHERE CreatedAt>=CONVERT(datetime2(0),@StartDate) AND CreatedAt<@EndExclusive
    GROUP BY whid,ProductId,LocationCode,CONVERT(date,CreatedAt)
),
OpeningByLocation AS
(
    SELECT whid,ProductId,LocationCode,Zone,
           SUM(CASE WHEN EventNo=1 THEN QtyAfter-QtyChange ELSE 0 END)
           +SUM(CASE WHEN CreatedAt<CONVERT(datetime2(0),@StartDate) THEN QtyChange ELSE 0 END) OpeningQuantity
    FROM #Events GROUP BY whid,ProductId,LocationCode,Zone
),
LocationDayBalance AS
(
    SELECT s.MovementDate,l.Zone,l.whid,l.ProductId,l.LocationCode,
           l.OpeningQuantity+SUM(COALESCE(x.NetChange,0)) OVER
           (PARTITION BY l.whid,l.ProductId,l.LocationCode ORDER BY s.MovementDate
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) ClosingQuantity
    FROM OpeningByLocation l CROSS JOIN DateSeries s
    LEFT JOIN DailyLocationChange x ON x.whid=l.whid AND x.ProductId=l.ProductId
     AND x.LocationCode=l.LocationCode AND x.MovementDate=s.MovementDate
),
StorageBalance AS
(
    SELECT MovementDate,
           SUM(CASE WHEN UPPER(Zone) IN('A','B','STORAGE') THEN ClosingQuantity ELSE 0 END) StorageQuantity
    FROM LocationDayBalance GROUP BY MovementDate
),
WithBalances AS
(
    SELECT d.*,
           @OpeningBalance+COALESCE(SUM(d.LedgerNetChange) OVER
             (ORDER BY d.MovementDate ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING),0) OpeningQuantity,
           @OpeningBalance+SUM(d.LedgerNetChange) OVER
             (ORDER BY d.MovementDate ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) ClosingQuantity
    FROM Daily d
)
SELECT
    d.MovementDate AS [วันที่เริ่มต้น],
    d.MovementDate AS [วันที่สิ้นสุด],
    p.ProductCode AS [SKU],
    p.ProductName AS [ชื่อสินค้า],
    @CategoryCode AS [หมวดสินค้า],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(d.OpeningQuantity,'0.0000','en-US') ELSE FORMAT(d.OpeningQuantity,'0.####','en-US') END AS [ยอดยกมา],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(d.AdjustmentQuantity,'0.0000','en-US') ELSE FORMAT(d.AdjustmentQuantity,'0.####','en-US') END AS [ADJUST ในวัน],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(d.InQuantity,'0.0000','en-US') ELSE FORMAT(d.InQuantity,'0.####','en-US') END AS [ยอดรับเข้า],
    d.DeliveryCount AS [จำนวนใบส่ง],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(d.OutQuantity,'0.0000','en-US') ELSE FORMAT(d.OutQuantity,'0.####','en-US') END AS [ยอดจ่ายออก],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(d.DocumentLoadQuantity,'0.0000','en-US') ELSE FORMAT(d.DocumentLoadQuantity,'0.####','en-US') END AS [ยืนยัน LOAD แล้วจากใบส่งชุดนี้],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(d.PendingOutQuantity,'0.0000','en-US') ELSE FORMAT(d.PendingOutQuantity,'0.####','en-US') END AS [เตรียม OUT รอยืนยันส่ง],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(d.ClosingQuantity,'0.0000','en-US') ELSE FORMAT(d.ClosingQuantity,'0.####','en-US') END AS [ยอดยกไป],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(COALESCE(s.StorageQuantity,0),'0.0000','en-US') ELSE FORMAT(COALESCE(s.StorageQuantity,0),'0.####','en-US') END AS [ยอดคงเหลือโซนจัดเก็บ]
FROM WithBalances AS d
CROSS JOIN dbMaster.dbo.T999000093 AS p
LEFT JOIN StorageBalance AS s ON s.MovementDate=d.MovementDate
WHERE p.ProductId=@ProductId
ORDER BY d.MovementDate
OPTION (MAXRECURSION 0);

-- Result set 2: detail rows for the delivery documents counted in the daily summary.
;WITH Loads AS
(
    SELECT whid,ProductId,LocationCode,RefDocNo,
           SUM(-QtyChange) AS LoadQuantity,
           COUNT_BIG(*) AS LoadEvents
    FROM #Events
    WHERE T999000047='LOAD' AND QtyChange<0
    GROUP BY whid,ProductId,LocationCode,RefDocNo
)
SELECT
    CONVERT(date,h.CreatedAt) AS [วันที่สร้างใบส่ง],
    h.CreatedAt AS [วันเวลาสร้าง],
    h.DeliveryNo AS [เลขที่ใบส่ง],
    h.Status AS [สถานะ],
    h.Prepared AS [เตรียมสินค้าแล้ว],
    h.DeliveryDate AS [วันที่เอกสาร],
    h.SentAt AS [วันเวลายืนยันส่ง],
    p.ProductCode AS [SKU],
    p.ProductName AS [ชื่อสินค้า],
    l.LocationCode AS [Location],
    l.UOM AS [หน่วย],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(l.Quantity,'0.0000','en-US') ELSE FORMAT(l.Quantity,'0.####','en-US') END AS [จำนวนตามใบส่ง],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(COALESCE(x.LoadQuantity,0),'0.0000','en-US') ELSE FORMAT(COALESCE(x.LoadQuantity,0),'0.####','en-US') END AS [จำนวนที่ LOAD แล้ว],
    COALESCE(x.LoadEvents,0) AS [จำนวนรายการ LOAD],
    CASE WHEN @CategoryCode='RM' THEN FORMAT
         (CASE WHEN h.Status='DRAFT' AND h.Prepared=1 AND l.Quantity>COALESCE(x.LoadQuantity,0)
               THEN l.Quantity-COALESCE(x.LoadQuantity,0) ELSE 0 END,'0.0000','en-US')
         ELSE FORMAT(CASE WHEN h.Status='DRAFT' AND h.Prepared=1 AND l.Quantity>COALESCE(x.LoadQuantity,0)
               THEN l.Quantity-COALESCE(x.LoadQuantity,0) ELSE 0 END,'0.####','en-US') END AS [ยอดเตรียม OUT รอยืนยัน],
    CASE WHEN h.Status IN('SENT','RECEIVED') AND COALESCE(x.LoadQuantity,0)=l.Quantity
         THEN N'ส่งแล้ว LOAD ตรงใบส่ง'
         WHEN h.Status='DRAFT' AND h.Prepared=1 AND COALESCE(x.LoadQuantity,0)=0
         THEN N'เตรียมไว้ OUT รอยืนยันส่ง'
         WHEN h.Status IN('SENT','RECEIVED') AND COALESCE(x.LoadQuantity,0)<>l.Quantity
         THEN N'ตรวจสอบยอด LOAD ไม่ตรง'
         ELSE N'ตรวจสอบสถานะ/ยอด LOAD' END AS [ผลเทียบ]
FROM dbWMS.dbo.DeliveryOrders AS h
INNER JOIN dbWMS.dbo.DeliveryLines AS l ON l.DeliveryId=h.DeliveryId
INNER JOIN dbMaster.dbo.T999000093 AS p ON p.ProductId=l.ProductId
LEFT JOIN Loads AS x
  ON x.whid=h.WhId AND x.ProductId=l.ProductId AND x.LocationCode=l.LocationCode
 AND x.RefDocNo=h.DeliveryNo
WHERE l.ProductId=@ProductId
  AND h.CreatedAt>=CONVERT(datetime2(0),@StartDate) AND h.CreatedAt<@EndExclusive
  AND h.DeliveryType<>'WAREHOUSE'
  AND (h.Status IN('SENT','RECEIVED') OR (h.Status='DRAFT' AND h.Prepared=1))
  AND (@WhId IS NULL OR h.WhId=@WhId)
ORDER BY h.CreatedAt,h.DeliveryNo,l.LocationCode
OPTION (MAXRECURSION 0);

DROP TABLE #Events;
