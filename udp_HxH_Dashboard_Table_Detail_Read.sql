
CREATE OR ALTER PROCEDURE [dbo].[udp_HxH_Dashboard_Table_Detail_Read]
(
    @ItemID     INT,          -- PNID o PNGroupID
    @ItemType   VARCHAR(10),  -- 'PN' | 'GROUP'
    @AreaID     INT,
    @DateN      DATE
)
AS
BEGIN
    SET NOCOUNT ON;

    ------------------------------------------------------------
    -- 0)  (06:00 – 05:59)
    ------------------------------------------------------------
    DECLARE @DateStart DATETIME2(0) =
        DATEADD(HOUR, 6, CAST(@DateN AS DATETIME2(0)));

    DECLARE @DateEnd DATETIME2(0) =
        DATEADD(HOUR, 6, DATEADD(DAY, 1, CAST(@DateN AS DATETIME2(0))));

    ------------------------------------------------------------
    -- 1) Resolve PartNumbers (PN o PNGroup)
    ------------------------------------------------------------
    DECLARE @PartNumbers TABLE (
        PartNumber NVARCHAR(200) PRIMARY KEY
    );

    IF @ItemType = 'PN'
    BEGIN
        INSERT INTO @PartNumbers (PartNumber)
        SELECT p.PartNumber
        FROM dbo.udt_HxH_PN p
        WHERE p.ID = @ItemID;
    END
    ELSE
    BEGIN
        INSERT INTO @PartNumbers (PartNumber)
        SELECT p.PartNumber
        FROM dbo.udt_HxH_PN p
        WHERE p.PNGroupID = @ItemID;
    END;

    ------------------------------------------------------------
    -- 2) Resolve stations (StationID REAL + Priority)
    ------------------------------------------------------------
    DECLARE @Stations TABLE (
        StationID INT PRIMARY KEY,  -- StationID
        Priority  INT
    );

    INSERT INTO @Stations (StationID, Priority)
    SELECT DISTINCT
        s.StationID,
        aps.Priority
    FROM dbo.udt_HxH_AreaPNStation aps
    JOIN dbo.udt_HxH_Station s
        ON s.ID = aps.StationID     -- ID → StationID
    WHERE
        aps.AreaID = @AreaID
        AND (
            (@ItemType = 'PN'    AND aps.PNID      = @ItemID)
            OR
            (@ItemType = 'GROUP' AND aps.PNGroupID = @ItemID)
        );

    ------------------------------------------------------------
    -- 3) Build CSVs Output
    ------------------------------------------------------------
    DECLARE @PartNumbersCSV NVARCHAR(MAX);
    DECLARE @StationIDsCSV  NVARCHAR(MAX);

    SELECT @PartNumbersCSV =
        STUFF((
            SELECT ',' + PartNumber
            FROM @PartNumbers
            FOR XML PATH(''), TYPE
        ).value('.', 'nvarchar(max)'), 1, 1, '');

    SELECT @StationIDsCSV =
        STUFF((
            SELECT ',' + CAST(StationID AS VARCHAR(20))
            FROM @Stations
            FOR XML PATH(''), TYPE
        ).value('.', 'nvarchar(max)'), 1, 1, '');

    ------------------------------------------------------------
    -- 4) Execute OUTPUT
    ------------------------------------------------------------
    CREATE TABLE #RawDetail
    (
        UnitID        INT,
        PartNumber    NVARCHAR(200),
        StationID     INT,
        UnitStateID   INT,
        UnitStateDesc NVARCHAR(200),
        ExitTime      DATETIME2(0),
        Hour24        INT
    );

    INSERT INTO #RawDetail
    EXEC dbo.udp_HxH_Dashboard_Output
        @DateStart      = @DateStart,
        @DateEnd        = @DateEnd,
        @PartNumbersCSV = @PartNumbersCSV,
        @StationIDsCSV  = @StationIDsCSV;

    ------------------------------------------------------------
    -- 5) Result
    ------------------------------------------------------------
    IF OBJECT_ID('tempdb..##HxH_Dashboard_Detail') IS NOT NULL
        DROP TABLE ##HxH_Dashboard_Detail;

    SELECT
        @DateN            AS WorkDate,
        rd.Hour24         AS [Hour],
        rd.PartNumber,

        rd.StationID,
        st.StationName,
        st.LabelStation,
        s.Priority,

        rd.UnitStateID,
        rd.UnitStateDesc,
        rd.UnitID,
        rd.ExitTime,

        CASE
            WHEN EXISTS (
                SELECT 1
                FROM dbo.udt_HxH_StationUnitstate su
                WHERE su.StationID = rd.StationID
                  AND su.UnitState = 'ALL'
            )
            OR EXISTS (
                SELECT 1
                FROM dbo.udt_HxH_StationUnitstate su
                WHERE su.StationID = rd.StationID
                  AND su.UnitState = rd.UnitStateDesc
            )
            THEN 1
            ELSE 0
        END AS CountsInDashboard

    INTO ##HxH_Dashboard_Detail
    FROM #RawDetail rd
    JOIN dbo.udt_HxH_Station st
        ON st.StationID = rd.StationID
    JOIN @Stations s
        ON s.StationID = rd.StationID;

END;
