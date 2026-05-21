CREATE OR ALTER PROCEDURE [dbo].[udp_HxH_Dashboard_Table_Read]
(
    @ItemID     INT,
    @ItemType   VARCHAR(10), -- 'PN' | 'GROUP'
    @AreaID     INT,
    @DateN      DATE
)
AS
BEGIN
    SET NOCOUNT ON;

    ------------------------------------------------------------
    -- 1) DETAIL 
    ------------------------------------------------------------
    EXEC dbo.udp_HxH_Dashboard_Table_Detail_Read
        @ItemID   = @ItemID,
        @ItemType = @ItemType,
        @AreaID   = @AreaID,
        @DateN    = @DateN;

    ------------------------------------------------------------
    -- 2) Time context
    ------------------------------------------------------------
    DECLARE @NowHour INT = DATEPART(HOUR, GETDATE());
    DECLARE @IsToday BIT = CASE WHEN @DateN = CAST(GETDATE() AS DATE) THEN 1 ELSE 0 END;

    ------------------------------------------------------------
    -- 3) Dynamic column builders 
    ------------------------------------------------------------
    DECLARE @cols NVARCHAR(MAX);
    DECLARE @cols_null NVARCHAR(MAX);
    DECLARE @cols_color NVARCHAR(MAX);
    DECLARE @cols_color_null NVARCHAR(MAX);
    DECLARE @cols_sum NVARCHAR(MAX);

    -- ===== =====
    SELECT @cols = STUFF((
        SELECT ',' + QUOTENAME(s.LabelStation)
        FROM dbo.udt_HxH_AreaPNStation aps
        JOIN dbo.udt_HxH_Station s ON s.ID = aps.StationID
        WHERE aps.AreaID = @AreaID
          AND (
                (@ItemType = 'PN'    AND aps.PNID      = @ItemID)
             OR (@ItemType = 'GROUP' AND aps.PNGroupID = @ItemID)
          )
        ORDER BY aps.Priority DESC
        FOR XML PATH(''), TYPE
    ).value('.', 'nvarchar(max)'), 1, 1, '');

    -- ===== COLUMNAS WITH NULL =====
    SELECT @cols_null = STUFF((
        SELECT ', CASE WHEN IsFuture = 1 THEN NULL ELSE ISNULL(' +
               QUOTENAME(s.LabelStation) + ',0) END AS ' +
               QUOTENAME(s.LabelStation)
        FROM dbo.udt_HxH_AreaPNStation aps
        JOIN dbo.udt_HxH_Station s ON s.ID = aps.StationID
        WHERE aps.AreaID = @AreaID
          AND (
                (@ItemType = 'PN'    AND aps.PNID      = @ItemID)
             OR (@ItemType = 'GROUP' AND aps.PNGroupID = @ItemID)
          )
        ORDER BY aps.Priority DESC
        FOR XML PATH(''), TYPE
    ).value('.', 'nvarchar(max)'), 1, 2, '');

    -- ===== COLORS =====
    SELECT @cols_color = STUFF((
        SELECT ', CASE WHEN IsFuture = 1 THEN NULL
                       WHEN ISNULL(' + QUOTENAME(s.LabelStation) + ',0) < (ISNULL(Goal,0) * 0.80) THEN ''WHITE''
                       WHEN ISNULL(' + QUOTENAME(s.LabelStation) + ',0) < ISNULL(Goal,0) THEN ''YELLOW''
                       ELSE ''GREEN'' END AS ' +
               QUOTENAME(s.LabelStation + '_Color')
        FROM dbo.udt_HxH_AreaPNStation aps
        JOIN dbo.udt_HxH_Station s ON s.ID = aps.StationID
        WHERE aps.AreaID = @AreaID
          AND (
                (@ItemType = 'PN'    AND aps.PNID      = @ItemID)
             OR (@ItemType = 'GROUP' AND aps.PNGroupID = @ItemID)
          )
        ORDER BY aps.Priority DESC
        FOR XML PATH(''), TYPE
    ).value('.', 'nvarchar(max)'), 1, 2, '');

    -- ===== COLORS NULL TOTALS =====
    SELECT @cols_color_null = STUFF((
        SELECT ', NULL AS ' + QUOTENAME(s.LabelStation + '_Color')
        FROM dbo.udt_HxH_AreaPNStation aps
        JOIN dbo.udt_HxH_Station s ON s.ID = aps.StationID
        WHERE aps.AreaID = @AreaID
          AND (
                (@ItemType = 'PN'    AND aps.PNID      = @ItemID)
             OR (@ItemType = 'GROUP' AND aps.PNGroupID = @ItemID)
          )
        ORDER BY aps.Priority DESC
        FOR XML PATH(''), TYPE
    ).value('.', 'nvarchar(max)'), 1, 2, '');

    -- ===== SUM TOTALS =====
    SELECT @cols_sum = STUFF((
        SELECT ', SUM(ISNULL(' + QUOTENAME(s.LabelStation) + ',0)) AS ' +
               QUOTENAME(s.LabelStation)
        FROM dbo.udt_HxH_AreaPNStation aps
        JOIN dbo.udt_HxH_Station s ON s.ID = aps.StationID
        WHERE aps.AreaID = @AreaID
          AND (
                (@ItemType = 'PN'    AND aps.PNID      = @ItemID)
             OR (@ItemType = 'GROUP' AND aps.PNGroupID = @ItemID)
          )
        ORDER BY aps.Priority DESC
        FOR XML PATH(''), TYPE
    ).value('.', 'nvarchar(max)'), 1, 2, '');

    ------------------------------------------------------------
