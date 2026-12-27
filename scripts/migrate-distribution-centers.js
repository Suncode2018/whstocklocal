const fs=require('fs'),path=require('path');
require('dotenv').config({path:path.join(__dirname,'..','.env'),quiet:true});
const {poolPromise}=require('../src/config/db');
(async()=>{const p=await poolPromise;try{const script=fs.readFileSync(path.join(__dirname,'..','mssql','DistributionCenters.sql'),'utf8');for(const batch of script.split(/^\s*GO\s*$/gim).map(s=>s.trim()).filter(Boolean))await p.request().batch(batch);const r=await p.request().query('SELECT DCCode,DCName,ShortName,CustomerName,IsActive FROM dbo.tblDistributionCenters ORDER BY DCCode');console.log(JSON.stringify({success:true,count:r.recordset.length,data:r.recordset},null,2))}finally{await p.close()}})().catch(e=>{console.error(e.message);process.exitCode=1});
