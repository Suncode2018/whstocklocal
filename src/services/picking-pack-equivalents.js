function formatPickingPackEquivalents(quantity,packing,baseUnit){
 const value=Number(quantity),perPack=Number(packing?.UnitsPerPack),unit=String(packing?.StockUnitLabel||baseUnit||'').trim();
 if(!Number.isFinite(value)||value<0)return [];
 const format=n=>Number(Number(n).toFixed(6)).toLocaleString('th-TH',{maximumFractionDigits:6});
 const parts=[format(value)+' '+(unit||'หน่วย')];
 if(!packing?.PackUnit||!Number.isFinite(perPack)||perPack<=0)return parts;
 const boxes=Math.floor((value+1e-8)/perPack),boxRemainder=Number((value-boxes*perPack).toFixed(6));
 parts.push(format(boxes)+' '+packing.PackUnit+(boxRemainder>1e-8?' + '+format(boxRemainder)+' '+(unit||'หน่วย'):''));
 const perOuter=Number(packing.PacksPerOuter);
 if(packing.OuterPackUnit&&Number.isFinite(perOuter)&&perOuter>0){
  const unitsPerOuter=perPack*perOuter,outers=Math.floor((value+1e-8)/unitsPerOuter),outerRemainder=Number((value-outers*unitsPerOuter).toFixed(6));
  parts.push(format(outers)+' '+packing.OuterPackUnit+(outerRemainder>1e-8?' + '+format(outerRemainder)+' '+(unit||'หน่วย'):''));
 }
 return parts;
}
module.exports={formatPickingPackEquivalents};
