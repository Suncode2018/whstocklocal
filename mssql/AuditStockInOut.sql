-- Audit ปริมาณสต๊อกเข้า/ออกตาม Location (ไม่ใช่มูลค่าทุน)
-- อ่าน dbWMS/dbMaster เท่านั้น; ตารางชั่วคราวใช้เฉพาะ session นี้
-- การย้ายภายในนับเป็นออกต้นทาง/เข้าปลายทาง ไม่ใช่ซื้อ/ขาย
SET NOCOUNT ON;
DECLARE @From datetime2='2026-11-01';
DECLARE @ToExclusive datetime2='2026-12-01'; -- ไม่รวมวันนี้
DECLARE @WhId int=NULL,@ProductCode nvarchar(100)=NULL,@LocationCode nvarchar(50)=NULL;
DECLARE @Tolerance decimal(18,6)=0.000001;
IF @From>=@ToExclusive THROW 51000,N'วันเริ่มต้องน้อยกว่าวันสิ้นสุด',1;
DROP TABLE IF EXISTS #AuditEvents;
DROP TABLE IF EXISTS #AuditStock;

-- เก็บประวัติทั้งหมดของขอบเขตที่เลือก เพื่อหายอดยกมาและเทียบยอดล่าสุด
SELECT t.TransId,t.whid,t.ProductId,t.LocationCode,t.TransType,t.QtyChange,t.QtyAfter,
 t.RefDocNo,t.CreatedAt,t.CreatedBy,
 LAG(t.QtyAfter) OVER(PARTITION BY t.whid,t.ProductId,t.LocationCode ORDER BY t.CreatedAt,t.TransId) AS PreviousQtyAfter,
 ROW_NUMBER() OVER(PARTITION BY t.whid,t.ProductId,t.LocationCode ORDER BY t.CreatedAt,t.TransId) AS EventNo
INTO #AuditEvents
FROM dbWMS.dbo.tblStockTransactions t
LEFT JOIN dbMaster.dbo.tblProducts p ON p.ProductId=t.ProductId
WHERE (@WhId IS NULL OR t.whid=@WhId)
 AND (@ProductCode IS NULL OR p.ProductCode=@ProductCode)
 AND (@LocationCode IS NULL OR t.LocationCode=@LocationCode);

SELECT s.whid,s.ProductId,s.LocationCode,SUM(s.Quantity) AS CurrentQuantity,COUNT_BIG(*) AS StockRows
INTO #AuditStock FROM dbWMS.dbo.tblStock s
LEFT JOIN dbMaster.dbo.tblProducts p ON p.ProductId=s.ProductId
WHERE (@WhId IS NULL OR s.whid=@WhId)
 AND (@ProductCode IS NULL OR p.ProductCode=@ProductCode)
 AND (@LocationCode IS NULL OR s.LocationCode=@LocationCode)
GROUP BY s.whid,s.ProductId,s.LocationCode;

-- 1. ยกมา + เข้า - ออก = ยอดคำนวณปลายงวด
-- ยกมาประเมินจาก QtyAfter-QtyChange ของรายการแรก + movement ก่อนงวด
-- ไม่สมมติว่าสต๊อกเริ่มต้นเป็นศูนย์; ไม่มีประวัติ = NULL และต้องตรวจสอบ
;WITH Keys AS (
 SELECT whid,ProductId,LocationCode FROM #AuditStock
 UNION SELECT whid,ProductId,LocationCode FROM #AuditEvents
)
SELECT k.whid,w.whname,k.ProductId,p.ProductCode,p.ProductName,u.UnitCode,k.LocationCode,
 a.OpeningQuantity,a.InQuantity,a.OutQuantity,
 a.OpeningQuantity+a.InQuantity-a.OutQuantity AS CalculatedClosingQuantity,
 lastPeriod.QtyAfter AS RecordedClosingQuantity,
 a.OpeningQuantity+a.InQuantity-a.OutQuantity-lastPeriod.QtyAfter AS PeriodDifference,
 s.CurrentQuantity,lastEvent.QtyAfter AS LatestLedgerQuantity,
 s.CurrentQuantity-lastEvent.QtyAfter AS CurrentDifference,s.StockRows,
 CASE WHEN lastEvent.TransId IS NULL THEN N'ไม่มีประวัติ ต้องตรวจยอดตั้งต้น'
 WHEN s.StockRows IS NULL THEN N'มีประวัติแต่ไม่มีแถวสต๊อก'
 WHEN s.StockRows>1 THEN N'มีหลายแถวสต๊อกในคีย์เดียว ตรวจสอบ'
 WHEN ABS(s.CurrentQuantity-lastEvent.QtyAfter)>@Tolerance THEN N'ยอดปัจจุบันไม่ตรงประวัติล่าสุด'
 ELSE N'ยอดปัจจุบันตรงประวัติล่าสุด' END AS AuditStatus
