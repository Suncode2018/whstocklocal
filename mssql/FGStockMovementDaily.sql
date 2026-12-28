-- สรุปความเคลื่อนไหวรายวันของ <SKU>
-- รับเข้า = RECEIVE/RECEIVE_CANCEL/RETURN_IN; จ่ายออก = LOAD ภายนอก
-- PUTAWAY/PICK/TRANSFER รวมในยอดคงเหลือ แต่ไม่แสดงเป็นรับเข้า/จ่ายออก
SET NOCOUNT ON;

IF OBJECT_ID('tempdb..#Ledger') IS NOT NULL DROP TABLE #Ledger;

DECLARE @StartDate date = DATEADD(day, -30, CAST(GETDATE() AS date));
DECLARE @EndDate   date = CAST(GETDATE() AS date);
DECLARE @Sku nvarchar(100) = NULL; -- ระบุรหัส SKU
DECLARE @EndExclusive datetime2(0) = DATEADD(day,1,CONVERT(datetime2(0),@EndDate));
DECLARE @ProductId int;
DECLARE @CategoryCode varchar(4);
DECLARE @OpeningBalance decimal(18,6);

SELECT @ProductId=p.ProductId,@CategoryCode=c.CategoryCode
FROM dbMaster.dbo.T999000093 AS p
INNER JOIN dbMaster.dbo.T999000088 AS c ON c.CategoryId=p.CategoryId
WHERE p.ProductCode=@Sku;

IF @ProductId IS NULL
    THROW 51000,N'ไม่พบ SKU ที่ระบุ',1;
IF @StartDate IS NULL OR @EndDate IS NULL OR @StartDate>@EndDate
    THROW 51000,N'กรุณาระบุวันที่เริ่มต้นและวันที่สิ้นสุดให้ถูกต้อง',1;

SELECT
    t.whid,t.ProductId,t.LocationCode,t.TransId,t.CreatedAt,t.T999000047,
    COALESCE(t.QtyChange,0) AS QtyChange,
    COALESCE(t.QtyAfter,0) AS QtyAfter,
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
INTO #Ledger
FROM dbWMS.dbo.tblStockT999000048s AS t
WHERE t.ProductId=@ProductId
  AND t.CreatedAt<@EndExclusive;

;WITH OpeningByLocation AS
(
    SELECT whid,ProductId,LocationCode,
           SUM(CASE WHEN EventNo=1 THEN QtyAfter-QtyChange ELSE 0 END)
           +SUM(CASE WHEN CreatedAt<CONVERT(datetime2(0),@StartDate) THEN QtyChange ELSE 0 END) AS OpeningQuantity
    FROM #Ledger
    GROUP BY whid,ProductId,LocationCode
)
SELECT @OpeningBalance=COALESCE(SUM(OpeningQuantity),0)
FROM OpeningByLocation;

;WITH DateSeries AS
(
    SELECT @StartDate AS MovementDate
    UNION ALL
    SELECT DATEADD(day,1,MovementDate)
    FROM DateSeries
    WHERE MovementDate<@EndDate
),
DailyMovement AS
(
    SELECT CONVERT(date,CreatedAt) AS MovementDate,
           SUM(CASE WHEN T999000047 IN('RECEIVE','RECEIVE_CANCEL','RETURN_IN')
                    THEN QtyChange ELSE 0 END) AS InQuantity,
           SUM(CASE WHEN T999000047='LOAD' AND QtyChange<0 AND IsWarehouseTransfer=0
                    THEN -QtyChange ELSE 0 END) AS OutQuantity,
           SUM(QtyChange) AS NetChange
    FROM #Ledger
    WHERE CreatedAt>=CONVERT(datetime2(0),@StartDate) AND CreatedAt<@EndExclusive
    GROUP BY CONVERT(date,CreatedAt)
),
Daily AS
(
    SELECT d.MovementDate,
           COALESCE(m.InQuantity,0) AS InQuantity,
           COALESCE(m.OutQuantity,0) AS OutQuantity,
           COALESCE(m.NetChange,0) AS NetChange
    FROM DateSeries AS d
    LEFT JOIN DailyMovement AS m ON m.MovementDate=d.MovementDate
),
Balances AS
(
    SELECT d.*,
           @OpeningBalance+COALESCE(SUM(NetChange) OVER
             (ORDER BY MovementDate ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING),0) AS OpeningQuantity,
           @OpeningBalance+SUM(NetChange) OVER
             (ORDER BY MovementDate ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS ClosingQuantity
    FROM Daily AS d
)
SELECT
    b.MovementDate AS [วันที่],
    p.ProductCode AS [รหัสสินค้า],
    p.ProductName AS [ชื่อสินค้า],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(b.OpeningQuantity,'0.0000','en-US') ELSE FORMAT(b.OpeningQuantity,'0.####','en-US') END AS [ยอดยกมา],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(b.InQuantity,'0.0000','en-US') ELSE FORMAT(b.InQuantity,'0.####','en-US') END AS [ยอดรับเข้า],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(b.OutQuantity,'0.0000','en-US') ELSE FORMAT(b.OutQuantity,'0.####','en-US') END AS [ยอดจ่ายออก],
    CASE WHEN @CategoryCode='RM' THEN FORMAT(b.ClosingQuantity,'0.0000','en-US') ELSE FORMAT(b.ClosingQuantity,'0.####','en-US') END AS [ยอดคงเหลือ]
FROM Balances AS b
INNER JOIN dbMaster.dbo.T999000093 AS p ON p.ProductId=@ProductId
ORDER BY b.MovementDate
OPTION (MAXRECURSION 0);

DROP TABLE #Ledger;
