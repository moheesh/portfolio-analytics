-- ============================================================
-- 04_stored_procedures.sql — Gold Layer Stored Procedures
-- Production-grade: TRY/CATCH, input validation, ETL logging
-- ============================================================


-- ────────────────────────────────────────────
-- 1. sp_PortfolioRisk
--    Duration contribution, DV01, convexity by position
--    Demonstrates: CTEs, window functions, parameterized
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.sp_PortfolioRisk', 'P') IS NOT NULL DROP PROCEDURE gold.sp_PortfolioRisk;
GO
CREATE PROCEDURE gold.sp_PortfolioRisk
    @AccountID INT = NULL,       -- NULL = all accounts
    @AsOfDate  DATE = NULL       -- NULL = latest date
AS
BEGIN
    SET NOCOUNT ON;

    BEGIN TRY
        -- Default to latest date
        IF @AsOfDate IS NULL
            SELECT @AsOfDate = MAX(AsOfDate) FROM silver.Holding;

        -- Validate
        IF @AccountID IS NOT NULL AND NOT EXISTS (SELECT 1 FROM silver.Account WHERE AccountID = @AccountID)
        BEGIN
            RAISERROR('Account %d not found.', 16, 1, @AccountID);
            RETURN;
        END;

        WITH PositionRisk AS (
            SELECT
                h.AccountID,
                a.AccountName,
                s.CUSIP,
                s.SecurityName,
                s.Issuer,
                s.CouponRate,
                s.MaturityDate,
                h.FaceValue,
                h.MarketValue,
                h.Duration,
                h.Convexity,
                h.YieldToMaturity,
                -- DV01: dollar change for 1 basis point yield move
                -- DV01 = MarketValue * Duration * 0.0001
                ROUND(h.MarketValue * h.Duration * 0.0001, 2)      AS DV01,
                -- Duration contribution = (MV / Total MV) * Duration
                h.Duration * h.MarketValue                          AS DurationMV
            FROM silver.Holding h
            INNER JOIN silver.Security s ON h.SecurityID = s.SecurityID
            INNER JOIN silver.Account a ON h.AccountID = a.AccountID
            WHERE h.AsOfDate = @AsOfDate
              AND (@AccountID IS NULL OR h.AccountID = @AccountID)
        ),
        AccountTotals AS (
            SELECT
                AccountID,
                SUM(MarketValue)    AS TotalMV,
                SUM(DV01)           AS TotalDV01
            FROM PositionRisk
            GROUP BY AccountID
        )
        SELECT
            p.AccountID,
            p.AccountName,
            p.CUSIP,
            p.SecurityName,
            p.Issuer,
            p.CouponRate,
            p.MaturityDate,
            p.FaceValue,
            p.MarketValue,
            p.Duration,
            p.Convexity,
            p.YieldToMaturity,
            p.DV01,
            -- Duration contribution to portfolio
            ROUND(
                CASE WHEN t.TotalMV > 0
                    THEN p.DurationMV / t.TotalMV
                    ELSE 0
                END, 4
            )                                                       AS DurationContribution,
            -- Percentage of portfolio
            ROUND(
                CASE WHEN t.TotalMV > 0
                    THEN p.MarketValue / t.TotalMV * 100
                    ELSE 0
                END, 2
            )                                                       AS PctOfPortfolio,
            -- Rank by risk contribution (highest DV01 first)
            ROW_NUMBER() OVER (
                PARTITION BY p.AccountID
                ORDER BY p.DV01 DESC
            )                                                       AS RiskRank,
            t.TotalMV                                               AS AccountTotalMV,
            t.TotalDV01                                             AS AccountTotalDV01
        FROM PositionRisk p
        INNER JOIN AccountTotals t ON p.AccountID = t.AccountID
        ORDER BY p.AccountID, p.DV01 DESC;

    END TRY
    BEGIN CATCH
        DECLARE @ErrMsg NVARCHAR(4000) = ERROR_MESSAGE();
        DECLARE @ErrSev INT = ERROR_SEVERITY();
        DECLARE @ErrState INT = ERROR_STATE();
        RAISERROR(@ErrMsg, @ErrSev, @ErrState);
    END CATCH
END;
GO


