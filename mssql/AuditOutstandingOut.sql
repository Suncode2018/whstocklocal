-- ตรวจสินค้าค้าง Location โซน OUT และหลักฐานตัดสต๊อก LOAD (read-only)
-- เปิดใน SSMS ที่เชื่อมต่อฐาน dbWMS/dbMaster ของระบบ แล้ว Execute ทั้งไฟล์
-- NULL = ทุกคลัง/สินค้า/Location; ไม่ใช่สคริปต์ปรับยอด
SET NOCOUNT ON;
DECLARE @WhId int = NULL;
DECLARE @ProductCode nvarchar(100) = NULL;
DECLARE @LocationCode nvarchar(50) = NULL;
DECLARE @FromDate datetime2 = DATEADD(day,-30,SYSDATETIME());
DECLARE @ToDate datetime2 = SYSDATETIME();

-- 1. ยอดปัจจุบัน OUT รวมใบส่ง DRAFT ที่เตรียมแล้ว โดยรวมก่อน JOIN ป้องกันยอดซ้ำ
SELECT s.StockId,s.whid,w.whname,p.ProductCode,p.ProductName,
 c.CategoryCode,u.UnitCode,s.LocationCode,l.IsActive AS LocationActive,
 s.Quantity AS OutOnHand,COALESCE(r.Reserved,0) AS PreparedDraftQuantity,
 s.Quantity-COALESCE(r.Reserved,0) AS UnlinkedBalance,
 CASE WHEN COALESCE(r.Reserved,0)>s.Quantity THEN N'ยอดผูกใบส่งเกินสต๊อก'
 WHEN COALESCE(r.Reserved,0)>0 THEN N'รอส่งตามใบส่ง' ELSE N'ไม่มีใบส่งร่างที่เตรียมแล้ว' END AS AuditStatus,
 s.UpdatedAt
FROM dbWMS.dbo.tblStock s
JOIN dbMaster.dbo.Locations l ON l.whid=s.whid AND l.LocationCode=s.LocationCode
JOIN dbMaster.dbo.tblWH w ON w.whid=s.whid
JOIN dbMaster.dbo.tblProducts p ON p.ProductId=s.ProductId
JOIN dbMaster.dbo.tblCategories c ON c.CategoryId=p.CategoryId
LEFT JOIN dbMaster.dbo.tblUnits u ON u.UnitId=p.UnitId
LEFT JOIN (
 SELECT h.WhId,x.ProductId,x.LocationCode,SUM(x.Quantity) Reserved
 FROM dbWMS.dbo.DeliveryOrders h JOIN dbWMS.dbo.DeliveryLines x ON x.DeliveryId=h.DeliveryId
 WHERE h.Status='DRAFT' AND h.Prepared=1 GROUP BY h.WhId,x.ProductId,x.LocationCode
) r ON r.WhId=s.whid AND r.ProductId=s.ProductId AND r.LocationCode=s.LocationCode
WHERE UPPER(l.Zone)='OUT' AND (s.Quantity<>0 OR COALESCE(r.Reserved,0)<>0)
 AND (@WhId IS NULL OR s.whid=@WhId)
 AND (@ProductCode IS NULL OR p.ProductCode=@ProductCode)
 AND (@LocationCode IS NULL OR s.LocationCode=@LocationCode)
ORDER BY s.whid,p.ProductCode,s.LocationCode;

-- 2. ใบส่งเทียบยอด LOAD สะสมตลอดอายุเอกสาร แม้ยอด OUT ปัจจุบันเป็นศูนย์
-- DRAFT ยังไม่ควรตัด LOAD; SENT/RECEIVED ต้องมี LOAD เท่ายอดส่ง
-- กรองวันที่สร้างเอกสาร; ไม่กรองวันที่ LOAD เพื่อไม่ตัดหลักฐานออกจากการตรวจ
;WITH Lines AS (
 SELECT h.DeliveryId,h.DeliveryNo,h.Status,h.Prepared,h.WhId,x.ProductId,x.LocationCode,
 SUM(x.Quantity) AS DocumentQuantity
 FROM dbWMS.dbo.DeliveryOrders h JOIN dbWMS.dbo.DeliveryLines x ON x.DeliveryId=h.DeliveryId
 WHERE h.CreatedAt>=@FromDate AND h.CreatedAt<=@ToDate
 GROUP BY h.DeliveryId,h.DeliveryNo,h.Status,h.Prepared,h.WhId,x.ProductId,x.LocationCode
), Loads AS (
 SELECT whid,ProductId,LocationCode,RefDocNo,-SUM(QtyChange) AS DeductedQuantity,COUNT_BIG(*) AS LoadEvents
 FROM dbWMS.dbo.tblStockTransactions WHERE TransType=N'LOAD'
 GROUP BY whid,ProductId,LocationCode,RefDocNo
)
SELECT d.*,p.ProductCode,p.ProductName,COALESCE(t.DeductedQuantity,0) AS LoadDeducted,
 COALESCE(t.LoadEvents,0) AS LoadEvents,
 CASE WHEN d.Status IN ('SENT','RECEIVED') AND COALESCE(t.DeductedQuantity,0)<>d.DocumentQuantity THEN N'ตรวจสอบยอด LOAD ไม่ตรงใบส่ง'
 WHEN d.Status='DRAFT' AND COALESCE(t.LoadEvents,0)>0 THEN N'ตรวจสอบใบส่งร่างมี LOAD'
 ELSE N'ตรวจตามสถานะเอกสารและประวัติ' END AS AuditNote
FROM Lines d JOIN dbMaster.dbo.tblProducts p ON p.ProductId=d.ProductId
LEFT JOIN Loads t ON t.whid=d.WhId AND t.ProductId=d.ProductId AND t.LocationCode=d.LocationCode AND t.RefDocNo=d.DeliveryNo
WHERE (@WhId IS NULL OR d.WhId=@WhId)
 AND (@ProductCode IS NULL OR p.ProductCode=@ProductCode)
 AND (@LocationCode IS NULL OR d.LocationCode=@LocationCode)
ORDER BY d.DeliveryNo,p.ProductCode,d.LocationCode;

-- 3. ประวัติเคลื่อนไหว OUT ในช่วงเวลา: QtyChange ลบ=ออก บวก=เข้า
-- QtyAfter คือยอดหลังรายการนั้น; ห้ามรวม QtyAfter เป็นยอดคงเหลือ
SELECT t.*,p.ProductCode,p.ProductName
FROM dbWMS.dbo.tblStockTransactions t
JOIN dbMaster.dbo.Locations l ON l.whid=t.whid AND l.LocationCode=t.LocationCode
JOIN dbMaster.dbo.tblProducts p ON p.ProductId=t.ProductId
WHERE UPPER(l.Zone)='OUT' AND t.CreatedAt>=@FromDate AND t.CreatedAt<=@ToDate
 AND (@WhId IS NULL OR t.whid=@WhId)
 AND (@ProductCode IS NULL OR p.ProductCode=@ProductCode)
 AND (@LocationCode IS NULL OR t.LocationCode=@LocationCode)
ORDER BY t.CreatedAt,t.whid,p.ProductCode;
-- ยอดแต่ละสินค้าใช้หน่วยฐานของสินค้านั้น ห้ามรวม KG กับ PCS
-- ผลหลาย SELECT อาจเปลี่ยนระหว่างรันหากมีงานคลังพร้อมกัน ไม่ใช่ snapshot ณ เวลาเดียว
