-- ============================================================
-- ASA FIXED INCOME PORTFOLIO ANALYTICS PLATFORM
-- 01_create_schema.sql
-- Medallion Architecture: Bronze → Silver → Gold → ETL
-- ============================================================

-- ============================================================
-- SCHEMAS
-- ============================================================
IF NOT EXISTS (SELECT * FROM sys.schemas WHERE name = 'bronze')
    EXEC('CREATE SCHEMA bronze');
GO
IF NOT EXISTS (SELECT * FROM sys.schemas WHERE name = 'silver')
    EXEC('CREATE SCHEMA silver');
GO
IF NOT EXISTS (SELECT * FROM sys.schemas WHERE name = 'gold')
    EXEC('CREATE SCHEMA gold');
GO
IF NOT EXISTS (SELECT * FROM sys.schemas WHERE name = 'etl')
    EXEC('CREATE SCHEMA etl');
GO


-- ============================================================
-- BRONZE LAYER — Raw Ingestion (land as-is, all NVARCHAR)
-- ============================================================

IF OBJECT_ID('bronze.YieldCurveRaw', 'U') IS NOT NULL DROP TABLE bronze.YieldCurveRaw;
CREATE TABLE bronze.YieldCurveRaw (
    RawID           BIGINT          IDENTITY(1,1) PRIMARY KEY,
    CurveDate       NVARCHAR(50)    NULL,
    Mo1             NVARCHAR(20)    NULL,
    Mo2             NVARCHAR(20)    NULL,
    Mo3             NVARCHAR(20)    NULL,
    Mo4             NVARCHAR(20)    NULL,
    Mo6             NVARCHAR(20)    NULL,
    Yr1             NVARCHAR(20)    NULL,
    Yr2             NVARCHAR(20)    NULL,
    Yr3             NVARCHAR(20)    NULL,
    Yr5             NVARCHAR(20)    NULL,
    Yr7             NVARCHAR(20)    NULL,
    Yr10            NVARCHAR(20)    NULL,
    Yr20            NVARCHAR(20)    NULL,
    Yr30            NVARCHAR(20)    NULL,
    LoadDate        DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    SourceFile      NVARCHAR(255)   NULL
);
GO

IF OBJECT_ID('bronze.FedFundsRaw', 'U') IS NOT NULL DROP TABLE bronze.FedFundsRaw;
CREATE TABLE bronze.FedFundsRaw (
    RawID           BIGINT          IDENTITY(1,1) PRIMARY KEY,
    ObservationDate NVARCHAR(50)    NULL,
    FedFundsRate    NVARCHAR(20)    NULL,
    LoadDate        DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    SourceFile      NVARCHAR(255)   NULL
);
GO

IF OBJECT_ID('bronze.SecurityRaw', 'U') IS NOT NULL DROP TABLE bronze.SecurityRaw;
CREATE TABLE bronze.SecurityRaw (
    RawID           BIGINT          IDENTITY(1,1) PRIMARY KEY,
    CUSIP           NVARCHAR(20)    NULL,
    SecurityName    NVARCHAR(500)   NULL,
    Issuer          NVARCHAR(500)   NULL,
    State           NVARCHAR(10)    NULL,
    CouponRate      NVARCHAR(20)    NULL,
    MaturityDate    NVARCHAR(50)    NULL,
    DatedDate       NVARCHAR(50)    NULL,
    MoodyRating     NVARCHAR(20)    NULL,
    SPRating        NVARCHAR(20)    NULL,
    BondType        NVARCHAR(50)    NULL,
    IsCallable      NVARCHAR(10)    NULL,
    FirstCallDate   NVARCHAR(50)    NULL,
    IsZeroCoupon    NVARCHAR(10)    NULL,
    IsTaxExempt     NVARCHAR(10)    NULL,
    Sector          NVARCHAR(100)   NULL,
    LoadDate        DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    SourceFile      NVARCHAR(255)   NULL
);
GO

