---
name: whstock-data-search
description: Search and cross-check WH Stock records in MSSQL and local evidence files, then report the matching documents and discrepancies without changing data.
---

# WH Stock Data Search

Use this skill for a read-only search across warehouse, delivery, PICK/LOAD, customer, PO/INV, DC, product, LOT, user, and status records. Use `whstock-stock-movement-audit` when the request is specifically about stock movement totals, LOT provenance, or an as-of stock balance. Use `whstock-delivery-document-correction` only when the user asks to repair or create delivery documents.

## Lean invocation

Accept a short request in this form:

`ค้นหา <ข้อมูล/เลขอ้างอิง> [ช่วงวันที่] [คลัง]`

Examples:

- `ค้นหา DOC000002`
- `ค้นหา DOC000001 วันที่ 11/12/2026`
- `ค้นหา T999000003 วันที่ 01/11/2026-11/12/2026 WH01`
- `ค้นหา DOC000003 พร้อมรายการและสถานะ`

Do not require the user to name the Skill or repeat fields that can be resolved from the supplied reference. Ask only when multiple materially different matches remain or a missing filter prevents a reliable result.

## Search procedure

1. Parse the target, requested date range, warehouse, and requested output. If the user says “ไฟล์นี้” or gives a folder, inspect only the attached/local evidence relevant to that request; never assume a workbook from a different date folder applies.
2. Search MSSQL with parameterized, read-only queries. Identify the schema and exact join keys before joining. Start from the strongest exact identifier (WH, PO, INV, PICK, LOAD, SKU/ProductId, or DC), then verify related headers and lines.
3. For delivery searches, inspect `DeliveryOrders`, `DeliveryLines`, and `DeliveryAudit`, plus linked PICK/LOAD evidence when relevant. Return customer, warehouse, delivery date, PO/INV, DC, SKU/name, quantity, status, recipient, and actor only when present in records.
4. For product searches, resolve the product code to the master record and show the exact identifier and product name. Do not use a product match alone to assert customer, PO/INV, DC, or shipment identity.
5. For workbook checks, state the exact file and sheet used. Compare PO/INV, DC, SKU, quantity, and date explicitly. Treat missing, conflicting, or duplicate values as findings; do not silently normalize or select one.
6. Reconcile quantities independently from document lines and ledger records. Avoid multi-table joins that multiply rows. Keep movement, document, and physical delivery dates separate; preserve stored T999000113s and flag timezone ambiguity.
7. Report only evidence found. Label candidate matches as candidates, state when a field is absent, and list unresolved conflicts. Never infer receipt from LOAD, LOT from FIFO expectation, or customer from SKU identity.

## Safety boundary

- Read-only: do not insert, update, delete, create documents, post inventory, or change status.
- For stock searches or exports that include DAMAGE locations, show total stock, non-DAMAGE stock, and DAMAGE stock separately. Identify each DAMAGE warehouse/location and quantity; do not present DAMAGE as ordinary available stock. Verify `total = non-DAMAGE + DAMAGE` within the same SKU and scope.
- Search and export summaries must use the same scope and permissions. If an export or screen shows a total that includes DAMAGE, label the total and show DAMAGE separately; verify the sum against the same product, warehouse, and location filters.
- Do not expose credentials or secret configuration values.
- Keep customer/shipment-specific query results in the local response or approved local-only files. Do not add those values to shared Skills, README, tracked examples, or GitHub.
- If the user asks to fix a record, stop this search workflow and use the correction or stock-safety Skill with the relevant evidence and T999000147 controls.

## Output

Default to a compact table with only relevant columns. For a WH search:

`WH | วันที่เอกสาร | คลัง | ลูกค้า | PO | INV | DC | SKU/จำนวน | สถานะ | ผู้รับ | User`

For a cross-source comparison, use:

`แหล่งหลักฐาน | คีย์ที่ตรงกัน | ค่าที่พบ | ผลเทียบ/ข้อขัดแย้ง`

Conclude with the searched scope, match count, and any missing evidence. Do not include unrelated history.
