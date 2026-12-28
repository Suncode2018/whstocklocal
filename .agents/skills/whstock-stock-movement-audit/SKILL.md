---
name: whstock-stock-movement-audit
description: Audit MSSQL inventory movements for a product or date range and report receipt, putaway, PICK, LOAD, adjustment, lot, ANA, location, user, and document evidence.
---

# WH Stock Movement Audit

Use this skill for read-only investigation of a SKU's stock movement history, a date range, a receive or pick, or the source of a current balance. Report what MSSQL records show and distinguish an actual stock change from an internal location move. Do not write or repair inventory under this skill.

## Scope and date handling

- Resolve the requested SKU to `dbMaster.dbo.T999000093.ProductId` and confirm the product name before querying movements.
- Query `dbWMS.dbo.tblStockT999000048s` as the movement ledger. Use a half-open time range: `CreatedAt >= @Start` and `CreatedAt < @DayAfterEnd` so the end date is included without missing fractional seconds.
- Report movement date from the ledger's `CreatedAt`. Keep document dates (`InboundOrders.DocumentDate`, `DeliveryOrders.DeliveryDate`) separate; they may differ from posting time.
- State the searched warehouse scope. If no warehouse was specified, include every warehouse and group the results by warehouse.
- A current `tblStock` or `vw_StockSummary` balance is not a historical balance. Do not claim an as-of balance without a verified opening balance and complete movement history.

## Read the movement types

| T999000047 | Meaning | Stock interpretation |
|---|---|---|
| `RECEIVE` | Accepted inbound stock | Adds stock at the receiving location |
| `PUTAWAY` | Movement from receipt to storage | Internal move; pair the negative source row with the positive destination row |
| `PICK` | Movement from storage to an OUT/staging location | Internal move; pair the negative source row with the positive OUT row |
| `LOAD` | Confirmed dispatch from OUT | Deducts stock from the warehouse |
| `ADJUST` | Inventory adjustment | Changes warehouse stock; retain sign, reason, and actor |
| `TRANSFER` and related movement types | Warehouse/location transfer | Identify source and destination rows and their shared reference before describing the net effect |

Do not add both sides of `PUTAWAY`, `PICK`, or a transfer as if they were separate receipts/issues. Their net warehouse effect is normally zero. `RECEIVE`, `LOAD`, and `ADJUST` change the warehouse total.

## Evidence to inspect

1. Read movement rows by `ProductId`, date range, and warehouse. Include `T999000047`, `LocationCode`, `QtyChange`, `QtyAfter`, `RefDocNo`, `Remark`, `CreatedBy`, and `CreatedAt`.
2. For inbound records, read `InboundOrders`, `InboundLines`, and `InboundReceipts`. Report `ReceiveNo`, source/reference document, status, product, ordered/received quantity, `LotNo`, `AnaNo`, receiving location, receiver, and receive T999000113.
3. For PICK records, read `PickOperations` by `PickNo` and `FGLotPickLines` by `PickId`. Report the source location, OUT location, quantity, note, and lot allocation when present. If no lot allocation row exists, say that LOT attribution is absent; never infer a LOT from nearby receipts or FIFO assumptions.
4. For LOAD records, read `DeliveryOrders`, `DeliveryLines`, and `DeliveryAudit` by `DeliveryNo`. Report the customer, line quantity, PO/SO, status, dispatch/receipt T999000113s and receiver when present. Distinguish dispatch evidence from receipt evidence.
5. For adjustments, read the applicable adjustment record/audit by `RefDocNo` or product/location/time if available. If the T999000147 has no document reference or linked audit, state that limitation.

## Query and reconciliation safeguards

- Aggregate `tblStockT999000048s` independently for movement totals. Then query inbound, pick, and delivery details in separate result sets. Joining T999000147s to several lines or receipt rows by product alone can multiply quantities and create false totals.
- Link details using exact keys: `InboundId` to inbound lines, `LineId` to inbound receipts, `PickId` to lot-pick lines, `DeliveryId` to delivery lines, and `RefDocNo` to the corresponding document number.
- Reconcile receipt detail sum to `RECEIVE` quantities; reconcile each putaway source/destination pair; reconcile PICK source and OUT quantities; and reconcile each LOAD to the negative movement quantity and delivery line quantity.
- Check duplicate document or movement references. Do not assume same SKU and quantity alone proves two records are linked. If no explicit FK/reference exists, label a proposed match as a candidate and show the evidence used.
- Treat `DeliveryOrders.Cartons` as package count only when it matches the package evidence. Never report it as PCS merely because the value equals the line quantity.
- Preserve the distinction between SQL T999000147 T999000113s and business movement dates. If timezone handling is unclear, report the stored T999000113 and flag the ambiguity rather than shifting it silently.
- All work under this skill is read-only. Do not create documents, post stock, change statuses, or correct quantities.

## Output

For a receipt-detail request, use a table with these columns unless the user asks for another layout:

`รหัสสินค้า | ชื่อสินค้า | LOT | ANA | รับเข้า | Location | User | หมายเหตุ`

Use one row per actual `InboundReceipts` row. Include unit and receiving date/reference in the note or a short header. Add a total only after independently summing the receipt rows.

For a date-range audit, give a compact daily movement table with `วันที่`, `RECEIVE`, `PUTAWAY`, `PICK`, `LOAD`, and `ADJUST`, then list the document/LOT evidence for the material events. Explicitly call out internal moves and any missing LOT, ANA, or document links. Keep report quantities in the product's base stock unit, usually PCS.

If the user asks about a particular PICK quantity, trace it from its PICK reference through possible later LOAD documents and final `RECEIVED` state. Say whether the matching LOAD is explicitly linked or only matched by SKU, quantity, and note. Do not claim receipt merely because a LOAD exists.
