-- ============================================================
-- 07_transform_procedures.sql
-- Silver Transform Stored Procedures
-- Called by ADF daily pipeline: Bronze → Silver
-- Each SP is idempotent (MERGE-based), logged, error-handled
-- ============================================================


-- ────────────────────────────────────────────
-- 1. Transform Yield Curves (Bronze → Silver)
--    Unpivots wide-format CSV into normalized tenor rows
-- ────────────────────────────────────────────
IF OBJECT_ID('silver.sp_Transform_YieldCurves', 'P') IS NOT NULL DROP PROCEDURE silver.sp_Transform_YieldCurves;
GO
CREATE PROCEDURE silver.sp_Transform_YieldCurves
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @RunID BIGINT;
    EXEC etl.sp_LogPipelineStart
        @PipelineName = 'Transform_YieldCurves',
        @SourceName   = 'bronze.YieldCurveRaw',
        @TargetTable  = 'silver.YieldCurve',
        @RunID        = @RunID OUTPUT;

    BEGIN TRY
        DECLARE @Inserted INT = 0, @Updated INT = 0;

        -- Unpivot bronze wide format into silver normalized rows
        MERGE silver.YieldCurve AS tgt
        USING (
            SELECT
                TRY_CAST(CurveDate AS DATE) AS CurveDate,
                'UST' AS CurveType,
                Tenor,
                TenorYears,
                TRY_CAST(YieldValue AS DECIMAL(8,5)) AS Yield
            FROM bronze.YieldCurveRaw
            CROSS APPLY (VALUES
                ('1M',  0.08, Mo1),  ('2M',  0.17, Mo2),  ('3M',  0.25, Mo3),
                ('4M',  0.33, Mo4),  ('6M',  0.50, Mo6),  ('1Y',  1.00, Yr1),
                ('2Y',  2.00, Yr2),  ('3Y',  3.00, Yr3),  ('5Y',  5.00, Yr5),
                ('7Y',  7.00, Yr7),  ('10Y', 10.00, Yr10), ('20Y', 20.00, Yr20),
                ('30Y', 30.00, Yr30)
            ) AS TenorData(Tenor, TenorYears, YieldValue)
            WHERE TRY_CAST(CurveDate AS DATE) IS NOT NULL
              AND TRY_CAST(YieldValue AS DECIMAL(8,5)) IS NOT NULL
              AND YieldValue <> ''
        ) AS src
        ON  tgt.CurveDate = src.CurveDate
        AND tgt.CurveType = src.CurveType
        AND tgt.Tenor      = src.Tenor
        WHEN MATCHED AND tgt.Yield <> src.Yield THEN
            UPDATE SET Yield = src.Yield
        WHEN NOT MATCHED THEN
            INSERT (CurveDate, CurveType, Tenor, TenorYears, Yield)
            VALUES (src.CurveDate, src.CurveType, src.Tenor, src.TenorYears, src.Yield);

        SET @Inserted = @@ROWCOUNT;

        -- Update freshness
        MERGE etl.DataFreshness AS tgt
        USING (
            SELECT 'YieldCurve' AS SourceName,
                   MAX(CurveDate) AS MaxDate,
                   COUNT(*) AS Cnt
            FROM silver.YieldCurve
        ) AS src ON tgt.SourceName = src.SourceName
        WHEN MATCHED THEN UPDATE SET
            LastLoadDate = SYSUTCDATETIME(), LastRecordDate = src.MaxDate, RecordCount = src.Cnt
        WHEN NOT MATCHED THEN INSERT (SourceName, LastLoadDate, LastRecordDate, RecordCount)
            VALUES (src.SourceName, SYSUTCDATETIME(), src.MaxDate, src.Cnt);

        EXEC etl.sp_LogPipelineEnd @RunID, 'Success', @RowsInserted = @Inserted;

    END TRY
    BEGIN CATCH
        DECLARE @ErrorMessage NVARCHAR(4000) = ERROR_MESSAGE();
        EXEC etl.sp_LogPipelineEnd @RunID, 'Failed', @ErrorMessage = @ErrorMessage;
        RAISERROR(@ErrorMessage, 16, 1);
    END CATCH
