'use strict';

const quantityCents=value=>{
 const text=String(value??'').trim();
 if(!/^\d{1,12}(?:\.\d{1,2})?$/.test(text))return null;
 const [whole,fraction='']=text.split('.');
 return BigInt(whole)*100n+BigInt((fraction+'00').slice(0,2));
};

const reconciliationCategory=value=>{
 const category=String(value||'').toUpperCase();
 if(category==='RM')return'RM';
 if(['PKG','PACK'].includes(category))return'PKG';
 if(['SEMI','SFG'].includes(category))return'SEMI';
 return'';
};

function validateLine({pickedQuantity,usedQuantity,returnQuantity,damagedQuantity,damageReason=''}){
 const picked=quantityCents(pickedQuantity),used=quantityCents(usedQuantity),returned=quantityCents(returnQuantity),damaged=quantityCents(damagedQuantity);
 if(picked===null||used===null||returned===null||damaged===null)return{valid:false,message:'จำนวนต้องเป็นเลขไม่ติดลบ ทศนิยมไม่เกิน 2 ตำแหน่ง'};
 if(picked<=0n)return{valid:false,message:'รายการนี้ยังไม่มียอด PICK ที่ยืนยันแล้ว'};
 if(used+returned+damaged!==picked)return{valid:false,message:'ยอดใช้จริง + เหลือคืน + ชำรุด ต้องเท่ากับยอด PICK ที่ยืนยันแล้ว'};
 if(damaged>0n&&(!String(damageReason).trim()||String(damageReason).trim().length>255))return{valid:false,message:'ระบุสาเหตุชำรุด ไม่เกิน 255 ตัวอักษร'};
 if(damaged===0n&&String(damageReason).length>255)return{valid:false,message:'สาเหตุชำรุดต้องไม่เกิน 255 ตัวอักษร'};
 return{valid:true,pickedQuantity:Number(picked)/100,usedQuantity:Number(used)/100,returnQuantity:Number(returned)/100,damagedQuantity:Number(damaged)/100,damageReason:String(damageReason).trim()||null};
}

module.exports={quantityCents,reconciliationCategory,validateLine};
