const pickCan=(req,type,action='VIEW')=>req.navigation?.user.Role==='ADMIN'||!!req.navigation&&require('../config/navigation').catalog.some(c=>c.scopeParent==='PICK'&&c.categoryCode===type&&require('../middleware/navigation').hasAction(req.navigation.profile,req.navigation.mode,c.code,action));
const express=require('express'),jwt=require('jsonwebtoken'),{randomUUID}=require('crypto');
const {poolPromise,sql}=require('../config/db');const router=express.Router();
const {fifoSort,availableFGLots,allocateFGLots,canonicalLotLines}=require('../services/picking-fifo');
const {parsePickingWarehouseStocks}=require('../services/picking-search-warehouses');
const {formatPickingPackEquivalents}=require('../services/picking-pack-equivalents');
const warehouseScope=require('../middleware/warehouse-scope');
const fail=(status,message)=>{const e=new Error(message);e.status=status;throw e};
const access=require('../middleware/access');
router.use(...access.operation('PICK'));
function error(res,e){if(e.number===51070)e.status=403;if(e.number===208&&String(e.message).includes('FGLotPickLines')){e.status=503;e.message='ยังไม่ได้ติดตั้ง mssql/FGLotPickTracking.sql กรุณาติดตั้งก่อนเบิก FG แบบ FIFO/LOT'}console.error('Picking:',e.code||e.status);res.status(e.status||500).json({success:false,message:e.status?e.message:'ทำรายการเบิกไม่สำเร็จ กรุณาตรวจการเชื่อมต่อและติดตั้ง PickingThreeTypes.sql'})}
const balances=`SELECT s.whid,s.ProductId,s.LocationCode,s.Quantity,UPPER(loc.Zone) Zone,CASE WHEN UPPER(loc.Zone)='DAMAGE' THEN 1 ELSE 0 END IsDamage,p.ProductCode,p.ProductName,p.ThaiName,p.Barcode,CASE WHEN UPPER(c.CategoryCode)='PACK' THEN 'PKG' ELSE UPPER(c.CategoryCode) END AS PickType,COALESCE(u.UnitCode,p.PackageType,N'') AS UOM,
COALESCE((SELECT SUM(l.Quantity-l.MovedQuantity) FROM dbWMS.dbo.StoragePlans h JOIN dbWMS.dbo.StoragePlanLines l ON l.PlanId=h.PlanId WHERE h.Status='OPEN' AND h.WhId=s.whid AND h.ProductId=s.ProductId AND h.FromLocationCode=s.LocationCode),0)+COALESCE((SELECT SUM(dl.Quantity) FROM dbWMS.dbo.DeliveryLines dl JOIN dbWMS.dbo.DeliveryOrders dh ON dh.DeliveryId=dl.DeliveryId WHERE dh.Status='DRAFT' AND dh.WhId=s.whid AND dl.ProductId=s.ProductId AND dl.LocationCode=s.LocationCode),0) AS ReservedQuantity
FROM dbWMS.dbo.tblStock s JOIN dbMaster.dbo.tblProducts p ON p.ProductId=s.ProductId AND p.IsActive=1 JOIN dbMaster.dbo.tblCategories c ON c.CategoryID=p.CategoryId JOIN dbMaster.dbo.Locations loc ON loc.whid=s.whid AND loc.LocationCode=s.LocationCode AND loc.IsActive=1 LEFT JOIN dbMaster.dbo.tblUnits u ON u.UnitId=p.UnitId
WHERE UPPER(loc.Zone) IN('A','B','STORAGE','DAMAGE') AND UPPER(c.CategoryCode) IN('RM','PKG','PACK','SEMI','FG') AND s.Quantity>0`;
router.get('/history',async(req,res)=>{try{
 const type=String(req.query.type||'').toUpperCase(),tab=String(req.query.tab||'today'),search=String(req.query.search||'').trim(),from=String(req.query.from||''),to=String(req.query.to||''),whid=Number(req.query.whid),page=Number(req.query.page||1);
 const validDate=v=>/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;
 if(!['RM','PKG','SEMI','FG'].includes(type)||!['today','history'].includes(tab)||!Number.isInteger(whid)||whid<=0||!Number.isInteger(page)||page<1||page>100000||search.length>100||(tab==='history'&&(!validDate(from)||!validDate(to)||from>to||(Date.parse(to)-Date.parse(from))/86400000>366)))fail(400,'ตัวกรองประวัติการเบิกไม่ถูกต้อง');
 if(!pickCan(req,type))fail(403,'ไม่มีสิทธิ์ดูการเบิกกลุ่มนี้');
 const pool=await poolPromise,request=pool.request().input('Type',sql.VarChar(4),type).input('Wh',sql.Int,whid).input('Search',sql.NVarChar(100),search).input('From',sql.Date,tab==='history'?from:null).input('To',sql.Date,tab==='history'?to:null).input('Offset',sql.Int,(page-1)*25);
 const filter=`o.PickType=@Type AND o.WhId=@Wh AND (@Search=N'' OR o.PickNo LIKE N'%'+@Search+N'%' OR o.ReferenceNo LIKE N'%'+@Search+N'%' OR EXISTS(SELECT 1 FROM dbMaster.dbo.tblProducts p WHERE p.ProductId=o.ProductId AND (p.ProductCode LIKE N'%'+@Search+N'%' OR p.ProductName LIKE N'%'+@Search+N'%')))
 AND (${tab==='today'?'o.CreatedAt>=CONVERT(date,SYSDATETIME()) AND o.CreatedAt<DATEADD(day,1,CONVERT(date,SYSDATETIME()))':'o.CreatedAt>=@From AND o.CreatedAt<DATEADD(day,1,@To)'})`;
 const r=await request.query(`SELECT COUNT(*) Total FROM dbWMS.dbo.PickOperations o WHERE ${filter};
 SELECT COUNT(*) TodayCount FROM dbWMS.dbo.PickOperations o WHERE o.PickType=@Type AND o.WhId=@Wh AND o.CreatedAt>=CONVERT(date,SYSDATETIME()) AND o.CreatedAt<DATEADD(day,1,CONVERT(date,SYSDATETIME()));
 WITH Page AS (SELECT o.PickId,o.PickNo,o.PickType,o.WhId,o.ProductId,o.FromLocationCode,o.ToLocationCode,o.Quantity,o.ReferenceNo,o.CreatedBy,o.CreatedAt,o.RMMode,o.RequestedQuantity,o.RequestedUnit FROM dbWMS.dbo.PickOperations o WHERE ${filter} ORDER BY o.PickId DESC OFFSET @Offset ROWS FETCH NEXT 25 ROWS ONLY)
 SELECT o.*,p.ProductCode,p.ProductName,u.UnitCode UOM FROM Page o JOIN dbMaster.dbo.tblProducts p ON p.ProductId=o.ProductId LEFT JOIN dbMaster.dbo.tblUnits u ON u.UnitId=p.UnitId ORDER BY o.PickId DESC;`);
 res.set('Cache-Control','no-store').json({success:true,total:r.recordsets[0][0].Total,today:r.recordsets[1][0].TodayCount,data:r.recordsets[2]});
 }catch(e){error(res,e)}});
