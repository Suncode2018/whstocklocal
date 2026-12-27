const fs = require('node:fs/promises');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const publicRoot = path.join(root, 'public');
const baseUrl = process.env.WMS_UI_BASE_URL || 'http://localhost:3000';

async function walk(dir) {
  const entries = await fs.readdir(dir, { withFileTypes: true });
  const nested = await Promise.all(entries.map(entry => {
    const target = path.join(dir, entry.name);
    return entry.isDirectory() ? walk(target) : [target];
  }));
  return nested.flat();
}

function publicUrl(file) {
  const relative = path.relative(publicRoot, file).split(path.sep).join('/');
  return `/${relative}`;
}

function pageUrl(file) {
  const relative = path.relative(publicRoot, file).split(path.sep).join('/');
  return `/${relative}`;
}

async function request(url) {
  const response = await fetch(new URL(url, baseUrl), { redirect: 'manual' });
  if (!response.ok) throw new Error(`${response.status} ${url}`);
  return response;
}

async function main() {
  const version = await (await request('/api/version')).json();
  if (!version?.success || path.resolve(version.root).T999000122() !== root.T999000122()) {
    throw new Error(`The running app does not point at this project: ${JSON.stringify(version)}`);
  }

  const files = (await walk(publicRoot)).filter(file => file.endsWith('.html'));
  const assetFailures = [];
  let assets = 0;
  for (const file of files) {
    const url = pageUrl(file);
    const html = await (await request(url)).text();
    if (/<head[ >]/i.test(html) && !html.includes('form-contrast.css?v=20261123-no-faded-form-text-1')) {
      assetFailures.push(`${url} does not load the project-wide non-fading text-box styles.`);
    }
    const references = [...html.matchAll(/\b(?:src|href)\s*=\s*["']([^"']+)["']/gi)]
      .map(match => match[1])
      .filter(value => value.startsWith('/') && !value.startsWith('//'))
      .filter(value => /\.(?:js|css)(?:[?#]|$)/i.test(value));
    for (const ref of references) {
      assets++;
      try { await request(ref); }
      catch (error) { assetFailures.push(`${url} -> ${ref}: ${error.message}`); }
    }
  }

  const pickHtml = await fs.readFile(path.join(publicRoot, 'desktop', 'pick.html'), 'utf8');
  const loadHtml = await fs.readFile(path.join(publicRoot, 'desktop', 'load.html'), 'utf8');
  const batchScript = await fs.readFile(path.join(publicRoot, 'js', 'fg-pick-batch.js'), 'utf8');
  const pickPackEntry = await fs.readFile(path.join(publicRoot, 'js', 'pick-pack-entry.js'), 'utf8');
  const formContrast = await fs.readFile(path.join(publicRoot, 'css', 'form-contrast.css'), 'utf8');
  const pickLean = await fs.readFile(path.join(publicRoot, 'css', 'pick-lean.css'), 'utf8');
  const pickingScript = await fs.readFile(path.join(publicRoot, 'js', 'warehouse-picking.js'), 'utf8');
  const sharedPickingUi = await fs.readFile(path.join(publicRoot, 'js', 'picking-shared-ui.js'), 'utf8');
  const fgPickingUi = await fs.readFile(path.join(publicRoot, 'js', 'fg-picking-ui.js'), 'utf8');
  const pickingRoute = await fs.readFile(path.join(root, 'src', 'routes', 'picking.js'), 'utf8');
  const pickingPackEquivalents = await fs.readFile(path.join(root, 'src', 'services', 'picking-pack-equivalents.js'), 'utf8');
  const productionIssueRoute = await fs.readFile(path.join(root, 'src', 'routes', 'production-issues.js'), 'utf8');
  const reconciliationService = await fs.readFile(path.join(root, 'src', 'services', 'production-issue-reconciliation.js'), 'utf8');
  const reconciliationSql = await fs.readFile(path.join(root, 'mssql', 'ProductionIssueReconciliation.sql'), 'utf8');
  const adminHtml = await fs.readFile(path.join(publicRoot, 'admin', 'index.html'), 'utf8');
  const T999000161 = await fs.readFile(path.join(publicRoot, 'desktop', 'warehouse-transfer.html'), 'utf8');
  const bomStockScript = await fs.readFile(path.join(publicRoot, 'js', 'bom-stock.js'), 'utf8');
  const issueFlowCss = await fs.readFile(path.join(publicRoot, 'css', 'production-issue-flow.css'), 'utf8');
  const warehouseDeliveryScript = await fs.readFile(path.join(publicRoot, 'js', 'warehouse-deliveries.js'), 'utf8');
  const bomWarehouseScope = await fs.readFile(path.join(root, 'src', 'services', 'bom-stock-warehouse-scope.js'), 'utf8');
  const productionIssuePickValidation = await fs.readFile(path.join(root, 'src', 'services', 'production-issue-progress.js'), 'utf8');
  if (!adminHtml.includes('bom-stock.js?v=20261128-post-production-flow-2') || !adminHtml.includes('production-issue-flow.css?v=20261128-post-production-flow-1') || !adminHtml.includes('id="bsRMWarehouse"') || !adminHtml.includes('id="bsRMReplenishmentFlow"') || !adminHtml.includes('id="bsRMFlowSteps"') || !adminHtml.includes('คลังที่เก็บ PKG / Semi') || !adminHtml.includes('ไม่ต้องเติมคลังย่อย') || !bomStockScript.includes('เติม RM จากคลังใหญ่') || !bomStockScript.includes('renderBOMRMReplenishmentFlow') || !bomStockScript.includes('โอนจากคลังใหญ่ไปคลังย่อย') || !bomStockScript.includes('renderProductionIssuePostFlow') || !bomStockScript.includes('รับคืนของดีเข้าคลัง') || !bomStockScript.includes('แยก / บันทึกของเสีย') || !bomStockScript.includes('/reconciliation') || !issueFlowCss.includes('.pi-post-steps') || !bomStockScript.includes('flow:\'rm-replenishment\'') || !bomStockScript.includes('rmWarehouseId') || !bomWarehouseScope.includes("if(value==='RM')return") || !productionIssuePickValidation.includes('doc.RMWarehouseId')) {
    assetFailures.push('BOM stock UI should show the RM replenishment flow, explain direct PKG supply, and offer a shortage action.');
  }
  if (!T999000161.includes('warehouse-deliveries.js?v=20261128-rm-replenishment-1') || !warehouseDeliveryScript.includes('rmReplenishmentContext') || !warehouseDeliveryScript.includes("document.getElementById('shipDestinationWh').value=String(ctx.destinationWhId)") || !warehouseDeliveryScript.includes('เติม RM ตาม BOM')) {
    assetFailures.push('RM replenishment should prefill the warehouse transfer page with the chosen source, destination, SKU, and shortage context.');
  }
  if (!pickHtml.includes('fg-pick-batch.js?v=20261203-confirm-pick-create-delivery-2')) {
    assetFailures.push('PICK page cache version does not reference the current FG batch UI.');
  }
  if (!pickHtml.includes('id="pickStep1Search"') || !pickHtml.includes('id="pickStep1Mode"') || !pickHtml.includes('id="pickStep1Stock" class="form-select" disabled') || !pickHtml.includes('value="available" selected>มีสต๊อกพร้อมเบิก') || !pickHtml.includes('id="pickStep1Category" class="form-select" required') || !pickHtml.includes('เลือกหมวดสินค้าก่อนค้นหา') || !pickHtml.includes('value="ready" selected>เปิดใช้งานเท่านั้น') || !pickHtml.includes('id="pickStep1Clinic"') || !pickingScript.includes("url:'/api/picking/search?'+params.toString()") || !pickingScript.includes("stockStatus:'available'") || !pickingScript.includes("masterStatus:'ready'") || !pickingScript.includes('selectPickStep1Result') || !pickingScript.includes('applyPickStep1CategoryPermissions') || !pickingScript.includes("pickingTypeAllowed(type,'VIEW')") || !pickingScript.includes('canConfirmPickStep1(row)') || !pickingRoute.includes("router.get('/search'") || !pickingRoute.includes("stockStatus!=='available'") || !pickingRoute.includes("masterStatus!=='ready'") || !pickingRoute.includes('if(!category)fail(400') || !pickingRoute.includes("p.IsActive=1 AND p.MasterStatus='READY' AND p.AvailableQuantity>0") || !pickingRoute.includes('allowedTypes=allTypes.filter(type=>pickCan(req,type))') || !pickingRoute.includes('warehouseScope.predicate(req,\'s.whid\')') || !pickLean.includes('.pick-step1-filters')) {
    assetFailures.push('PICK Step 1 should search the authorized product catalog with stock, category, clinic, and product status filters.');
  }
  if (!pickingRoute.includes('WarehouseStocks') || !pickingRoute.includes('FOR JSON PATH') || !pickingRoute.includes("UPPER(loc.Zone) IN('A','B','STORAGE','DAMAGE')") || !pickingScript.includes('warehouseStocks.map((wh,whIndex)=>') || !pickHtml.includes('เลือกคลังต้นทางเดียวต่อใบเบิก') || !pickHtml.includes('หากต้องใช้หลาย WH ให้แยกใบเบิกหรือโอนรวมก่อน')) {
    assetFailures.push('PICK search should show authorized pickable quantities per warehouse and explain the single-source-warehouse rule.');
  }
  if (!pickHtml.includes('id="pickWarehouseDetailDialog"') || !pickHtml.includes('ไม่จองและไม่ตัดสต๊อก') || !pickingScript.includes("data-pick-step1-warehouse-index") || !pickingScript.includes("/warehouses/'+encodeURIComponent(warehouse.whid)") || !pickingScript.includes('Location') || !pickingScript.includes('ReservedQuantity') || !pickingRoute.includes("router.get('/search/:productId/warehouses/:whid'") || !pickingRoute.includes("if(!warehouseScope.has(req,whid))fail(403,'ไม่มีสิทธิ์ดูคลังนี้')") || !pickLean.includes('.pick-warehouse-dialog')) {
    assetFailures.push('PICK warehouse tiles should open a read-only detail popup with location balances and access checks.');
  }
  if (!pickingRoute.includes('v.IsActive=1 AND v.IsDeleted=0') || !pickingRoute.includes('assertPassedTest(row,row.UOM)') || !pickingRoute.includes('PackEquivalents:formatPickingPackEquivalents(warehouse.AvailableQuantity') || !pickingRoute.includes('PackEquivalents:formatPickingPackEquivalents(row.AvailableQuantity') || !pickingScript.includes('wh.PackEquivalents?.[0]') || !pickingScript.includes('packEquivalents.slice(1)') || !pickingScript.includes('pick-step1-total-equivalent') || !pickingScript.includes('pick-step1-warehouse-equivalent') || !pickingPackEquivalents.includes('UnitsPerPack') || !pickingPackEquivalents.includes('PacksPerOuter')) {
    assetFailures.push('PICK should show base, pack, and case equivalents for the SKU aggregate and each warehouse using the active tested pack version.');
  }
  if (!pickHtml.includes('pickCustomerDelivery') || !pickingScript.includes('nav=typeof wmsNavigation') || !pickingScript.includes('createCustomerDeliveryFromPick') || !loadHtml.includes('id="shipStockTitle"') || !loadHtml.includes('id="shipStockHint"') || !warehouseDeliveryScript.includes('เมื่อเตรียมส่ง ระบบจะย้ายสินค้าไป OUT')) {
    assetFailures.push('PICK-to-delivery should expose the permitted handoff and explain category-specific source locations.');
  }
  if (!loadHtml.includes('warehouse-deliveries.js?v=20261203-pick-delivery-storage-search-4') || !warehouseDeliveryScript.includes('deliveryStockZoneAllowed(s)') || !warehouseDeliveryScript.includes("fromPick&&['PKG','SEMI'].includes(category)") || !warehouseDeliveryScript.includes('สินค้า PKG / Semi ต้องเริ่มจาก PICK')) {
    assetFailures.push('PICK-to-customer delivery should allow additional PKG/SEMI lines from storage while preserving OUT-only rules for other customer delivery flows.');
  }
  if (!pickHtml.includes('fg-pick-lean.css?v=20261123-compact-warehouse-cards-2') || !batchScript.includes('if(batch&&!batch.lines.length)') || !batchScript.includes('batch?.lines?.length?localStorage.setItem')) {
    assetFailures.push('FG PICK should use the lean layout and avoid persisting empty batch drafts.');
  }
  if (!pickHtml.includes('pick-pack-entry.js?v=20261123-pick-no-fg-pack-fields-1') || pickPackEntry.includes('WmsPacking.mount(input,fgPickState.product.ProductId)') || !pickPackEntry.includes('if(input)WmsPacking.clear(input)') || !pickPackEntry.includes('WmsPacking.mount(input,pickSelected.ProductId)')) {
    assetFailures.push('FG PICK should keep direct quantity entry without the extra packaging panel; PKG/SEMI helper stays available.');
  }
  if (!pickHtml.includes('warehouse-picking.js?v=20261208-pick-warehouse-detail-18') || !pickHtml.includes('rm-picking.js?v=20261127-production-issue-2') || !pickHtml.includes('production-issue-pick.css?v=20261128-issue-handover-1') || !pickHtml.includes('fg-picking-ui.js?v=20261123-fg-dialog-no-header-x-1') || fgPickingUi.includes('class="btn-close" onclick="closeFGPickDialog()"') || !pickHtml.includes('pick-lean.css?v=20261208-pick-warehouse-detail-5') || !pickHtml.includes('picking-shared-ui.js?v=20261123-pack-semi-lean-flow-1') || !pickingScript.includes('สต๊อกพร้อมเบิก') || !pickingScript.includes("'/api/picking?type='+encodeURIComponent(type)") || pickingScript.includes('<th>ประเภท</th><th>ต้องเบิก</th><th>สต๊อกพร้อมเบิก</th>') || !pickingScript.includes('ISSUE-HOLD') || !pickingScript.includes('/handover') || !pickingScript.includes('/api/production-issues/staging')) {
    assetFailures.push('PICK page should load current assets and render warehouse-scoped production issue stock availability.');
  }
  const issuePickCss = await fs.readFile(path.join(publicRoot, 'css', 'production-issue-pick.css'), 'utf8');
  const rmPicking = await fs.readFile(path.join(publicRoot, 'js', 'rm-picking.js'), 'utf8');
  if (!pickHtml.includes('id="productionIssueHeader"') || !pickHtml.includes('เบิกหน้างานตามใบขอเบิกผลิต') || !pickHtml.includes('id="productionIssuePickModal"') || !pickHtml.includes('class="modal-body production-issue-pick-layout"') || !pickHtml.includes('id="productionIssuePickDocument"') || !pickHtml.includes('คีย์ยอดเบิกหน้างาน') || !issuePickCss.includes('html.production-issue-mode #standardPickHeader') || !issuePickCss.includes('production-issue-pick-modal .modal-dialog') || !issuePickCss.includes('grid-template-columns: minmax(0, 1.15fr) minmax(0, 1fr)') || !issuePickCss.includes('production-issue-paper') || !issuePickCss.includes('production-issue-inline-entry input') || !pickingScript.includes('renderProductionIssuePaperMeta(d)') || !pickingScript.includes('วัตถุดิบ (RM)') || !pickingScript.includes('บรรจุภัณฑ์ (PKG)') || !pickingScript.includes('constrainProductionIssueWarehouses()') || !pickingScript.includes('openProductionIssuePickDialog(line)') || !pickingScript.includes('>ตรวจและยืนยัน</button>') || !pickingScript.includes('productionIssueInlineQty') || !pickingScript.includes('value=String(initialQuantity||') || !rmPicking.includes("q.placeholder='ระบุจำนวน '+(rmPickMode==='WHOLE'?spec.PackUnit:spec.ContentUnit)")) {
    assetFailures.push('Production issue PICK should use a document-first workspace and limit warehouse choices to the issue scope.');
  }
  if (!pickingScript.includes('สรุปงานผลิตในใบเดิม') || !pickingScript.includes('คืนของดี') || !pickingScript.includes('SEMI') || !pickingScript.includes('ของเสีย') || !pickingScript.includes('ยอดจัดสรรคงเหลือ') || !pickingScript.includes('refreshProductionIssueReconciliationPreview') || !pickingScript.includes('รอคลังรับของดีคืนเข้าสต๊อก') || !pickingScript.includes('/reconciliation') || !pickingScript.includes("returnQuantity:returned") || !productionIssueRoute.includes("router.post('/:id/reconciliation'") || !productionIssueRoute.includes('categoryOf(line.CategoryCode)') || !reconciliationService.includes('reconciliationCategory') || !reconciliationService.includes('ต้องเท่ากับยอด PICK ที่ยืนยันแล้ว') || !reconciliationSql.includes('ProductionIssueReconciliationEvents')) {
    assetFailures.push('Production issue closeout should be in the same document, balance used/good-return/waste quantities, and wait for warehouse receipt.');
  }
  for (const cue of ['searchText.length<2', 'products.size?', "dataset.selection='selected'", "quantityLabel.T999000101='จำนวนเบิก ("]) {
    if (!pickingScript.includes(cue)) assetFailures.push(`PKG/SEMI search and quantity flow is missing ${cue}.`);
  }
  if (!pickHtml.includes('data-selection="none"') || !pickHtml.includes('id="pickSubtitle"') || !sharedPickingUi.includes('กรอกจำนวนบรรจุภัณฑ์และใบงานแพ็ค') || !sharedPickingUi.includes('กรอกจำนวนกึ่งสำเร็จรูปและใบงานแพ็ค') || !sharedPickingUi.includes('พิมพ์อย่างน้อย 2 ตัวอักษร แล้วเลือกสินค้าและ Location ที่ต้องการเบิก')) {
    assetFailures.push('PICK should guide the Pack/SEMI steps and hide the empty issue form.');
  }
  if (!pickLean.includes('#fgPickWorkspace .fg-result') || !pickLean.includes('#sharedPickDetailsHost') || !pickLean.includes('flex: 0 0 50%') || !pickLean.includes('max-width: 575.98px')) {
    assetFailures.push('PKG/SEMI picker should group stock by product and use compact selection controls.');
  }
  if (!formContrast.includes('opacity: 1 !important') || !formContrast.includes('color: #34415d !important')) {
    assetFailures.push('Project-wide text-box styles must keep disabled values fully readable.');
  }
  if (pickingScript.includes('class=\\"btn-close\\"') || !pickingScript.includes('>ปิด</button>')) {
    assetFailures.push('FG stock dialog should use one clear footer close action without a redundant X control.');
  }
  if (!batchScript.includes('reference.hidden=!isFG') || !batchScript.includes("reference.style.display=isFG?'block':'none'")) {
    assetFailures.push('FG-only batch number is not hidden in non-FG pick modes.');
  }
  if (!pickHtml.includes('<details id="pickHistoryDetails"') || !pickingScript.includes('!disclosure.open') || batchScript.includes('h.open=true')) {
    assetFailures.push('Pick history should stay collapsed until opened by the user.');
  }
  if (!pickingRoute.includes("warehouseScope.predicate(req,'s.whid')") || !pickingRoute.includes("warehouseScope.predicate(req,'wh.whid')")) {
    assetFailures.push('Pick inventory queries should filter warehouses in SQL before loading rows.');
  }
  const fgPkgScript = await fs.readFile(path.join(publicRoot, 'js', 'fg-pkg-usage.js'), 'utf8');
  const fgPkgRoute = await fs.readFile(path.join(root, 'src', 'routes', 'fg-pkg-usage.js'), 'utf8');
  if (!adminHtml.includes('id="tab-fg-pkg-usage"') || !adminHtml.includes('id="pane-fg-pkg-usage"') || !adminHtml.includes('fg-pkg-usage.js?v=20261223-pk-label-5') || !adminHtml.includes("if (tab === 'fg-pkg-usage') { loadFGPKGOverview(); loadFGPKGUsage(); }") || !fgPkgScript.includes('after.fgq??after.FGQuantity') || !fgPkgRoute.includes('router.use(access.authenticate,access.admin)')) {
    assetFailures.push('FG-PKG usage admin tab should load current script on tab open, render disable history quantities, and enforce ADMIN-only API access.');
  }
  const dcScript = await fs.readFile(path.join(publicRoot, 'js', 'distribution-centers.js'), 'utf8');
  const dcRoute = await fs.readFile(path.join(root, 'src', 'routes', 'distribution-centers.js'), 'utf8');
  const dcSql = await fs.readFile(path.join(root, 'mssql', 'DistributionCenters.sql'), 'utf8');
  if (!adminHtml.includes('id="tab-distribution-centers"') || !adminHtml.includes('id="pane-distribution-centers"') || !adminHtml.includes('ลูกค้า</th>') || !adminHtml.includes('distribution-centers.js?v=20261227-dc-master-1') || !adminHtml.includes("if (tab === 'distribution-centers') loadDistributionCenters();") || !dcScript.includes('/api/distribution-centers') || !dcScript.includes('x.CustomerName') || !dcRoute.includes('router.use(access.authenticate,access.admin)') || !dcSql.includes('tblDistributionCenterAudit')) {
    assetFailures.push('DC master UI should have an Admin menu, CRUD table, protected API, and audit-backed schema.');
  }
  if (assetFailures.length) throw new Error(assetFailures.join('\n'));
  console.log(JSON.stringify({ success: true, appVersion: version.version, htmlPages: files.length, localJsCssReferences: assets, checkedRoot: version.root }, null, 2));
}

main().catch(error => { console.error(error.message); process.exitCode = 1; });
