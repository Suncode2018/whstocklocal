const test=require('node:test');
const assert=require('node:assert/strict');
const {formatPackEquivalents}=require('../src/services/delivery-pdf');

const pack={UnitsPerPack:6,PackUnit:'กล่อง',StockUnitLabel:'PCS',PacksPerOuter:10,OuterPackUnit:'ลัง'};

test('renders box and outer-case equivalents without changing base quantity',()=>{
 assert.equal(formatPackEquivalents(60,pack),'10 กล่อง  |  1 ลัง');
 assert.equal(formatPackEquivalents(61,pack),'10 กล่อง + 1 PCS  |  1 ลัง + 1 PCS');
});

test('supports an optional intermediate pack and loose remainder',()=>{
 assert.equal(formatPackEquivalents(60,{...pack,InnerPackUnit:'ซอง',UnitsPerInnerPack:2}),'30 ซอง  |  10 กล่อง  |  1 ลัง');
 assert.equal(formatPackEquivalents(5,pack),'');
});

test('omits unconfigured or invalid ratios instead of guessing',()=>{
 assert.equal(formatPackEquivalents(60,null),'');
 assert.equal(formatPackEquivalents(60,{...pack,UnitsPerPack:0}),'');
 assert.equal(formatPackEquivalents(60,{...pack,OuterPackUnit:null,PacksPerOuter:null}),'10 กล่อง');
});
