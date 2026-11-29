'use strict';

const test=require('node:test');
const assert=require('node:assert/strict');
const {issuePickedQuantity,issueReturnedQuantity,printDateTimeText}=require('../src/services/production-issue-pdf');

test('production issue PDF formats each print timestamp in Bangkok local time',()=>{
 assert.match(printDateTimeText('2026-11-28T09:05:07Z'),/28\/11\/2569.*16:05:07/);
 assert.equal(printDateTimeText('not-a-date'),'');
});

test('production issue PDF uses only confirmed PICK quantities in the actual-quantity column',()=>{
 assert.equal(issuePickedQuantity({RequiredQuantity:1,PickedQuantity:0}), '');
 assert.equal(issuePickedQuantity({RequiredQuantity:10,PickedQuantity:'2.5'}), Number(2.5).toLocaleString('th-TH',{maximumFractionDigits:6}));
 assert.equal(issuePickedQuantity({RequiredQuantity:10,PickedQuantity:-1}), '');
});

test('production issue PDF shows returned quantity only after saved reconciliation exists',()=>{
 const line={IssueLineId:8};
 assert.equal(issueReturnedQuantity(line,[]),'');
 assert.equal(issueReturnedQuantity(line,[{IssueLineId:8,ReturnQuantity:0}]),'0');
 assert.equal(issueReturnedQuantity(line,[{IssueLineId:8,ReturnQuantity:'0.75'}]),Number(0.75).toLocaleString('th-TH',{maximumFractionDigits:6}));
 assert.equal(issueReturnedQuantity({IssueLineId:9},[{IssueLineId:8,ReturnQuantity:2}]),'');
});
