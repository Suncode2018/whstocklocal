-- สินค้าค้างรับเข้า RCV ที่ยังรอจัดเก็บ (อ่านอย่างเดียว)
-- ใช้ SSMS เชื่อมต่อ SQL Server ของระบบที่มี dbWMS และ dbMaster
-- รันทั้งไฟล์: NULL = ทุกคลัง/สินค้า/Location
-- ยอด RCV ปัจจุบันรวมสินค้ารับใหม่และรับคืนที่ยังอยู่ RCV
SET NOCOUNT ON;
DECLARE @WhId int = NULL;
DECLARE @ProductCode nvarchar(100) = NULL;
DECLARE @LocationCode nvarchar(50) = NULL;
DECLARE @HistoryFrom datetime2 = DATEADD(day,-30,SYSDATETIME());
DECLARE @HistoryTo datetime2 = SYSDATETIME();

-- 1. รายการรอจัดเก็บ: ใช้ยอดคงเหลือจริง ไม่ใช้ยอดรับเข้าสะสม
-- รวม Location ที่ปิดใช้งานแล้วด้วย เพื่อไม่ซ่อนสินค้าตกค้าง
SELECT s.StockId,s.whid,w.whname,p.ProductCode,p.ProductName,
 c.CategoryCode,u.UnitCode,s.LocationCode,l.Description AS LocationDescription,
 l.IsActive AS LocationActive,s.Quantity AS PendingPutawayQuantity,
 s.UpdatedAt AS StockLastUpdatedAt,
 CASE WHEN l.IsActive=0 THEN N'มีสต๊อกใน RCV ที่ปิดใช้งาน'
 ELSE N'รอจัดเก็บจาก RCV' END AS AuditStatus
FROM dbWMS.dbo.tblStock s
JOIN dbMaster.dbo.Locations l ON l.whid=s.whid AND l.LocationCode=s.LocationCode
LEFT JOIN dbMaster.dbo.tblWH w ON w.whid=s.whid
LEFT JOIN dbMaster.dbo.tblProducts p ON p.ProductId=s.ProductId
LEFT JOIN dbMaster.dbo.tblCategories c ON c.CategoryId=p.CategoryId
LEFT JOIN dbMaster.dbo.tblUnits u ON u.UnitId=p.UnitId
WHERE UPPER(l.Zone)='RCV' AND s.Quantity>0
 AND (@WhId IS NULL OR s.whid=@WhId)
 AND (@ProductCode IS NULL OR p.ProductCode=@ProductCode)
 AND (@LocationCode IS NULL OR s.LocationCode=@LocationCode)
ORDER BY s.whid,s.LocationCode,p.ProductCode,s.StockId;

-- 2. สรุปยอดรอจัดเก็บ แยกคลัง/Location/สินค้า/หน่วย ห้ามรวม KG กับ PCS
SELECT s.whid,w.whname,s.LocationCode,s.ProductId,p.ProductCode,p.ProductName,
 u.UnitCode,SUM(s.Quantity) AS PendingPutawayQuantity,COUNT_BIG(*) AS StockRows
FROM dbWMS.dbo.tblStock s
JOIN dbMaster.dbo.Locations l ON l.whid=s.whid AND l.LocationCode=s.LocationCode
LEFT JOIN dbMaster.dbo.tblWH w ON w.whid=s.whid
LEFT JOIN dbMaster.dbo.tblProducts p ON p.ProductId=s.ProductId
LEFT JOIN dbMaster.dbo.tblUnits u ON u.UnitId=p.UnitId
WHERE UPPER(l.Zone)='RCV' AND s.Quantity>0
 AND (@WhId IS NULL OR s.whid=@WhId)
 AND (@ProductCode IS NULL OR p.ProductCode=@ProductCode)
 AND (@LocationCode IS NULL OR s.LocationCode=@LocationCode)
GROUP BY s.whid,w.whname,s.LocationCode,s.ProductId,p.ProductCode,p.ProductName,u.UnitCode
ORDER BY s.whid,s.LocationCode,p.ProductCode;

-- 3. ประวัติเข้า/ออก RCV ตามช่วงเวลา รวมรายการที่จัดเก็บหมดแล้ว
-- QtyChange บวก=เข้า RCV ลบ=ออก RCV; ตรวจ TransType/Remark เพื่อแยกเหตุการณ์
-- การออกจาก RCV อาจเป็นการย้ายหรือปรับยอด ไม่ได้แปลว่าจัดเก็บทุกกรณี
SELECT t.CreatedAt,t.whid,p.ProductCode,p.ProductName,t.LocationCode,
 t.TransType,t.QtyChange,t.QtyAfter,t.RefDocNo,t.Remark,t.CreatedBy
FROM dbWMS.dbo.tblStockTransactions t
JOIN dbMaster.dbo.Locations l ON l.whid=t.whid AND l.LocationCode=t.LocationCode
LEFT JOIN dbMaster.dbo.tblProducts p ON p.ProductId=t.ProductId
WHERE UPPER(l.Zone)='RCV'
 AND t.CreatedAt>=@HistoryFrom AND t.CreatedAt<=@HistoryTo
 AND (@WhId IS NULL OR t.whid=@WhId)
 AND (@ProductCode IS NULL OR p.ProductCode=@ProductCode)
 AND (@LocationCode IS NULL OR t.LocationCode=@LocationCode)
ORDER BY t.CreatedAt,t.whid,p.ProductCode,t.LocationCode;

-- ช่วงวันที่มีผลเฉพาะประวัติ ไม่ตัดสินค้าค้างเก่าออกจากยอดปัจจุบัน
-- UpdatedAt คือเวลาแก้ยอดล่าสุด ไม่ใช่วันรับเข้าหรืออายุของล็อต
-- รายงานนี้ไม่จัดสรรยอดคงเหลือกลับไปยังใบรับ/LOT รายใบ
-- แต่ละ SELECT อาจเห็นยอดต่างเวลากันหากมีการทำงานคลังพร้อมกัน
