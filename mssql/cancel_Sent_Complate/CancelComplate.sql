USE dbWMS;
GO
SET XACT_ABORT ON;
SET NOCOUNT ON;

DECLARE @DeliveryNo NVARCHAR(40) = NULL; -- ระบุเลขที่ใบส่ง เช่น N'WH01-YYYYMMDD-XX'
DECLARE @ReceiptLocation NVARCHAR(50) = N'WH01-RCV-01';
DECLARE @Actor NVARCHAR(50) = LEFT(COALESCE(SUSER_SNAME(), N'SQL Admin'), 50);

DECLARE @DeliveryId INT, @WhId INT, @Status VARCHAR(12);
DECLARE @RequestId UNIQUEIDENTIFIER = NEWID();
DECLARE @ReturnId INT, @ReturnNo NVARCHAR(60), @AuditDetails NVARCHAR(MAX);

DECLARE @Lines TABLE (
    LineId INT PRIMARY KEY,
    ProductId INT NOT NULL,
    ProductCode NVARCHAR(100) NOT NULL,
    ProductName NVARCHAR(500) NOT NULL,
    UOM NVARCHAR(100) NULL,
    Quantity DECIMAL(18,2) NOT NULL,
    Barcode NVARCHAR(100) NULL,
    RcvBefore DECIMAL(18,2) NOT NULL
);

IF NULLIF(LTRIM(RTRIM(@DeliveryNo)), N'') IS NULL
    THROW 51000, N'กรุณาระบุ @DeliveryNo ก่อนรันสคริปต์', 1;

