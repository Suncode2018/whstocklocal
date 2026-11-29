'use strict';

const fail=(status,message)=>{throw Object.assign(new Error(message),{status})};

async function holdLocation(request,sql,whid){
 const rows=(await request().input('Wh',sql.Int,whid).query("SELECT LocationCode FROM dbMaster.dbo.Locations WITH(UPDLOCK,HOLDLOCK) WHERE whid=@Wh AND IsActive=1 AND UPPER(Zone)='ISSUE-HOLD' ORDER BY LocationCode")).recordset;
 if(rows.length!==1)fail(503,'คลังนี้ยังไม่มี Location ISSUE-HOLD ที่ใช้งานได้หนึ่งตำแหน่ง กรุณาติดตั้ง mssql/ProductionIssueHandover.sql');
 return rows[0].LocationCode;
}

async function stageStock(request,sql,{whid,productId,fromLocation,toLocation,quantity,barcode,referenceNo,pickNo,actor}){
 if(!toLocation)fail(503,'ไม่พบ Location ISSUE-HOLD');
 await request().input('Wh',sql.Int,whid).input('Product',sql.Int,productId)
  .input('From',sql.NVarChar(50),fromLocation).input('To',sql.NVarChar(50),toLocation)
  .input('Qty',sql.Decimal(18,2),quantity).input('Barcode',sql.NVarChar(50),barcode||null)
  .input('Reference',sql.NVarChar(60),referenceNo).input('PickNo',sql.NVarChar(60),pickNo)
  .input('By',sql.NVarChar(100),actor).query(`
DECLARE @FromQty decimal(18,2),@ToQty decimal(18,2),@ToId int;
SELECT @FromQty=Quantity FROM dbWMS.dbo.tblStock WITH(UPDLOCK,HOLDLOCK) WHERE whid=@Wh AND ProductId=@Product AND LocationCode=@From;
IF @FromQty IS NULL OR @FromQty<@Qty THROW 51000,N'ยอดสต๊อกต้นทางไม่พอสำหรับย้ายไป ISSUE-HOLD',1;
UPDATE dbWMS.dbo.tblStock SET Quantity=Quantity-@Qty,UpdatedAt=SYSDATETIME() WHERE whid=@Wh AND ProductId=@Product AND LocationCode=@From;
INSERT dbWMS.dbo.tblStockTransactions(TransType,whid,ProductId,Barcode,LocationCode,QtyChange,QtyAfter,RefDocNo,Remark,CreatedBy,CreatedAt)
VALUES(N'PICK',@Wh,@Product,@Barcode,@From,-@Qty,@FromQty-@Qty,@PickNo,CONCAT(N'ย้ายเข้า ISSUE-HOLD · ',@Reference),@By,SYSDATETIME());
SELECT @ToQty=Quantity,@ToId=StockId FROM dbWMS.dbo.tblStock WITH(UPDLOCK,HOLDLOCK) WHERE whid=@Wh AND ProductId=@Product AND LocationCode=@To;
SET @ToQty=COALESCE(@ToQty,0);
IF @ToId IS NULL INSERT dbWMS.dbo.tblStock(whid,ProductId,Barcode,LocationCode,Quantity,CreatedAt,UpdatedAt) VALUES(@Wh,@Product,@Barcode,@To,@Qty,SYSDATETIME(),SYSDATETIME());
ELSE UPDATE dbWMS.dbo.tblStock SET Quantity=Quantity+@Qty,UpdatedAt=SYSDATETIME() WHERE StockId=@ToId;
INSERT dbWMS.dbo.tblStockTransactions(TransType,whid,ProductId,Barcode,LocationCode,QtyChange,QtyAfter,RefDocNo,Remark,CreatedBy,CreatedAt)
VALUES(N'PICK',@Wh,@Product,@Barcode,@To,@Qty,@ToQty+@Qty,@PickNo,CONCAT(N'พักรอส่งมอบฝ่ายผลิต · ',@Reference),@By,SYSDATETIME());
`);
}

module.exports={holdLocation,stageStock};
