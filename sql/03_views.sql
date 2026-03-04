-- ============================================================
-- 03_views.sql — Gold Layer Analytical Views
-- These are the ONLY objects Power BI reads from.
-- ============================================================

-- ────────────────────────────────────────────
-- 1. CURRENT HOLDINGS — Latest snapshot with full detail
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.vw_CurrentHoldings', 'V') IS NOT NULL DROP VIEW gold.vw_CurrentHoldings;
GO
CREATE VIEW gold.vw_CurrentHoldings AS
WITH LatestDate AS (
    SELECT MAX(AsOfDate) AS MaxDate FROM silver.Holding
)
SELECT
    h.HoldingID,
    a.AccountID,
    a.AccountName,
    a.AccountNumber,
    c.ClientID,
    c.ClientName,
    c.ClientType,
    s.SecurityID,
    s.CUSIP,
    s.SecurityName,
    s.Issuer,
    s.StateCode,
    s.CouponRate,
    s.MaturityDate,
    s.IsZeroCoupon,
    s.IsCallable,
    s.IsTaxExempt,
    s.Sector,
    s.YearsToMaturity,
    bt.BondTypeName,
    mc.CategoryName AS MuniCategory,
    mr.Rating AS MoodyRating,
    sr.Rating AS SPRating,
    mr.RatingRank AS MoodyRank,
    h.AsOfDate,
    h.FaceValue,
    h.BookValue,
    h.MarketValue,
    h.AccruedInterest,
    h.YieldToMaturity,
    h.Duration,
    h.Convexity,
    h.UnrealizedGL,
    CASE
        WHEN h.BookValue > 0 THEN (h.MarketValue - h.BookValue) / h.BookValue * 100
        ELSE 0
    END AS UnrealizedGLPct
FROM silver.Holding h
CROSS JOIN LatestDate ld
INNER JOIN silver.Account a ON h.AccountID = a.AccountID
INNER JOIN silver.Client c ON a.ClientID = c.ClientID
INNER JOIN silver.Security s ON h.SecurityID = s.SecurityID
INNER JOIN silver.BondType bt ON s.BondTypeID = bt.BondTypeID
LEFT JOIN silver.MuniBondCategory mc ON s.CategoryID = mc.CategoryID
LEFT JOIN silver.CreditRating mr ON s.MoodyRatingID = mr.CreditRatingID
LEFT JOIN silver.CreditRating sr ON s.SPRatingID = sr.CreditRatingID
WHERE h.AsOfDate = ld.MaxDate;
GO