IF OBJECT_ID('bronze.TradeRaw', 'U') IS NOT NULL DROP TABLE bronze.TradeRaw;
CREATE TABLE bronze.TradeRaw (
    RawID           BIGINT          IDENTITY(1,1) PRIMARY KEY,
    CUSIP           NVARCHAR(20)    NULL,
    TradeDate       NVARCHAR(50)    NULL,
    TradeTime       NVARCHAR(50)    NULL,
    SettleDate      NVARCHAR(50)    NULL,
    Price           NVARCHAR(20)    NULL,
    Yield           NVARCHAR(20)    NULL,
    ParTraded       NVARCHAR(30)    NULL,
    DollarAmount    NVARCHAR(30)    NULL,
    BuySell         NVARCHAR(10)    NULL,
    LoadDate        DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    SourceFile      NVARCHAR(255)   NULL
);
GO

IF OBJECT_ID('bronze.HoldingRaw', 'U') IS NOT NULL DROP TABLE bronze.HoldingRaw;
CREATE TABLE bronze.HoldingRaw (
    RawID           BIGINT          IDENTITY(1,1) PRIMARY KEY,
    AccountID       NVARCHAR(20)    NULL,
    CUSIP           NVARCHAR(20)    NULL,
    AsOfDate        NVARCHAR(50)    NULL,
    FaceValue       NVARCHAR(30)    NULL,
    BookValue       NVARCHAR(30)    NULL,
    MarketValue     NVARCHAR(30)    NULL,
    AccruedInterest NVARCHAR(30)    NULL,
    YieldToMaturity NVARCHAR(20)    NULL,
    Duration        NVARCHAR(20)    NULL,
    Convexity       NVARCHAR(20)    NULL,
    LoadDate        DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    SourceFile      NVARCHAR(255)   NULL
);
GO

IF OBJECT_ID('bronze.CouponPaymentRaw', 'U') IS NOT NULL DROP TABLE bronze.CouponPaymentRaw;
CREATE TABLE bronze.CouponPaymentRaw (
    RawID           BIGINT          IDENTITY(1,1) PRIMARY KEY,
    AccountID       NVARCHAR(20)    NULL,
    CUSIP           NVARCHAR(20)    NULL,
    PaymentDate     NVARCHAR(50)    NULL,
    FaceValueHeld   NVARCHAR(30)    NULL,
    CouponAmount    NVARCHAR(30)    NULL,
    IsTaxExempt     NVARCHAR(10)    NULL,
    LoadDate        DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    SourceFile      NVARCHAR(255)   NULL
);
GO

IF OBJECT_ID('bronze.AccountPerformanceRaw', 'U') IS NOT NULL DROP TABLE bronze.AccountPerformanceRaw;
CREATE TABLE bronze.AccountPerformanceRaw (
    RawID           BIGINT          IDENTITY(1,1) PRIMARY KEY,
    AccountID       NVARCHAR(20)    NULL,
    PeriodDate      NVARCHAR(50)    NULL,
    BeginningMV     NVARCHAR(30)    NULL,
    EndingMV        NVARCHAR(30)    NULL,
    NetContributions NVARCHAR(30)   NULL,
    IncomeEarned    NVARCHAR(30)    NULL,
    RealizedGL      NVARCHAR(30)    NULL,
    UnrealizedGL    NVARCHAR(30)    NULL,
    MonthlyReturn   NVARCHAR(30)    NULL,
    LoadDate        DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    SourceFile      NVARCHAR(255)   NULL
);
GO


-- ============================================================
-- SILVER LAYER — Cleansed & Conformed (proper types, FK enforced)
-- ============================================================

-- Reference Tables
IF OBJECT_ID('silver.BondType', 'U') IS NOT NULL DROP TABLE silver.BondType;
CREATE TABLE silver.BondType (
    BondTypeID      TINYINT         PRIMARY KEY,
    BondTypeName    VARCHAR(50)     NOT NULL,
    CONSTRAINT UQ_BondType_Name UNIQUE (BondTypeName)
);
GO

IF OBJECT_ID('silver.CreditRating', 'U') IS NOT NULL DROP TABLE silver.CreditRating;
CREATE TABLE silver.CreditRating (
    CreditRatingID  TINYINT         PRIMARY KEY,
    Agency          VARCHAR(20)     NOT NULL CHECK (Agency IN ('Moody''s','S&P','Fitch','Kroll')),
    Rating          VARCHAR(10)     NOT NULL,
    RatingRank      SMALLINT        NOT NULL CHECK (RatingRank BETWEEN 1 AND 30),
    CONSTRAINT UQ_CreditRating UNIQUE (Agency, Rating)
);
GO

