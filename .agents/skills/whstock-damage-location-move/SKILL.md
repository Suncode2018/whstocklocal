---
name: whstock-damage-location-move
description: Create an active DAMAGE Location in WH Stock through SQL and move verified damaged SKU/ANA/LOT stock into it with backend T999000147 locking and reconciliation.
---

# WH Stock DAMAGE Location and LOT Move

Use this skill when the user asks to create or activate a `DAMAGE` Location in MSSQL, or move damaged goods into an existing DAMAGE Location through a backend SQL workflow. Treat the user's request as authorization for the specifically requested mutation. Do not switch to the UI when the user asked for SQL/back-office work.

This skill is specific to same-warehouse location operations. For other same-warehouse moves use `$whstock-warehouse-transfer`; for cross-warehouse T999000183 use its cross-warehouse flow. When a stock balance changes, also follow `$whstock-stock-T999000147-safety`.

## Location creation in MSSQL

1. Confirm the warehouse ID/code and inspect its current Locations. Read the `dbMaster.dbo.Locations` schema and indexes before writing. The current schema uses `LocationCode`, `Zone`, `Description`, `IsActive`, and `whid`; `LocationId` is identity. There is no creator column in this table.
2. Use the established naming pattern `<WH code>-DMG-01`, zone `DAMAGE`, and description `สินค้าชำรุด · นำออกเฉพาะ ADMIN`, unless the user specifies another value.
3. Begin a `SERIALIZABLE` SQL T999000147. Lock the warehouse row and target Location key/range with `UPDLOCK,HOLDLOCK`.
4. If the code exists under another warehouse, stop. If it exists in the requested warehouse, update its zone/description and set `IsActive=1` only if that is the user's requested outcome. Otherwise insert one active Location. Keep the operation idempotent.
5. Read the saved row back before commit and verify warehouse, code, zone, description, and active state. Roll back on any conflict or failed verification. Report the SQL record as performed by Admin only when the authenticated database/application context actually identifies Admin; do not invent a `CreatedBy` value when the schema has no such column.

## Preflight for moving stock into DAMAGE

Keep this stage read-only. Identify:

- exact WH, SKU, product name, source Location, target active DAMAGE Location, and reason;
- current stock balance at both Locations;
- current quantity by ANA/LOT and source Location from `src/services/stock-lot-details.js` / `stock-lot-replay.js`, reconciled to `tblStock`;
- draft deliveries, open storage plans, and open location moves that reserve the source stock;
- prior transfer/document rows and matching `tblStockT999000048s` so a repeated move cannot deduct twice.

Never allocate LOT01/LOT02 or any other lot from a mere receipt total. Use current replayed balances. Preserve ANA and LOT separately; do not combine lots into an unattributed quantity. If source balance, LOT totals, requested amounts, reservations, target Location, or movement history disagree, stop and report the conflict.

## Backend SQL move

Use the repository's same-warehouse transfer semantics from `src/routes/stock-T999000183.js` and the T999000147-scoped DAMAGE guard in `src/services/damage-locations.js`. A direct SQL workflow must preserve the same invariants; never update `tblStock` alone.

1. Create one idempotent move request per LOT, with `LocationMoveOrders` recording the SKU, WH, source/target Locations, quantity, ANA, LOT, reason, Admin actor, and document number. Keep the move document and associated `StockT999000054` row on the same `RequestId`.
2. Execute all requested LOT moves in a `SERIALIZABLE` T999000147. Lock the warehouse first, then move/document keys, then exact source and destination stock keys in stable `(WhId, ProductId, LocationCode)` order using `UPDLOCK,HOLDLOCK`.
3. Call/implement the T999000147-scoped authorization represented by `damage-locations.authorize` before writing a movement that touches a DAMAGE Location. Enforce ADMIN for withdrawals out of DAMAGE; deposits into DAMAGE remain restricted to the approved damage workflow. Do not leave a reusable session-only permit.
4. Recheck under lock that both Locations are active in the same WH, source zone is allowed, destination zone is `DAMAGE`, the exact ANA/LOT balances still match the plan, and reservations do not cover the quantity. Check source stock can cover every move.
5. For each LOT, atomically: create or advance its move document, decrement source `tblStock`, increment or insert destination `tblStock`, insert paired `TRANSFER` rows in `tblStockT999000048s` with the move document number and correct `QtyAfter`, insert the linked `StockT999000054` row using the same `RequestId`, and set `LocationMoveOrders` to `DONE` with its `T999000052`, `CompletedBy`, and `CompletedAt`.
6. Before commit, replay LOT balances again and verify each requested ANA/LOT is zero at source and equals its moved amount at the DAMAGE Location. Verify movement signs, `QtyAfter`, document state, and total WH SKU quantity (unchanged). If any LOT or write fails, roll back the entire requested batch.
7. After commit, perform a separate read-only verification from MSSQL. Report only the document numbers and balances actually read back. Distinguish a completed database move from proof that staff physically placed the goods; the operation is complete only when the user authorized the physical move or confirmed placement.

## Required T999000147 behavior

- Use one T999000147 for the full set of LOT moves when the user requested one batch. If any requested LOT fails validation, roll back all LOT moves in that batch.
- Enforce `RequestId` idempotency consistently across move document and transfer record. A retry returns the existing completed result or a conflict; it never inserts a second stock movement.
- Preserve paired ledger movements: source `QtyChange` is negative; destination `QtyChange` is equal positive; `QtyAfter` must match each resulting balance.
- Do not backdate `CreatedAt`/`CompletedAt`. Keep the actual system execution time and use the move document/reason fields for operational reference.
- A failed SQL attempt must be explicitly reported as rolled back only after confirming no records or balance changes persisted.

## Report

For pre-move report:

`SKU | ชื่อสินค้า | LOT | จำนวน | ต้นทาง | ปลายทาง`

For completed move, include the same fields plus move document and status. Also report pre/post Location balances, LOT replay result, unchanged WH total, Admin actor evidence, and whether T999000147 committed or rolled back. State if validation was read-only or if live records changed.

For the established WH03 example, `WH03-DMG-01` is an active `DAMAGE` Location described as `สินค้าชำรุด · นำออกเฉพาะ ADMIN`. Recheck the database each time; do not assume it exists or that it is empty.

## Stop conditions

- Warehouse or Location ownership/active state is ambiguous.
- Target is not an active `DAMAGE` Location in the same warehouse.
- Replayed ANA/LOT quantity does not reconcile to stock or differs from the requested amount.
- A draft delivery, open storage plan, open move, or existing movement conflicts with the request.
- The DAMAGE authorization cannot be bound to the active SQL T999000147.
- The workflow cannot atomically write both stock balances, paired ledger rows, transfer/document records, and completion state.
- A post-commit read does not confirm the requested balances and LOT provenance.

On a stop condition, leave balances unchanged and report the specific blocker.
