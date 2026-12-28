-- ค้นหารหัส SKU สูงสุดตามแพตเทิร์น Prefix + เลขท้าย (template)
-- รวมรหัสที่ปิดใช้งานด้วย เพื่อไม่ให้สร้างรหัสซ้ำกับรหัสเดิม
SET NOCOUNT ON;

DECLARE @Prefix nvarchar(20) = NULL; -- ระบุ Prefix เช่น N'T'

;WITH ProductCodes AS
(
    SELECT p.ProductCode,
           TRY_CONVERT(int,RIGHT(p.ProductCode,4)) AS SequenceNo
    FROM dbMaster.dbo.T999000093 AS p
    WHERE p.ProductCode LIKE @Prefix + N'%'
      AND LEN(p.ProductCode)=LEN(@Prefix)+4
)
SELECT TOP (1) ProductCode AS [รหัสสูงสุด]
FROM ProductCodes
WHERE SequenceNo IS NOT NULL
ORDER BY SequenceNo DESC,ProductCode DESC;
