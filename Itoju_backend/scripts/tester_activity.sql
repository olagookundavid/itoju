-- Tester activity report: who actually used the app, day by day.
--
-- READ-ONLY. Lists each account with how many of the last N days it logged
-- anything (a symptom, meal, sleep, medication, exercise, urine, bowel, blood
-- pressure or mood entry) and a day-by-day strip. No health values are shown.
--
-- Only signed-in accounts appear: someone using "Continue without an account"
-- keeps their data on the phone and is invisible here. Entries reach the server
-- when the app syncs, so a day can fill in later; dates are the day the person
-- logged the entry for.
--
-- last_backup is the last time the account's phone uploaded anything (an entry,
-- a setting, a selection). A tester who says they logged "offline" will show an
-- old or empty last_backup; one who backs up but has no entries didn't log.
-- (Backfilled rows from migrations count from the migration date: treat dates
-- before a person joined, or identical across many accounts, as no signal.)
--
-- Runs as-is in any SQL client (Koyeb console, TablePlus, DBeaver, psql).
-- To change the window, edit the 14 in `params` below. CSV from the terminal:
--   psql "$DB_URL" --csv -f scripts/tester_activity.sql > tester_activity.csv

WITH params AS (
    SELECT 14 AS days                      -- <- window length in days
),
entries AS (
    SELECT user_id, date AS day FROM user_symptoms_metric   WHERE deleted_at IS NULL
    UNION ALL SELECT user_id, date FROM user_food_metric       WHERE deleted_at IS NULL
    UNION ALL SELECT user_id, date FROM user_sleep_metric      WHERE deleted_at IS NULL
    UNION ALL SELECT user_id, date FROM user_medication_metric WHERE deleted_at IS NULL
    UNION ALL SELECT user_id, date FROM user_exercise_metric   WHERE deleted_at IS NULL
    UNION ALL SELECT user_id, date FROM user_urine_metric      WHERE deleted_at IS NULL
    UNION ALL SELECT user_id, date FROM user_bowel_metric      WHERE deleted_at IS NULL
    UNION ALL SELECT user_id, date FROM user_bp_metric         WHERE deleted_at IS NULL
    UNION ALL SELECT user_id, granted_at::date FROM user_smiley WHERE deleted_at IS NULL
),
window_days AS (
    SELECT generate_series(CURRENT_DATE - (p.days - 1), CURRENT_DATE, interval '1 day')::date AS day
    FROM params p
),
active AS (
    SELECT DISTINCT e.user_id, e.day
    FROM entries e, params p
    WHERE e.day BETWEEN CURRENT_DATE - (p.days - 1) AND CURRENT_DATE
),
-- The server awards "Login" points on every sign-in (never synced to phones),
-- so these rows show whether and when an account signed in to the app. An
-- account with entries but no recent sign-in is still fine: sessions last 90 days.
-- Every row a phone has sent. server_updated_at is stamped by the server on
-- each write; server-only Login points are excluded (they are written at sign-in).
uploads AS (
    SELECT user_id, server_updated_at AS at FROM user_symptoms_metric
    UNION ALL SELECT user_id, server_updated_at FROM user_food_metric
    UNION ALL SELECT user_id, server_updated_at FROM user_sleep_metric
    UNION ALL SELECT user_id, server_updated_at FROM user_medication_metric
    UNION ALL SELECT user_id, server_updated_at FROM user_exercise_metric
    UNION ALL SELECT user_id, server_updated_at FROM user_urine_metric
    UNION ALL SELECT user_id, server_updated_at FROM user_bowel_metric
    UNION ALL SELECT user_id, server_updated_at FROM user_bp_metric
    UNION ALL SELECT user_id, server_updated_at FROM user_smiley
    UNION ALL SELECT user_id, server_updated_at FROM user_med_reminder
    UNION ALL SELECT user_id, server_updated_at FROM user_trackedmetric
    UNION ALL SELECT user_id, server_updated_at FROM user_conditions
    UNION ALL SELECT user_id, server_updated_at FROM menstruation
    UNION ALL SELECT user_id, server_updated_at FROM bodymeasure
    UNION ALL SELECT user_id, server_updated_at FROM user_point_record
        WHERE scope IS DISTINCT FROM 'Login'
),
sign_ins AS (
    SELECT user_id, count(DISTINCT date) AS sign_in_days, max(date) AS last_sign_in
    FROM user_point_record
    WHERE scope = 'Login'
    GROUP BY user_id
)
SELECT
    u.email,
    u.first_name || ' ' || u.last_name                         AS name,
    u.created_at::date                                         AS joined,
    (SELECT count(*) FROM active a WHERE a.user_id = u.id)     AS days_active,
    (SELECT days FROM params)                                  AS out_of_days,
    (SELECT max(e.day) FROM entries e WHERE e.user_id = u.id)  AS last_logged,
    COALESCE(s.sign_in_days, 0)                                AS sign_in_days,
    s.last_sign_in,
    (SELECT max(up.at) FROM uploads up WHERE up.user_id = u.id)::date AS last_backup,
    -- One character per day, oldest first: X = logged something, . = nothing.
    (SELECT string_agg(CASE WHEN EXISTS (
                SELECT 1 FROM active a WHERE a.user_id = u.id AND a.day = w.day)
             THEN 'X' ELSE '.' END, '' ORDER BY w.day)
       FROM window_days w)                                     AS daily
FROM users u
LEFT JOIN sign_ins s ON s.user_id = u.id
ORDER BY days_active DESC, last_logged DESC NULLS LAST, u.email;
