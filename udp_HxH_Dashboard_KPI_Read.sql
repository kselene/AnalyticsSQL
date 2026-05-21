
-- udp_HxH_Dashboard_KPI_Read
-- FINAL version aligned 1:1 with legacy IIS logic
-- Uses udp_HxH_Dashboard_Output as single source of truth
-- Applies:
--  * First-pass logic (already in Output)
--  * FAIL exclusion
--  * Panel/Lot exclusion
--  * 06:00–05:59 production window
--  * Same 80% color logic

CREATE OR ALTER   PROCEDURE [dbo].[udp_HxH_Dashboard_KPI_Read]
(
    @ItemID     INT,          -- GROUP or PN identifier
    @ItemType   VARCHAR(10),  -- 'GROUP' | 'PN'
    @AreaID     INT,
    @DateN      DATE
)
AS
BEGIN
    SET NOCOUNT ON;

    ------------------------------------------------------------
    -- 1) Materialize DETAIL (already filtered via Output)
    ------------------------------------------------------------
    EXEC dbo.udp_HxH_Dashboard_Table_Detail_Read
        @ItemID   = @ItemID,
        @ItemType = @ItemType,
        @AreaID   = @AreaID,
        @DateN    = @DateN;

    ------------------------------------------------------------
    -- 2) Determine time context (shift 06:00)
    ------------------------------------------------------------
    DECLARE @NowHour INT = DATEPART(HOUR, GETDATE());
    DECLARE @IsToday BIT = CASE WHEN @DateN = CAST(GETDATE() AS DATE) THEN 1 ELSE 0 END;

    ------------------------------------------------------------
    -- 3) REAL production (only first-pass, non-future hours)
    ------------------------------------------------------------
    DECLARE @Real INT;

    SELECT @Real = COUNT(*)
    FROM ##HxH_Dashboard_Detail d
    WHERE d.CountsInDashboard = 1
      AND d.Priority = 1
      AND (
            @IsToday = 0
            OR
            CASE WHEN d.Hour >= 6 THEN d.Hour ELSE d.Hour + 24 END <=
            CASE WHEN @NowHour >= 6 THEN @NowHour ELSE @NowHour + 24 END
          );

    ------------------------------------------------------------
    -- 4) DAILY GOAL (full shift)
    ------------------------------------------------------------
    DECLARE @DailyGoal INT;

    SELECT @DailyGoal = COALESCE(SUM(ta.Quantity),0)
    FROM dbo.udt_HxH_TargetActivity ta
    JOIN dbo.udt_HxH_TargetArea tar ON tar.TargetID = ta.TargetID
    WHERE tar.AreaID = @AreaID;

    ------------------------------------------------------------
    -- 5) HOUR GOAL (up to current hour if today)
    ------------------------------------------------------------
    DECLARE @HourGoal INT;

    SELECT @HourGoal = COALESCE(SUM(ta.Quantity),0)
    FROM dbo.udt_HxH_TargetActivity ta
    JOIN dbo.udt_HxH_TargetArea tar ON tar.TargetID = ta.TargetID
    WHERE tar.AreaID = @AreaID
      AND (
            @IsToday = 0
            OR
            CASE
                WHEN DATEPART(HOUR, ta.StartTime) >= 6
                    THEN DATEPART(HOUR, ta.StartTime)
                ELSE DATEPART(HOUR, ta.StartTime) + 24
            END
            <=
            CASE WHEN @NowHour >= 6 THEN @NowHour ELSE @NowHour + 24 END
          );

    ------------------------------------------------------------
    -- 6) Output KPIs (exact IIS color logic)
    ------------------------------------------------------------
    SELECT 'DAILY_GOAL' AS KPI, @DailyGoal AS VALUE, 'GREEN' AS COLOR

    UNION ALL

    SELECT 'REAL', @Real,
        CASE
            WHEN @Real < (@DailyGoal * 0.80) THEN 'WHITE'
            WHEN @Real < @DailyGoal THEN 'YELLOW'
            ELSE 'GREEN'
        END

    UNION ALL

    SELECT 'DELTA_DAILY', (@Real - @DailyGoal),
        CASE
            WHEN (@Real - @DailyGoal) < (@DailyGoal * -0.20) THEN 'WHITE'
            WHEN (@Real - @DailyGoal) < 0 THEN 'YELLOW'
            ELSE 'GREEN'
        END

    UNION ALL

    SELECT 'HOUR_GOAL', @HourGoal, 'GREEN'

    UNION ALL

    SELECT 'DELTA_HOUR', (@Real - @HourGoal),
        CASE
            WHEN (@Real - @HourGoal) < (@HourGoal * -0.20) THEN 'WHITE'
            WHEN (@Real - @HourGoal) < 0 THEN 'YELLOW'
            ELSE 'GREEN'
        END;

END;