-- 3.1) Fallback
------------------------------------------------------------
IF @cols IS NULL OR LTRIM(RTRIM(@cols)) = ''
BEGIN
    -- COLUMN dummy 
    SET @cols = '[__NO_STATION__]';

    SET @cols_null =
        'NULL AS [__NO_STATION__]';

    SET @cols_color =
        'NULL AS [__NO_STATION___Color]';

    SET @cols_color_null =
        'NULL AS [__NO_STATION___Color]';

    SET @cols_sum =
        '0 AS [__NO_STATION__]';
END

    ------------------------------------------------------------
    -- 4) Dynamic SQL BODY
    ------------------------------------------------------------
    DECLARE @sql NVARCHAR(MAX) = '
    WITH Hours AS (
        SELECT TOP (24)
            (ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 + 6) % 24 AS Hour,
            FORMAT(DATEADD(HOUR,
                (ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 + 6) % 24,
                CAST(@DateN AS DATETIME2)), ''hh tt'') AS HourLabel
        FROM sys.objects
    ),
    Prod AS (
        SELECT d.Hour, d.LabelStation, COUNT(*) Qty
        FROM ##HxH_Dashboard_Detail d
        WHERE d.CountsInDashboard = 1
        GROUP BY d.Hour, d.LabelStation
    ),
    Pivoted AS (
        SELECT Hour, ' + @cols + '
        FROM Prod
        PIVOT (SUM(Qty) FOR LabelStation IN (' + @cols + ')) p
    ),
    Totals AS (
        SELECT Hour, COUNT(*) AS Total
        FROM ##HxH_Dashboard_Detail
        WHERE CountsInDashboard = 1 AND Priority = 1
        GROUP BY Hour
    ),
    Goals AS (
        SELECT DATEPART(HOUR, ta.StartTime) AS Hour, ta.Quantity AS Goal
        FROM dbo.udt_HxH_TargetActivity ta
        JOIN dbo.udt_HxH_TargetArea tar ON tar.TargetID = ta.TargetID
        WHERE tar.AreaID = ' + CAST(@AreaID AS NVARCHAR(10)) + '
    ),
    Comments AS (
        SELECT
            c.Hour,
            CONCAT(c.Comment, '' - '', c.CreatedBy, '' - '', ISNULL(CAST(c.Minute AS VARCHAR(10)),''0''), '' min'') AS Comment,
            c.Minute
        FROM dbo.udt_HxH_Comments c
        WHERE c.AreaID = ' + CAST(@AreaID AS NVARCHAR(10)) + '
          AND c.CommentDate = @DateN
          AND (
                (''' + @ItemType + ''' = ''PN''    AND c.PNID      = ' + CAST(@ItemID AS NVARCHAR(10)) + ')
             OR (''' + @ItemType + ''' = ''GROUP'' AND c.PNGroupID = ' + CAST(@ItemID AS NVARCHAR(10)) + ')
          )
    ),
    Base AS (
        SELECT
            h.Hour,
            h.HourLabel,
            CASE WHEN ' + CAST(@IsToday AS NVARCHAR(1)) + ' = 1 AND
                      CASE WHEN h.Hour >= 6 THEN h.Hour ELSE h.Hour + 24 END >
                      CASE WHEN ' + CAST(@NowHour AS NVARCHAR(2)) + ' >= 6 THEN ' + CAST(@NowHour AS NVARCHAR(2)) + ' ELSE ' + CAST(@NowHour AS NVARCHAR(2)) + ' + 24 END
                 THEN 1 ELSE 0 END AS IsFuture,
            ' + @cols + ',
            t.Total,
            g.Goal,
            c.Comment,
            c.Minute
        FROM Hours h
        LEFT JOIN Pivoted p ON p.Hour = h.Hour
        LEFT JOIN Totals t ON t.Hour = h.Hour
        LEFT JOIN Goals g ON g.Hour = h.Hour
        LEFT JOIN Comments c ON c.Hour = h.Hour
    ),
    Final AS (
        SELECT
            CASE WHEN Hour >= 6 THEN Hour - 5 ELSE Hour + 19 END AS Hour,
            HourLabel,
            ' + @cols_null + ',
            ' + @cols_color + ',
            CASE WHEN IsFuture = 1 THEN NULL ELSE ISNULL(Total,0) END AS Total,
            CASE WHEN IsFuture = 1 THEN NULL ELSE ISNULL(Goal,0) END AS Goal,
            CASE WHEN IsFuture = 1 THEN NULL ELSE ISNULL(Total,0)-ISNULL(Goal,0) END AS Delta,
            CASE WHEN IsFuture = 1 THEN NULL ELSE
                CASE WHEN (ISNULL(Total,0)-ISNULL(Goal,0)) < (ISNULL(Goal,0)*-0.20) THEN ''WHITE''
                     WHEN (ISNULL(Total,0)-ISNULL(Goal,0)) < 0 THEN ''YELLOW''
                     ELSE ''GREEN'' END END AS DeltaColor,
            Comment,
            NULL AS TimeOut
        FROM Base

        UNION ALL

        SELECT
            99,
            ''TOTALS'',
            ' + @cols_sum + ',
            ' + @cols_color_null + ',
            COALESCE(SUM(Total),0),
            COALESCE(SUM(Goal),0),
            COALESCE(SUM(Total),0)-COALESCE(SUM(Goal),0),
            CASE WHEN (COALESCE(SUM(Total),0)-COALESCE(SUM(Goal),0)) < (COALESCE(SUM(Goal),0)*-0.20) THEN ''WHITE''
                 WHEN (COALESCE(SUM(Total),0)-COALESCE(SUM(Goal),0)) < 0 THEN ''YELLOW''
                 ELSE ''GREEN'' END,
            NULL AS Comment,
            SUM(ISNULL(Minute,0)) AS TimeOut
        FROM Base
        WHERE IsFuture = 0
    )
    SELECT *
    FROM Final
    ORDER BY Hour;';

    EXEC sp_executesql @sql, N'@DateN DATE', @DateN = @DateN;
END;