IF OBJECT_ID('silver.MuniBondCategory', 'U') IS NOT NULL DROP TABLE silver.MuniBondCategory;
CREATE TABLE silver.MuniBondCategory (
    CategoryID      TINYINT         PRIMARY KEY,
    CategoryName    VARCHAR(50)     NOT NULL,
    TaxExempt       BIT             NOT NULL DEFAULT 1,
    CONSTRAINT UQ_MuniCategory_Name UNIQUE (CategoryName)
);
GO

IF OBJECT_ID('silver.State', 'U') IS NOT NULL DROP TABLE silver.State;
CREATE TABLE silver.State (
    StateCode       CHAR(2)         PRIMARY KEY,
    StateName       VARCHAR(50)     NOT NULL
);
GO

-- Drop tables with FK dependencies in reverse order
IF OBJECT_ID('silver.AccountPerformance', 'U') IS NOT NULL DROP TABLE silver.AccountPerformance;
IF OBJECT_ID('silver.CouponPayment', 'U') IS NOT NULL DROP TABLE silver.CouponPayment;
IF OBJECT_ID('silver.Holding', 'U') IS NOT NULL DROP TABLE silver.Holding;
IF OBJECT_ID('silver.Trade', 'U') IS NOT NULL DROP TABLE silver.Trade;
IF OBJECT_ID('silver.DailyPrice', 'U') IS NOT NULL DROP TABLE silver.DailyPrice;
IF OBJECT_ID('silver.Security', 'U') IS NOT NULL DROP TABLE silver.Security;
IF OBJECT_ID('silver.Account', 'U') IS NOT NULL DROP TABLE silver.Account;
IF OBJECT_ID('silver.Client', 'U') IS NOT NULL DROP TABLE silver.Client;
IF OBJECT_ID('silver.YieldCurve', 'U') IS NOT NULL DROP TABLE silver.YieldCurve;
IF OBJECT_ID('silver.FedFundsRate', 'U') IS NOT NULL DROP TABLE silver.FedFundsRate;
GO

-- Core Entity Tables
CREATE TABLE silver.Client (
    ClientID        INT             PRIMARY KEY,
    ClientName      NVARCHAR(200)   NOT NULL,
    ClientType      VARCHAR(30)     NOT NULL CHECK (ClientType IN ('Family Office','Corporation','Individual','Foundation')),
    TaxStatus       VARCHAR(20)     NOT NULL CHECK (TaxStatus IN ('Taxable','Tax-Exempt','Tax-Deferred')),
    RiskTolerance   VARCHAR(15)     NOT NULL CHECK (RiskTolerance IN ('Conservative','Moderate','Aggressive')),
    InceptionDate   DATE            NOT NULL,
    IsActive        BIT             NOT NULL DEFAULT 1,
    CreatedDate     DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    ModifiedDate    DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME()
);
GO

CREATE TABLE silver.Account (
    AccountID       INT             PRIMARY KEY,
    ClientID        INT             NOT NULL REFERENCES silver.Client(ClientID),
    AccountNumber   VARCHAR(20)     NOT NULL,
    AccountName     NVARCHAR(150)   NOT NULL,
    AccountType     VARCHAR(30)     NOT NULL CHECK (AccountType IN ('SMA','Limited Partnership','Private Loan Fund')),
    CustodianName   VARCHAR(50)     NOT NULL DEFAULT 'Schwab',
    OpenDate        DATE            NOT NULL,
    IsActive        BIT             NOT NULL DEFAULT 1,
    CreatedDate     DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    ModifiedDate    DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT UQ_Account_Number UNIQUE (AccountNumber)
);
GO

