-- ============================================================
-- 06_etl_framework.sql — ETL Logging & Data Quality Checks
-- Called by ADF pipeline and by manual validation
-- ============================================================

-- ────────────────────────────────────────────
-- ETL Logging Procedures
-- ────────────────────────────────────────────

IF OBJECT_ID('etl.sp_LogPipelineStart', 'P') IS NOT NULL DROP PROCEDURE etl.sp_LogPipelineStart;
GO
CREATE PROCEDURE etl.sp_LogPipelineStart
    @PipelineName  VARCHAR(100),
    @SourceName    VARCHAR(200) = NULL,
    @TargetTable   VARCHAR(200) = NULL,
    @RunID         BIGINT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO etl.PipelineRun (PipelineName, RunStatus, SourceName, TargetTable)
    VALUES (@PipelineName, 'Running', @SourceName, @TargetTable);

    SET @RunID = SCOPE_IDENTITY();
END;
GO


IF OBJECT_ID('etl.sp_LogPipelineEnd', 'P') IS NOT NULL DROP PROCEDURE etl.sp_LogPipelineEnd;
GO
CREATE PROCEDURE etl.sp_LogPipelineEnd
    @RunID          BIGINT,
    @RunStatus      VARCHAR(20) = 'Success',
    @RowsProcessed  INT = NULL,
    @RowsInserted   INT = NULL,
    @RowsUpdated    INT = NULL,
    @RowsRejected   INT = NULL,
    @ErrorMessage   NVARCHAR(4000) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE etl.PipelineRun
    SET RunStatus      = @RunStatus,
        EndTime        = SYSUTCDATETIME(),
        RowsProcessed  = @RowsProcessed,
        RowsInserted   = @RowsInserted,
        RowsUpdated    = @RowsUpdated,
        RowsRejected   = @RowsRejected,
        ErrorMessage   = @ErrorMessage
    WHERE RunID = @RunID;
END;
GO


-- ────────────────────────────────────────────
-- Data Quality Check Procedure
-- ────────────────────────────────────────────

