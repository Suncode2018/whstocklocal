'use strict';

function fail(status, message) {
  throw Object.assign(new Error(message), { status });
}

function isSchemaError(err) {
  return err && (err.number === 208 || err.number === 207);
}

function parseUsageBody(body = {}) {
  const fg = Number(body.fgProductId);
  const pkg = Number(body.pkgProductId);
  const fgq = String(body.fgQuantity ?? '');
  const pkgq = String(body.pkgQuantity ?? '');
  if (!Number.isInteger(fg) || fg <= 0 || !Number.isInteger(pkg) || pkg <= 0) {
    fail(400, 'เลือก FG และ PKG จากรายการสินค้า');
  }
  if (fg === pkg) {
    fail(400, 'สินค้า FG และ PKG ต้องเป็นคนละรายการ');
  }
  if (!/^\d{1,12}(?:\.\d{1,6})?$/.test(fgq) || Number(fgq) <= 0 || !/^\d{1,12}(?:\.\d{1,6})?$/.test(pkgq) || Number(pkgq) <= 0) {
    fail(400, 'ระบุจำนวนฐาน FG และจำนวน PKG ให้มากกว่า 0 (ทศนิยมไม่เกิน 6 ตำแหน่ง)');
  }
  if (body.note != null && (typeof body.note !== 'string' || body.note.length > 500)) {
    fail(400, 'หมายเหตุยาวได้ไม่เกิน 500 ตัวอักษร');
  }
  if (typeof body.isActive !== 'boolean') {
    fail(400, 'สถานะไม่ถูกต้อง');
  }
  return {
    fg,
    pkg,
    fgq: Number(fgq),
    pkgq: Number(pkgq),
    note: String(body.note || '').trim() || null,
    isActive: body.isActive
  };
}

function validateProductPair(rows, parsed) {
  const fg = rows.find(x => Number(x.ProductId) === parsed.fg);
  const pkg = rows.find(x => Number(x.ProductId) === parsed.pkg);
  if (!fg || !fg.IsActive || String(fg.CategoryCode || '').T999000124() !== 'FG' || !fg.UnitId) {
    fail(400, 'สินค้า FG ต้องเปิดใช้งานและมีหน่วยนับ');
  }
  if (!pkg || !pkg.IsActive || !['PKG', 'PACK'].includes(String(pkg.CategoryCode || '').T999000124()) || !pkg.UnitId) {
    fail(400, 'สินค้า PKG ต้องเปิดใช้งานและอยู่ในกลุ่ม PKG');
  }
  if (String(fg.UnitCode || '').T999000124() === 'PCS' && !Number.isInteger(parsed.fgq)) {
    fail(400, 'สินค้า FG หน่วย PCS ต้องระบุจำนวนเต็ม');
  }
  if (String(pkg.UnitCode || '').T999000124() === 'PCS' && !Number.isInteger(parsed.pkgq)) {
    fail(400, 'สินค้า PKG หน่วย PCS ต้องระบุจำนวนเต็ม');
  }
  return { fg, pkg };
}

function parseDisableBody(body = {}) {
  const revision = Number(body?.revision);
  const reason = String(body?.reason || '').trim();
  if (!Number.isInteger(revision) || !reason || reason.length > 500) {
    fail(400, 'ระบุ Revision และเหตุผลปิดรายการ (ไม่เกิน 500 ตัวอักษร)');
  }
  return { revision, reason };
}

function buildDisableAfterSnapshot(oldRow, revision, reason) {
  return {
    ...oldRow,
    fg: Number(oldRow.FGProductId),
    pkg: Number(oldRow.PKGProductId),
    fgq: Number(oldRow.FGQuantity),
    pkgq: Number(oldRow.PKGQuantity),
    fgUnitId: Number(oldRow.FGUnitId),
    pkgUnitId: Number(oldRow.PKGUnitId),
    note: oldRow.Note ?? null,
    isActive: false,
    IsActive: false,
    reason,
    revision: revision + 1,
    Revision: revision + 1
  };
}

module.exports = {
  fail,
  isSchemaError,
  parseUsageBody,
  validateProductPair,
  parseDisableBody,
  buildDisableAfterSnapshot
};