-- ────────────────────────────────────────────
-- 2. sp_IncomeProjection
--    Project coupon income for the next 12 months
--    Demonstrates: recursive CTE, date math
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.sp_IncomeProjection', 'P') IS NOT NULL DROP PROCEDURE gold.sp_IncomeProjection;
GO
CREATE PROCEDURE gold.sp_IncomeProjection
    @AccountID INT = NULL,
    @Months    INT = 12
AS
BEGIN
    SET NOCOUNT ON;

    BEGIN TRY
        DECLARE @Today DATE = GETDATE();
        DECLARE @EndDate DATE = DATEADD(MONTH, @Months, @Today);
        DECLARE @LatestDate DATE;
        SELECT @LatestDate = MAX(AsOfDate) FROM silver.Holding;

        -- Get current holdings with coupon info
        WITH CurrentHoldings AS (
            SELECT
                h.AccountID,
                a.AccountName,
                c.ClientName,
                s.CUSIP,
                s.SecurityName,
                s.CouponRate,
                s.CouponFrequency,
                s.MaturityDate,
                s.IsZeroCoupon,
                s.IsTaxExempt,
                h.FaceValue
            FROM silver.Holding h
            INNER JOIN silver.Security s ON h.SecurityID = s.SecurityID
            INNER JOIN silver.Account a ON h.AccountID = a.AccountID
            INNER JOIN silver.Client c ON a.ClientID = c.ClientID
            WHERE h.AsOfDate = @LatestDate
              AND s.IsZeroCoupon = 0
              AND s.CouponFrequency > 0
              AND s.MaturityDate > @Today
              AND (@AccountID IS NULL OR h.AccountID = @AccountID)
        ),
        -- Generate payment months
        MonthSequence AS (
            SELECT 1 AS MonthNum, DATEADD(MONTH, 1, @Today) AS PaymentMonth
            UNION ALL
            SELECT MonthNum + 1, DATEADD(MONTH, 1, PaymentMonth)
            FROM MonthSequence
            WHERE MonthNum < @Months
        ),
        -- Calculate projected payments
        ProjectedPayments AS (
            SELECT
                ch.AccountID,
                ch.AccountName,
                ch.ClientName,
                ch.CUSIP,
                ch.SecurityName,
                ms.PaymentMonth,
                FORMAT(ms.PaymentMonth, 'yyyy-MM') AS PaymentPeriod,
                ch.FaceValue,
                ch.CouponRate,
                ch.IsTaxExempt,
                -- Semi-annual coupon payment
                ROUND(ch.FaceValue * ch.CouponRate / 100.0 / ch.CouponFrequency, 2) AS ProjectedCoupon
            FROM CurrentHoldings ch
            CROSS JOIN MonthSequence ms
            -- Semi-annual: pay every 6 months; approximate by picking 2 months per year
            WHERE ms.MonthNum % (12 / ch.CouponFrequency) = 0
              AND ms.PaymentMonth <= ch.MaturityDate
        )
        SELECT
            AccountID,
            AccountName,
            ClientName,
            PaymentPeriod,
            COUNT(DISTINCT CUSIP)                                   AS BondsPaying,
            SUM(ProjectedCoupon)                                    AS TotalProjectedIncome,
            SUM(CASE WHEN IsTaxExempt = 1 THEN ProjectedCoupon ELSE 0 END) AS TaxExemptIncome,
            SUM(CASE WHEN IsTaxExempt = 0 THEN ProjectedCoupon ELSE 0 END) AS TaxableIncome,
            -- Running cumulative
            SUM(SUM(ProjectedCoupon)) OVER (
                PARTITION BY AccountID
                ORDER BY PaymentPeriod
                ROWS UNBOUNDED PRECEDING
            )                                                       AS CumulativeIncome
        FROM ProjectedPayments
        GROUP BY AccountID, AccountName, ClientName, PaymentPeriod
        ORDER BY AccountID, PaymentPeriod

        OPTION (MAXRECURSION 100);

    END TRY
    BEGIN CATCH
        DECLARE @ErrMsg2 NVARCHAR(4000) = ERROR_MESSAGE();
        DECLARE @ErrSev2 INT = ERROR_SEVERITY();
        DECLARE @ErrState2 INT = ERROR_STATE();
        RAISERROR(@ErrMsg2, @ErrSev2, @ErrState2);
    END CATCH