-- ────────────────────────────────────────────
-- 2. PORTFOLIO SUMMARY — Account-level aggregation
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.vw_PortfolioSummary', 'V') IS NOT NULL DROP VIEW gold.vw_PortfolioSummary;
GO
CREATE VIEW gold.vw_PortfolioSummary AS
WITH LatestDate AS (
    SELECT MAX(AsOfDate) AS MaxDate FROM silver.Holding
),
Holdings AS (
    SELECT
        h.AccountID,
        h.SecurityID,
        h.FaceValue,
        h.BookValue,
        h.MarketValue,
        h.YieldToMaturity,
        h.Duration,
        h.UnrealizedGL,
        s.CouponRate,
        mr.RatingRank AS MoodyRank
    FROM silver.Holding h
    CROSS JOIN LatestDate ld
    INNER JOIN silver.Security s ON h.SecurityID = s.SecurityID
    LEFT JOIN silver.CreditRating mr ON s.MoodyRatingID = mr.CreditRatingID
    WHERE h.AsOfDate = ld.MaxDate
)
SELECT
    a.AccountID,
    a.AccountName,
    a.AccountNumber,
    c.ClientName,
    c.ClientType,
    COUNT(*)                                                    AS PositionCount,
    SUM(h.FaceValue)                                            AS TotalFaceValue,
    SUM(h.MarketValue)                                          AS TotalMarketValue,
    SUM(h.BookValue)                                            AS TotalBookValue,
    SUM(h.UnrealizedGL)                                         AS TotalUnrealizedGL,
    -- Weighted average duration (weighted by market value)
    CASE WHEN SUM(h.MarketValue) > 0
        THEN SUM(h.Duration * h.MarketValue) / SUM(h.MarketValue)
        ELSE 0
    END                                                         AS WtdAvgDuration,
    -- Weighted average yield
    CASE WHEN SUM(h.MarketValue) > 0
        THEN SUM(h.YieldToMaturity * h.MarketValue) / SUM(h.MarketValue)
        ELSE 0
    END                                                         AS WtdAvgYTM,
    -- Weighted average coupon
    CASE WHEN SUM(h.FaceValue) > 0
        THEN SUM(h.CouponRate * h.FaceValue) / SUM(h.FaceValue)
        ELSE 0
    END                                                         AS WtdAvgCoupon,
    -- Weighted average credit quality (lower rank = higher quality)
    CASE WHEN SUM(CASE WHEN h.MoodyRank IS NOT NULL THEN h.MarketValue ELSE 0 END) > 0
        THEN SUM(CASE WHEN h.MoodyRank IS NOT NULL THEN h.MoodyRank * h.MarketValue ELSE 0 END)
           / SUM(CASE WHEN h.MoodyRank IS NOT NULL THEN h.MarketValue ELSE 0 END)
        ELSE NULL
    END                                                         AS WtdAvgCreditRank
FROM Holdings h
INNER JOIN silver.Account a ON h.AccountID = a.AccountID
INNER JOIN silver.Client c ON a.ClientID = c.ClientID
GROUP BY a.AccountID, a.AccountName, a.AccountNumber, c.ClientName, c.ClientType;
GO


-- ────────────────────────────────────────────
-- 3. MATURITY LADDER — Bucketed by years to maturity
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.vw_MaturityLadder', 'V') IS NOT NULL DROP VIEW gold.vw_MaturityLadder;
GO
CREATE VIEW gold.vw_MaturityLadder AS
WITH LatestDate AS (
    SELECT MAX(AsOfDate) AS MaxDate FROM silver.Holding
)
SELECT
    h.AccountID,
    a.AccountName,
    c.ClientName,
    CASE
        WHEN s.YearsToMaturity <= 2  THEN '0-2 Years'
        WHEN s.YearsToMaturity <= 5  THEN '2-5 Years'
        WHEN s.YearsToMaturity <= 10 THEN '5-10 Years'
        WHEN s.YearsToMaturity <= 20 THEN '10-20 Years'
        ELSE '20+ Years'
    END AS MaturityBucket,
    CASE
        WHEN s.YearsToMaturity <= 2  THEN 1
        WHEN s.YearsToMaturity <= 5  THEN 2
        WHEN s.YearsToMaturity <= 10 THEN 3
        WHEN s.YearsToMaturity <= 20 THEN 4
        ELSE 5
    END AS BucketOrder,
    COUNT(*)                AS PositionCount,
    SUM(h.FaceValue)        AS TotalFaceValue,
    SUM(h.MarketValue)      AS TotalMarketValue,
    CASE WHEN SUM(h.MarketValue) > 0
        THEN SUM(h.Duration * h.MarketValue) / SUM(h.MarketValue)
        ELSE 0
    END                     AS WtdAvgDuration,
    CASE WHEN SUM(h.MarketValue) > 0
        THEN SUM(h.YieldToMaturity * h.MarketValue) / SUM(h.MarketValue)
        ELSE 0
    END                     AS WtdAvgYTM