router.use('/fg-batch',require('./picking-fg-batch')(balances));
// Step 1 of the revised PICK flow: search the authorized product catalog first.
// This endpoint is read-only; selecting a result does not reserve or move stock.
router.get('/search',async(req,res)=>{try{
 const search=String(req.query.search||'').trim(),mode=String(req.query.mode||'code'),category=String(req.query.category||'').toUpperCase(),stockStatus=String(req.query.stockStatus||'available'),clinic=String(req.query.clinic||''),masterStatus=String(req.query.masterStatus||'ready');
 if(search.length<2||search.length>100||!['code','reference','name','barcode'].includes(mode)||stockStatus!=='available'||!['','yes','no'].includes(clinic)||masterStatus!=='ready')fail(400,'การค้นหาเบิกต้องเลือกคำค้น หมวดสินค้า และใช้เฉพาะสินค้าที่เปิดใช้งานพร้อมมีสต๊อก');
 if(!category)fail(400,'เลือกหมวดสินค้าก่อนค้นหา');
 const allTypes=['RM','PKG','SEMI','FG'],allowedTypes=allTypes.filter(type=>pickCan(req,type));
 if(!allowedTypes.length)fail(403,'ไม่มีสิทธิ์ค้นหาสินค้าสำหรับเบิก');
 if(!allowedTypes.includes(category))fail(403,'ไม่มีสิทธิ์ค้นหาสินค้าในหมวดนี้');
 const pool=await poolPromise,request=pool.request().input('Search',sql.NVarChar(100),search).input('Mode',sql.VarChar(12),mode).input('Category',sql.VarChar(8),category).input('StockStatus',sql.VarChar(12),stockStatus).input('Clinic',sql.VarChar(3),clinic).input('MasterStatus',sql.VarChar(12),masterStatus);
 allowedTypes.forEach((type,index)=>request.input('Type'+index,sql.VarChar(8),type));
 const typeParams=allowedTypes.map((_,index)=>'@Type'+index).join(',');
 const whScope=warehouseScope.predicate(req,'s.whid');
 const result=await request.query(`
 WITH StockByLocation AS (
   SELECT s.whid,s.ProductId,s.LocationCode,UPPER(loc.Zone) Zone,SUM(s.Quantity) Quantity,
     COALESCE((SELECT SUM(l.Quantity-l.MovedQuantity) FROM dbWMS.dbo.StoragePlans h JOIN dbWMS.dbo.StoragePlanLines l ON l.PlanId=h.PlanId WHERE h.Status='OPEN' AND h.WhId=s.whid AND h.ProductId=s.ProductId AND h.FromLocationCode=s.LocationCode),0)+
     COALESCE((SELECT SUM(dl.Quantity) FROM dbWMS.dbo.DeliveryLines dl JOIN dbWMS.dbo.DeliveryOrders dh ON dh.DeliveryId=dl.DeliveryId WHERE dh.Status='DRAFT' AND dh.WhId=s.whid AND dl.ProductId=s.ProductId AND dl.LocationCode=s.LocationCode),0) ReservedQuantity
   FROM dbWMS.dbo.tblStock s JOIN dbMaster.dbo.Locations loc ON loc.whid=s.whid AND loc.LocationCode=s.LocationCode AND loc.IsActive=1
   WHERE ${whScope} AND UPPER(loc.Zone) IN('A','B','STORAGE','DAMAGE') GROUP BY s.whid,s.ProductId,s.LocationCode,UPPER(loc.Zone)
 ), ProductStock AS (
   SELECT ProductId,SUM(CASE WHEN Zone<>'DAMAGE' THEN Quantity ELSE 0 END) UsableQuantity,
     SUM(CASE WHEN Zone<>'DAMAGE' THEN CASE WHEN Quantity>ReservedQuantity THEN Quantity-ReservedQuantity ELSE 0 END ELSE 0 END) AvailableQuantity
   FROM StockByLocation GROUP BY ProductId
 ), Candidates AS (
   SELECT p.ProductId,p.ProductCode,p.ProductName,p.ThaiName,p.Barcode,p.Nickname,p.ProductName1,p.ProductName2,p.ProID1,p.ProID2,p.ProID3,p.ProID4,
     p.CategoryId,CASE WHEN UPPER(c.CategoryCode)='PACK' THEN 'PKG' ELSE UPPER(c.CategoryCode) END CategoryCode,c.CategoryName,
     COALESCE(NULLIF(UPPER(p.MasterStatus),''),CASE WHEN p.IsActive=1 THEN 'READY' ELSE 'INACTIVE' END) MasterStatus,
     p.IsActive,p.AllowClinicDelivery,COALESCE(p.MinStock,0) MinStock,COALESCE(u.UnitCode,p.PackageType,N'') UOM,
     COALESCE(s.UsableQuantity,0) UsableQuantity,COALESCE(s.AvailableQuantity,0) AvailableQuantity,
     pack.PackVersionId,pack.VersionNo,pack.StockUnitId,pack.StockUnitLabel,pack.InnerPackUnit,pack.UnitsPerInnerPack,
     pack.PackUnit,pack.UnitsPerPack,pack.OuterPackUnit,pack.PacksPerOuter,pack.PackTestFingerprint,pack.PackTestPassedAt,
     (SELECT sb.whid,wh.whname,wh.whdescription,
       SUM(CASE WHEN sb.Zone<>'DAMAGE' AND sb.Quantity>sb.ReservedQuantity THEN sb.Quantity-sb.ReservedQuantity WHEN sb.Zone<>'DAMAGE' THEN 0 ELSE 0 END) AvailableQuantity
      FROM StockByLocation sb JOIN dbMaster.dbo.tblWH wh ON wh.whid=sb.whid
      WHERE sb.ProductId=p.ProductId GROUP BY sb.whid,wh.whname,wh.whdescription
      HAVING SUM(CASE WHEN sb.Zone<>'DAMAGE' AND sb.Quantity>sb.ReservedQuantity THEN sb.Quantity-sb.ReservedQuantity ELSE 0 END)>0
      ORDER BY sb.whid FOR JSON PATH) WarehouseStocks
   FROM dbMaster.dbo.tblProducts p JOIN dbMaster.dbo.tblCategories c ON c.CategoryId=p.CategoryId
   LEFT JOIN dbMaster.dbo.tblUnits u ON u.UnitId=p.UnitId LEFT JOIN ProductStock s ON s.ProductId=p.ProductId
   OUTER APPLY(SELECT TOP(1) v.PackVersionId,v.VersionNo,v.StockUnitId,v.StockUnitLabel,v.InnerPackUnit,v.UnitsPerInnerPack,
       v.PackUnit,v.UnitsPerPack,v.OuterPackUnit,v.PacksPerOuter,v.PackTestFingerprint,v.PackTestPassedAt
     FROM dbMaster.dbo.tblProductPackVersions v
     WHERE v.ProductId=p.ProductId AND v.StockUnitId=p.UnitId AND v.IsActive=1 AND v.IsDeleted=0
     ORDER BY v.EffectiveFrom DESC,v.VersionNo DESC) pack
   WHERE CASE WHEN UPPER(c.CategoryCode)='PACK' THEN 'PKG' ELSE UPPER(c.CategoryCode) END IN (${typeParams})
 )
 SELECT TOP (200) * FROM Candidates p
 WHERE p.CategoryCode=@Category AND p.IsActive=1 AND p.MasterStatus='READY' AND p.AvailableQuantity>0
   AND (@Clinic='' OR (CASE WHEN p.AllowClinicDelivery=1 THEN 'yes' ELSE 'no' END)=@Clinic)
   AND (@MasterStatus='' OR (@MasterStatus='ready' AND p.MasterStatus='READY') OR (@MasterStatus='draft' AND p.MasterStatus='DRAFT') OR (@MasterStatus='inactive' AND p.MasterStatus='INACTIVE'))
   AND (@StockStatus='' OR (@StockStatus='available' AND p.AvailableQuantity>0) OR (@StockStatus='empty' AND p.AvailableQuantity<=0) OR (@StockStatus='low' AND p.MinStock>0 AND p.AvailableQuantity<p.MinStock))
   AND ((@Mode='code' AND p.ProductCode LIKE N'%'+@Search+N'%')
     OR (@Mode='reference' AND (p.ProID1 LIKE N'%'+@Search+N'%' OR p.ProID2 LIKE N'%'+@Search+N'%' OR p.ProID3 LIKE N'%'+@Search+N'%' OR p.ProID4 LIKE N'%'+@Search+N'%'))
     OR (@Mode='name' AND (p.ProductName LIKE N'%'+@Search+N'%' OR p.ThaiName LIKE N'%'+@Search+N'%' OR p.Nickname LIKE N'%'+@Search+N'%' OR p.ProductName1 LIKE N'%'+@Search+N'%' OR p.ProductName2 LIKE N'%'+@Search+N'%'))
     OR (@Mode='barcode' AND p.Barcode LIKE N'%'+@Search+N'%'))
 ORDER BY CASE WHEN p.ProductCode=@Search THEN 0 ELSE 1 END,p.ProductCode;
 SELECT CategoryId,CategoryCode,CategoryName FROM dbMaster.dbo.tblCategories WHERE CASE WHEN UPPER(CategoryCode)='PACK' THEN 'PKG' ELSE UPPER(CategoryCode) END IN (${typeParams}) ORDER BY CategoryName;`);
 const categories=result.recordsets[1].map(row=>({...row,CategoryCode:String(row.CategoryCode).toUpperCase()==='PACK'?'PKG':String(row.CategoryCode).toUpperCase()})).filter(row=>allowedTypes.includes(row.CategoryCode));
 const packPolicy=require('../services/product-pack-version-policy');
 const data=result.recordsets[0].map(row=>{
  let packingVersion=null;
  try{if(row.PackVersionId&&row.PackTestPassedAt&&row.PackTestFingerprint){packPolicy.assertPassedTest(row,row.UOM);packingVersion={VersionNo:row.VersionNo,StockUnitLabel:row.StockUnitLabel||row.UOM,InnerPackUnit:row.InnerPackUnit,UnitsPerInnerPack:row.UnitsPerInnerPack,PackUnit:row.PackUnit,UnitsPerPack:row.UnitsPerPack,OuterPackUnit:row.OuterPackUnit,PacksPerOuter:row.PacksPerOuter}}}catch{}
  const warehouseStocks=parsePickingWarehouseStocks(row.WarehouseStocks).map(warehouse=>({...warehouse,PackEquivalents:formatPickingPackEquivalents(warehouse.AvailableQuantity,packingVersion,row.UOM)}));
  return {...row,WarehouseStocks:warehouseStocks,PackingVersion:packingVersion,PackEquivalents:formatPickingPackEquivalents(row.AvailableQuantity,packingVersion,row.UOM)};
 });
 res.set('Cache-Control','no-store').json({success:true,data,categories,limit:200,truncated:data.length===200});
}catch(e){error(res,e)}});
// Read-only warehouse detail used by PICK Step 1. Enforce both category and warehouse access.
router.get('/search/:productId/warehouses/:whid',async(req,res)=>{try{
 const productId=Number(req.params.productId),whid=Number(req.params.whid),type=String(req.query.category||'').toUpperCase();
 if(!Number.isInteger(productId)||productId<=0||!Number.isInteger(whid)||whid<=0||!['RM','PKG','SEMI','FG'].includes(type))fail(400,'ระบุสินค้า คลัง และหมวดสินค้าให้ถูกต้อง');
 if(!pickCan(req,type))fail(403,'ไม่มีสิทธิ์ดูสต๊อกหมวดสินค้านี้');
 if(!warehouseScope.has(req,whid))fail(403,'ไม่มีสิทธิ์ดูคลังนี้');
 const pool=await poolPromise,r=await pool.request().input('Wh',sql.Int,whid).input('Product',sql.Int,productId).input('Type',sql.VarChar(8),type).query(`${balances} AND s.whid=@Wh AND s.ProductId=@Product AND CASE WHEN UPPER(c.CategoryCode)='PACK' THEN 'PKG' ELSE UPPER(c.CategoryCode) END=@Type AND COALESCE(NULLIF(UPPER(p.MasterStatus),''),CASE WHEN p.IsActive=1 THEN 'READY' ELSE 'INACTIVE' END)='READY' ORDER BY s.LocationCode`);
 const stock=r.recordset.map(row=>({...row,AvailableQuantity:row.IsDamage?0:Math.max(0,Number(row.Quantity)-Number(row.ReservedQuantity))}));
 const baseLots=stock.length?await require('../services/stock-lot-details').load(pool,sql,productId,stock):[];
 const lots=stock.flatMap(item=>availableFGLots(baseLots.filter(lot=>String(lot.LocationCode)===String(item.LocationCode)),item.ReservedQuantity));
 const detail=await pool.request().input('Wh',sql.Int,whid).input('Product',sql.Int,productId).input('Type',sql.VarChar(8),type).query(`SELECT TOP(1) wh.whid,wh.whname,wh.whdescription,p.ProductCode,p.ProductName,COALESCE(NULLIF(p.ThaiName,N''),p.Nickname,p.ProductName) ThaiName,COALESCE(u.UnitCode,p.PackageType,N'') UOM,c.CategoryCode,c.CategoryName FROM dbMaster.dbo.tblWH wh JOIN dbMaster.dbo.tblProducts p ON p.ProductId=@Product JOIN dbMaster.dbo.tblCategories c ON c.CategoryId=p.CategoryId LEFT JOIN dbMaster.dbo.tblUnits u ON u.UnitId=p.UnitId WHERE wh.whid=@Wh AND p.IsActive=1 AND COALESCE(NULLIF(UPPER(p.MasterStatus),''),'READY')='READY' AND CASE WHEN UPPER(c.CategoryCode)='PACK' THEN 'PKG' ELSE UPPER(c.CategoryCode) END=@Type`).then(x=>x.recordset[0]);
 if(!detail)fail(404,'ไม่พบสินค้าในคลังนี้');
 res.set('Cache-Control','no-store').json({success:true,warehouse:detail,stock,lots});
}catch(e){error(res,e)}});
router.get('/fg-search',async(req,res)=>{try{if(!pickCan(req,'FG'))fail(403,'ไม่มีสิทธิ์ค้นหา FG');const search=String(req.query.search||'').trim();if(search.length<2||search.length>100)fail(400,'ค้นหาอย่างน้อย 2 ตัวอักษร และไม่เกิน 100 ตัว');const pool=await poolPromise,r=await pool.request().input('Search',sql.NVarChar(100),search).query(balances.replace('SELECT s.whid','SELECT TOP (500) s.whid').replace("AND s.Quantity>0","AND s.Quantity>0 AND "+require('../middleware/warehouse-scope').predicate(req,'s.whid')+" AND UPPER(c.CategoryCode)='FG' AND (p.ProductCode LIKE N'%'+@Search+N'%' OR p.ProductName LIKE N'%'+@Search+N'%' OR p.ThaiName LIKE N'%'+@Search+N'%' OR p.Barcode LIKE N'%'+@Search+N'%')"));res.set('Cache-Control','no-store').json({success:true,stock:r.recordset.map(s=>({...s,AvailableQuantity:s.IsDamage?0:Math.max(0,s.Quantity-s.ReservedQuantity)}))})}catch(e){error(res,e)}});router.get('/fg-lots',async(req,res)=>{try{
 if(!pickCan(req,'FG'))fail(403,'ไม่มีสิทธิ์ดูการเบิก FG');
 const whid=Number(req.query.whid),productId=Number(req.query.productId),locationCode=String(req.query.locationCode||'');
 if(!Number.isInteger(whid)||whid<=0||!Number.isInteger(productId)||productId<=0||!locationCode||locationCode.length>50)fail(400,'ระบุคลัง สินค้า และ Location ให้ถูกต้อง');
 if(!require('../middleware/warehouse-scope').has(req,whid))fail(403,'ไม่มีสิทธิ์ดูคลังนี้');
 const pool=await poolPromise,r=await pool.request().input('Wh',sql.Int,whid).input('Product',sql.Int,productId).input('Loc',sql.NVarChar(50),locationCode).query(`${balances} AND s.whid=@Wh AND s.ProductId=@Product AND s.LocationCode=@Loc AND UPPER(c.CategoryCode)='FG'`),stock=r.recordset[0];
 if(!stock||stock.IsDamage)fail(404,'ไม่พบสต๊อก FG ที่พร้อมหยิบใน Location นี้');
 const lots=await require('../services/stock-lot-details').load(pool,sql,productId,[stock]);
 const total=lots.reduce((n,x)=>n+Number(x.Quantity),0);
 if(Math.abs(total-Number(stock.Quantity))>0.005)fail(409,'ยอด LOT ไม่ตรงกับยอดสต๊อก กรุณาตรวจสอบก่อนเบิก');
 const availableLots=availableFGLots(lots,stock.ReservedQuantity),out=(await pool.request().input('Wh',sql.Int,whid).query("SELECT LocationCode FROM dbMaster.dbo.Locations WHERE whid=@Wh AND IsActive=1 AND UPPER(Zone)='OUT' ORDER BY LocationCode")).recordset;
 res.set('Cache-Control','no-store').json({success:true,stock:{whid,productId,locationCode,quantity:Number(stock.Quantity),reservedQuantity:Number(stock.ReservedQuantity),availableQuantity:Math.max(0,Number(stock.Quantity)-Number(stock.ReservedQuantity)),uom:stock.UOM,productCode:stock.ProductCode,productName:stock.ProductName},lots:availableLots,outLocations:out});
 }catch(e){error(res,e)}});