CREATE TABLE silver.Security (
    SecurityID      INT             IDENTITY(1,1),
    CUSIP           CHAR(9)         NOT NULL,
    SecurityName    NVARCHAR(250)   NOT NULL,
    BondTypeID      TINYINT         NOT NULL REFERENCES silver.BondType(BondTypeID),
    CategoryID      TINYINT         NULL REFERENCES silver.MuniBondCategory(CategoryID),
    Issuer          NVARCHAR(200)   NOT NULL,
    StateCode       CHAR(2)         NULL REFERENCES silver.State(StateCode),
    CouponRate      DECIMAL(6,4)    NOT NULL CHECK (CouponRate >= 0 AND CouponRate <= 15),
    CouponFrequency TINYINT         NOT NULL DEFAULT 2 CHECK (CouponFrequency IN (0,1,2,4,12)),
    MaturityDate    DATE            NOT NULL,
    IssueDate       DATE            NOT NULL,
    ParValue        DECIMAL(15,2)   NOT NULL DEFAULT 1000.00,
    IsCallable      BIT             NOT NULL DEFAULT 0,
    FirstCallDate   DATE            NULL,
    CallPrice       DECIMAL(8,4)    NULL,
    IsZeroCoupon    BIT             NOT NULL DEFAULT 0,
    IsTaxExempt     BIT             NOT NULL DEFAULT 1,
    IsAMTSubject    BIT             NOT NULL DEFAULT 0,
    MoodyRatingID   TINYINT         NULL REFERENCES silver.CreditRating(CreditRatingID),
    SPRatingID      TINYINT         NULL REFERENCES silver.CreditRating(CreditRatingID),
    Sector          VARCHAR(50)     NULL,
    IsActive        BIT             NOT NULL DEFAULT 1,
    CreatedDate     DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    ModifiedDate    DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    -- Computed column
    YearsToMaturity AS DATEDIFF(DAY, GETDATE(), MaturityDate) / 365.25,
    CONSTRAINT PK_Security PRIMARY KEY (SecurityID),
    CONSTRAINT UQ_Security_CUSIP UNIQUE (CUSIP),
    CONSTRAINT CK_Security_Dates CHECK (MaturityDate > IssueDate),
    CONSTRAINT CK_Security_ZeroCoupon CHECK (
        (IsZeroCoupon = 1 AND CouponRate = 0) OR
        (IsZeroCoupon = 0 AND CouponRate > 0)
    )
);
GO

-- Market Data Tables
CREATE TABLE silver.YieldCurve (
    CurveID         BIGINT          IDENTITY(1,1) PRIMARY KEY,
    CurveDate       DATE            NOT NULL,
    CurveType       VARCHAR(30)     NOT NULL CHECK (CurveType IN ('UST','AAA_Muni','AA_Muni','A_Muni','Swap')),
    Tenor           VARCHAR(10)     NOT NULL,
    TenorYears      DECIMAL(5,2)    NOT NULL,
    Yield           DECIMAL(8,5)    NOT NULL,
    CreatedDate     DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT UQ_YieldCurve UNIQUE (CurveDate, CurveType, Tenor)
);
GO

CREATE TABLE silver.FedFundsRate (
    RateID          BIGINT          IDENTITY(1,1) PRIMARY KEY,
    ObservationDate DATE            NOT NULL,
    Rate            DECIMAL(8,5)    NOT NULL,
    CreatedDate     DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT UQ_FedFundsRate UNIQUE (ObservationDate)
);
GO

CREATE TABLE silver.DailyPrice (
    PriceID         BIGINT          IDENTITY(1,1) PRIMARY KEY,
    SecurityID      INT             NOT NULL REFERENCES silver.Security(SecurityID),
    PriceDate       DATE            NOT NULL,
    BidPrice        DECIMAL(10,6)   NULL,
    AskPrice        DECIMAL(10,6)   NULL,
    MidPrice        DECIMAL(10,6)   NOT NULL CHECK (MidPrice > 0),
    YieldToMaturity DECIMAL(8,5)    NULL,
    SpreadToBenchmark DECIMAL(8,5)  NULL,
    CreatedDate     DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT UQ_DailyPrice UNIQUE (SecurityID, PriceDate)
);
GO

