/*
  Single-SKU purge for WH Stock System (SQL Server)

  Default is PREVIEW. The execute phase removes rows in dbMaster/dbWMS whose
  ProductId, FGProductId, ComponentProductId, or SkuId matches the selected SKU,
  then removes the product master row. It is transactional and rolls back if a
  dependent row (for example a document child row or an unhandled FK) blocks it.
  JSON/text snapshots are reported separately and are not automatically purged.
  Stop the application and take external backups of BOTH databases first.
*/
SET NOCOUNT ON;

IF DB_ID(N'dbMaster') IS NULL OR DB_ID(N'dbWMS') IS NULL
    THROW 51000, N'Required databases dbMaster and dbWMS were not found.', 1;

CREATE TABLE #SkuIds
(
    ProductId int NOT NULL PRIMARY KEY
);

DECLARE @ProductCode nvarchar(50)=N'T588880137'; -- Replace this value with the exact SKU/ProductCode to inspect/delete.
DECLARE @Execute bit=0; -- 0=preview, 1=delete selected SKU
DECLARE @Confirmation nvarchar(100)=N''; -- execution requires DELETE:<ProductCode>
DECLARE @ProductId int;

INSERT #SkuIds(ProductId)
SELECT ProductId
FROM dbMaster.dbo.tblProducts
WHERE ProductCode=@ProductCode;