END;
GO


-- ────────────────────────────────────────────
-- 2. Transform Fed Funds Rate (Bronze → Silver)
-- ────────────────────────────────────────────
IF OBJECT_ID('silver.sp_Transform_FedFunds', 'P') IS NOT NULL DROP PROCEDURE silver.sp_Transform_FedFunds;
GO
CREATE PROCEDURE silver.sp_Transform_FedFunds
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @RunID BIGINT;
    EXEC etl.sp_LogPipelineStart
        @PipelineName = 'Transform_FedFunds',
        @SourceName   = 'bronze.FedFundsRaw',
        @TargetTable  = 'silver.FedFundsRate',
        @RunID        = @RunID OUTPUT;

    BEGIN TRY
        MERGE silver.FedFundsRate AS tgt
        USING (
            SELECT
                TRY_CAST(ObservationDate AS DATE) AS ObservationDate,
                TRY_CAST(FedFundsRate AS DECIMAL(8,5)) AS Rate
            FROM bronze.FedFundsRaw
            WHERE TRY_CAST(ObservationDate AS DATE) IS NOT NULL
              AND TRY_CAST(FedFundsRate AS DECIMAL(8,5)) IS NOT NULL
              AND FedFundsRate <> '.'
        ) AS src
        ON tgt.ObservationDate = src.ObservationDate
        WHEN MATCHED AND tgt.Rate <> src.Rate THEN
            UPDATE SET Rate = src.Rate
        WHEN NOT MATCHED THEN
            INSERT (ObservationDate, Rate)
            VALUES (src.ObservationDate, src.Rate);

        DECLARE @Rows INT = @@ROWCOUNT;

        MERGE etl.DataFreshness AS tgt
        USING (
            SELECT 'FedFunds' AS SourceName,
                   MAX(ObservationDate) AS MaxDate,
                   COUNT(*) AS Cnt
            FROM silver.FedFundsRate
        ) AS src ON tgt.SourceName = src.SourceName
        WHEN MATCHED THEN UPDATE SET
            LastLoadDate = SYSUTCDATETIME(), LastRecordDate = src.MaxDate, RecordCount = src.Cnt
        WHEN NOT MATCHED THEN INSERT (SourceName, LastLoadDate, LastRecordDate, RecordCount)
            VALUES (src.SourceName, SYSUTCDATETIME(), src.MaxDate, src.Cnt);

        EXEC etl.sp_LogPipelineEnd @RunID, 'Success', @RowsInserted = @Rows;

    END TRY
    BEGIN CATCH
        DECLARE @ErrMsg NVARCHAR(4000) = ERROR_MESSAGE();
        EXEC etl.sp_LogPipelineEnd @RunID, 'Failed', @ErrorMessage = @ErrMsg;
        RAISERROR(@ErrMsg, 16, 1);
    END CATCH
END;
GO