router.get('/',async(req,res)=>{try{const type=String(req.query.type||'RM').toUpperCase();if(!['RM','PKG','SEMI','FG'].includes(type))fail(400,'ประเภทสินค้าไม่ถูกต้อง');if(!pickCan(req,type))fail(403,'ไม่มีสิทธิ์ดูการเบิกกลุ่มนี้');const pool=await poolPromise,warehouseFilter=warehouseScope.predicate(req,'wh.whid'),stockScope=warehouseScope.predicate(req,'s.whid'),outScope=warehouseScope.predicate(req,'whid'),stockQuery=balances.replace("SELECT s.whid",type==='FG'?"SELECT TOP (0) s.whid":"SELECT s.whid").replace("AND s.Quantity>0",`AND s.Quantity>0 AND ${stockScope} AND CASE WHEN UPPER(c.CategoryCode)='PACK' THEN 'PKG' ELSE UPPER(c.CategoryCode) END=@PickType`),r=await pool.request().input('PickType',sql.VarChar(4),type).query(`SELECT wh.whid,wh.whname,wh.whdescription FROM dbMaster.dbo.tblWH wh WHERE ${warehouseFilter} ORDER BY wh.whid;${stockQuery};SELECT whid,LocationCode FROM dbMaster.dbo.Locations WHERE IsActive=1 AND UPPER(Zone)='OUT' AND ${outScope} ORDER BY whid,LocationCode;`);res.set('Cache-Control','no-store').json({success:true,warehouses:r.recordsets[0],stock:r.recordsets[1].map(s=>({...s,AvailableQuantity:s.IsDamage?0:Math.max(0,s.Quantity-s.ReservedQuantity)})),outLocations:r.recordsets[2]})}catch(e){error(res,e)}});
router.post('/',async(req,res)=>{let tx;try{const b=req.body||{};if(b.pickType==='RM')fail(400,'RM ต้องเลือกเบิกเต็มภาชนะหรือแบ่งเบิกผ่านเมนู RM');if(!pickCan(req,b.pickType,'CONFIRM'))fail(403,'ไม่มีสิทธิ์เบิกสินค้ากลุ่มนี้');if(!['RM','PKG','SEMI','FG'].includes(b.pickType)||!Number.isInteger(b.whid)||b.whid<=0||!Number.isInteger(b.productId)||b.productId<=0||typeof b.fromLocationCode!=='string'||!b.fromLocationCode||b.fromLocationCode.length>50||typeof b.requestId!=='string'||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(b.requestId)||!['number','string'].includes(typeof b.quantity)||!/^\d{1,12}(?:\.\d{1,2})?$/.test(String(b.quantity))||Number(b.quantity)<=0||(b.pickType==='FG'&&!Number.isInteger(Number(b.quantity)))||typeof b.referenceNo!=='string'||!b.referenceNo.trim()||b.referenceNo.length>60||typeof b.note!=='string'||b.note.length>255||(b.pickType==='FG'&&(typeof b.toLocationCode!=='string'||!b.toLocationCode||b.toLocationCode.length>50))||(b.pickType!=='FG'&&b.toLocationCode))fail(400,'กรุณาตรวจประเภท คลัง สินค้า จำนวน และเอกสารอ้างอิงให้ครบ');
if(b.pickType==='FG'&&(!Array.isArray(b.lotLines)||!b.lotLines.length||b.lotLines.length>200||b.lotLines.some(x=>!x||typeof x!=='object'||x.AnaNo!=null&&(typeof x.AnaNo!=='string'||x.AnaNo.length>100)||x.LotNo!=null&&(typeof x.LotNo!=='string'||x.LotNo.length>100)||x.FifoDate!=null&&(typeof x.FifoDate!=='string'||!Number.isFinite(Date.parse(x.FifoDate)))||!/^\d{1,12}(?:\.\d{1,2})?$/.test(String(x.Quantity))||Number(x.Quantity)<=0)))fail(400,'กรุณาระบุจำนวน LOT ที่ต้องหยิบ');
if(b.pickType!=='FG'&&b.lotLines!=null)fail(400,'LOT lines ใช้ได้กับ FG เท่านั้น');
const pool=await poolPromise;tx=new sql.Transaction(pool);await tx.begin(sql.ISOLATION_LEVEL.SERIALIZABLE);const rq=()=>new sql.Request(tx);
const wh=(await rq().input('Wh',sql.Int,b.whid).query('SELECT whid FROM dbMaster.dbo.tblWH WITH(UPDLOCK,HOLDLOCK) WHERE whid=@Wh')).recordset[0];if(!wh)fail(400,'ไม่พบคลัง');
const prior=(await rq().input('Key',sql.UniqueIdentifier,b.requestId).query('SELECT * FROM dbWMS.dbo.PickOperations WITH(UPDLOCK,HOLDLOCK) WHERE RequestId=@Key')).recordset[0];if(prior){if(prior.PickType!==b.pickType||prior.ProductId!==b.productId||prior.WhId!==b.whid||prior.FromLocationCode!==b.fromLocationCode||Number(prior.Quantity)!==Number(b.quantity)||(prior.ToLocationCode||'')!==(b.toLocationCode||'')||prior.ReferenceNo!==b.referenceNo.trim()||prior.Note!==b.note.trim())fail(409,'รหัสคำขอถูกใช้กับข้อมูลอื่นแล้ว');await tx.commit();return res.json({success:true,...prior,duplicate:true})}
const stock=(await rq().query(balances)).recordset.find(s=>s.whid===b.whid&&s.ProductId===b.productId&&s.LocationCode===b.fromLocationCode);if(!stock||stock.PickType!==b.pickType)fail(400,'สินค้าไม่ตรงกลุ่ม หรือไม่พบยอดในตำแหน่งจัดเก็บที่เปิดใช้งาน');if(stock.IsDamage)fail(require('../services/damage-locations').isAdmin(req)?409:403,'สินค้าชำรุด DAMAGE ห้ามเบิกปกติ · ให้ ADMIN จัดการผ่านเมนูโอนย้าย');if(Number(b.quantity)>stock.Quantity-stock.ReservedQuantity+0.000001)fail(409,'จำนวนเกินยอดพร้อมเบิก กรุณารีเฟรชข้อมูล');
let fgLotLines=null;if(b.pickType==='FG'){if(!require('../middleware/warehouse-scope').has(req,b.whid))fail(403,'ไม่มีสิทธิ์เบิกจากคลังนี้');const lots=await require('../services/stock-lot-details').load(pool,sql,b.productId,[stock],rq);if(Math.abs(lots.reduce((n,x)=>n+Number(x.Quantity),0)-Number(stock.Quantity))>0.005)fail(409,'ยอด LOT ไม่ตรงกับยอดสต๊อก กรุณาตรวจสอบก่อนเบิก');const expected=allocateFGLots(availableFGLots(lots,stock.ReservedQuantity),b.quantity);if(!expected)fail(409,'ยอด LOT พร้อมหยิบไม่พอ กรุณารีเฟรช');if(canonicalLotLines(expected)!==canonicalLotLines(b.lotLines))fail(409,'ยอดจองหรือ LOT เปลี่ยน กรุณารีเฟรช Location แล้วจัด FIFO ใหม่');fgLotLines=expected;}
const productionIssue=/^PRD-ISS-/i.test(b.referenceNo.trim());let to=null;if(b.pickType==='FG'){to=(await rq().input('Wh',sql.Int,b.whid).input('To',sql.NVarChar(50),b.toLocationCode).query("SELECT LocationCode FROM dbMaster.dbo.Locations WITH(HOLDLOCK) WHERE whid=@Wh AND LocationCode=@To AND UPPER(Zone)='OUT' AND IsActive=1")).recordset[0]?.LocationCode;if(!to)fail(400,'FG ต้องย้ายไปตำแหน่ง OUT ในคลังเดียวกัน')}else if(productionIssue)to=await require('../services/production-issue-staging').holdLocation(rq,sql,b.whid);
const no='PICK-'+b.pickType+'-'+randomUUID().slice(0,18).toUpperCase(),by=String(req.user.username||req.user.id).slice(0,50);
if(productionIssue)await require('../services/production-issue-staging').stageStock(rq,sql,{whid:b.whid,productId:b.productId,fromLocation:b.fromLocationCode,toLocation:to,quantity:b.quantity,barcode:stock.Barcode,referenceNo:b.referenceNo.trim(),pickNo:no,actor:by});
else await rq().input('Wh',sql.Int,b.whid).input('Product',sql.Int,b.productId).input('Barcode',sql.NVarChar(50),stock.Barcode).input('From',sql.NVarChar(50),b.fromLocationCode).input('To',sql.NVarChar(50),to).input('Qty',sql.Decimal(18,2),b.quantity).input('Ref',sql.NVarChar(60),no).input('By',sql.NVarChar(50),by).input('Note',sql.NVarChar(255),b.note.trim()||('เอกสาร '+b.referenceNo).slice(0,255)).query(`
DECLARE @Old DECIMAL(18,2),@DestinationOld DECIMAL(18,2),@DestinationId INT;
SELECT @Old=Quantity FROM dbWMS.dbo.tblStock WITH(UPDLOCK,HOLDLOCK) WHERE whid=@Wh AND ProductId=@Product AND LocationCode=@From;
IF @Old IS NULL OR @Old<@Qty THROW 51000, N'ยอดสต๊อกไม่เพียงพอ',1;
UPDATE dbWMS.dbo.tblStock SET Quantity=Quantity-@Qty,UpdatedAt=SYSDATETIME() WHERE whid=@Wh AND ProductId=@Product AND LocationCode=@From;
INSERT INTO dbWMS.dbo.tblStockTransactions(TransType,whid,ProductId,Barcode,LocationCode,QtyChange,QtyAfter,RefDocNo,Remark,CreatedBy,CreatedAt) VALUES(N'PICK',@Wh,@Product,@Barcode,@From,-@Qty,@Old-@Qty,@Ref,@Note,@By,SYSDATETIME());
IF @To IS NOT NULL BEGIN
SELECT @DestinationOld=Quantity,@DestinationId=StockId FROM dbWMS.dbo.tblStock WITH(UPDLOCK,HOLDLOCK) WHERE whid=@Wh AND ProductId=@Product AND LocationCode=@To;
SET @DestinationOld=COALESCE(@DestinationOld,0);
IF @DestinationId IS NULL INSERT INTO dbWMS.dbo.tblStock(whid,ProductId,Barcode,LocationCode,Quantity,CreatedAt,UpdatedAt) VALUES(@Wh,@Product,@Barcode,@To,@Qty,SYSDATETIME(),SYSDATETIME());
ELSE UPDATE dbWMS.dbo.tblStock SET Quantity=Quantity+@Qty,UpdatedAt=SYSDATETIME() WHERE StockId=@DestinationId;
INSERT INTO dbWMS.dbo.tblStockTransactions(TransType,whid,ProductId,Barcode,LocationCode,QtyChange,QtyAfter,RefDocNo,Remark,CreatedBy,CreatedAt) VALUES(N'PICK',@Wh,@Product,@Barcode,@To,@Qty,@DestinationOld+@Qty,@Ref,N'FG พักรอส่งที่ OUT',@By,SYSDATETIME());END;`);
const result=await rq().input('Key',sql.UniqueIdentifier,b.requestId).input('No',sql.NVarChar(40),no).input('Type',sql.VarChar(4),b.pickType).input('Wh',sql.Int,b.whid).input('Product',sql.Int,b.productId).input('From',sql.NVarChar(50),b.fromLocationCode).input('To',sql.NVarChar(50),to).input('Qty',sql.Decimal(18,2),b.quantity).input('Ref',sql.NVarChar(60),b.referenceNo.trim()).input('Note',sql.NVarChar(255),b.note.trim()).input('By',sql.NVarChar(50),by).query('INSERT INTO dbWMS.dbo.PickOperations(RequestId,PickNo,PickType,WhId,ProductId,FromLocationCode,ToLocationCode,Quantity,ReferenceNo,Note,CreatedBy) OUTPUT inserted.PickId VALUES(@Key,@No,@Type,@Wh,@Product,@From,@To,@Qty,@Ref,@Note,@By)');const pickId=result.recordset[0].PickId;if(fgLotLines){for(let i=0;i<fgLotLines.length;i++){const lot=fgLotLines[i];await rq().input('Pick',sql.Int,pickId).input('Line',sql.Int,i+1).input('Wh',sql.Int,b.whid).input('Product',sql.Int,b.productId).input('From',sql.NVarChar(50),b.fromLocationCode).input('To',sql.NVarChar(50),to).input('Ana',sql.NVarChar(100),lot.AnaNo).input('Lot',sql.NVarChar(100),lot.LotNo).input('Date',sql.DateTime2,lot.FifoDate?new Date(lot.FifoDate):null).input('Qty',sql.Decimal(18,2),lot.Quantity).query('INSERT INTO dbWMS.dbo.FGLotPickLines(PickId,[LineNo],WhId,ProductId,FromLocationCode,ToLocationCode,AnaNo,LotNo,FifoDate,Quantity) VALUES(@Pick,@Line,@Wh,@Product,@From,@To,@Ana,@Lot,@Date,@Qty)')}}await tx.commit();res.status(201).json({success:true,PickId:pickId,PickNo:no});
}catch(e){if(tx)try{await tx.rollback()}catch{}error(res,e)}});
router.post('/batch',async(req,res)=>{let tx;try{
 const b=req.body||{},lines=b.lines,ref=String(b.referenceNo||'').trim(),note=String(b.note||'').trim();
 if(!['PKG','SEMI'].includes(b.pickType)||!Array.isArray(lines)||lines.length<1||lines.length>100||!ref||ref.length>60||note.length>255)fail(400,'ใบเบิกต้องมีสินค้า 1–100 รายการและเอกสารอ้างอิง');
 if(!pickCan(req,b.pickType,'CONFIRM'))fail(403,'ไม่มีสิทธิ์เบิกสินค้ากลุ่มนี้');
 const seen=new Set(),requestIds=new Set();for(const x of lines){if(!x||typeof x!=='object'||!Number.isInteger(x.whid)||x.whid<=0||!Number.isInteger(x.productId)||x.productId<=0||typeof x.fromLocationCode!=='string'||!x.fromLocationCode||x.fromLocationCode.length>50||typeof x.requestId!=='string'||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x.requestId)||!['number','string'].includes(typeof x.quantity)||!/^[0-9]{1,12}(?:\.[0-9]{1,2})?$/.test(String(x.quantity))||Number(x.quantity)<=0)fail(400,'ตรวจสินค้า Location จำนวน และรหัสคำขอของแต่ละรายการ');const key=`${x.whid}|${x.productId}|${x.fromLocationCode}`;if(seen.has(key))fail(400,'พบ SKU และ Location ซ้ำ กรุณารวมจำนวนไว้บรรทัดเดียว');seen.add(key);if(requestIds.has(x.requestId.toLowerCase()))fail(400,'รหัสคำขอของแต่ละรายการต้องไม่ซ้ำ');requestIds.add(x.requestId.toLowerCase());}
 const whids=[...new Set(lines.map(x=>x.whid))];if(whids.length!==1)fail(400,'ใบเบิกหนึ่งใบเลือกได้คลังเดียว');if(whids.some(id=>!warehouseScope.has(req,id)))fail(403,'ไม่มีสิทธิ์เบิกจากคลังที่เลือก');
 const pool=await poolPromise;tx=new sql.Transaction(pool);await tx.begin(sql.ISOLATION_LEVEL.SERIALIZABLE);const rq=()=>new sql.Request(tx);
 const oldRows=[];for(const x of lines){const old=(await rq().input('Key',sql.UniqueIdentifier,x.requestId).query('SELECT * FROM dbWMS.dbo.PickOperations WITH(UPDLOCK,HOLDLOCK) WHERE RequestId=@Key')).recordset[0];if(old){if(old.PickType!==b.pickType||old.ProductId!==x.productId||old.WhId!==x.whid||old.FromLocationCode!==x.fromLocationCode||Number(old.Quantity)!==Number(x.quantity)||old.ReferenceNo!==ref||old.Note!==note)fail(409,'รหัสคำขอรายการหนึ่งถูกใช้กับข้อมูลอื่นแล้ว');oldRows.push(old);}else oldRows.push(null);}
 if(oldRows.some(Boolean)){if(oldRows.some(x=>!x))fail(409,'พบใบเบิกที่บันทึกไว้บางส่วน กรุณารีเฟรชประวัติก่อนทำรายการซ้ำ');await tx.commit();return res.json({success:true,duplicate:true,picks:oldRows});}
 await require('../services/production-issue-progress').validateIssuePick(rq,sql,{referenceNo:ref,whid:whids[0],pickType:b.pickType,lines:lines.map(x=>({productId:x.productId,quantity:x.quantity}))});
 const grouped=new Map();for(const x of lines){const key=`${x.whid}|${x.productId}|${x.fromLocationCode}`;grouped.set(key,(grouped.get(key)||0)+Number(x.quantity));}
 const stockByKey=new Map();for(const x of lines){const key=`${x.whid}|${x.productId}|${x.fromLocationCode}`;if(stockByKey.has(key))continue;const request=rq().input('Wh',sql.Int,x.whid).input('Product',sql.Int,x.productId).input('Loc',sql.NVarChar(50),x.fromLocationCode).input('Type',sql.VarChar(4),b.pickType);const q=balances.replace('FROM dbWMS.dbo.tblStock s','FROM dbWMS.dbo.tblStock s WITH(UPDLOCK,HOLDLOCK)');const stock=(await request.query(`${q} AND s.whid=@Wh AND s.ProductId=@Product AND s.LocationCode=@Loc AND CASE WHEN UPPER(c.CategoryCode)='PACK' THEN 'PKG' ELSE UPPER(c.CategoryCode) END=@Type`)).recordset[0];if(!stock||stock.IsDamage)fail(409,'ไม่พบสต๊อกที่พร้อมเบิกของบางรายการ กรุณารีเฟรช');const total=grouped.get(key);if(total>Number(stock.Quantity)-Number(stock.ReservedQuantity)+0.000001)fail(409,`${stock.ProductCode} ที่ ${stock.LocationCode} มียอดพร้อมเบิกไม่พอ`);stockByKey.set(key,stock);}
 const by=String(req.user.username||req.user.id).slice(0,50),picks=[],productionIssue=/^PRD-ISS-/i.test(ref),holdByWarehouse=new Map();if(productionIssue)holdByWarehouse.set(whids[0],await require('../services/production-issue-staging').holdLocation(rq,sql,whids[0]));
 for(const x of lines){const stock=stockByKey.get(`${x.whid}|${x.productId}|${x.fromLocationCode}`),no='PICK-'+b.pickType+'-'+randomUUID().slice(0,18).toUpperCase(),qty=Number(x.quantity);
  const to=productionIssue?holdByWarehouse.get(x.whid):null;if(productionIssue)await require('../services/production-issue-staging').stageStock(rq,sql,{whid:x.whid,productId:x.productId,fromLocation:x.fromLocationCode,toLocation:to,quantity:x.quantity,barcode:stock.Barcode,referenceNo:ref,pickNo:no,actor:by});else await rq().input('Wh',sql.Int,x.whid).input('Product',sql.Int,x.productId).input('Barcode',sql.NVarChar(50),stock.Barcode).input('From',sql.NVarChar(50),x.fromLocationCode).input('Qty',sql.Decimal(18,2),x.quantity).input('RefDoc',sql.NVarChar(40),no).input('By',sql.NVarChar(50),by).input('Note',sql.NVarChar(255),note||('เอกสาร '+ref).slice(0,255)).query(`DECLARE @Old DECIMAL(18,2);SELECT @Old=Quantity FROM dbWMS.dbo.tblStock WITH(UPDLOCK,HOLDLOCK) WHERE whid=@Wh AND ProductId=@Product AND LocationCode=@From;IF @Old IS NULL OR @Old<@Qty THROW 51000,N'ยอดสต๊อกไม่เพียงพอ',1;UPDATE dbWMS.dbo.tblStock SET Quantity=Quantity-@Qty,UpdatedAt=SYSDATETIME() WHERE whid=@Wh AND ProductId=@Product AND LocationCode=@From;INSERT INTO dbWMS.dbo.tblStockTransactions(TransType,whid,ProductId,Barcode,LocationCode,QtyChange,QtyAfter,RefDocNo,Remark,CreatedBy,CreatedAt) VALUES(N'PICK',@Wh,@Product,@Barcode,@From,-@Qty,@Old-@Qty,@RefDoc,@Note,@By,SYSDATETIME());`);
  const result=await rq().input('Key',sql.UniqueIdentifier,x.requestId).input('No',sql.NVarChar(40),no).input('Type',sql.VarChar(4),b.pickType).input('Wh',sql.Int,x.whid).input('Product',sql.Int,x.productId).input('From',sql.NVarChar(50),x.fromLocationCode).input('To',sql.NVarChar(50),to).input('Qty',sql.Decimal(18,2),x.quantity).input('Ref',sql.NVarChar(60),ref).input('Note',sql.NVarChar(255),note).input('By',sql.NVarChar(50),by).query('INSERT INTO dbWMS.dbo.PickOperations(RequestId,PickNo,PickType,WhId,ProductId,FromLocationCode,ToLocationCode,Quantity,ReferenceNo,Note,CreatedBy) OUTPUT inserted.PickId,inserted.PickNo VALUES(@Key,@No,@Type,@Wh,@Product,@From,@To,@Qty,@Ref,@Note,@By)');picks.push({...result.recordset[0],ProductCode:stock.ProductCode,Quantity:qty});
 }
 await tx.commit();res.status(201).json({success:true,picks});
 }catch(e){if(tx)try{await tx.rollback()}catch{}error(res,e)}});module.exports=router;
