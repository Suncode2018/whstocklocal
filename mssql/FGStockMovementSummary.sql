-- สรุปความเคลื่อนไหวสินค้า FG / PKG / RM / ALL ตามช่วงวันที่ (หนึ่งแถวต่อ SKU)
-- เพิ่มยอดคงเหลือสิ้นช่วงในโซนจัดเก็บ A/B/STORAGE แยกจากทุก Location
-- อ่านอย่างเดียว: dbWMS.dbo.tblStockT999000048s และ dbMaster.dbo.T999000093/T999000088
-- วันที่สิ้นสุดเป็นวันรวม (inclusive); @WhId = NULL หมายถึงรวมทุกคลัง
-- ยอดรับเข้า = RECEIVE/RECEIVE_CANCEL/RETURN_IN; ยอดจ่ายออกตามเอกสาร = LOAD ของใบส่งที่สร้างในช่วงและยืนยันแล้ว
-- ยอดจ่ายออกตาม Ledger จัดตามเวลาบันทึก LOAD; อาจรวมใบส่งที่สร้างก่อนช่วงแต่ตัดสต๊อกในช่วงนี้
-- จุดรอขึ้นรถ = คงเหลือโซน OUT ณ วันสิ้นสุด; PUTAWAY/PICK/TRANSFER เป็นการย้ายภายใน
-- ยอดยกมาเริ่มจาก QtyAfter - QtyChange ของรายการแรกในแต่ละคลัง/สินค้า/location
-- หากสินค้าไม่มีประวัติ ledger ก่อนช่วงวันที่ ยอดยกมาอาจไม่ครบ ต้องตรวจสอบยอดตั้งต้น

SET NOCOUNT ON;

DECLARE @StartDate date = CAST(GETDATE() AS date);
DECLARE @EndDate   date = CAST(GETDATE() AS date);
DECLARE @CategoryFilter varchar(4) = 'ALL'; -- FG, PKG, RM, ALL
DECLARE @Sku nvarchar(100) = NULL; -- ระบุ SKU เช่น N'<SKU>'; NULL = ทุก SKU ตามหมวดที่เลือก
DECLARE @WhId int = NULL; -- เช่น 1; NULL = ทุกคลัง
DECLARE @EndExclusive datetime2(0) = DATEADD(day, 1, CONVERT(datetime2(0), @EndDate));

IF @StartDate IS NULL OR @EndDate IS NULL OR @StartDate > @EndDate
    THROW 51000, N'กรุณาระบุวันที่เริ่มต้นและวันที่สิ้นสุดให้ถูกต้อง', 1;

IF @CategoryFilter NOT IN ('FG', 'PKG', 'RM', 'ALL')
    THROW 51000, N'หมวดสินค้าต้องเป็น FG, PKG, RM หรือ ALL', 1;