IF (SELECT COUNT_BIG(*) FROM #SkuIds)<>1
    THROW 51000, N'The ProductCode must match exactly one SKU in dbMaster.dbo.tblProducts.', 1;
SELECT @ProductId=ProductId FROM #SkuIds;

SELECT DB_NAME() AS ConnectedDatabase,
       @@SERVERNAME AS ServerName,
       @ProductCode AS ProductCode,
       COUNT_BIG(*) AS SkuCount
FROM #SkuIds;

/* Declared foreign keys that reference the product master. */
SELECT DB_NAME() AS ReferencedDatabase,
       OBJECT_SCHEMA_NAME(fkc.parent_object_id, DB_ID(N'dbMaster')) AS ChildSchema,
       OBJECT_NAME(fkc.parent_object_id, DB_ID(N'dbMaster')) AS ChildTable,
       pc.name AS ChildColumn,
       OBJECT_SCHEMA_NAME(fkc.referenced_object_id, DB_ID(N'dbMaster')) AS ParentSchema,
       OBJECT_NAME(fkc.referenced_object_id, DB_ID(N'dbMaster')) AS ParentTable,
       rc.name AS ParentColumn,
       fk.name AS ForeignKeyName,
       fk.delete_referential_action_desc AS OnDeleteAction
FROM dbMaster.sys.foreign_key_columns fkc
JOIN dbMaster.sys.foreign_keys fk ON fk.object_id=fkc.constraint_object_id
JOIN dbMaster.sys.columns pc ON pc.object_id=fkc.parent_object_id AND pc.column_id=fkc.parent_column_id
JOIN dbMaster.sys.columns rc ON rc.object_id=fkc.referenced_object_id AND rc.column_id=fkc.referenced_column_id
WHERE fkc.referenced_object_id=OBJECT_ID(N'dbMaster.dbo.tblProducts')
UNION ALL
SELECT N'dbWMS',
       OBJECT_SCHEMA_NAME(fkc.parent_object_id, DB_ID(N'dbWMS')),
       OBJECT_NAME(fkc.parent_object_id, DB_ID(N'dbWMS')),
       pc.name,
       OBJECT_SCHEMA_NAME(fkc.referenced_object_id, DB_ID(N'dbMaster')),
       OBJECT_NAME(fkc.referenced_object_id, DB_ID(N'dbMaster')),
       rc.name,
       fk.name,
       fk.delete_referential_action_desc
FROM dbWMS.sys.foreign_key_columns fkc
JOIN dbWMS.sys.foreign_keys fk ON fk.object_id=fkc.constraint_object_id
JOIN dbWMS.sys.columns pc ON pc.object_id=fkc.parent_object_id AND pc.column_id=fkc.parent_column_id
JOIN dbMaster.sys.columns rc ON rc.object_id=fkc.referenced_object_id AND rc.column_id=fkc.referenced_column_id
WHERE fkc.referenced_object_id=OBJECT_ID(N'dbMaster.dbo.tblProducts')
ORDER BY ChildSchema, ChildTable, ChildColumn;

/* Count live rows for same-named product reference columns, including no-FK refs. */
CREATE TABLE #Refs
(
    DatabaseName sysname NOT NULL,
    SchemaName sysname NOT NULL,
    TableName sysname NOT NULL,
    ColumnName sysname NOT NULL,
    MatchingRows bigint NULL,
    QueryError nvarchar(2048) NULL
);

DECLARE @Db sysname, @Schema sysname, @Table sysname, @Column sysname, @Sql nvarchar(max);
/* Populate using each database's own catalog to avoid cross-database metadata ambiguity. */
INSERT #Refs(DatabaseName,SchemaName,TableName,ColumnName)
SELECT N'dbMaster',s.name,t.name,c.name
FROM dbMaster.sys.tables t
JOIN dbMaster.sys.schemas s ON s.schema_id=t.schema_id
JOIN dbMaster.sys.columns c ON c.object_id=t.object_id
WHERE c.name IN (N'ProductId',N'FGProductId',N'ComponentProductId',N'SkuId');

INSERT #Refs(DatabaseName,SchemaName,TableName,ColumnName)
SELECT N'dbWMS',s.name,t.name,c.name
FROM dbWMS.sys.tables t
JOIN dbWMS.sys.schemas s ON s.schema_id=t.schema_id
JOIN dbWMS.sys.columns c ON c.object_id=t.object_id
WHERE c.name IN (N'ProductId',N'FGProductId',N'ComponentProductId',N'SkuId');

DECLARE count_cursor CURSOR LOCAL FAST_FORWARD FOR
    SELECT DatabaseName,SchemaName,TableName,ColumnName FROM #Refs;
OPEN count_cursor;
FETCH NEXT FROM count_cursor INTO @Db,@Schema,@Table,@Column;
WHILE @@FETCH_STATUS=0
BEGIN
    SET @Sql=N' UPDATE #Refs SET MatchingRows=(SELECT COUNT_BIG(*) FROM '+QUOTENAME(@Db)+N'.'+QUOTENAME(@Schema)+N'.'+QUOTENAME(@Table)+N' AS x JOIN #SkuIds k ON TRY_CONVERT(int,x.'+QUOTENAME(@Column)+N')=k.ProductId) WHERE DatabaseName=@D AND SchemaName=@S AND TableName=@T AND ColumnName=@C;';
    BEGIN TRY
        EXEC sys.sp_executesql @Sql,N'@D sysname,@S sysname,@T sysname,@C sysname',@Db,@Schema,@Table,@Column;
    END TRY
    BEGIN CATCH
        UPDATE #Refs SET QueryError=ERROR_MESSAGE()
        WHERE DatabaseName=@Db AND SchemaName=@Schema AND TableName=@Table AND ColumnName=@Column;
    END CATCH;
    FETCH NEXT FROM count_cursor INTO @Db,@Schema,@Table,@Column;
END;
CLOSE count_cursor;
DEALLOCATE count_cursor;

SELECT DatabaseName,SchemaName,TableName,ColumnName,MatchingRows,QueryError
FROM #Refs
WHERE ISNULL(MatchingRows,0)>0 OR QueryError IS NOT NULL
ORDER BY DatabaseName,SchemaName,TableName,ColumnName;

/* JSON/text snapshots cannot be found by the column scan; inspect these known tables too. */
SELECT N'dbMaster' AS DatabaseName, s.name AS SchemaName, t.name AS TableName
FROM dbMaster.sys.tables t
JOIN dbMaster.sys.schemas s ON s.schema_id=t.schema_id
WHERE t.name LIKE N'%Audit%' OR t.name LIKE N'%Backup%' OR t.name LIKE N'%Import%'
UNION ALL
SELECT N'dbWMS',s.name,t.name
FROM dbWMS.sys.tables t
JOIN dbWMS.sys.schemas s ON s.schema_id=t.schema_id
WHERE t.name LIKE N'%Audit%' OR t.name LIKE N'%Backup%' OR t.name LIKE N'%Import%'
ORDER BY DatabaseName,SchemaName,TableName;

IF @Execute=0
BEGIN
    PRINT N'PREVIEW ONLY: no rows were changed. To delete this SKU, set @Execute=1 and @Confirmation to DELETE:<ProductCode>.';
    RETURN;
END;

IF @Confirmation<>N'DELETE:'+@ProductCode
    THROW 51000, N'Confirmation does not match. Set @Confirmation to DELETE:<ProductCode>.', 1;

BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @LockResult int;
    EXEC @LockResult=sys.sp_getapplock @Resource=N'WHStock_DeleteSingleSKU',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
    IF @LockResult<0 THROW 51000,N'Could not obtain SKU delete lock.',1;

    /* The FG lot pick detail is keyed by PickId rather than ProductId. */
    IF OBJECT_ID(N'dbWMS.dbo.FGLotPickLines',N'U') IS NOT NULL
       AND OBJECT_ID(N'dbWMS.dbo.PickOperations',N'U') IS NOT NULL
       EXEC sys.sp_executesql N'DELETE lot FROM dbWMS.dbo.FGLotPickLines lot JOIN dbWMS.dbo.PickOperations p ON p.PickId=lot.PickId WHERE p.ProductId=@P;',N'@P int',@ProductId;

    /* Delete only rows tied directly to this ProductId. FK blockers abort and roll back the whole operation. */
    DECLARE delete_cursor CURSOR LOCAL FAST_FORWARD FOR
        SELECT DatabaseName,SchemaName,TableName,ColumnName
        FROM #Refs
        WHERE TableName<>N'tblProducts'
          AND ColumnName IN (N'ProductId',N'FGProductId',N'ComponentProductId',N'SkuId')
        ORDER BY CASE
            WHEN TableName IN (N'tblBOMLines',N'ProductPackStatusAudit',N'ProductPackEditAudit',N'ProductSevenElevenAudit',N'ProductClinicAudit') THEN 0
            WHEN TableName IN (N'tblBOMHeaders',N'tblCustomerProducts',N'tblSupplierProducts',N'tblManufacturerProducts',N'tblTransportProducts') THEN 1
            ELSE 2 END,
            DatabaseName,TableName;
    OPEN delete_cursor;
    FETCH NEXT FROM delete_cursor INTO @Db,@Schema,@Table,@Column;
    WHILE @@FETCH_STATUS=0
    BEGIN
        SET @Sql=N'DELETE x FROM '+QUOTENAME(@Db)+N'.'+QUOTENAME(@Schema)+N'.'+QUOTENAME(@Table)+N' x WHERE TRY_CONVERT(int,x.'+QUOTENAME(@Column)+N')=@P;';
        EXEC sys.sp_executesql @Sql,N'@P int',@ProductId;
        FETCH NEXT FROM delete_cursor INTO @Db,@Schema,@Table,@Column;
    END;
    CLOSE delete_cursor;
    DEALLOCATE delete_cursor;

    DELETE FROM dbMaster.dbo.tblProducts WHERE ProductId=@ProductId AND ProductCode=@ProductCode;
    IF @@ROWCOUNT<>1 THROW 51000,N'Product master row was not deleted exactly once.',1;

    IF EXISTS(SELECT 1 FROM dbMaster.dbo.tblProducts WHERE ProductCode=@ProductCode)
        THROW 51000,N'SKU still exists in the product master. Transaction will roll back.',1;

    COMMIT;
    SELECT @ProductCode AS DeletedProductCode,N'Deleted' AS Result;
END TRY
BEGIN CATCH
    IF CURSOR_STATUS('local','delete_cursor')>=0 CLOSE delete_cursor;
    IF CURSOR_STATUS('local','delete_cursor')>-3 DEALLOCATE delete_cursor;
    IF @@TRANCOUNT>0 ROLLBACK;
    THROW;
END CATCH;