FROM Keys k
LEFT JOIN #AuditStock s ON s.whid=k.whid AND s.ProductId=k.ProductId AND s.LocationCode=k.LocationCode
LEFT JOIN dbMaster.dbo.tblWH w ON w.whid=k.whid
LEFT JOIN dbMaster.dbo.tblProducts p ON p.ProductId=k.ProductId
LEFT JOIN dbMaster.dbo.tblUnits u ON u.UnitId=p.UnitId
OUTER APPLY (
 SELECT MAX(CASE WHEN EventNo=1 THEN QtyAfter-QtyChange END)
  +SUM(CASE WHEN CreatedAt<@From THEN QtyChange ELSE 0 END) AS OpeningQuantity,
 SUM(CASE WHEN CreatedAt>=@From AND CreatedAt<@ToExclusive AND QtyChange>0 THEN QtyChange ELSE 0 END) AS InQuantity,
 SUM(CASE WHEN CreatedAt>=@From AND CreatedAt<@ToExclusive AND QtyChange<0 THEN -QtyChange ELSE 0 END) AS OutQuantity
 FROM #AuditEvents e WHERE e.whid=k.whid AND e.ProductId=k.ProductId AND e.LocationCode=k.LocationCode
) a
OUTER APPLY (SELECT TOP(1) e.TransId,e.QtyAfter FROM #AuditEvents e WHERE e.whid=k.whid AND e.ProductId=k.ProductId AND e.LocationCode=k.LocationCode ORDER BY e.CreatedAt DESC,e.TransId DESC) lastEvent
OUTER APPLY (SELECT TOP(1) e.QtyAfter FROM #AuditEvents e WHERE e.whid=k.whid AND e.ProductId=k.ProductId AND e.LocationCode=k.LocationCode AND e.CreatedAt<@ToExclusive ORDER BY e.CreatedAt DESC,e.TransId DESC) lastPeriod
ORDER BY k.whid,p.ProductCode,k.LocationCode;

-- 2. แยกประเภท movement เพื่อแยกรับเข้า จ่ายออก ย้าย และปรับยอด
SELECT e.whid,e.ProductId,p.ProductCode,u.UnitCode,e.LocationCode,e.TransType,
 SUM(CASE WHEN e.QtyChange>0 THEN e.QtyChange ELSE 0 END) AS InQuantity,
 SUM(CASE WHEN e.QtyChange<0 THEN -e.QtyChange ELSE 0 END) AS OutQuantity,
 SUM(e.QtyChange) AS NetChange,COUNT_BIG(*) AS EventCount
FROM #AuditEvents e LEFT JOIN dbMaster.dbo.tblProducts p ON p.ProductId=e.ProductId
LEFT JOIN dbMaster.dbo.tblUnits u ON u.UnitId=p.UnitId
WHERE e.CreatedAt>=@From AND e.CreatedAt<@ToExclusive
GROUP BY e.whid,e.ProductId,p.ProductCode,u.UnitCode,e.LocationCode,e.TransType;

-- 3. ประวัติและผลตรวจความต่อเนื่องของยอดแต่ละรายการในงวด
SELECT e.*,p.ProductCode,
 e.QtyAfter-(e.PreviousQtyAfter+e.QtyChange) AS LedgerDifference,
 CASE WHEN e.EventNo=1 THEN N'รายการแรก: ตรวจยอดตั้งต้น'
 WHEN e.QtyAfter IS NULL OR e.PreviousQtyAfter IS NULL OR e.QtyChange IS NULL THEN N'ข้อมูลยอดไม่ครบ'
 WHEN ABS(e.QtyAfter-e.PreviousQtyAfter-e.QtyChange)>@Tolerance THEN N'ยอดไม่ต่อเนื่อง'
 ELSE N'ยอดต่อเนื่อง' END AS LedgerStatus
FROM #AuditEvents e LEFT JOIN dbMaster.dbo.tblProducts p ON p.ProductId=e.ProductId
WHERE e.CreatedAt>=@From AND e.CreatedAt<@ToExclusive
ORDER BY e.whid,e.ProductId,e.LocationCode,e.CreatedAt,e.TransId;
DROP TABLE #AuditEvents;
DROP TABLE #AuditStock;
-- ไม่รวมยอดสินค้าต่างหน่วยเข้าด้วยกัน
-- ควรรันช่วงไม่มีการลงรายการคลัง: การอ่านประวัติและสต๊อกไม่ได้เป็น snapshot เดียวกัน
-- ผลต่างเป็นสัญญาณให้ตรวจเอกสาร/ยอดตั้งต้น ไม่ใช่คำสั่งปรับสต๊อกอัตโนมัติ