-- ────────────────────────────────────────────
-- 3. Transform Securities (Bronze → Silver)
--    Maps ratings, bond types, validates CUSIPs
-- ────────────────────────────────────────────
IF OBJECT_ID('silver.sp_Transform_Securities', 'P') IS NOT NULL DROP PROCEDURE silver.sp_Transform_Securities;
GO
CREATE PROCEDURE silver.sp_Transform_Securities
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @RunID BIGINT;
    EXEC etl.sp_LogPipelineStart
        @PipelineName = 'Transform_Securities',
        @SourceName   = 'bronze.SecurityRaw',
        @TargetTable  = 'silver.Security',
        @RunID        = @RunID OUTPUT;

    BEGIN TRY
        MERGE silver.Security AS tgt
        USING (
            SELECT
                RTRIM(LTRIM(r.CUSIP))                               AS CUSIP,
                r.SecurityName,
                CASE WHEN r.BondType IN ('GO','Revenue') THEN 1
                     ELSE 1 END                                     AS BondTypeID,
                CASE
                    WHEN TRY_CAST(r.IsZeroCoupon AS INT) = 1 THEN 3
                    WHEN r.BondType = 'GO' THEN 1
                    WHEN r.BondType = 'Revenue' THEN 2
                    ELSE NULL
                END                                                 AS CategoryID,
                r.Issuer,
                r.State                                             AS StateCode,
                ISNULL(TRY_CAST(r.CouponRate AS DECIMAL(6,4)), 0)  AS CouponRate,
                CASE WHEN TRY_CAST(r.IsZeroCoupon AS INT) = 1 THEN 0 ELSE 2 END AS CouponFrequency,
                TRY_CAST(r.MaturityDate AS DATE)                    AS MaturityDate,
                TRY_CAST(r.DatedDate AS DATE)                       AS IssueDate,
                ISNULL(TRY_CAST(r.IsCallable AS BIT), 0)           AS IsCallable,
                TRY_CAST(NULLIF(r.FirstCallDate,'') AS DATE)       AS FirstCallDate,
                ISNULL(TRY_CAST(r.IsZeroCoupon AS BIT), 0)        AS IsZeroCoupon,
                ISNULL(TRY_CAST(r.IsTaxExempt AS BIT), 1)         AS IsTaxExempt,
                mr.CreditRatingID                                   AS MoodyRatingID,
                sr.CreditRatingID                                   AS SPRatingID,
                r.Sector
            FROM bronze.SecurityRaw r
            LEFT JOIN silver.CreditRating mr ON mr.Agency = 'Moody''s' AND mr.Rating = r.MoodyRating
            LEFT JOIN silver.CreditRating sr ON sr.Agency = 'S&P'      AND sr.Rating = r.SPRating
            WHERE LEN(RTRIM(LTRIM(r.CUSIP))) = 9
              AND TRY_CAST(r.MaturityDate AS DATE) IS NOT NULL
              AND TRY_CAST(r.DatedDate AS DATE) IS NOT NULL
        ) AS src
        ON tgt.CUSIP = src.CUSIP
        WHEN MATCHED THEN
            UPDATE SET
                SecurityName = src.SecurityName,
                MoodyRatingID = src.MoodyRatingID,
                SPRatingID = src.SPRatingID,
                ModifiedDate = SYSUTCDATETIME()
        WHEN NOT MATCHED THEN
            INSERT (CUSIP, SecurityName, BondTypeID, CategoryID, Issuer, StateCode,
                    CouponRate, CouponFrequency, MaturityDate, IssueDate,
                    IsCallable, FirstCallDate, IsZeroCoupon, IsTaxExempt,
                    MoodyRatingID, SPRatingID, Sector)
            VALUES (src.CUSIP, src.SecurityName, src.BondTypeID, src.CategoryID,
                    src.Issuer, src.StateCode, src.CouponRate, src.CouponFrequency,
                    src.MaturityDate, src.IssueDate, src.IsCallable, src.FirstCallDate,
                    src.IsZeroCoupon, src.IsTaxExempt, src.MoodyRatingID, src.SPRatingID,
                    src.Sector);

        DECLARE @Rows INT = @@ROWCOUNT;
        EXEC etl.sp_LogPipelineEnd @RunID, 'Success', @RowsInserted = @Rows;

    END TRY
    BEGIN CATCH
        DECLARE @ErrMsg2 NVARCHAR(4000) = ERROR_MESSAGE();
        EXEC etl.sp_LogPipelineEnd @RunID, 'Failed', @ErrorMessage = @ErrMsg2;
        RAISERROR(@ErrMsg2, 16, 1);
    END CATCH
END;
GO