BEGIN TRY
    BEGIN T999000014;

    SELECT @WhId = WhId
    FROM dbo.DeliveryOrders
    WHERE DeliveryNo = @DeliveryNo;

    IF @WhId IS NULL
        THROW 51000, N'ไม่พบใบส่ง', 1;

    SELECT whid
    FROM dbMaster.dbo.tblWH WITH (UPDLOCK, HOLDLOCK)
    WHERE whid = @WhId;

    SELECT @DeliveryId = DeliveryId, @Status = Status
    FROM dbo.DeliveryOrders WITH (UPDLOCK, HOLDLOCK)
    WHERE DeliveryNo = @DeliveryNo;

    IF @Status <> 'SENT'
        THROW 51000, N'สถานะใบไม่ใช่ SENT หรือถูกแก้ไปแล้ว', 1;

    IF NOT EXISTS (
        SELECT 1
        FROM dbMaster.dbo.Locations WITH (UPDLOCK, HOLDLOCK)
        WHERE whid = @WhId
          AND LocationCode = @ReceiptLocation
          AND IsActive = 1
          AND UPPER(Zone) = 'RCV'
    )
        THROW 51000, N'Location รับคืนไม่ใช่ RCV ที่ Active', 1;

    IF EXISTS (
        SELECT 1
        FROM dbo.CustomerDeliveryReturns WITH (UPDLOCK, HOLDLOCK)
        WHERE DeliveryId = @DeliveryId
    )
        THROW 51000, N'พบรายการคืนเดิมแล้ว ห้ามคืนซ้ำ', 1;

    IF EXISTS (
        SELECT 1
        FROM dbo.DeliveryAudit WITH (UPDLOCK, HOLDLOCK)
        WHERE DeliveryId = @DeliveryId
          AND Action IN ('CORRECTIVE_CANCEL', 'CORRECTIVE_CANCEL_RETURN')
    )
        THROW 51000, N'พบ audit ยกเลิกเดิมแล้ว ห้ามทำซ้ำ', 1;

    INSERT @Lines
        (LineId, ProductId, ProductCode, ProductName, UOM,
         Quantity, Barcode, RcvBefore)
    SELECT l.LineId, l.ProductId, l.ProductCode, l.ProductName, l.UOM,
           l.Quantity, p.Barcode, COALESCE(s.Quantity, 0)
    FROM dbo.DeliveryLines l WITH (UPDLOCK, HOLDLOCK)
    JOIN dbMaster.dbo.T999000093 p ON p.ProductId = l.ProductId
    LEFT JOIN dbo.tblStock s WITH (UPDLOCK, HOLDLOCK)
      ON s.whid = @WhId
     AND s.ProductId = l.ProductId
     AND s.LocationCode = @ReceiptLocation
    WHERE l.DeliveryId = @DeliveryId;

    IF NOT EXISTS (SELECT 1 FROM @Lines)
        THROW 51000, N'ใบส่งไม่มีรายการสินค้า', 1;

    IF EXISTS (
        SELECT 1
        FROM @Lines l
        OUTER APPLY (
            SELECT SUM(t.QtyChange) AS LoadQty
            FROM dbo.tblStockT999000048s t WITH (UPDLOCK, HOLDLOCK)
            WHERE t.RefDocNo = @DeliveryNo
              AND t.whid = @WhId
              AND t.ProductId = l.ProductId
              AND t.T999000047 = N'LOAD'
        ) x
        WHERE ABS(COALESCE(x.LoadQty, 0) + l.Quantity) > 0.005
    )
        THROW 51000, N'ยอด LOAD ไม่ตรงกับจำนวนในใบส่ง', 1;

    INSERT dbo.CustomerDeliveryReturns
        (RequestId, ReturnNo, DeliveryId, WhId, Note, CreatedBy, ReturnStatus)
    VALUES
        (@RequestId, N'PENDING-' + CONVERT(NVARCHAR(36), @RequestId),
         @DeliveryId, @WhId,
         N'รับคืนสินค้าจริงครบตามใบส่ง เข้าจุด WH01-RCV-01 และยกเลิกใบส่ง',
         @Actor, 'RECEIVED');

    SET @ReturnId = SCOPE_IDENTITY();
    SET @ReturnNo =
        N'CR-' + @DeliveryNo + N'-' +
        RIGHT(N'000000' + CONVERT(NVARCHAR(20), @ReturnId), 6);

    UPDATE dbo.CustomerDeliveryReturns
    SET ReturnNo = @ReturnNo
    WHERE ReturnId = @ReturnId;

    INSERT dbo.CustomerDeliveryReturnLines
        (ReturnId, DeliveryLineId, ProductId, ProductCode, ProductName, UOM,
         Quantity, CaseType, PhysicalReturned, ReceiptLocationCode,
         ExpectedReturn, SentQuantity)
    SELECT @ReturnId, LineId, ProductId, ProductCode, ProductName, UOM,
           Quantity, 'STOCK_RETURN', 1, @ReceiptLocation, 1, Quantity
    FROM @Lines;

    UPDATE s
    SET s.Quantity = s.Quantity + l.Quantity,
        s.UpdatedAt = SYSDATETIME()
    FROM dbo.tblStock s
    JOIN @Lines l ON l.ProductId = s.ProductId
    WHERE s.whid = @WhId
      AND s.LocationCode = @ReceiptLocation;

    INSERT dbo.tblStock (whid, ProductId, Barcode, LocationCode, Quantity)
    SELECT @WhId, l.ProductId, l.Barcode, @ReceiptLocation, l.Quantity
    FROM @Lines l
    WHERE NOT EXISTS (
        SELECT 1
        FROM dbo.tblStock s WITH (UPDLOCK, HOLDLOCK)
        WHERE s.whid = @WhId
          AND s.ProductId = l.ProductId
          AND s.LocationCode = @ReceiptLocation
    );

    INSERT dbo.tblStockT999000048s
        (T999000047, whid, ProductId, Barcode, LocationCode,
         QtyChange, QtyAfter, RefDocNo, Remark, CreatedBy, CreatedAt)
    SELECT N'RETURN_IN', @WhId, ProductId, Barcode, @ReceiptLocation,
           Quantity, RcvBefore + Quantity, @ReturnNo,
           N'รับคืนจากลูกค้าเข้าจุด RCV', @Actor, SYSDATETIME()
    FROM @Lines;

    UPDATE dbo.DeliveryOrders
    SET Status = 'CANCELLED'
    WHERE DeliveryId = @DeliveryId
      AND Status = 'SENT';

    IF @@ROWCOUNT <> 1
        THROW 51000, N'เปลี่ยนสถานะใบส่งไม่สำเร็จ', 1;

    SELECT @AuditDetails = (
        SELECT @ReturnNo AS returnNo,
               @ReceiptLocation AS returnLocation,
               N'รับคืนครบตามจำนวนในใบส่ง' AS reason,
               JSON_QUERY((
                   SELECT ProductCode, Quantity, RcvBefore,
                          RcvBefore + Quantity AS RcvAfter
                   FROM @Lines
                   FOR JSON PATH
               )) AS lines
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    INSERT dbo.DeliveryAudit (DeliveryId, Action, Actor, Details)
    VALUES
        (@DeliveryId, 'CUSTOMER_RETURN_RECEIVE', @Actor, @AuditDetails),
        (@DeliveryId, 'CORRECTIVE_CANCEL_RETURN', @Actor, @AuditDetails);

    COMMIT T999000014;

    SELECT @DeliveryNo AS DeliveryNo,
           N'CANCELLED' AS WHStatus,
           @ReturnNo AS ReturnNo,
           ProductCode,
           Quantity AS ReturnedQty,
           @ReceiptLocation AS ReceiptLocation
    FROM @Lines
    ORDER BY ProductCode;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK T999000014;
    THROW;
END CATCH;