;WITH Ledger AS
(
    SELECT
        t.whid,
        t.ProductId,
        t.LocationCode,
        t.TransId,
        t.CreatedAt,
        t.T999000047,
        t.RefDocNo,
        t.QtyChange,
        t.QtyAfter,
        COALESCE(loc.Zone,N'') AS Zone,
        CASE WHEN t.T999000047='LOAD' AND EXISTS
        (
            SELECT 1 FROM dbWMS.dbo.tblStockT999000048s AS T999000162
            WHERE T999000162.ProductId=t.ProductId
              AND T999000162.RefDocNo=t.RefDocNo
              AND T999000162.T999000047='SHIP_RECEIVE'
        ) THEN 1 ELSE 0 END AS IsWarehouseTransfer,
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
    LEFT JOIN dbMaster.dbo.Locations AS loc
        ON loc.whid=t.whid AND loc.LocationCode=t.LocationCode
    WHERE (@CategoryFilter = 'ALL' OR c.CategoryCode = @CategoryFilter)
      AND t.CreatedAt < @EndExclusive
      AND (@WhId IS NULL OR t.whid = @WhId)
),
ByLocation AS
(
    SELECT
        whid,
        ProductId,
        LocationCode,
        Zone,
        SUM(CASE WHEN EventNo = 1
                 THEN COALESCE(QtyAfter, 0) - COALESCE(QtyChange, 0)
                 ELSE 0 END)
        + SUM(CASE WHEN CreatedAt < CONVERT(datetime2(0), @StartDate)
                   THEN COALESCE(QtyChange, 0)
                   ELSE 0 END) AS OpeningQuantity,
       SUM(CASE WHEN CreatedAt >= CONVERT(datetime2(0), @StartDate)
                      AND CreatedAt < @EndExclusive
                      AND T999000047 IN ('RECEIVE','RECEIVE_CANCEL','RETURN_IN')
                THEN COALESCE(QtyChange,0) ELSE 0 END) AS InQuantity,
       SUM(CASE WHEN CreatedAt >= CONVERT(datetime2(0), @StartDate)
                      AND CreatedAt < @EndExclusive
                      AND T999000047='LOAD' AND QtyChange<0 AND IsWarehouseTransfer=0
                THEN -QtyChange ELSE 0 END) AS OutQuantity,
       SUM(CASE WHEN CreatedAt >= CONVERT(datetime2(0), @StartDate)
                      AND CreatedAt < @EndExclusive
                THEN COALESCE(QtyChange,0) ELSE 0 END) AS LedgerNetChange,
        SUM(CASE WHEN CreatedAt >= CONVERT(datetime2(0), @StartDate)
                       AND CreatedAt < @EndExclusive
                 THEN 1 ELSE 0 END) AS MovementCount
    FROM Ledger
    GROUP BY whid, ProductId, LocationCode, Zone
),
ByProduct AS
(
    SELECT
        ProductId,
        SUM(OpeningQuantity) AS OpeningQuantity,
        SUM(InQuantity) AS InQuantity,
        SUM(OutQuantity) AS OutQuantity,
        SUM(MovementCount) AS MovementCount,
        SUM(LedgerNetChange) AS LedgerNetChange,
        SUM(LedgerNetChange - InQuantity + OutQuantity) AS OtherNetChange,
        SUM(CASE WHEN UPPER(Zone) IN ('A','B','STORAGE')
                 THEN OpeningQuantity + LedgerNetChange
                 ELSE 0 END) AS StorageBalance,
        SUM(CASE WHEN UPPER(Zone)='OUT'
                 THEN OpeningQuantity + LedgerNetChange
                 ELSE 0 END) AS WaitingTruckBalance
    FROM ByLocation
    GROUP BY ProductId
),
DeliveryOut AS
(
    -- Confirmed LOAD quantity grouped by the delivery document creation date.
    SELECT l.ProductId,SUM(COALESCE(x.LoadQuantity,0)) AS OutQuantity
    FROM dbWMS.dbo.DeliveryOrders AS h
    INNER JOIN dbWMS.dbo.DeliveryLines AS l ON l.DeliveryId=h.DeliveryId
    LEFT JOIN
    (
        SELECT t.whid,t.ProductId,t.LocationCode,t.RefDocNo,SUM(-t.QtyChange) AS LoadQuantity
        FROM dbWMS.dbo.tblStockT999000048s AS t
        WHERE t.T999000047='LOAD' AND t.QtyChange<0 AND t.CreatedAt<@EndExclusive
        GROUP BY t.whid,t.ProductId,t.LocationCode,t.RefDocNo
    ) AS x
      ON x.whid=h.WhId AND x.ProductId=l.ProductId
     AND x.LocationCode=l.LocationCode AND x.RefDocNo=h.DeliveryNo
    WHERE h.CreatedAt>=CONVERT(datetime2(0),@StartDate) AND h.CreatedAt<@EndExclusive
      AND h.Status IN ('SENT','RECEIVED')
      AND h.DeliveryType<>'WAREHOUSE'
      AND (@WhId IS NULL OR h.WhId=@WhId)
      AND (@Sku IS NULL OR EXISTS
          (SELECT 1 FROM dbMaster.dbo.T999000093 AS sp WHERE sp.ProductId=l.ProductId AND sp.ProductCode=@Sku))
      AND (@CategoryFilter='ALL' OR EXISTS
          (SELECT 1 FROM dbMaster.dbo.T999000093 AS cp
           INNER JOIN dbMaster.dbo.T999000088 AS cc ON cc.CategoryId=cp.CategoryId
           WHERE cp.ProductId=l.ProductId AND cc.CategoryCode=@CategoryFilter))
    GROUP BY l.ProductId
)
SELECT
    @StartDate AS [วันที่เริ่มต้น],
    @EndDate AS [วันที่สิ้นสุด],
    p.ProductCode AS [SKU],
    p.ProductName AS [ชื่อสินค้า],
    c.CategoryCode AS [หมวดสินค้า],
    CASE WHEN c.CategoryCode = 'RM' THEN FORMAT(b.OpeningQuantity, '0.0000', 'en-US') ELSE FORMAT(b.OpeningQuantity, '0.####', 'en-US') END AS [ยอดยกมา],
    CASE WHEN c.CategoryCode = 'RM' THEN FORMAT(b.InQuantity, '0.0000', 'en-US') ELSE FORMAT(b.InQuantity, '0.####', 'en-US') END AS [ยอดรับเข้า],
    CASE WHEN c.CategoryCode = 'RM' THEN FORMAT(COALESCE(d.OutQuantity,0), '0.0000', 'en-US') ELSE FORMAT(COALESCE(d.OutQuantity,0), '0.####', 'en-US') END AS [ยอดจ่ายออกตามใบส่งที่สร้างในช่วง],
    CASE WHEN c.CategoryCode = 'RM' THEN FORMAT(b.OutQuantity, '0.0000', 'en-US') ELSE FORMAT(b.OutQuantity, '0.####', 'en-US') END AS [ยอดจ่ายออกตามวันที่บันทึก Ledger],
    CASE WHEN c.CategoryCode = 'RM' THEN FORMAT(b.OtherNetChange, '0.0000', 'en-US') ELSE FORMAT(b.OtherNetChange, '0.####', 'en-US') END AS [ADJUST/รายการอื่นสุทธิ],
    CASE WHEN c.CategoryCode = 'RM' THEN FORMAT(b.OpeningQuantity + b.LedgerNetChange, '0.0000', 'en-US') ELSE FORMAT(b.OpeningQuantity + b.LedgerNetChange, '0.####', 'en-US') END AS [ยอดยกไป],
    CASE WHEN c.CategoryCode = 'RM' THEN FORMAT(b.StorageBalance, '0.0000', 'en-US') ELSE FORMAT(b.StorageBalance, '0.####', 'en-US') END AS [ยอดคงเหลือโซนจัดเก็บ],
    CASE WHEN c.CategoryCode = 'RM' THEN FORMAT(b.WaitingTruckBalance, '0.0000', 'en-US') ELSE FORMAT(b.WaitingTruckBalance, '0.####', 'en-US') END AS [จุดรอขึ้นรถ]
FROM ByProduct AS b
INNER JOIN dbMaster.dbo.T999000093 AS p
    ON p.ProductId = b.ProductId
INNER JOIN dbMaster.dbo.T999000088 AS c
    ON c.CategoryId = p.CategoryId
LEFT JOIN DeliveryOut AS d ON d.ProductId=b.ProductId
WHERE b.MovementCount > 0
  AND (@Sku IS NULL OR p.ProductCode = @Sku)
ORDER BY p.ProductCode;
