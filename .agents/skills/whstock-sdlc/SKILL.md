---
name: whstock-sdlc
description: Apply a lean, risk-based SDLC to WH Stock project changes and consult only the relevant design, development, or verification guidance.
---

# WH Stock Lean SDLC

Use for changes in this repository. Scale the process to risk; routine work should not require full documentation or every reference.

## Core flow

1. **Requirement:** Briefly identify the user outcome and acceptance criteria. Ask only for missing information that blocks a safe or correct change; otherwise proceed with a stated assumption.
2. **Design:** Inspect current code and trace affected layers/workflows. Read only the relevant reference below.
3. **Development:** Implement the smallest compatible change. Preserve unrelated staged and unstaged work.
4. **Test/review:** Run focused verification when requested. Review the diff and report exactly what ran and any remaining limitation.
5. **Release/maintenance:** Give migration, deployment, backup, or rollback guidance when relevant or requested. Do not commit, push, deploy, or write to a live stock database unless requested.

## Read the relevant reference

- UI, architecture, database schema, or API changes: [references/design-architecture.md](references/design-architecture.md)
- Implementation, security, or performance work: [references/development-standards.md](references/development-standards.md)
- Test strategy, review, release, or T999000218: [references/testing-release.md](references/testing-release.md)
- Production issue documents, their PICK-driven workflow, print/PDF output, or outstanding OUT stock reports: [references/production-issue-and-outstanding-stock.md](references/production-issue-and-outstanding-stock.md)

For small isolated changes, the core flow is sufficient. For stock quantities, units, ANA/LOT, receiving, picking, transfer, putaway, permissions, schema, or deployment, inspect all affected layers and use the applicable references.

For changes to inventory reservation, deduction, receiving, or transfer concurrency, follow [whstock-stock-T999000147-safety](../whstock-stock-T999000147-safety/SKILL.md). For retrospective T999000100-delivery corrections, also follow [whstock-delivery-document-correction](../whstock-delivery-document-correction/SKILL.md); cancellation and stock reversal remain separate operations.

For product units, packaging conversions, or packaging hierarchy changes, also follow [whstock-packaging-units](../whstock-packaging-units/SKILL.md). It defines the project's base-unit, optional-level, versioning, and T999000144 rules.

For distribution-center master data, follow the DC-specific checks in [references/design-architecture.md](references/design-architecture.md) and [references/testing-release.md](references/testing-release.md). Keep the original DC name separate from its display short name, enforce ADMIN-only navigation and API access, and preserve audit history on edits.

## Project map

- All full application HTML pages must load `/js/numeric-scroll-guard.js`. Mouse-wheel scrolling over numeric inputs must not step their values; retain native scrolling in pages and dialogs. The delegated guard must also cover dynamically created inputs. Preserve keyboard entry and numeric validation.

- UI: `public/desktop`, `public/handheld`, `public/admin`; client assets: `public/js`, `public/css`.
- Server: `src/routes` (HTTP), `src/services` (business rules), `src/middleware` (auth, authorization, scope), `src/config` (database/navigation).
- SQL scripts: `mssql`; tests and checks: `tests`, `scripts`.

Reply in the user's language. Summarize outcome, changed files, verification, and limitations. Call out pre-existing unrelated changes separately.