END;
GO


-- ────────────────────────────────────────────
-- 3. sp_YieldCurveAnalysis
--    Compare curves over time, calc steepness & muni ratios
--    Demonstrates: PIVOT, LAG, date comparison
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.sp_YieldCurveAnalysis', 'P') IS NOT NULL DROP PROCEDURE gold.sp_YieldCurveAnalysis;
GO
CREATE PROCEDURE gold.sp_YieldCurveAnalysis
    @CurveDate DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;

    BEGIN TRY
        IF @CurveDate IS NULL
            SELECT @CurveDate = MAX(CurveDate) FROM silver.YieldCurve;

        DECLARE @PriorWeek DATE = DATEADD(WEEK, -1, @CurveDate);
        DECLARE @PriorMonth DATE = DATEADD(MONTH, -1, @CurveDate);

        -- Find closest actual dates to targets
        DECLARE @ActualPriorWeek DATE, @ActualPriorMonth DATE;

        SELECT @ActualPriorWeek = MAX(CurveDate)
        FROM silver.YieldCurve
        WHERE CurveDate <= @PriorWeek;

        SELECT @ActualPriorMonth = MAX(CurveDate)
        FROM silver.YieldCurve
        WHERE CurveDate <= @PriorMonth;

        -- Current curve with period comparisons
        WITH CurrentCurve AS (
            SELECT Tenor, TenorYears, Yield
            FROM silver.YieldCurve
            WHERE CurveDate = @CurveDate AND CurveType = 'UST'
        ),
        WeekAgoCurve AS (
            SELECT Tenor, Yield AS YieldWeekAgo
            FROM silver.YieldCurve
            WHERE CurveDate = @ActualPriorWeek AND CurveType = 'UST'
        ),
        MonthAgoCurve AS (
            SELECT Tenor, Yield AS YieldMonthAgo
            FROM silver.YieldCurve
            WHERE CurveDate = @ActualPriorMonth AND CurveType = 'UST'
        )
        SELECT
            cc.Tenor,
            cc.TenorYears,
            cc.Yield                                            AS CurrentYield,
            wa.YieldWeekAgo,
            ma.YieldMonthAgo,
            ROUND(cc.Yield - ISNULL(wa.YieldWeekAgo, cc.Yield), 4)  AS ChangeWeek,
            ROUND(cc.Yield - ISNULL(ma.YieldMonthAgo, cc.Yield), 4) AS ChangeMonth,
            @CurveDate                                          AS AsOfDate,
            @ActualPriorWeek                                    AS PriorWeekDate,
            @ActualPriorMonth                                   AS PriorMonthDate
        FROM CurrentCurve cc
        LEFT JOIN WeekAgoCurve wa ON cc.Tenor = wa.Tenor
        LEFT JOIN MonthAgoCurve ma ON cc.Tenor = ma.Tenor
        ORDER BY cc.TenorYears;

        -- Curve steepness metrics
        DECLARE @Yr2 DECIMAL(8,5), @Yr10 DECIMAL(8,5), @Yr30 DECIMAL(8,5);
        SELECT @Yr2  = Yield FROM silver.YieldCurve WHERE CurveDate = @CurveDate AND CurveType = 'UST' AND Tenor = '2Y';
        SELECT @Yr10 = Yield FROM silver.YieldCurve WHERE CurveDate = @CurveDate AND CurveType = 'UST' AND Tenor = '10Y';
        SELECT @Yr30 = Yield FROM silver.YieldCurve WHERE CurveDate = @CurveDate AND CurveType = 'UST' AND Tenor = '30Y';

        SELECT
            @CurveDate              AS AsOfDate,
            @Yr2                    AS Yield_2Y,
            @Yr10                   AS Yield_10Y,
            @Yr30                   AS Yield_30Y,
            @Yr10 - @Yr2            AS Spread_10Y_2Y,
            @Yr30 - @Yr10           AS Spread_30Y_10Y,
            @Yr30 - @Yr2            AS Spread_30Y_2Y,
            CASE
                WHEN @Yr10 - @Yr2 > 0 THEN 'Normal (Upward Sloping)'
                WHEN @Yr10 - @Yr2 < 0 THEN 'Inverted'
                ELSE 'Flat'
            END                     AS CurveShape;

    END TRY
    BEGIN CATCH
        DECLARE @ErrMsg3 NVARCHAR(4000) = ERROR_MESSAGE();
        DECLARE @ErrSev3 INT = ERROR_SEVERITY();
        DECLARE @ErrState3 INT = ERROR_STATE();
        RAISERROR(@ErrMsg3, @ErrSev3, @ErrState3);
    END CATCH
