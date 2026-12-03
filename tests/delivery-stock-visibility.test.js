const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '..', 'public', 'js', 'warehouse-deliveries.js'), 'utf8');
const context = { location: { pathname: '/desktop/load.html', search: '' }, URLSearchParams, shipEsc: value => String(value ?? '').replace(/[&<>"']/g, char => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[char]), deliveryType: 'CUSTOMER', deliveryCategory: 'PKG', customerDeliveryFromPick: false };
vm.runInNewContext(source, context, { filename: 'warehouse-deliveries.js' });

test('PICK to customer delivery allows PKG and SEMI stock from storage zones', () => {
  for (const category of ['PKG', 'SEMI']) {
    for (const Zone of ['A', 'B', 'STORAGE', 'OUT']) {
      assert.equal(context.deliveryStockZoneAllowed({ Zone }, { type: 'CUSTOMER', category, fromPick: true }), true, `${category} ${Zone}`);
    }
    for (const Zone of ['RCV', 'ISSUE-HOLD', 'DAMAGE']) {
      assert.equal(context.deliveryStockZoneAllowed({ Zone }, { type: 'CUSTOMER', category, fromPick: true }), false, `${category} ${Zone}`);
    }
  }
});

test('normal customer deliveries and FG handoffs remain restricted to OUT', () => {
  for (const options of [
    { type: 'CUSTOMER', category: 'PKG', fromPick: false },
    { type: 'CUSTOMER', category: 'FG', fromPick: true },
  ]) {
    assert.equal(context.deliveryStockZoneAllowed({ Zone: 'OUT' }, options), true);
    for (const Zone of ['A', 'B', 'STORAGE']) {
      assert.equal(context.deliveryStockZoneAllowed({ Zone }, options), false, `${options.category} ${Zone}`);
    }
  }
});

test('normal PKG customer delivery explains that the user must continue from PICK', () => {
  const message = context.deliveryStockEmptyMessage('T288880303');
  assert.match(message, /สินค้า PKG \/ Semi ต้องเริ่มจาก PICK/);
  assert.match(message, /นำรายการไปทำใบส่งลูกค้าชั่วคราว/);
  assert.match(message, /href="\/desktop\/pick\.html"/);
});
