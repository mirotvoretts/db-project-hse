-- CinemaMax, вариант 9. Установка трёх представлений в одной транзакции.
BEGIN;

-- 1. Цена по расписанию и цены реальных продаж. Один тариф на один сеанс.
CREATE OR REPLACE VIEW v_sales_dynamics AS
WITH shows AS (
    SELECT s.screening_id, s.ticket_price,
           EXTRACT(ISODOW FROM s.starts_at)::int AS dow,
           CASE WHEN s.starts_at::time >= TIME '06:00' AND s.starts_at::time < TIME '12:00' THEN 1
                WHEN s.starts_at::time >= TIME '12:00' AND s.starts_at::time < TIME '18:00' THEN 2
                WHEN s.starts_at::time >= TIME '18:00' AND s.starts_at::time < TIME '23:00' THEN 3
                ELSE 4 END AS period_id,
           COUNT(t.ticket_id) AS sold, COALESCE(SUM(t.paid_price), 0) AS revenue
    FROM screenings s
    LEFT JOIN tickets t ON t.screening_id = s.screening_id AND t.status IN ('paid','used')
    WHERE s.starts_at < LOCALTIMESTAMP
    GROUP BY s.screening_id
)
SELECT dow, (ARRAY['Понедельник','Вторник','Среда','Четверг','Пятница','Суббота','Воскресенье'])[dow] AS weekday,
       period_id, (ARRAY['Утро','День','Вечер','Ночь'])[period_id] AS time_period,
       COUNT(*) AS screenings_count, SUM(sold) AS tickets_sold,
       ROUND(AVG(ticket_price), 2) AS avg_list_price,
       ROUND(SUM(revenue) / NULLIF(SUM(sold), 0), 2) AS avg_paid_price
FROM shows
GROUP BY dow, period_id;

-- 2. Сравнение жанров внутри каждой возрастной маркировки фильма.
CREATE OR REPLACE VIEW v_genre_popularity AS
WITH totals AS (
    SELECT m.age_rating, m.genre, COUNT(t.ticket_id) AS visits
    FROM movies m
    JOIN screenings s USING (movie_id)
    LEFT JOIN tickets t ON t.screening_id = s.screening_id AND t.status = 'used'
    WHERE s.starts_at < LOCALTIMESTAMP
    GROUP BY m.age_rating, m.genre
)
SELECT age_rating, genre, visits,
       DENSE_RANK() OVER (PARTITION BY age_rating ORDER BY visits DESC) AS popularity_rank
FROM totals
WHERE visits > 0;

-- 3. Максимум прогнозной кассы при фиксированных залах, стартах и тарифах.
-- Только свободные для замены сеансы ближайших семи дней, начиная с завтра.
CREATE OR REPLACE VIEW v_optimal_schedule AS
WITH capacity AS (
    SELECT hall_id, COUNT(*) AS seats FROM hall_seats GROUP BY hall_id
), timeline AS (
    -- Соседние сеансы определяем ДО исключения сеансов с билетами.
    SELECT s.*,
           LEAD(starts_at) OVER (PARTITION BY hall_id ORDER BY starts_at) AS next_start,
           MAX(starts_at + m.duration_minutes * INTERVAL '1 minute') OVER (
               PARTITION BY hall_id ORDER BY starts_at
               ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
           ) AS previous_end
    FROM screenings s JOIN movies m USING (movie_id)
), slots AS (
    SELECT s.*, c.seats
    FROM timeline s JOIN capacity c USING (hall_id)
    WHERE s.starts_at >= CURRENT_DATE + 1 AND s.starts_at < CURRENT_DATE + 8
      AND (s.previous_end IS NULL OR s.previous_end <= s.starts_at)
      AND NOT EXISTS (SELECT 1 FROM tickets t WHERE t.screening_id = s.screening_id)
), history AS (
    -- Сеансы без продаж входят в расчёт с нулём.
    SELECT s.screening_id, s.movie_id, s.hall_id, EXTRACT(HOUR FROM s.starts_at) AS hr,
           c.seats, COUNT(t.ticket_id) AS sold
    FROM screenings s
    JOIN capacity c USING (hall_id)
    LEFT JOIN tickets t ON t.screening_id = s.screening_id AND t.status IN ('paid','used')
    WHERE s.starts_at >= CURRENT_DATE - 28 AND s.starts_at < CURRENT_DATE
    GROUP BY s.screening_id, c.seats
), demand AS (
    -- Популярность фильма в этот час в данном зале по доле проданных мест.
    SELECT movie_id, hall_id, hr, COUNT(*) AS sample_size,
           SUM(sold) / SUM(seats) AS fill_rate
    FROM history
    GROUP BY movie_id, hall_id, hr
), candidates AS (
    SELECT s.screening_id, s.starts_at, s.hall_id, s.movie_id AS current_movie_id,
           m.movie_id, m.title, m.duration_minutes, s.ticket_price, s.seats,
           d.sample_size, d.fill_rate, d.fill_rate * s.seats * s.ticket_price AS forecast
    FROM slots s
    JOIN demand d ON d.hall_id = s.hall_id AND d.hr = EXTRACT(HOUR FROM s.starts_at)
    JOIN movies m ON m.movie_id = d.movie_id
    WHERE m.premiere_date <= s.starts_at::date
      AND (s.next_start IS NULL OR
           s.starts_at + m.duration_minutes * INTERVAL '1 minute' <= s.next_start)
), ranked AS (
    SELECT c.*, ROW_NUMBER() OVER (
        PARTITION BY screening_id
        ORDER BY forecast DESC, (movie_id = current_movie_id) DESC, sample_size DESC, movie_id
    ) AS pos
    FROM candidates c
)
SELECT r.screening_id, h.hall_number, r.starts_at,
       r.starts_at + r.duration_minutes * INTERVAL '1 minute' AS ends_at,
       r.current_movie_id, r.movie_id AS recommended_movie_id, r.title AS recommended_title,
       r.sample_size, r.seats, r.ticket_price,
       ROUND(100 * r.fill_rate, 2) AS expected_fill_pct,
       ROUND(r.forecast, 2) AS expected_revenue
FROM ranked r JOIN movie_halls h USING (hall_id)
WHERE r.pos = 1;

COMMIT;
