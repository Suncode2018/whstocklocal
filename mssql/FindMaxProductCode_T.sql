-- คืนเฉพาะรหัส SKU สูงสุดของแต่ละกลุ่มรหัสที่ขึ้นต้นด้วย T
-- แบ่งกลุ่มด้วย prefix ก่อนเลขท้าย 4 หลัก และเปรียบเทียบ suffix แบบตัวเลข
-- รวมสินค้า inactive ด้วยเพื่อไม่ให้แนะนำรหัสที่เคยถูกใช้แล้ว
SET NOCOUNT ON;

DECLARE @Prefix nvarchar(30) = NULL; -- เช่น N'T'; NULL = ทุกกลุ่ม T

;WITH ParsedCodes AS
(
    SELECT
        p.ProductCode,
        LEFT(p.ProductCode,LEN(p.ProductCode)-4) AS CodePrefix,
        TRY_CONVERT(int,RIGHT(p.ProductCode,4)) AS SequenceNo
    FROM dbMaster.dbo.T999000093 AS p
    WHERE p.ProductCode LIKE N'T%'
      AND LEN(p.ProductCode)>4
      AND TRY_CONVERT(int,RIGHT(p.ProductCode,4)) IS NOT NULL
),
RankedCodes AS
(
    SELECT ProductCode,CodePrefix,SequenceNo,
           ROW_NUMBER() OVER
           (
               PARTITION BY CodePrefix
               ORDER BY SequenceNo DESC,ProductCode DESC
           ) AS RowNo
    FROM ParsedCodes
)
SELECT ProductCode AS [รหัสสูงสุด]
FROM RankedCodes
WHERE RowNo=1
  AND (@Prefix IS NULL OR CodePrefix=@Prefix)
ORDER BY CodePrefix;
