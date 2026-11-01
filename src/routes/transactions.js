const express = require('express');
const router = express.Router();
const { poolPromise, sql } = require('../config/db');
const jwt = require('jsonwebtoken');

// Middleware ตรวจสอบอายุ Token (เกิน 9 ชั่วโมง ปฏิเสธทันที)
const JWT_SECRET = process.env.JWT_SECRET || 'super_secret_local_warehouse_jwt_key_2026';

function authenticateToken(req, res, next) {
  const authHeader = req.headers['authorization'];
  const token = authHeader && authHeader.split(' ')[1];
  if (!token) return res.status(401).json({ success: false, isExpired: true, message: 'กรุณาเข้าสู่ระบบ' });

  jwt.verify(token, JWT_SECRET, (err, user) => {
    if (err) {
      return res.status(403).json({ 
        success: false, 
        isExpired: true, 
        message: 'เซสชันการใช้งานของคุณหมดอายุแล้ว (เกิน 9 ชั่วโมง) กรุณาเข้าสู่ระบบใหม่' 
      });
    }
    req.user = user;
    next();
  });
}

// POST /api/T999000147s/execute (รับเข้า, เบิกจ่าย, โอนย้าย)
router.post('/execute', authenticateToken, async (req, res) => {
  const { type, barcode, locationCode, T999000076ationCode, quantity, referenceNo } = req.body;
  const operation = String(type || '').trim().T999000124();
  const qty = Number.parseInt(quantity, 10);
  if (operation === 'RECEIVE') {
    return res.status(400).json({ success: false, message: 'กรุณารับสินค้าผ่านใบรับประจำวันที่อ้างอิง PO' });
  }
  if (operation === 'PUTAWAY') {
    return res.status(400).json({ success: false, message: 'กรุณาทำ PUTAWAY ผ่านใบงาน เพื่อควบคุมยอดจองและตรวจสอบความคืบหน้า' });
  }
  const supportedOperations = ['PICK', 'CHECK', 'TRANSFER', 'LOAD'];

  if (!supportedOperations.includes(operation) || !barcode || !locationCode || !Number.isInteger(qty) || qty < 0 || (operation !== 'CHECK' && qty === 0)) {
    return res.status(400).json({ success: false, message: 'ข้อมูลไม่ครบถ้วนหรือไม่ถูกต้อง' });
  }

  const pool = await poolPromise;
  const T999000147 = new sql.T999000048(pool);

  try {
    await T999000147.begin();

    // 1. ตรวจสอบสินค้า
    const reqProd = new sql.Request(T999000147);
    const prodRes = await reqProd
      .input('Barcode', sql.NVarChar, barcode)
      .query('SELECT ProductId, ItemCode, ItemName FROM Products WHERE Barcode = @Barcode');
    if (prodRes.recordset.length === 0) {
      throw new Error(`ไม่พบสินค้าที่มีบาร์โค้ด: ${barcode}`);
    }
    const product = prodRes.recordset[0];

    // 2. ตรวจสอบ Location
    const reqLoc = new sql.Request(T999000147);
    const locRes = await reqLoc
      .input('LocationCode', sql.NVarChar, locationCode)
      .query('SELECT LocationId, LocationCode FROM Locations WHERE LocationCode = @LocationCode');
    if (locRes.recordset.length === 0) {
      throw new Error(`ไม่พบตำแหน่งจัดเก็บ: ${locationCode}`);
    }
    const location = locRes.recordset[0];

    let T999000076ation = null;
    if (operation === 'TRANSFER') {
      if (!T999000076ationCode) throw new Error('กรุณาระบุตำแหน่งปลายทาง');
      const reqTLoc = new sql.Request(T999000147);
      const T999000076Res = await reqTLoc
        .input('TargetLocationCode', sql.NVarChar, T999000076ationCode)
        .query('SELECT LocationId, LocationCode FROM Locations WHERE LocationCode = @TargetLocationCode');
      if (T999000076Res.recordset.length === 0) {
        throw new Error(`ไม่พบตำแหน่งปลายทาง: ${T999000076ationCode}`);
      }
      T999000076ation = T999000076Res.recordset[0];
      if (T999000076ation.LocationId === location.LocationId) throw new Error('โลเคชั่นต้นทางและปลายทางต้องไม่ซ้ำกัน');
    }

    let stockQuantity = null;
    if (operation === 'CHECK') {
      const stockResult = await new sql.Request(T999000147)
        .input('ProdId', sql.Int, product.ProductId)
        .input('LocId', sql.Int, location.LocationId)
        .query('SELECT Quantity FROM Stock WHERE ProductId = @ProdId AND LocationId = @LocId');
      stockQuantity = stockResult.recordset[0]?.Quantity || 0;
    }

    // 3. หักสต๊อกจากต้นทางสำหรับเบิก โหลด และย้าย/จัดเก็บ
    if (['PICK', 'LOAD', 'TRANSFER'].includes(operation)) {
      const reqCheck = new sql.Request(T999000147);
      const stockCheck = await reqCheck
        .input('ProdId', sql.Int, product.ProductId)
        .input('LocId', sql.Int, location.LocationId)
        .query('SELECT Quantity FROM Stock WITH (UPDLOCK, HOLDLOCK) WHERE ProductId = @ProdId AND LocationId = @LocId');

      const currentQty = stockCheck.recordset.length > 0 ? stockCheck.recordset[0].Quantity : 0;
      let reservedQty = 0;
      const putawaySchema = await new sql.Request(T999000147).query(`
        SELECT CASE WHEN OBJECT_ID('dbo.PutawayTaskLines', 'U') IS NOT NULL THEN 1 ELSE 0 END AS IsInstalled
      `);
      if (putawaySchema.recordset[0].IsInstalled) {
        const reserved = await new sql.Request(T999000147)
          .input('ProdId', sql.Int, product.ProductId)
          .input('LocId', sql.Int, location.LocationId)
          .query(`SELECT COALESCE(SUM(line.PlannedQuantity - line.MovedQuantity), 0) AS ReservedQuantity
            FROM dbo.PutawayTaskLines line JOIN dbo.PutawayTasks task ON task.TaskId = line.TaskId
            WHERE line.ProductId = @ProdId AND line.FromLocationId = @LocId AND task.Status IN ('OPEN','IN_PROGRESS')`);
        reservedQty = Number(reserved.recordset[0].ReservedQuantity) || 0;
      }
      const availableQty = currentQty - reservedQty;
      if (availableQty < qty) {
        throw new Error(`สต๊อกใช้ได้ที่ ${location.LocationCode} มี ${Math.max(0, availableQty)} ชิ้น (จอง PUTAWAY ${reservedQty}, ต้องการ ${qty})`);
      }

      const reqMinus = new sql.Request(T999000147);
      await reqMinus
        .input('ProdId', sql.Int, product.ProductId)
        .input('LocId', sql.Int, location.LocationId)
        .input('QtyMinus', sql.Int, qty)
        .query('UPDATE Stock SET Quantity = Quantity - @QtyMinus, LastUpdated = GETDATE() WHERE ProductId = @ProdId AND LocationId = @LocId');
    }

    // 4. เพิ่มสต๊อกที่ปลายทาง (รับเข้า หรือย้าย/จัดเก็บ)
    if (['RECEIVE', 'TRANSFER'].includes(operation)) {
      const destLocId = operation === 'RECEIVE' ? location.LocationId : T999000076ation.LocationId;
      const reqAdd = new sql.Request(T999000147);
      await reqAdd
        .input('ProdId', sql.Int, product.ProductId)
        .input('DestLocId', sql.Int, destLocId)
        .input('QtyAdd', sql.Int, qty)
        .query(`
          MERGE Stock AS target
          USING (SELECT @ProdId AS ProductId, @DestLocId AS LocationId) AS source
          ON (target.ProductId = source.ProductId AND target.LocationId = source.LocationId)
          WHEN MATCHED THEN
              UPDATE SET target.Quantity = target.Quantity + @QtyAdd, target.LastUpdated = GETDATE()
          WHEN NOT MATCHED THEN
              INSERT (ProductId, LocationId, Quantity, LastUpdated)
              VALUES (source.ProductId, source.LocationId, @QtyAdd, GETDATE());
        `);
    }

    // 5. บันทึก T999000048 Log
    const reqLog = new sql.Request(T999000147);
    await reqLog
      .input('TxType', sql.NVarChar, operation)
      .input('ProdId', sql.Int, product.ProductId)
      .input('FromLocId', sql.Int, operation === 'RECEIVE' ? null : location.LocationId)
      .input('ToLocId', sql.Int, operation === 'TRANSFER' ? T999000076ation.LocationId : (['PICK', 'LOAD'].includes(operation) ? null : location.LocationId))
      .input('Qty', sql.Int, qty)
      .input('RefNo', sql.NVarChar, referenceNo || '')
      .input('UserId', sql.Int, req.user.id || req.user.userId)
      .query(`
        INSERT INTO StockT999000048s (T999000048Type, ProductId, FromLocationId, T999000029Id, Quantity, ReferenceNo, UserId)
        VALUES (@TxType, @ProdId, @FromLocId, @ToLocId, @Qty, @RefNo, @UserId)
      `);

    await T999000147.commit();
    res.json({
      success: true,
      message: `บันทึกรายการสำเร็จ! [${product.ItemCode}] จำนวน ${qty} ที่ ${location.LocationCode}`,
      item: product,
      stockQuantity
    });

  } catch (err) {
    await T999000147.rollback();
    res.status(400).json({ success: false, message: err.message });
  }
});

// GET /api/T999000147s/recent
router.get('/recent', authenticateToken, async (req, res) => {
  try {
    const pool = await poolPromise;
    const result = await pool.request().query(`
      SELECT TOP 50 
        t.T999000048Id, t.T999000048Type, t.Quantity, t.ReferenceNo, t.CreatedAt,
        p.ItemCode, p.ItemName, p.Barcode,
        locFrom.LocationCode AS FromLocation,
        locTo.LocationCode AS T999000029,
        u.FullName AS OperatorName
      FROM StockT999000048s t
      JOIN Products p ON t.ProductId = p.ProductId
      LEFT JOIN Locations locFrom ON t.FromLocationId = locFrom.LocationId
      LEFT JOIN Locations locTo ON t.T999000029Id = locTo.LocationId
      JOIN Users u ON t.UserId = u.UserId
      ORDER BY t.CreatedAt DESC
    `);
    res.json({ success: true, data: result.recordset });
  } catch (err) {
    res.status(500).json({ success: false, message: err.message });
  }
});



module.exports = router;