-- Transaction & Holdings Tables
CREATE TABLE silver.Holding (
    HoldingID       BIGINT          IDENTITY(1,1) PRIMARY KEY,
    AccountID       INT             NOT NULL REFERENCES silver.Account(AccountID),
    SecurityID      INT             NOT NULL REFERENCES silver.Security(SecurityID),
    AsOfDate        DATE            NOT NULL,
    FaceValue       DECIMAL(15,2)   NOT NULL CHECK (FaceValue > 0),
    BookValue       DECIMAL(15,2)   NOT NULL CHECK (BookValue > 0),
    MarketValue     DECIMAL(15,2)   NOT NULL CHECK (MarketValue > 0),
    AccruedInterest DECIMAL(12,2)   NOT NULL DEFAULT 0,
    YieldToMaturity DECIMAL(8,5)    NULL,
    YieldToWorst    DECIMAL(8,5)    NULL,
    Duration        DECIMAL(8,4)    NULL CHECK (Duration >= 0),
    Convexity       DECIMAL(8,4)    NULL,
    CreatedDate     DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    -- Computed columns
    UnrealizedGL    AS (MarketValue - BookValue),
    CONSTRAINT UQ_Holding_Snapshot UNIQUE (AccountID, SecurityID, AsOfDate)
);
GO

CREATE TABLE silver.Trade (
    TradeID         BIGINT          IDENTITY(1,1) PRIMARY KEY,
    AccountID       INT             NOT NULL REFERENCES silver.Account(AccountID),
    SecurityID      INT             NOT NULL REFERENCES silver.Security(SecurityID),
    TradeDate       DATE            NOT NULL,
    SettleDate      DATE            NOT NULL,
    TradeType       VARCHAR(10)     NOT NULL CHECK (TradeType IN ('BUY','SELL','MATURE','CALL')),
    FaceValue       DECIMAL(15,2)   NOT NULL CHECK (FaceValue > 0),
    Price           DECIMAL(10,6)   NOT NULL CHECK (Price > 0),
    AccruedInterest DECIMAL(12,2)   NOT NULL DEFAULT 0,
    TotalAmount     DECIMAL(15,2)   NOT NULL,
    YieldAtTrade    DECIMAL(8,5)    NULL,
    Commission      DECIMAL(10,2)   NOT NULL DEFAULT 0,
    Broker          VARCHAR(50)     NULL,
    CreatedDate     DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT CK_Trade_Dates CHECK (SettleDate >= TradeDate)
);
GO

CREATE TABLE silver.CouponPayment (
    PaymentID       BIGINT          IDENTITY(1,1) PRIMARY KEY,
    AccountID       INT             NOT NULL REFERENCES silver.Account(AccountID),
    SecurityID      INT             NOT NULL REFERENCES silver.Security(SecurityID),
    PaymentDate     DATE            NOT NULL,
    FaceValueHeld   DECIMAL(15,2)   NOT NULL CHECK (FaceValueHeld > 0),
    CouponAmount    DECIMAL(12,2)   NOT NULL CHECK (CouponAmount >= 0),
    IsTaxExempt     BIT             NOT NULL DEFAULT 1,
    CreatedDate     DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME()
);
GO

-- Performance Table
CREATE TABLE silver.AccountPerformance (
    PerfID          BIGINT          IDENTITY(1,1) PRIMARY KEY,
    AccountID       INT             NOT NULL REFERENCES silver.Account(AccountID),
    PeriodDate      DATE            NOT NULL,
    BeginningMV     DECIMAL(15,2)   NOT NULL,
    EndingMV        DECIMAL(15,2)   NOT NULL,
    NetContributions DECIMAL(15,2)  NOT NULL DEFAULT 0,
    IncomeEarned    DECIMAL(12,2)   NOT NULL DEFAULT 0,
    RealizedGL      DECIMAL(12,2)   NOT NULL DEFAULT 0,
    UnrealizedGL    DECIMAL(12,2)   NOT NULL DEFAULT 0,
    MonthlyReturn   DECIMAL(10,6)   NULL,
    YTDReturn       DECIMAL(10,6)   NULL,
    InceptionReturn DECIMAL(10,6)   NULL,
    CreatedDate     DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT UQ_AccountPerf UNIQUE (AccountID, PeriodDate)
);
GO


-- ============================================================
-- SILVER LAYER — INDEXES
-- ============================================================

-- Holdings: frequent lookups by date, account, security
CREATE NONCLUSTERED INDEX IX_Holding_AsOfDate
    ON silver.Holding (AsOfDate)
    INCLUDE (AccountID, SecurityID, MarketValue, FaceValue);

CREATE NONCLUSTERED INDEX IX_Holding_Account_Date
    ON silver.Holding (AccountID, AsOfDate)
    INCLUDE (SecurityID, MarketValue, Duration);

