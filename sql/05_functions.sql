-- ============================================================
-- 05_functions.sql — Gold Layer Reusable Functions
-- Bond math calculations used by views and SPs
-- ============================================================

-- ────────────────────────────────────────────
-- 1. Modified Duration
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.fn_ModifiedDuration', 'FN') IS NOT NULL DROP FUNCTION gold.fn_ModifiedDuration;
GO
CREATE FUNCTION gold.fn_ModifiedDuration (
    @CouponRate   DECIMAL(6,4),
    @YTM          DECIMAL(8,5),
    @YearsToMat   DECIMAL(8,2),
    @Frequency    INT = 2
)
RETURNS DECIMAL(10,4)
AS
BEGIN
    IF @Frequency = 0 OR @YearsToMat <= 0
        RETURN @YearsToMat;

    DECLARE @n INT = CAST(@YearsToMat * @Frequency AS INT);
    DECLARE @c DECIMAL(10,6) = @CouponRate / @Frequency;
    DECLARE @y DECIMAL(10,6) = @YTM / @Frequency;
    DECLARE @MacD DECIMAL(15,6) = 0;
    DECLARE @Price DECIMAL(15,6) = 0;
    DECLARE @i INT = 1;
    DECLARE @pv DECIMAL(15,6);

    IF @y = 0
        RETURN @YearsToMat;

    WHILE @i <= @n
    BEGIN
        SET @pv = (@c * 100) / POWER(1 + @y, @i);
        SET @MacD = @MacD + @i * @pv;
        SET @Price = @Price + @pv;
        SET @i = @i + 1;
    END

    -- Add principal
    SET @pv = 100 / POWER(1 + @y, @n);
    SET @MacD = @MacD + @n * @pv;
    SET @Price = @Price + @pv;

    IF @Price = 0
        RETURN 0;

    -- Macaulay duration in periods, convert to years, then modify
    SET @MacD = (@MacD / @Price) / @Frequency;
    RETURN ROUND(@MacD / (1 + @y), 4);
END;
GO


-- ────────────────────────────────────────────
-- 2. Dollar Value of a Basis Point (DV01)
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.fn_DV01', 'FN') IS NOT NULL DROP FUNCTION gold.fn_DV01;
GO
CREATE FUNCTION gold.fn_DV01 (
    @MarketValue  DECIMAL(15,2),
    @Duration     DECIMAL(8,4)
)
RETURNS DECIMAL(12,4)
AS
BEGIN
    -- DV01 = MV * ModDuration * 0.0001
    RETURN ROUND(@MarketValue * @Duration * 0.0001, 4);
END;
GO


-- ────────────────────────────────────────────
-- 3. Accrued Interest (30/360 day count)
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.fn_AccruedInterest', 'FN') IS NOT NULL DROP FUNCTION gold.fn_AccruedInterest;
GO
CREATE FUNCTION gold.fn_AccruedInterest (
    @FaceValue       DECIMAL(15,2),
    @CouponRate      DECIMAL(6,4),
    @LastCouponDate  DATE,
    @SettleDate      DATE,
    @Frequency       INT = 2
)
RETURNS DECIMAL(12,4)
AS
BEGIN
    IF @CouponRate = 0 OR @Frequency = 0
        RETURN 0;

    -- 30/360 day count convention (standard for munis)
    DECLARE @d1 INT = DAY(@LastCouponDate);
    DECLARE @m1 INT = MONTH(@LastCouponDate);
    DECLARE @y1 INT = YEAR(@LastCouponDate);
    DECLARE @d2 INT = DAY(@SettleDate);
    DECLARE @m2 INT = MONTH(@SettleDate);
    DECLARE @y2 INT = YEAR(@SettleDate);

    IF @d1 = 31 SET @d1 = 30;
    IF @d2 = 31 AND @d1 >= 30 SET @d2 = 30;

    DECLARE @days INT = (@y2 - @y1) * 360 + (@m2 - @m1) * 30 + (@d2 - @d1);
    DECLARE @period_days INT = 360 / @Frequency;

    RETURN ROUND(@FaceValue * @CouponRate / @Frequency * CAST(@days AS DECIMAL) / @period_days, 4);
END;
GO


-- ────────────────────────────────────────────
-- 4. Tax-Equivalent Yield
-- ────────────────────────────────────────────
IF OBJECT_ID('gold.fn_TaxEquivalentYield', 'FN') IS NOT NULL DROP FUNCTION gold.fn_TaxEquivalentYield;
GO
CREATE FUNCTION gold.fn_TaxEquivalentYield (
    @TaxExemptYield  DECIMAL(8,5),
    @TaxRate         DECIMAL(5,4) = 0.37   -- Default top federal rate
)
RETURNS DECIMAL(8,5)
AS
BEGIN
    IF @TaxRate >= 1 RETURN @TaxExemptYield;
    RETURN ROUND(@TaxExemptYield / (1 - @TaxRate), 5);
END;
GO


PRINT 'Functions created successfully.';
PRINT '  gold.fn_ModifiedDuration';
PRINT '  gold.fn_DV01';
PRINT '  gold.fn_AccruedInterest';
PRINT '  gold.fn_TaxEquivalentYield';
GO