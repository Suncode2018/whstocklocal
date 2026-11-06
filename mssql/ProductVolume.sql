USE dbMaster;
GO
/* Dimensions are measured in cm per product UOM; UnitVolumeCm3 is calculated as W*L*H. */
IF COL_LENGTH('dbo.T999000093', 'UnitVolumeCm3') IS NULL
  ALTER TABLE dbo.T999000093 ADD UnitVolumeCm3 DECIMAL(18,3) NULL;
GO

IF COL_LENGTH('dbo.T999000093', 'UnitWidthCm') IS NULL
  ALTER TABLE dbo.T999000093 ADD UnitWidthCm DECIMAL(18,3) NULL;
GO

IF COL_LENGTH('dbo.T999000093', 'UnitLengthCm') IS NULL
  ALTER TABLE dbo.T999000093 ADD UnitLengthCm DECIMAL(18,3) NULL;
GO

IF COL_LENGTH('dbo.T999000093', 'UnitHeightCm') IS NULL
  ALTER TABLE dbo.T999000093 ADD UnitHeightCm DECIMAL(18,3) NULL;
GO

IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE parent_object_id = OBJECT_ID('dbo.T999000093') AND name = 'CK_T999000093_UnitDimensions')
  ALTER TABLE dbo.T999000093 ADD CONSTRAINT CK_T999000093_UnitDimensions CHECK (
    (UnitWidthCm IS NULL AND UnitLengthCm IS NULL AND UnitHeightCm IS NULL)
    OR (UnitWidthCm IS NOT NULL AND UnitLengthCm IS NOT NULL AND UnitHeightCm IS NOT NULL
      AND UnitWidthCm > 0 AND UnitLengthCm > 0 AND UnitHeightCm > 0)
  );
GO
