-- ============================================================
-- 02_reference_data.sql
-- Load reference/lookup tables using MERGE (idempotent)
-- Safe to re-run — will not duplicate data
-- ============================================================

-- Bond Types
MERGE silver.BondType AS tgt
USING (VALUES
    (1, 'Municipal'),
    (2, 'Corporate'),
    (3, 'Treasury'),
    (4, 'Agency')
) AS src (BondTypeID, BondTypeName)
ON tgt.BondTypeID = src.BondTypeID
WHEN MATCHED THEN UPDATE SET BondTypeName = src.BondTypeName
WHEN NOT MATCHED THEN INSERT (BondTypeID, BondTypeName) VALUES (src.BondTypeID, src.BondTypeName);
GO

-- Muni Bond Categories
MERGE silver.MuniBondCategory AS tgt
USING (VALUES
    (1, 'General Obligation', 1),
    (2, 'Revenue', 1),
    (3, 'Zero-Coupon', 1),
    (4, 'Private Activity', 0),
    (5, 'Taxable Municipal', 0)
) AS src (CategoryID, CategoryName, TaxExempt)
ON tgt.CategoryID = src.CategoryID
WHEN MATCHED THEN UPDATE SET CategoryName = src.CategoryName, TaxExempt = src.TaxExempt
WHEN NOT MATCHED THEN INSERT (CategoryID, CategoryName, TaxExempt) VALUES (src.CategoryID, src.CategoryName, src.TaxExempt);
GO

-- Credit Ratings — Moody's
MERGE silver.CreditRating AS tgt
USING (VALUES
    (1,  'Moody''s', 'Aaa',  1),
    (2,  'Moody''s', 'Aa1',  2),
    (3,  'Moody''s', 'Aa2',  3),
    (4,  'Moody''s', 'Aa3',  4),
    (5,  'Moody''s', 'A1',   5),
    (6,  'Moody''s', 'A2',   6),
    (7,  'Moody''s', 'A3',   7),
    (8,  'Moody''s', 'Baa1', 8),
    (9,  'Moody''s', 'Baa2', 9),
    (10, 'Moody''s', 'Baa3', 10),
    (11, 'Moody''s', 'Ba1',  11),
    (12, 'Moody''s', 'Ba2',  12),
    (13, 'Moody''s', 'Ba3',  13),
    (14, 'Moody''s', 'B1',   14),
    (15, 'Moody''s', 'B2',   15),
    (16, 'Moody''s', 'B3',   16)
) AS src (CreditRatingID, Agency, Rating, RatingRank)
ON tgt.CreditRatingID = src.CreditRatingID
WHEN MATCHED THEN UPDATE SET Agency = src.Agency, Rating = src.Rating, RatingRank = src.RatingRank
WHEN NOT MATCHED THEN INSERT (CreditRatingID, Agency, Rating, RatingRank) VALUES (src.CreditRatingID, src.Agency, src.Rating, src.RatingRank);
GO

-- Credit Ratings — S&P
MERGE silver.CreditRating AS tgt
USING (VALUES
    (101, 'S&P', 'AAA',  1),
    (102, 'S&P', 'AA+',  2),
    (103, 'S&P', 'AA',   3),
    (104, 'S&P', 'AA-',  4),
    (105, 'S&P', 'A+',   5),
    (106, 'S&P', 'A',    6),
    (107, 'S&P', 'A-',   7),
    (108, 'S&P', 'BBB+', 8),
    (109, 'S&P', 'BBB',  9),
    (110, 'S&P', 'BBB-', 10),
    (111, 'S&P', 'BB+',  11),
    (112, 'S&P', 'BB',   12),
    (113, 'S&P', 'BB-',  13),
    (114, 'S&P', 'B+',   14),
    (115, 'S&P', 'B',    15),
    (116, 'S&P', 'B-',   16)
) AS src (CreditRatingID, Agency, Rating, RatingRank)
ON tgt.CreditRatingID = src.CreditRatingID
WHEN MATCHED THEN UPDATE SET Agency = src.Agency, Rating = src.Rating, RatingRank = src.RatingRank
WHEN NOT MATCHED THEN INSERT (CreditRatingID, Agency, Rating, RatingRank) VALUES (src.CreditRatingID, src.Agency, src.Rating, src.RatingRank);
GO

-- States (all 50 + DC)
MERGE silver.State AS tgt
USING (VALUES
    ('AL','Alabama'),('AK','Alaska'),('AZ','Arizona'),('AR','Arkansas'),
    ('CA','California'),('CO','Colorado'),('CT','Connecticut'),('DE','Delaware'),
    ('DC','District of Columbia'),('FL','Florida'),('GA','Georgia'),('HI','Hawaii'),
    ('ID','Idaho'),('IL','Illinois'),('IN','Indiana'),('IA','Iowa'),
    ('KS','Kansas'),('KY','Kentucky'),('LA','Louisiana'),('ME','Maine'),
    ('MD','Maryland'),('MA','Massachusetts'),('MI','Michigan'),('MN','Minnesota'),
    ('MS','Mississippi'),('MO','Missouri'),('MT','Montana'),('NE','Nebraska'),
    ('NV','Nevada'),('NH','New Hampshire'),('NJ','New Jersey'),('NM','New Mexico'),
    ('NY','New York'),('NC','North Carolina'),('ND','North Dakota'),('OH','Ohio'),
    ('OK','Oklahoma'),('OR','Oregon'),('PA','Pennsylvania'),('RI','Rhode Island'),
    ('SC','South Carolina'),('SD','South Dakota'),('TN','Tennessee'),('TX','Texas'),
    ('UT','Utah'),('VT','Vermont'),('VA','Virginia'),('WA','Washington'),
    ('WV','West Virginia'),('WI','Wisconsin'),('WY','Wyoming')
) AS src (StateCode, StateName)
ON tgt.StateCode = src.StateCode
WHEN MATCHED THEN UPDATE SET StateName = src.StateName
WHEN NOT MATCHED THEN INSERT (StateCode, StateName) VALUES (src.StateCode, src.StateName);
GO

PRINT 'Reference data loaded successfully.';
PRINT '  - 4 bond types';
PRINT '  - 5 muni bond categories';
PRINT '  - 32 credit ratings (16 Moody''s + 16 S&P)';
PRINT '  - 51 states (50 + DC)';
GO