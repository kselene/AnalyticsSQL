

CREATE OR ALTER PROCEDURE [dbo].[udp_HxH_Dashboard_Output]
(
    @DateStart        DATETIME2(0),
    @DateEnd          DATETIME2(0),
    @PartNumbersCSV   NVARCHAR(MAX),
    @StationIDsCSV    NVARCHAR(MAX)
)
AS
BEGIN
    SET NOCOUNT ON;

    ------------------------------------------------------------
    -- Split PartNumbers CSV
    ------------------------------------------------------------
    DECLARE @PartNumbers TABLE (
        PartNumber NVARCHAR(200) PRIMARY KEY
    );

    IF @PartNumbersCSV IS NOT NULL AND LEN(@PartNumbersCSV) > 0
    BEGIN
        DECLARE @p NVARCHAR(MAX) = @PartNumbersCSV;
        DECLARE @ppos INT;
        DECLARE @pval NVARCHAR(200);

        WHILE LEN(@p) > 0
        BEGIN
            SET @ppos = CHARINDEX(',', @p);
            SET @pval = LTRIM(RTRIM(CASE WHEN @ppos = 0 THEN @p ELSE SUBSTRING(@p, 1, @ppos - 1) END));

            IF LEN(@pval) > 0 AND NOT EXISTS (SELECT 1 FROM @PartNumbers WHERE PartNumber = @pval)
                INSERT INTO @PartNumbers VALUES (@pval);

            IF @ppos = 0 BREAK;
            SET @p = SUBSTRING(@p, @ppos + 1, LEN(@p));
        END;
    END;

    ------------------------------------------------------------
    -- Split StationIDs CSV
    ------------------------------------------------------------
    DECLARE @StationIDs TABLE (
        StationID INT PRIMARY KEY
    );

    IF @StationIDsCSV IS NOT NULL AND LEN(@StationIDsCSV) > 0
    BEGIN
        DECLARE @s NVARCHAR(MAX) = @StationIDsCSV;
        DECLARE @spos INT;
        DECLARE @sval NVARCHAR(50);

        WHILE LEN(@s) > 0
        BEGIN
            SET @spos = CHARINDEX(',', @s);
            SET @sval = LTRIM(RTRIM(CASE WHEN @spos = 0 THEN @s ELSE SUBSTRING(@s, 1, @spos - 1) END));

            IF TRY_CAST(@sval AS INT) IS NOT NULL AND NOT EXISTS (
                SELECT 1 FROM @StationIDs WHERE StationID = CAST(@sval AS INT)
            )
                INSERT INTO @StationIDs VALUES (CAST(@sval AS INT));

            IF @spos = 0 BREAK;
            SET @s = SUBSTRING(@s, @spos + 1, LEN(@s));
        END;
    END;

    ------------------------------------------------------------
    -- FIRST PASS with legacy exclusions applied
    ------------------------------------------------------------
;WITH Passes AS (
        SELECT
            h.UnitID,
            p.PartNumber               AS PartNumber,
            h.StationID,
            us.ID                      AS UnitStateID,
            us.Description             AS UnitStateDesc,
            h.ExitTime,
            DATEPART(HOUR, h.ExitTime) AS Hour24,

            ROW_NUMBER() OVER (
                PARTITION BY h.UnitID, h.StationID
                ORDER BY h.ExitTime
            ) AS rn
        FROM dbo.MES_History h        WITH (NOLOCK)
        JOIN dbo.MES_Part p           WITH (NOLOCK) ON p.ID = h.PartID
        JOIN dbo.MES_UnitState us     WITH (NOLOCK) ON us.ID = h.UnitStateID
        JOIN dbo.MES_SerialNumber sn  WITH (NOLOCK) ON sn.UnitID = h.UnitID
        WHERE
            h.ExitTime >= @DateStart
            AND h.ExitTime <  @DateEnd

            -- Exclude FAIL unit states
            AND us.Description NOT LIKE '%fail%'

            -- Exclude panel / lot / placeholder serials
            AND sn.Value NOT LIKE '%Panel%'
            AND sn.Value NOT LIKE 'P%'
            AND sn.Value NOT LIKE '&&PH%'
            AND sn.Value NOT LIKE 'LOT%'

            -- Filter Part Numbers
            AND EXISTS (
                SELECT 1 FROM @PartNumbers pn WHERE pn.PartNumber = p.PartNumber
            )

            -- Filter Stations
            AND EXISTS (
                SELECT 1 FROM @StationIDs sid WHERE sid.StationID = h.StationID
            )
    )

    ------------------------------------------------------------
    -- FINAL OUTPUT
    ------------------------------------------------------------
    SELECT
        UnitID,
        PartNumber,
        StationID,
        UnitStateID,
        UnitStateDesc,
        ExitTime,
        Hour24
    FROM Passes
    WHERE rn = 1
    ORDER BY ExitTime;

END;