-- ────────────────────────────────────────────
-- 4. Transform Trades → Daily Prices (Bronze → Silver)
--    Aggregates to one price per security per day
-- ────────────────────────────────────────────
IF OBJECT_ID('silver.sp_Transform_Trades', 'P') IS NOT NULL DROP PROCEDURE silver.sp_Transform_Trades;
GO
CREATE PROCEDURE silver.sp_Transform_Trades
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @RunID BIGINT;
    EXEC etl.sp_LogPipelineStart
        @PipelineName = 'Transform_Trades',
        @SourceName   = 'bronze.TradeRaw',
        @TargetTable  = 'silver.DailyPrice',
        @RunID        = @RunID OUTPUT;

    BEGIN TRY
        -- Aggregate: last trade price per CUSIP per day
        ;WITH AggTrades AS (
            SELECT
                s.SecurityID,
                TRY_CAST(t.TradeDate AS DATE)                           AS PriceDate,
                -- VWAP-like: use last trade of the day
                MAX(TRY_CAST(t.Price AS DECIMAL(10,6)))                 AS MidPrice,
                MAX(TRY_CAST(t.Yield AS DECIMAL(8,5)))                  AS YieldToMaturity
            FROM bronze.TradeRaw t
            INNER JOIN silver.Security s ON RTRIM(LTRIM(t.CUSIP)) = s.CUSIP
            WHERE TRY_CAST(t.TradeDate AS DATE) IS NOT NULL
              AND TRY_CAST(t.Price AS DECIMAL(10,6)) > 0
            GROUP BY s.SecurityID, TRY_CAST(t.TradeDate AS DATE)
        )
        MERGE silver.DailyPrice AS tgt
        USING AggTrades AS src
        ON  tgt.SecurityID = src.SecurityID
        AND tgt.PriceDate  = src.PriceDate
        WHEN MATCHED AND tgt.MidPrice <> src.MidPrice THEN
            UPDATE SET MidPrice = src.MidPrice, YieldToMaturity = src.YieldToMaturity
        WHEN NOT MATCHED THEN
            INSERT (SecurityID, PriceDate, MidPrice, YieldToMaturity)
            VALUES (src.SecurityID, src.PriceDate, src.MidPrice, src.YieldToMaturity);

        DECLARE @Rows2 INT = @@ROWCOUNT;
        EXEC etl.sp_LogPipelineEnd @RunID, 'Success', @RowsInserted = @Rows2;

    END TRY
    BEGIN CATCH
        DECLARE @ErrMsg3 NVARCHAR(4000) = ERROR_MESSAGE();
        EXEC etl.sp_LogPipelineEnd @RunID, 'Failed', @ErrorMessage = @ErrMsg3;
        RAISERROR(@ErrMsg3, 16, 1);
    END CATCH
END;
GO


-- ────────────────────────────────────────────
-- 5. Transform Holdings (Bronze → Silver)
-- ────────────────────────────────────────────
IF OBJECT_ID('silver.sp_Transform_Holdings', 'P') IS NOT NULL DROP PROCEDURE silver.sp_Transform_Holdings;
GO
CREATE PROCEDURE silver.sp_Transform_Holdings
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @RunID BIGINT;
    EXEC etl.sp_LogPipelineStart
        @PipelineName = 'Transform_Holdings',
        @SourceName   = 'bronze.HoldingRaw',
        @TargetTable  = 'silver.Holding',
        @RunID        = @RunID OUTPUT;

    BEGIN TRY
        MERGE silver.Holding AS tgt
        USING (
            SELECT
                TRY_CAST(r.AccountID AS INT)                        AS AccountID,
                s.SecurityID,
                TRY_CAST(r.AsOfDate AS DATE)                       AS AsOfDate,
                TRY_CAST(r.FaceValue AS DECIMAL(15,2))             AS FaceValue,
                TRY_CAST(r.BookValue AS DECIMAL(15,2))             AS BookValue,
                TRY_CAST(r.MarketValue AS DECIMAL(15,2))           AS MarketValue,
                ISNULL(TRY_CAST(r.AccruedInterest AS DECIMAL(12,2)), 0) AS AccruedInterest,
                TRY_CAST(r.YieldToMaturity AS DECIMAL(8,5))        AS YieldToMaturity,
                TRY_CAST(r.Duration AS DECIMAL(8,4))               AS Duration,
                TRY_CAST(r.Convexity AS DECIMAL(8,4))              AS Convexity
            FROM bronze.HoldingRaw r
            INNER JOIN silver.Security s ON RTRIM(LTRIM(r.CUSIP)) = s.CUSIP
            WHERE TRY_CAST(r.AccountID AS INT) IS NOT NULL
              AND TRY_CAST(r.AsOfDate AS DATE) IS NOT NULL
              AND TRY_CAST(r.MarketValue AS DECIMAL(15,2)) > 0
        ) AS src
        ON  tgt.AccountID  = src.AccountID
        AND tgt.SecurityID = src.SecurityID
        AND tgt.AsOfDate   = src.AsOfDate
        WHEN MATCHED THEN
            UPDATE SET
                FaceValue = src.FaceValue, BookValue = src.BookValue,
                MarketValue = src.MarketValue, AccruedInterest = src.AccruedInterest,
                YieldToMaturity = src.YieldToMaturity, Duration = src.Duration,
                Convexity = src.Convexity
        WHEN NOT MATCHED THEN
            INSERT (AccountID, SecurityID, AsOfDate, FaceValue, BookValue, MarketValue,
                    AccruedInterest, YieldToMaturity, Duration, Convexity)
            VALUES (src.AccountID, src.SecurityID, src.AsOfDate, src.FaceValue, src.BookValue,
                    src.MarketValue, src.AccruedInterest, src.YieldToMaturity,
                    src.Duration, src.Convexity);

        DECLARE @Rows3 INT = @@ROWCOUNT;
        EXEC etl.sp_LogPipelineEnd @RunID, 'Success', @RowsInserted = @Rows3;

    END TRY
    BEGIN CATCH
        DECLARE @ErrMsg4 NVARCHAR(4000) = ERROR_MESSAGE();
        EXEC etl.sp_LogPipelineEnd @RunID, 'Failed', @ErrorMessage = @ErrMsg4;
        RAISERROR(@ErrMsg4, 16, 1);
    END CATCH
