'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {holdLocation,stageStock}=require('../src/services/production-issue-staging');
const sql={Int:'INT',NVarChar:n=>`NVARCHAR(${n})`,Decimal:(p,s)=>`DECIMAL(${p},${s})`};

test('ISSUE-HOLD resolver requires one active staging location per warehouse',async()=>{
 const request=()=>({input(){return this},async query(){return{recordset:[{LocationCode:'WH-1-ISSUE-HOLD-01'}]}}});
 assert.equal(await holdLocation(request,sql,1),'WH-1-ISSUE-HOLD-01');
 await assert.rejects(()=>holdLocation(()=>({input(){return this},async query(){return{recordset:[]}}}),sql,1),e=>e.status===503);
 await assert.rejects(()=>holdLocation(()=>({input(){return this},async query(){return{recordset:[{LocationCode:'A'},{LocationCode:'B'}]}}}),sql,1),e=>e.status===503);
});

test('production PICK moves the same quantity from storage into ISSUE-HOLD without changing warehouse total',async()=>{
 let statement='';const inputs={};const request=()=>({input(name,_type,value){inputs[name]=value;return this},async query(text){statement=text;return{recordset:[]}}});
 await stageStock(request,sql,{whid:1,productId:9,fromLocation:'WH01-A-01-01',toLocation:'WH-1-ISSUE-HOLD-01',quantity:'2.5',barcode:'123',referenceNo:'PRD-ISS-20261128-001',pickNo:'PICK-RM-1',actor:'operator'});
 assert.equal(inputs.Qty,'2.5');
 assert.match(statement,/Quantity=Quantity-@Qty/);
 assert.match(statement,/Quantity=Quantity\+@Qty/);
 assert.match(statement,/-@Qty,@FromQty-@Qty/);
 assert.match(statement,/@To,@Qty,@ToQty\+@Qty/);
 assert.match(statement,/พักรอส่งมอบฝ่ายผลิต/);
});
