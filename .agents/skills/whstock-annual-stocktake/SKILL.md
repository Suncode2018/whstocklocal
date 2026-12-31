---
name: whstock-annual-stocktake
description: Reconcile annual physical stocktake files for RM, PK, and FG against WH Stock MSSQL balances and produce local comparison tables.
---

# WH Stock Annual Stocktake

Use this skill to read annual physical stocktake files, compare them with current WH Stock MSSQL balances, and prepare review tables. Keep all customer, product, stock, location, and count data local. Do not place source rows or annual results in this skill.

## Inputs and scope

- Look for the user's stated stocktake folder first. If none is stated, inspect the relevant year folder under the local `work/` directory and report which files were found.
- Read every relevant source file, including files in subfolders when the user asks for the whole folder. Preserve the source file, worksheet, location, count date, and unit for T999000144.
- Treat the workbook/text count as the physical count. Treat `dbWMS.dbo.tblStock` as current system stock, not as a historical balance at the count date.
- Compare RM to category `RM`, PK to category `PKG` (display the business label as `PK`), and FG to category `FG`.
- Query the product master in `dbMaster.dbo.T999000093` and its category in `dbMaster.dbo.T999000088`. Resolve base stock unit through `dbMaster.dbo.tblUnits`. Aggregate stock by `ProductId` before joining to products so location rows cannot duplicate master rows or quantities.
- Use a read-only MSSQL connection and queries. Never post, adjust, or otherwise mutate stock as part of a stocktake comparison.

## Adjustment review gate

- Before any stock adjustment, inventory reset, or stock-related MSSQL update requested in the context of a stocktake, prepare and show the user a review summary first. Do not make the change in the same step as preparing that summary.
- The summary must identify the exact product codes and names, warehouse and location, current quantity, proposed quantity, quantity change, units, and adjustment reason/reference. Include totals by warehouse and an overall total. Explicitly call out DAMAGE locations and any LOT / ANA / packaging-version effects.
- State which items or locations are excluded, including anything the user said not to update. Do not silently broaden the scope to other warehouses, SKUs, locations, or related product codes.
- Wait for the user's explicit go-ahead after presenting the concrete summary. A general request to summarize, prepare, or review is not authorization to execute the adjustment.
- After approval, re-read current MSSQL quantities and compare them with the reviewed summary. Stop and prepare a revised summary if any expected quantity or scope changed.
- Apply only the approved changes through the supported Admin adjustment path where available, preserving expected-quantity guards and transaction audit fields. For any backend operation, preserve equivalent authorization, locking, validation, and ADJUST history; never silently overwrite balances.
- Verify the resulting quantities and adjustment history, then report actual changed rows, totals, and any failures. Keep the review summary and generated exports in ignored local-only paths.

## Excel-to-MSSQL adjustment plan

- When the user says the Excel count is the target, use the explicitly named Excel quantity column as the proposed final quantity. Do not substitute the old MSSQL quantity, infer an average, or calculate a target by summing duplicate-looking rows.
- Before proposing any write, build a row-level plan with these columns: `Excel #`, `รหัสสินค้า`, `รหัสสินค้า Adj`, `ชื่อสินค้า`, `Qty Excel (C)`, `MSSQL ยอดเดิม`, `ต้องการให้ Adj`, and `หมายเหตุ / Location`.
- Resolve the MSSQL adjustment code using the explicit Excel reference/mapping column when populated. Preserve the Excel row code separately. When the mapping is blank, use an exact matching MSSQL product code only; mark missing or ambiguous matches for review.
- Keep separate Excel rows separate, even when product codes repeat. If the same adjustment SKU is assigned to multiple warehouses or locations, show one row per target location and highlight that condition.
- Respect explicit location assignments. Use a warehouse default location only when the user has specified that default or the source establishes it; show warehouse and exact LocationCode in the plan.
- Highlight non-default warehouse/location rows, one-SKU/multiple-location cases, and paused/excluded SKUs distinctly. A paused row must show a clear paused status and must not be assigned an adjustment quantity for execution.
- Show Qty Excel (C) as the proposed final target in the plan. If the MSSQL current quantity is unavailable or comes only from a stale workbook snapshot, label that provenance clearly and do not claim the difference is current.
- Sum Excel targets by row and separately summarize excluded/paused rows. Do not claim totals match MSSQL unless both sides were queried/reconciled at the same scope and granularity.
- After user approval, re-query live balances by exact ProductId, warehouse, and LocationCode and compare each against the reviewed plan before writing. Stop and revise the plan if a target code, location, current balance, duplicate mapping, or excluded status differs.

## Matching and comparison

1. Load the complete stocktake detail from each source. Keep separate locations and count dates visible; do not combine different units.
2. Query the relevant product categories and include product code, product name, alternate names/nickname when useful, base stock unit, active status, and summed current stock quantity.
3. Match by exact product code when available. Otherwise match normalized exact product names or documented nicknames. A similar name alone is not enough when grade, variant, formulation, pack type, or color may differ.
4. Only calculate a difference when item identity and unit are compatible. Use `Difference = MSSQL Qty - Count Qty`; a negative value means the system balance is lower than the physical count.
5. If one count could match multiple SKUs, the base unit differs, a conversion is required, or identity is uncertain, leave the difference blank and mark the row for confirmation. Do not infer grams/kilograms or packaging conversions.
6. Preserve unmatched count lines as separate rows with blank SKU and system quantity. Do not discard them or attach them to a guessed SKU.
7. For PK, include active and inactive PKG master rows when the user requests the full PK product list. Show active/inactive counts separately. Do not mistake package quantity units such as PCS for the count unit unless the source establishes equivalence.
8. For FG, leave count quantity blank when no FG count source exists and state that the comparison is pending the count file.

## Output

Write results only under an ignored local `work/` path. Never stage, commit, upload, or publish stocktake data. Prefer one CSV per category with these core columns:

`ประเภท, รหัสสินค้า, ชื่อสินค้า, Qty, Qty ตรวจนับ, ส่วนต่าง`

Add unit, active status, count location/date, source, and match status when needed to explain the comparison. Keep an unmatched count as a row with an explicit unresolved status. If a combined detail file is useful, avoid duplicating count quantities across rows.

Provide a short Thai summary with source files, row counts, count dates/locations, active/inactive counts where applicable, totals by unit, confirmed differences, unresolved matches, and missing category files. Never total unlike units together. Distinguish current MSSQL balances from count-date balances.

## Local data safeguards

- Keep source workbooks, exports, SQL extracts, and comparison outputs in local-only paths ignored by Git.
- Before delivering files, confirm each output is ignored with `git check-ignore -v <path>` and inspect the generated CSV headers, row counts, and rows with count quantities.
- Do not add customer- or shipment-specific product names, codes, identifiers, counts, balances, dates, or locations to this shared skill.
