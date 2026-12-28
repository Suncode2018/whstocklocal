# Local business data rule

Treat customer- and shipment-specific data in this repository as local-only unless the user explicitly identifies particular data as approved for publication.

## Keep local

Do not stage, commit, push, publish, or otherwise send these data to GitHub:

- Customer names, codes, addresses, contacts, and customer-specific product mappings.
- Product identifiers and mappings such as `ProductID1`, `ProductID2`/SKU, names, nicknames, and carton, unit, or sachet barcodes when tied to a customer or shipment.
- PO, INV, DC, WH, PICK, LOAD, and transfer document numbers or their line details.
- Shipment quantities, stock balances, LOT/ANA values, locations, dates, audit records, and T999000147 extracts.
- Customer or shipment screenshots, PDFs, workbooks, exports, and database query results.

## Required handling

1. Store approved local working references in local-only files and add exact ignore rules to `.gitignore`. Keep secrets and exports out of tracked source files, shared skills, examples, and documentation.
2. Shared skills and code may describe the process, but must refer to local data files instead of embedding customer-specific rows, identifiers, barcodes, or shipment facts.
3. Before staging or publishing, inspect `git status --short`, `git diff --cached --name-only`, and the staged diff. Confirm local-only data files are ignored with `git check-ignore -v <path>` and are absent from the index.
4. Do not use broad staging (`git add .`) while local data or exports are present unless the staged file list and content have been reviewed. Never stage or push a local-only data file.
5. If sensitive data is already tracked, stop before publishing and remove it from the Git index/history using an appropriate reviewed cleanup; do not assume `.gitignore` removes tracked content.

The product reference at `.agents/skills/whstock-delivery-document-correction/local-7-11-product-reference.md` is local-only and must remain ignored.