FROM silver.Holding h
CROSS JOIN LatestDate ld
INNER JOIN silver.Security s ON h.SecurityID = s.SecurityID
INNER JOIN silver.Account a ON h.AccountID = a.AccountID
INNER JOIN silver.Client c ON a.ClientID = c.ClientID
WHERE h.AsOfDate = ld.MaxDate
GROUP BY h.AccountID, a.AccountName, c.ClientName,
    CASE
        WHEN s.YearsToMaturity <= 2  THEN '0-2 Years'
        WHEN s.YearsToMaturity <= 5  THEN '2-5 Years'
        WHEN s.YearsToMaturity <= 10 THEN '5-10 Years'
        WHEN s.YearsToMaturity <= 20 THEN '10-20 Years'
        ELSE '20+ Years'
    END,
    CASE
        WHEN s.YearsToMaturity <= 2  THEN 1
        WHEN s.YearsToMaturity <= 5  THEN 2
        WHEN s.YearsToMaturity <= 10 THEN 3
        WHEN s.YearsToMaturity <= 20 THEN 4
        ELSE 5
    END;
GO


-- ────────────────────────────────────────────
-- 4. YIELD CURVE LATEST — Pivoted for charting
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.vw_YieldCurveLatest', 'V') IS NOT NULL DROP VIEW gold.vw_YieldCurveLatest;
GO
CREATE VIEW gold.vw_YieldCurveLatest AS
WITH LatestCurveDate AS (
    SELECT MAX(CurveDate) AS MaxDate FROM silver.YieldCurve
),
RankedCurves AS (
    SELECT
        yc.CurveDate,
        yc.CurveType,
        yc.Tenor,
        yc.TenorYears,
        yc.Yield,
        ROW_NUMBER() OVER (
            PARTITION BY yc.CurveType, yc.Tenor
            ORDER BY yc.CurveDate DESC
        ) AS rn
    FROM silver.YieldCurve yc
)
SELECT
    CurveDate,
    CurveType,
    Tenor,
    TenorYears,
    Yield
FROM RankedCurves
WHERE rn = 1;
GO


-- ────────────────────────────────────────────
-- 5. SECTOR EXPOSURE — Diversification analysis
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.vw_SectorExposure', 'V') IS NOT NULL DROP VIEW gold.vw_SectorExposure;
GO
CREATE VIEW gold.vw_SectorExposure AS
WITH LatestDate AS (
    SELECT MAX(AsOfDate) AS MaxDate FROM silver.Holding
)
SELECT
    h.AccountID,
    a.AccountName,
    ISNULL(s.Sector, 'Other')      AS Sector,
    s.StateCode,
    mc.CategoryName                 AS MuniCategory,
    mr.Rating                       AS MoodyRating,
    COUNT(*)                        AS PositionCount,
    SUM(h.MarketValue)              AS TotalMarketValue,
    SUM(h.FaceValue)                AS TotalFaceValue,
    -- Percentage of account
    CASE WHEN SUM(SUM(h.MarketValue)) OVER (PARTITION BY h.AccountID) > 0
        THEN SUM(h.MarketValue) / SUM(SUM(h.MarketValue)) OVER (PARTITION BY h.AccountID) * 100
        ELSE 0
    END                             AS PctOfAccount
FROM silver.Holding h
CROSS JOIN LatestDate ld
INNER JOIN silver.Security s ON h.SecurityID = s.SecurityID
INNER JOIN silver.Account a ON h.AccountID = a.AccountID
LEFT JOIN silver.MuniBondCategory mc ON s.CategoryID = mc.CategoryID
LEFT JOIN silver.CreditRating mr ON s.MoodyRatingID = mr.CreditRatingID
WHERE h.AsOfDate = ld.MaxDate
GROUP BY h.AccountID, a.AccountName, s.Sector, s.StateCode, mc.CategoryName, mr.Rating;
GO