IF OBJECT_ID('etl.sp_RunAllQualityChecks', 'P') IS NOT NULL DROP PROCEDURE etl.sp_RunAllQualityChecks;
GO
CREATE PROCEDURE etl.sp_RunAllQualityChecks
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Failed INT;

    -- 1. Completeness: Silver tables not empty
    DECLARE @Tables TABLE (TableName VARCHAR(200));
    INSERT @Tables VALUES
        ('silver.Client'),('silver.Account'),('silver.Security'),
        ('silver.YieldCurve'),('silver.Holding'),('silver.DailyPrice');

    DECLARE @tbl VARCHAR(200);
    DECLARE @sql NVARCHAR(500);
    DECLARE @cnt INT;

    DECLARE tbl_cursor CURSOR FOR SELECT TableName FROM @Tables;
    OPEN tbl_cursor;
    FETCH NEXT FROM tbl_cursor INTO @tbl;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @sql = N'SELECT @c = COUNT(*) FROM ' + @tbl;
        EXEC sp_executesql @sql, N'@c INT OUTPUT', @c = @cnt OUTPUT;

        INSERT INTO etl.DataQualityLog (CheckName, CheckType, TargetTable, Passed, FailedRows, Details)
        VALUES (
            'Table not empty',
            'Completeness',
            @tbl,
            CASE WHEN @cnt > 0 THEN 1 ELSE 0 END,
            CASE WHEN @cnt = 0 THEN 1 ELSE 0 END,
            CAST(@cnt AS VARCHAR) + ' rows'
        );

        FETCH NEXT FROM tbl_cursor INTO @tbl;
    END
    CLOSE tbl_cursor;
    DEALLOCATE tbl_cursor;

    -- 2. Validity: No negative prices
    SELECT @Failed = COUNT(*) FROM silver.DailyPrice WHERE MidPrice <= 0;
    INSERT INTO etl.DataQualityLog (CheckName, CheckType, TargetTable, Passed, FailedRows, Details)
    VALUES ('No negative prices', 'Validity', 'silver.DailyPrice',
            CASE WHEN @Failed = 0 THEN 1 ELSE 0 END, @Failed,
            CASE WHEN @Failed = 0 THEN 'All prices positive' ELSE CAST(@Failed AS VARCHAR) + ' invalid prices' END);

    -- 3. Validity: CUSIP length = 9
    SELECT @Failed = COUNT(*) FROM silver.Security WHERE LEN(CUSIP) <> 9;
    INSERT INTO etl.DataQualityLog (CheckName, CheckType, TargetTable, Passed, FailedRows, Details)
    VALUES ('CUSIP length valid', 'Validity', 'silver.Security',
            CASE WHEN @Failed = 0 THEN 1 ELSE 0 END, @Failed,
            CASE WHEN @Failed = 0 THEN 'All CUSIPs 9 chars' ELSE CAST(@Failed AS VARCHAR) + ' invalid CUSIPs' END);

    -- 4. Uniqueness: No duplicate holdings per snapshot
    SELECT @Failed = COUNT(*) FROM (
        SELECT AccountID, SecurityID, AsOfDate, COUNT(*) AS cnt
        FROM silver.Holding
        GROUP BY AccountID, SecurityID, AsOfDate
        HAVING COUNT(*) > 1
    ) dupes;
    INSERT INTO etl.DataQualityLog (CheckName, CheckType, TargetTable, Passed, FailedRows, Details)
    VALUES ('No duplicate holdings', 'Uniqueness', 'silver.Holding',
            CASE WHEN @Failed = 0 THEN 1 ELSE 0 END, @Failed,
            CASE WHEN @Failed = 0 THEN 'No duplicates' ELSE CAST(@Failed AS VARCHAR) + ' duplicate snapshots' END);

    -- 5. Consistency: Holdings reference valid securities
    SELECT @Failed = COUNT(*) FROM silver.Holding h
    WHERE NOT EXISTS (SELECT 1 FROM silver.Security s WHERE s.SecurityID = h.SecurityID);
    INSERT INTO etl.DataQualityLog (CheckName, CheckType, TargetTable, Passed, FailedRows, Details)
    VALUES ('Holdings reference valid securities', 'Consistency', 'silver.Holding',
            CASE WHEN @Failed = 0 THEN 1 ELSE 0 END, @Failed,
            CASE WHEN @Failed = 0 THEN 'All FKs valid' ELSE CAST(@Failed AS VARCHAR) + ' orphaned holdings' END);

    -- 6. Freshness: Yield curve data within last 7 days
    DECLARE @MaxCurveDate DATE;
    SELECT @MaxCurveDate = MAX(CurveDate) FROM silver.YieldCurve;
    DECLARE @DaysOld INT = DATEDIFF(DAY, @MaxCurveDate, GETDATE());

    INSERT INTO etl.DataQualityLog (CheckName, CheckType, TargetTable, Passed, FailedRows, Details)
    VALUES ('Yield curve freshness', 'Freshness', 'silver.YieldCurve',
            CASE WHEN @DaysOld <= 7 THEN 1 ELSE 0 END, @DaysOld,
            'Latest curve: ' + CAST(@MaxCurveDate AS VARCHAR) + ' (' + CAST(@DaysOld AS VARCHAR) + ' days old)');

    -- Update freshness tracking
    MERGE etl.DataFreshness AS tgt
    USING (SELECT 'YieldCurve' AS SourceName) AS src ON tgt.SourceName = src.SourceName
    WHEN MATCHED THEN UPDATE SET LastLoadDate = SYSUTCDATETIME(), LastRecordDate = @MaxCurveDate
    WHEN NOT MATCHED THEN INSERT (SourceName, LastLoadDate, LastRecordDate) VALUES ('YieldCurve', SYSUTCDATETIME(), @MaxCurveDate);

    -- Print summary
    DECLARE @Passed INT, @TotalChecks INT;
    SELECT @TotalChecks = COUNT(*), @Passed = SUM(CAST(Passed AS INT))
    FROM etl.DataQualityLog
    WHERE CheckTime >= DATEADD(MINUTE, -1, SYSUTCDATETIME());

    PRINT 'Data quality checks complete: ' + CAST(@Passed AS VARCHAR) + '/' + CAST(@TotalChecks AS VARCHAR) + ' passed';
END;
GO


PRINT 'ETL framework created successfully.';
PRINT '  etl.sp_LogPipelineStart';
PRINT '  etl.sp_LogPipelineEnd';
PRINT '  etl.sp_RunAllQualityChecks';
GO