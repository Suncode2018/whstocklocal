'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  isSchemaError,
  parseUsageBody,
  validateProductPair,
  parseDisableBody,
  buildDisableAfterSnapshot
} = require('../src/services/fg-pkg-usage');
const { catalog } = require('../src/config/navigation');
const { capabilities, actionForRequest } = require('../src/config/menu-actions');

const validBody = {
  fgProductId: 101,
  pkgProductId: 202,
  fgQuantity: '10',
  pkgQuantity: '1',
  note: ' ใช้กล่อง 1 ใบต่อ 10 ชิ้น ',
  isActive: true
};

const sampleRows = [
  { ProductId: 101, UnitId: 1, IsActive: true, CategoryCode: 'FG', UnitCode: 'PCS' },
  { ProductId: 202, UnitId: 2, IsActive: true, CategoryCode: 'PKG', UnitCode: 'PCS' }
];

test('parseUsageBody accepts valid quantities and trims optional note', () => {
  assert.deepEqual(parseUsageBody(validBody), {
    fg: 101,
    pkg: 202,
    fgq: 10,
    pkgq: 1,
    note: 'ใช้กล่อง 1 ใบต่อ 10 ชิ้น',
    isActive: true
  });
  assert.equal(parseUsageBody({ ...validBody, note: '   ' }).note, null);
  assert.equal(parseUsageBody({ ...validBody, fgQuantity: '1.25', pkgQuantity: '0.125' }).pkgq, 0.125);
});

test('parseUsageBody rejects invalid IDs, identical FG/PKG, non-positive or over-precision quantities, and bad status', () => {
  const cases = [
    { ...validBody, fgProductId: 0 },
    { ...validBody, pkgProductId: -5 },
    { ...validBody, fgProductId: 101, pkgProductId: 101 },
    { ...validBody, fgQuantity: '0' },
    { ...validBody, pkgQuantity: '-1' },
    { ...validBody, fgQuantity: '1.1234567' },
    { ...validBody, pkgQuantity: 'abc' },
    { ...validBody, note: 'x'.repeat(501) },
    { ...validBody, isActive: 'true' }
  ];
  for (const invalid of cases) {
    assert.throws(() => parseUsageBody(invalid), err => err.status === 400);
  }
});

test('validateProductPair enforces active FG/PKG categories, units, and integer PCS rule', () => {
  const parsed = parseUsageBody(validBody);
  const { fg, pkg } = validateProductPair(sampleRows, parsed);
  assert.equal(fg.ProductId, 101);
  assert.equal(pkg.ProductId, 202);

  // PACK alias is accepted as PKG
  assert.doesNotThrow(() => validateProductPair([
    sampleRows[0],
    { ...sampleRows[1], CategoryCode: 'PACK', UnitCode: 'KG' }
  ], parseUsageBody({ ...validBody, pkgQuantity: '0.5' })));

  // PCS rejects decimals
  assert.throws(() => validateProductPair(sampleRows, parseUsageBody({ ...validBody, fgQuantity: '1.5' })), err => err.status === 400);
  assert.throws(() => validateProductPair(sampleRows, parseUsageBody({ ...validBody, pkgQuantity: '0.5' })), err => err.status === 400);

  // Wrong category, inactive product, or missing unit rejected
  assert.throws(() => validateProductPair([{ ...sampleRows[0], CategoryCode: 'RM' }, sampleRows[1]], parsed), err => err.status === 400);
  assert.throws(() => validateProductPair([sampleRows[0], { ...sampleRows[1], CategoryCode: 'SEMI' }], parsed), err => err.status === 400);
  assert.throws(() => validateProductPair([{ ...sampleRows[0], IsActive: false }, sampleRows[1]], parsed), err => err.status === 400);
  assert.throws(() => validateProductPair([sampleRows[0], { ...sampleRows[1], UnitId: null }], parsed), err => err.status === 400);
});

test('parseDisableBody and buildDisableAfterSnapshot keep revision, reason, and normalized quantities for history view', () => {
  assert.deepEqual(parseDisableBody({ revision: 3, reason: ' เปลี่ยนแบบกล่อง ' }), { revision: 3, reason: 'เปลี่ยนแบบกล่อง' });
  for (const invalid of [{ revision: 'x', reason: 'ok' }, { revision: 1, reason: '   ' }, { revision: 1, reason: 'a'.repeat(501) }]) {
    assert.throws(() => parseDisableBody(invalid), err => err.status === 400);
  }

  const oldRow = {
    UsageId: 7,
    FGProductId: 101,
    PKGProductId: 202,
    FGUnitId: 1,
    PKGUnitId: 2,
    FGQuantity: 10,
    PKGQuantity: 1,
    Note: 'เดิม',
    IsActive: true,
    Revision: 3
  };
  const after = buildDisableAfterSnapshot(oldRow, 3, 'ยกเลิกกล่องรุ่นเก่า');
  assert.equal(after.fgq, 10);
  assert.equal(after.pkgq, 1);
  assert.equal(after.isActive, false);
  assert.equal(after.IsActive, false);
  assert.equal(after.revision, 4);
  assert.equal(after.Revision, 4);
  assert.equal(after.reason, 'ยกเลิกกล่องรุ่นเก่า');
});

test('isSchemaError detects MSSQL missing object/column error numbers', () => {
  assert.equal(isSchemaError({ number: 208 }), true);
  assert.equal(isSchemaError({ number: 207 }), true);
  assert.equal(isSchemaError({ number: 2627 }), false);
});

test('FG_PKG_USAGE navigation and menu actions restrict access to ADMIN only', () => {
  const menu = catalog.find(item => item.code === 'FG_PKG_USAGE');
  assert.ok(menu, 'FG_PKG_USAGE should exist in navigation catalog');
  assert.deepEqual(menu.roles, ['ADMIN']);
  assert.deepEqual(menu.reads, ['/fg-pkg-usage']);

  assert.equal(capabilities('FG_PKG_USAGE', 'ADMIN').VIEW, true);
  assert.equal(capabilities('FG_PKG_USAGE', 'ADMIN').EDIT, true);
  assert.equal(capabilities('FG_PKG_USAGE', 'USER').VIEW, false);
  assert.equal(capabilities('FG_PKG_USAGE', 'USER').EDIT, false);

  assert.equal(actionForRequest('/fg-pkg-usage', 'GET').action, 'VIEW');
  assert.equal(actionForRequest('/fg-pkg-usage', 'POST').action, 'EDIT');
  assert.equal(actionForRequest('/fg-pkg-usage/5', 'PUT').action, 'EDIT');
  assert.equal(actionForRequest('/fg-pkg-usage/5', 'DELETE').action, 'EDIT');
});