END;
GO


-- ────────────────────────────────────────────
-- 4. sp_PerformanceAttribution
--    Decompose returns: income vs price vs curve
--    Demonstrates: window functions, multi-CTE
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.sp_PerformanceAttribution', 'P') IS NOT NULL DROP PROCEDURE gold.sp_PerformanceAttribution;
GO
CREATE PROCEDURE gold.sp_PerformanceAttribution
    @AccountID INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    BEGIN TRY
        WITH MonthlyPerf AS (
            SELECT
                ap.AccountID,
                a.AccountName,
                c.ClientName,
                ap.PeriodDate,
                ap.BeginningMV,
                ap.EndingMV,
                ap.IncomeEarned,
                ap.UnrealizedGL,
                ap.MonthlyReturn,
                -- Income return component
                CASE WHEN ap.BeginningMV > 0
                    THEN ap.IncomeEarned / ap.BeginningMV
                    ELSE 0
                END                                                 AS IncomeReturn,
                -- Price return component (total return minus income)
                CASE WHEN ap.BeginningMV > 0
                    THEN ap.MonthlyReturn - (ap.IncomeEarned / ap.BeginningMV)
                    ELSE 0
                END                                                 AS PriceReturn,
                -- Prior period values
                LAG(ap.EndingMV) OVER (
                    PARTITION BY ap.AccountID ORDER BY ap.PeriodDate
                )                                                   AS PriorEndingMV,
                LAG(ap.UnrealizedGL) OVER (
                    PARTITION BY ap.AccountID ORDER BY ap.PeriodDate
                )                                                   AS PriorUnrealizedGL
            FROM silver.AccountPerformance ap
            INNER JOIN silver.Account a ON ap.AccountID = a.AccountID
            INNER JOIN silver.Client c ON a.ClientID = c.ClientID
            WHERE @AccountID IS NULL OR ap.AccountID = @AccountID
        )
        SELECT
            AccountID,
            AccountName,
            ClientName,
            PeriodDate,
            FORMAT(PeriodDate, 'yyyy-MM')                           AS Period,
            BeginningMV,
            EndingMV,
            IncomeEarned,
            ROUND(MonthlyReturn * 100, 4)                           AS TotalReturnPct,
            ROUND(IncomeReturn * 100, 4)                            AS IncomeReturnPct,
            ROUND(PriceReturn * 100, 4)                             AS PriceReturnPct,
            -- MV change
            EndingMV - BeginningMV                                  AS MVChange,
            -- Unrealized G/L change from prior month
            UnrealizedGL - ISNULL(PriorUnrealizedGL, 0)             AS UnrealizedGLChange,
            -- Cumulative return (product of 1+r)
            EXP(SUM(LOG(1 + MonthlyReturn)) OVER (
                PARTITION BY AccountID
                ORDER BY PeriodDate
                ROWS UNBOUNDED PRECEDING
            )) - 1                                                  AS CumulativeReturn
        FROM MonthlyPerf
        ORDER BY AccountID, PeriodDate;

    END TRY
    BEGIN CATCH
        DECLARE @ErrMsg4 NVARCHAR(4000) = ERROR_MESSAGE();
        DECLARE @ErrSev4 INT = ERROR_SEVERITY();
        DECLARE @ErrState4 INT = ERROR_STATE();
        RAISERROR(@ErrMsg4, @ErrSev4, @ErrState4);
    END CATCH
END;
GO


PRINT 'Stored procedures created successfully.';
PRINT '  gold.sp_PortfolioRisk';
PRINT '  gold.sp_IncomeProjection';
PRINT '  gold.sp_YieldCurveAnalysis';
PRINT '  gold.sp_PerformanceAttribution';
GO