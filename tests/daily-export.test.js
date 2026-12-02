const test=require('node:test');
const assert=require('node:assert/strict');
const {csv}=require('../src/services/daily-export');

test('daily operations CSV exports PO and SO columns with values aligned',()=>{
 const output=csv([{EventAt:'2026-12-01T03:00:00Z',Direction:'OUT',GroupCode:'CUSTOMER',DocumentNo:'WH01-TEST-01',PONo:'PO-123',SoNo:'SO-456',Category:'FG',ProductCode:'FG-01',ProductName:'Sample',whid:1,whname:'WH01',whdescription:'Main',LocationCode:'OUT',Quantity:60,UOM:'PCS',Party:'Customer',Actor:'tester',Status:'SENT'}]);
 const rows=output.replace(/^\uFEFF/,'').split('\r\n').map(line=>line.match(/"((?:[^"]|"")*)"/g).map(cell=>cell.slice(1,-1).replace(/""/g,'"')));
 assert.deepEqual(rows[0].slice(3,7),['เลขเอกสาร','PO','SO','หมวดสินค้า']);
 assert.deepEqual(rows[1].slice(3,7),['WH01-TEST-01','PO-123','SO-456','FG']);
});

test('daily operations CSV keeps PO/SO blank when the workflow has no such references',()=>{
 const output=csv([{EventAt:'2026-12-01T03:00:00Z',Direction:'IN',GroupCode:'WAREHOUSE_RECEIPT',DocumentNo:'WH02-TEST-01',PONo:null,SoNo:null,Category:'FG',ProductCode:'FG-01',ProductName:'Sample',whid:2,whname:'WH02',whdescription:'Sub',LocationCode:'RCV',Quantity:3,UOM:'PCS',Party:'WH01',Actor:'tester',Status:'RECEIVED'}]);
 const rows=output.replace(/^\uFEFF/,'').split('\r\n').map(line=>line.match(/"((?:[^"]|"")*)"/g).map(cell=>cell.slice(1,-1).replace(/""/g,'"')));
 assert.deepEqual(rows[1].slice(4,6),['','']);
});
