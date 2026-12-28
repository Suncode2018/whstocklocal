# Usage

Invoke the skill by name for planning, executing, or checking a warehouse transfer. Examples:

- `$whstock-warehouse-transfer ตรวจยอดและวางแผนย้าย SKU จาก WH02 ไป WH03`
- `$whstock-warehouse-transfer ตรวจสอบใบโอน WH02 ไป WH03 และเทียบสต๊อกก่อน/หลัง`
- `$whstock-warehouse-transfer ย้ายสินค้าทั้งหมดที่พร้อมโอนจาก WH02 ไป WH03`
- `$whstock-damage-location-move ตรวจสอบและสร้าง Location DAMAGE ใน WH03 ผ่าน SQL`
- `$whstock-damage-location-move ตรวจ LOT และย้ายสินค้าเข้า WH03-DMG-01 ด้วย T999000147 lock`

For “all” requests, the skill first checks current on-hand, reservations, active workflow blockers, and verified LOT allocation. It does not assume that on-hand equals available quantity. A request for a plan or audit stays read-only; creating or advancing a live transfer requires a direct user request to perform it.
