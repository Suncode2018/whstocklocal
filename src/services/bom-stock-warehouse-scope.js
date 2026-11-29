'use strict';
function warehouseIdsForCategory(category,rmWarehouseId,warehouseIds){
 const value=String(category||'').toUpperCase();
 if(value==='RM')return Number.isInteger(Number(rmWarehouseId))&&Number(rmWarehouseId)>0?[Number(rmWarehouseId)]:[];
 return Array.isArray(warehouseIds)?[...new Set(warehouseIds.map(Number).filter(id=>Number.isInteger(id)&&id>0))]:[];
}
module.exports=warehouseIdsForCategory;
