'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const warehouseIdsForCategory=require('../src/services/bom-stock-warehouse-scope');
const {validateIssuePick}=require('../src/services/production-issue-progress');

test('BOM RM availability is scoped only to the selected subwarehouse',()=>{
 assert.deepEqual(warehouseIdsForCategory('RM',3,[1,2,3]),[3]);
});
test('PKG and SEMI availability can use the selected storage warehouses',()=>{
 assert.deepEqual(warehouseIdsForCategory('PKG',3,[1,2,3]),[1,2,3]);
 assert.deepEqual(warehouseIdsForCategory('SEMI',3,[1,2,3]),[1,2,3]);
});
test('production BOM RM pick is rejected from any warehouse except its saved subwarehouse',async()=>{
 const doc={IssueId:10,IssueNo:'PRD-ISS-20261128-001',Status:'DRAFT',WarehouseIdsJson:'[1,2,3]',RMWarehouseId:3};
 const factory=()=>({input(){return this},async query(text){if(text.includes('ProductionIssueRequests'))return{recordset:[doc]};return{recordsets:[[{IssueLineId:1,LineNo:1,ProductId:100,ProductCode:'RM-100',ProductName:'Material',CategoryCode:'RM',RequiredQuantity:2,UnitCode:'KG'}],[],[]]}}});
 await assert.rejects(validateIssuePick(factory,{Int:'int',NVarChar:()=> 'nvarchar'},{referenceNo:doc.IssueNo,whid:1,pickType:'RM',lines:[{productId:100,quantity:1}]}),e=>e.status===403&&/คลังย่อย/.test(e.message));
 assert.equal(await validateIssuePick(factory,{Int:'int',NVarChar:()=> 'nvarchar'},{referenceNo:doc.IssueNo,whid:3,pickType:'RM',lines:[{productId:100,quantity:1}]}),doc);
});
