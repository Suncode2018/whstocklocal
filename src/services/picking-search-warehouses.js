function parsePickingWarehouseStocks(value){
 let rows=value;
 if(typeof rows==='string'){
  try{rows=JSON.parse(rows)}catch{return []}
 }
 if(!Array.isArray(rows))return [];
 return rows.map(row=>({
  whid:Number(row.whid),
  whname:String(row.whname||''),
  whdescription:String(row.whdescription||''),
  AvailableQuantity:Number(row.AvailableQuantity)||0
 })).filter(row=>Number.isInteger(row.whid)&&row.whid>0&&row.AvailableQuantity>0)
  .sort((a,b)=>a.whid-b.whid);
}
module.exports={parsePickingWarehouseStocks};