-- ────────────────────────────────────────────
-- 6. UNREALIZED GAIN/LOSS — Per position detail
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.vw_UnrealizedGainLoss', 'V') IS NOT NULL DROP VIEW gold.vw_UnrealizedGainLoss;
GO
CREATE VIEW gold.vw_UnrealizedGainLoss AS
WITH LatestDate AS (
    SELECT MAX(AsOfDate) AS MaxDate FROM silver.Holding
)
SELECT
    h.AccountID,
    a.AccountName,
    c.ClientName,
    s.CUSIP,
    s.SecurityName,
    s.Issuer,
    s.Sector,
    h.FaceValue,
    h.BookValue,
    h.MarketValue,
    h.UnrealizedGL,
    CASE
        WHEN h.BookValue > 0 THEN (h.MarketValue - h.BookValue) / h.BookValue * 100
        ELSE 0
    END AS UnrealizedGLPct,
    CASE
        WHEN h.UnrealizedGL >= 0 THEN 'Gain'
        ELSE 'Loss'
    END AS GainLossFlag,
    -- Rank within account: largest loss first
    ROW_NUMBER() OVER (
        PARTITION BY h.AccountID
        ORDER BY h.UnrealizedGL ASC
    ) AS LossRank
FROM silver.Holding h
CROSS JOIN LatestDate ld
INNER JOIN silver.Security s ON h.SecurityID = s.SecurityID
INNER JOIN silver.Account a ON h.AccountID = a.AccountID
INNER JOIN silver.Client c ON a.ClientID = c.ClientID
WHERE h.AsOfDate = ld.MaxDate;
GO


-- ────────────────────────────────────────────
-- 7. INCOME SCHEDULE — Coupon payments over time
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.vw_IncomeSchedule', 'V') IS NOT NULL DROP VIEW gold.vw_IncomeSchedule;
GO
CREATE VIEW gold.vw_IncomeSchedule AS
SELECT
    cp.AccountID,
    a.AccountName,
    c.ClientName,
    cp.PaymentDate,
    FORMAT(cp.PaymentDate, 'yyyy-MM')   AS PaymentMonth,
    s.CUSIP,
    s.SecurityName,
    s.Issuer,
    cp.FaceValueHeld,
    cp.CouponAmount,
    cp.IsTaxExempt,
    CASE WHEN cp.IsTaxExempt = 1 THEN 'Tax-Exempt' ELSE 'Taxable' END AS TaxStatus,
    -- Running total by account
    SUM(cp.CouponAmount) OVER (
        PARTITION BY cp.AccountID
        ORDER BY cp.PaymentDate
        ROWS UNBOUNDED PRECEDING
    ) AS CumulativeIncome
FROM silver.CouponPayment cp
INNER JOIN silver.Security s ON cp.SecurityID = s.SecurityID
INNER JOIN silver.Account a ON cp.AccountID = a.AccountID
INNER JOIN silver.Client c ON a.ClientID = c.ClientID;
GO


-- ────────────────────────────────────────────
-- 8. ACCOUNT PERFORMANCE — Monthly returns
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.vw_AccountPerformance', 'V') IS NOT NULL DROP VIEW gold.vw_AccountPerformance;
GO
CREATE VIEW gold.vw_AccountPerformance AS
SELECT
    ap.AccountID,
    a.AccountName,
    c.ClientName,
    c.ClientType,
    ap.PeriodDate,
    FORMAT(ap.PeriodDate, 'yyyy-MM')    AS PeriodMonth,
    ap.BeginningMV,
    ap.EndingMV,
    ap.IncomeEarned,
    ap.UnrealizedGL,
    ap.MonthlyReturn,
    ap.MonthlyReturn * 100              AS MonthlyReturnPct,
    -- Prior month comparison
    LAG(ap.EndingMV) OVER (
        PARTITION BY ap.AccountID
        ORDER BY ap.PeriodDate
    ) AS PriorMonthMV,
    ap.EndingMV - LAG(ap.EndingMV) OVER (
        PARTITION BY ap.AccountID
        ORDER BY ap.PeriodDate
    ) AS MVChange
FROM silver.AccountPerformance ap
INNER JOIN silver.Account a ON ap.AccountID = a.AccountID
INNER JOIN silver.Client c ON a.ClientID = c.ClientID;
GO


PRINT 'Gold layer views created successfully.';
PRINT '  8 views ready for Power BI consumption.';
GO