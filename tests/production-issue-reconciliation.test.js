'use strict';

const test=require('node:test');
const assert=require('node:assert/strict');
const {quantityCents,reconciliationCategory,validateLine}=require('../src/services/production-issue-reconciliation');

test('BOM semi-finished categories are included in post-production reconciliation',()=>{
 assert.equal(reconciliationCategory('SEMI'),'SEMI');
 assert.equal(reconciliationCategory('SFG'),'SEMI');
 assert.equal(reconciliationCategory('RM'),'RM');
 assert.equal(reconciliationCategory('PACK'),'PKG');
 assert.equal(reconciliationCategory('PKG'),'PKG');
 assert.equal(reconciliationCategory('FG'),'');
});

test('one issue line reconciles used, good-return and waste quantities with exact decimal arithmetic',()=>{
 assert.equal(quantityCents('0.1')+quantityCents('0.2'),quantityCents('0.3'));
 assert.equal(validateLine({pickedQuantity:'1',usedQuantity:'0.4',returnQuantity:'0.5',damagedQuantity:'0.1',damageReason:'ชำรุด'}).valid,true);
});

test('reconciliation rejects totals that do not equal confirmed PICK',()=>{
 assert.equal(validateLine({pickedQuantity:'1',usedQuantity:'0.4',returnQuantity:'0.5',damagedQuantity:'0'}).valid,false);
 assert.equal(validateLine({pickedQuantity:'1',usedQuantity:'1.01',returnQuantity:'0',damagedQuantity:'0'}).valid,false);
});

test('damaged quantity requires a reason and quantity precision is bounded',()=>{
 assert.equal(validateLine({pickedQuantity:'1',usedQuantity:'0',returnQuantity:'0.5',damagedQuantity:'0.5'}).valid,false);
 assert.equal(validateLine({pickedQuantity:'1',usedQuantity:'0.995',returnQuantity:'0',damagedQuantity:'0.005'}).valid,false);
});
