const test=require('node:test');
const assert=require('node:assert/strict');
const {formatPickingPackEquivalents}=require('../src/services/picking-pack-equivalents');

const packing={StockUnitLabel:'PCS',UnitsPerPack:6,PackUnit:'กล่อง',PacksPerOuter:10,OuterPackUnit:'ลัง'};

test('PICK warehouse quantities show base, box and case equivalents from the SKU packing version',()=>{
 assert.deepEqual(formatPickingPackEquivalents(120,packing,'PCS'),['120 PCS','20 กล่อง','2 ลัง']);
 assert.deepEqual(formatPickingPackEquivalents(99360,packing,'PCS'),['99,360 PCS','16,560 กล่อง','1,656 ลัง']);
 assert.deepEqual(formatPickingPackEquivalents(99480,packing,'PCS'),['99,480 PCS','16,580 กล่อง','1,658 ลัง']);
});

test('PICK pack equivalents retain loose base units instead of rounding them away',()=>{
 assert.deepEqual(formatPickingPackEquivalents(121,packing,'PCS'),['121 PCS','20 กล่อง + 1 PCS','2 ลัง + 1 PCS']);
});

test('PICK does not invent carton or case conversions without a valid tested pack',()=>{
 assert.deepEqual(formatPickingPackEquivalents(120,null,'PCS'),['120 PCS']);
 assert.deepEqual(formatPickingPackEquivalents(120,{...packing,UnitsPerPack:0},'PCS'),['120 PCS']);
});