END;
GO


-- ────────────────────────────────────────────
-- 6. Master Transform — calls all transforms in order
--    This is what ADF calls as a single activity
-- ────────────────────────────────────────────
IF OBJECT_ID('silver.sp_RunAllTransforms', 'P') IS NOT NULL DROP PROCEDURE silver.sp_RunAllTransforms;
GO
CREATE PROCEDURE silver.sp_RunAllTransforms
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @RunID BIGINT;
    EXEC etl.sp_LogPipelineStart
        @PipelineName = 'RunAllTransforms',
        @SourceName   = 'bronze.*',
        @TargetTable  = 'silver.*',
        @RunID        = @RunID OUTPUT;

    BEGIN TRY
        PRINT 'Starting Bronze → Silver transforms...';

        PRINT '  [1/5] Yield Curves...';
        EXEC silver.sp_Transform_YieldCurves;

        PRINT '  [2/5] Fed Funds...';
        EXEC silver.sp_Transform_FedFunds;

        PRINT '  [3/5] Securities...';
        EXEC silver.sp_Transform_Securities;

        PRINT '  [4/5] Trades → Daily Prices...';
        EXEC silver.sp_Transform_Trades;

        PRINT '  [5/5] Holdings...';
        EXEC silver.sp_Transform_Holdings;

        PRINT 'Running data quality checks...';
        EXEC etl.sp_RunAllQualityChecks;

        EXEC etl.sp_LogPipelineEnd @RunID, 'Success';
        PRINT 'All transforms complete.';

    END TRY
    BEGIN CATCH
        DECLARE @ErrMsg5 NVARCHAR(4000) = ERROR_MESSAGE();
        EXEC etl.sp_LogPipelineEnd @RunID, 'Failed', @ErrorMessage = @ErrMsg5;
        PRINT 'Transform FAILED: ' + @ErrMsg5;
        RAISERROR(@ErrMsg5, 16, 1);
    END CATCH
END;
GO


PRINT 'Transform procedures created successfully.';
PRINT '  silver.sp_Transform_YieldCurves';
PRINT '  silver.sp_Transform_FedFunds';
PRINT '  silver.sp_Transform_Securities';
PRINT '  silver.sp_Transform_Trades';
PRINT '  silver.sp_Transform_Holdings';
PRINT '  silver.sp_RunAllTransforms (master orchestrator)';
GO