-- Trades: query by date range and account
CREATE NONCLUSTERED INDEX IX_Trade_Date
    ON silver.Trade (TradeDate)
    INCLUDE (AccountID, SecurityID, TradeType, FaceValue, Price);

CREATE NONCLUSTERED INDEX IX_Trade_Account
    ON silver.Trade (AccountID, TradeDate)
    INCLUDE (SecurityID, TradeType, TotalAmount);

-- Daily prices: lookups by security and date
CREATE NONCLUSTERED INDEX IX_DailyPrice_Security_Date
    ON silver.DailyPrice (SecurityID, PriceDate DESC)
    INCLUDE (MidPrice, YieldToMaturity, SpreadToBenchmark);

-- Yield curve: lookups by date and type
CREATE NONCLUSTERED INDEX IX_YieldCurve_Date_Type
    ON silver.YieldCurve (CurveDate, CurveType)
    INCLUDE (TenorYears, Yield);

-- Coupon payments: income reporting
CREATE NONCLUSTERED INDEX IX_CouponPayment_Account_Date
    ON silver.CouponPayment (AccountID, PaymentDate)
    INCLUDE (CouponAmount, IsTaxExempt);

-- Performance: time-series queries
CREATE NONCLUSTERED INDEX IX_AccountPerf_Account_Date
    ON silver.AccountPerformance (AccountID, PeriodDate);
GO


-- ============================================================
-- ETL LAYER — Pipeline Logging & Data Quality
-- ============================================================

IF OBJECT_ID('etl.PipelineRun', 'U') IS NOT NULL DROP TABLE etl.PipelineRun;
CREATE TABLE etl.PipelineRun (
    RunID           BIGINT          IDENTITY(1,1) PRIMARY KEY,
    PipelineName    VARCHAR(100)    NOT NULL,
    RunStatus       VARCHAR(20)     NOT NULL DEFAULT 'Running' CHECK (RunStatus IN ('Running','Success','Failed','Warning')),
    StartTime       DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME(),
    EndTime         DATETIME2       NULL,
    RowsProcessed   INT             NULL,
    RowsInserted    INT             NULL,
    RowsUpdated     INT             NULL,
    RowsRejected    INT             NULL,
    ErrorMessage    NVARCHAR(4000)  NULL,
    SourceName      VARCHAR(200)    NULL,
    TargetTable     VARCHAR(200)    NULL
);
GO

IF OBJECT_ID('etl.DataQualityLog', 'U') IS NOT NULL DROP TABLE etl.DataQualityLog;
CREATE TABLE etl.DataQualityLog (
    CheckID         BIGINT          IDENTITY(1,1) PRIMARY KEY,
    RunID           BIGINT          NULL REFERENCES etl.PipelineRun(RunID),
    CheckName       VARCHAR(200)    NOT NULL,
    CheckType       VARCHAR(50)     NOT NULL CHECK (CheckType IN ('Completeness','Validity','Uniqueness','Consistency','Freshness')),
    TargetTable     VARCHAR(200)    NOT NULL,
    Passed          BIT             NOT NULL,
    FailedRows      INT             NULL,
    Details         NVARCHAR(2000)  NULL,
    CheckTime       DATETIME2       NOT NULL DEFAULT SYSUTCDATETIME()
);
GO

IF OBJECT_ID('etl.DataFreshness', 'U') IS NOT NULL DROP TABLE etl.DataFreshness;
CREATE TABLE etl.DataFreshness (
    FreshnessID     INT             IDENTITY(1,1) PRIMARY KEY,
    SourceName      VARCHAR(100)    NOT NULL,
    LastLoadDate    DATETIME2       NOT NULL,
    LastRecordDate  DATE            NULL,
    RecordCount     INT             NULL,
    CONSTRAINT UQ_DataFreshness UNIQUE (SourceName)
);
GO

PRINT '============================================';
PRINT 'Schema deployment complete.';
PRINT 'Bronze: 7 raw landing tables';
PRINT 'Silver: 4 reference + 10 entity tables';
PRINT 'ETL:    3 logging tables';
PRINT 'Gold:   Views & SPs deployed separately';
PRINT '============================================';
GO