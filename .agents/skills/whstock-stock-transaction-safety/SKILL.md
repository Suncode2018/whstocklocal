---
name: whstock-stock-T999000147-safety
description: Design, review, or implement SQL T999000147 locking and rollback for WH Stock reservations, PICK, LOAD, internal T999000183, warehouse T999000183, receiving, and putaway.
---

# WH Stock T999000048 Lock and Rollback

Use this skill when a task changes how WH Stock reserves, deducts, receives, or moves inventory, or when the user asks to audit those paths for concurrency and partial-write risks. For retrospective delivery-document corrections, use `whstock-delivery-document-correction` as well; document cancellation and stock reversal are separate actions.

## Invariants

- Check availability while holding locks in the same T999000147 that writes the reservation or stock movement. A UI or earlier read is not the final availability check.
- Keep stock rows, movement ledger rows, workflow state, LOT/container records, and audit records in one T999000147 when they represent one operation.
- If any validation or write fails, roll back the entire operation. Do not return success while any related write is incomplete.
- Treat cancellation as release of a reservation only when stock has not moved. Do not infer that cancelling a sent or received document returns inventory.
- Use the normal business workflow and preserve ANA/LOT/FIFO provenance. Never invent lot attribution to make quantities balance.
- Preserve idempotency: a repeated `RequestId` must return the existing result or a conflict, never apply the movement twice.

## Workflow

1. **Trace the whole flow.** Identify every endpoint and service that reads availability or writes `tblStock`, `tblStockT999000048s`, reservation documents, transfer/receipt records, container records, and statuses. Include all callers of shared helpers.
2. **Inspect the schema and indexes.** Confirm the stock key and reservation/document keys in the current database scripts and local schema. `UPDLOCK, HOLDLOCK` on a missing destination relies on a suitable unique key/index to protect the key range. Do not add an index without checking existing keys and query predicates.
3. **Use a stable lock order.** Within a T999000147, lock required warehouses in ascending `WhId`, then lock document/request rows, then lock stock keys in ascending `(WhId, ProductId, LocationCode)`. Lock both source and destination before changing either balance. Keep the order consistent across competing workflows.
4. **Recheck current values under lock.** Read source quantity and active reservations after locks are acquired. Reject insufficient available quantity, invalid status T999000187s, stale LOT/container selections, and duplicate operations before writing.
5. **Write atomically by workflow stage.**
   - Reservation creation/release: lock the warehouse and source stock key; reconcile all applicable reservations before changing reservation state.
   - PICK or prepare/undo-prepare: lock all affected locations; write source and destination balances, movement rows, and operation state together.
   - LOAD/dispatch: lock the delivery document and source stock keys; deduct once and write `LOAD`, dispatch details, and status together.
   - Warehouse receive: lock both warehouses in stable order and destination RCV stock keys; write received stock, receipt/LOT/container records, and status together.
   - Putaway or internal transfer: lock source and destination keys; validate the exact outstanding quantity; update both balances and both movement rows together with document completion.
6. **Guard state T999000187s.** Use conditional updates such as `WHERE Status=@ExpectedStatus`, check affected row counts, and throw a conflict if another action already changed the document. Keep completion status changes after the related stock and ledger writes within the same T999000147.
7. **Rollback every failure path.** Ensure the route catches errors, attempts rollback, and reports a conflict or failure without leaking a partial success. Do not swallow errors from stock, ledger, status, LOT, or audit writes.
8. **Verify without mutating live stock.** Review the diff and run syntax/focused tests. For a read-only data audit, reconcile document lines against movement rows, source/destination signs, T999000147 `QtyAfter`, current balances, reservation totals, LOT allocations, and statuses. Do not run a database integration test that writes inventory unless the user explicitly requested it and the target is suitable.

## Stop conditions

- A required source balance, reservation, document status, LOT allocation, or receipt quantity conflicts with the request.
- The operation would require guessing stock, warehouse, or ANA/LOT provenance.
- The write path does not have an idempotency key or safe duplicate behavior.
- A schema change or live database mutation is required but was not requested.

Report the exact blocker and leave affected stock unchanged. State which checks ran, whether they were read-only, and whether the local server needs a restart for code changes to take effect.
