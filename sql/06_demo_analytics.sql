-- Демонстрация после 04_views.sql. Данные не меняются.
SELECT * FROM v_sales_dynamics ORDER BY dow, period_id;

SELECT * FROM v_genre_popularity
WHERE popularity_rank = 1 ORDER BY age_rating, genre;

SELECT * FROM v_optimal_schedule ORDER BY starts_at, hall_number LIMIT 12;

-- Контроль результатов. В последних трёх столбцах ожидаются нули.
WITH plan AS (
    SELECT p.*, LEAD(starts_at) OVER (PARTITION BY hall_number ORDER BY starts_at) AS following
    FROM v_optimal_schedule p
)
SELECT COUNT(*) AS recommendations,
       COUNT(*) FILTER (WHERE current_movie_id <> recommended_movie_id) AS changes,
       COUNT(*) - COUNT(DISTINCT screening_id) AS duplicates,
       COUNT(*) FILTER (WHERE EXISTS (
           SELECT 1 FROM tickets t WHERE t.screening_id = p.screening_id
       )) AS locked_slots,
       COUNT(*) FILTER (WHERE ends_at > following OR EXISTS (
           SELECT 1 FROM screenings s JOIN movie_halls h USING (hall_id)
           WHERE h.hall_number = p.hall_number AND s.starts_at > p.starts_at
             AND s.starts_at < p.ends_at
       )) AS overlaps
FROM plan p;
