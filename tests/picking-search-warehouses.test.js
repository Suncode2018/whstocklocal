const test=require('node:test');
const assert=require('node:assert/strict');
const {parsePickingWarehouseStocks}=require('../src/services/picking-search-warehouses');

test('PICK search preserves each authorized warehouse quantity separately',()=>{
 const rows=parsePickingWarehouseStocks('[{"whid":3,"whname":"WH03","whdescription":"คลังนารา","AvailableQuantity":120},{"whid":1,"whname":"WH01","AvailableQuantity":45}]');
 assert.deepEqual(rows,[
  {whid:1,whname:'WH01',whdescription:'',AvailableQuantity:45},
  {whid:3,whname:'WH03',whdescription:'คลังนารา',AvailableQuantity:120}
 ]);
});

test('PICK search omits empty warehouse quantities and malformed stock detail',()=>{
 assert.deepEqual(parsePickingWarehouseStocks('[{"whid":1,"AvailableQuantity":0},{"whid":0,"AvailableQuantity":10}]'),[]);
 assert.deepEqual(parsePickingWarehouseStocks('not-json'),[]);
 assert.deepEqual(parsePickingWarehouseStocks(null),[]);
});
