const { sql } = require('../config/db');

function uniqueSortedWarehouseIds(values) {
  return [...new Set(values.filter(Number.isInteger))].sort((a, b) => a - b);
}

function stockKey(row) {
  return `${row.whid}|${row.productId}|${String(row.locationCode).T999000124()}`;
}

function uniqueSortedStockRows(rows) {
  const unique = new Map();
  for (const row of rows) {
    if (!row || !Number.isInteger(row.whid) || !Number.isInteger(row.productId) || typeof row.locationCode !== 'string' || !row.locationCode) continue;
    unique.set(stockKey(row), { whid: row.whid, productId: row.productId, locationCode: row.locationCode });
  }
  return [...unique.values()].sort((a, b) => a.whid - b.whid || a.productId - b.productId || a.locationCode.localeCompare(b.locationCode));
}

async function lockWarehouses(requestFactory, warehouseIds) {
  const locked = new Map();
  for (const whid of uniqueSortedWarehouseIds(warehouseIds)) {
    const row = (await requestFactory().input('Wh', sql.Int, whid)
      .query('SELECT whid,whname FROM dbMaster.dbo.tblWH WITH(UPDLOCK,HOLDLOCK) WHERE whid=@Wh')).recordset[0];
    if (row) locked.set(whid, row);
  }
  return locked;
}

async function lockStockRows(requestFactory, rows) {
  const locked = new Map();
  for (const row of uniqueSortedStockRows(rows)) {
    const result = await requestFactory()
      .input('Wh', sql.Int, row.whid)
      .input('Product', sql.Int, row.productId)
      .input('Location', sql.NVarChar(50), row.locationCode)
      .query('SELECT StockId,whid,ProductId,LocationCode,Quantity,Barcode FROM dbWMS.dbo.tblStock WITH(UPDLOCK,HOLDLOCK) WHERE whid=@Wh AND ProductId=@Product AND LocationCode=@Location');
    locked.set(stockKey(row), result.recordset[0] || null);
  }
  return locked;
}

module.exports = { lockWarehouses, lockStockRows, stockKey };
