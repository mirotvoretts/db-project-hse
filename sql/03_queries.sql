-- CinemaMax, вариант 9. PostgreSQL. Каждый запрос запускается отдельно.

-- 1. Средняя фактическая заполняемость за семь полных дней до сегодня.
WITH capacity AS (
    SELECT hall_id, COUNT(*) AS seats
    FROM hall_seats
    GROUP BY hall_id
), per_show AS (
    SELECT s.screening_id, s.hall_id, COUNT(t.ticket_id) AS visits
    FROM screenings s
    LEFT JOIN tickets t ON t.screening_id = s.screening_id AND t.status = 'used'
    WHERE s.starts_at >= CURRENT_DATE - 7 AND s.starts_at < CURRENT_DATE
    GROUP BY s.screening_id, s.hall_id
)
SELECT h.hall_number, ROUND(100 * AVG(p.visits) / c.seats, 2) AS avg_occupancy_pct
FROM per_show p
JOIN capacity c USING (hall_id)
JOIN movie_halls h USING (hall_id)
GROUP BY h.hall_number, c.seats
HAVING AVG(p.visits) > 0.90 * c.seats
ORDER BY avg_occupancy_pct DESC, h.hall_number;

-- 2. Более 30 разных дат фактического показа и средняя оценка строго ниже 5.
-- LEFT JOIN сохраняет дни без отзывов. AVG пропускает отсутствующие оценки.
SELECT m.title, ROUND(AVG(r.rating), 2) AS avg_rating
FROM movies m
JOIN screenings s USING (movie_id)
LEFT JOIN tickets t USING (screening_id)
LEFT JOIN reviews r USING (ticket_id)
WHERE s.starts_at < LOCALTIMESTAMP
GROUP BY m.movie_id, m.title
HAVING COUNT(DISTINCT s.starts_at::date) > 30 AND AVG(r.rating) < 5
ORDER BY AVG(r.rating), m.movie_id;

-- 3. Все дни-лидеры по среднему числу посещений за день работы.
WITH daily AS (
    SELECT s.starts_at::date AS show_date, COUNT(t.ticket_id) AS visits
    FROM screenings s
    LEFT JOIN tickets t ON t.screening_id = s.screening_id AND t.status = 'used'
    WHERE s.starts_at < CURRENT_DATE
    GROUP BY s.starts_at::date
), weekdays AS (
    SELECT EXTRACT(ISODOW FROM show_date)::int AS dow, AVG(visits) AS mean_visits
    FROM daily
    GROUP BY 1
)
SELECT (ARRAY['Понедельник','Вторник','Среда','Четверг','Пятница','Суббота','Воскресенье'])[dow]
           AS weekday, ROUND(mean_visits, 2) AS avg_viewers
FROM weekdays
WHERE mean_visits = (SELECT MAX(mean_visits) FROM weekdays)
ORDER BY dow;

-- 4. Топ-10 физических мест. Номер зала отличает одинаковые координаты.
SELECT h.hall_number, hs.row_number, hs.seat_number, COUNT(*) AS bookings
FROM tickets t
JOIN hall_seats hs USING (seat_id)
JOIN movie_halls h USING (hall_id)
WHERE t.booked_at IS NOT NULL AND t.booked_at <= LOCALTIMESTAMP
GROUP BY h.hall_number, hs.row_number, hs.seat_number
ORDER BY bookings DESC, h.hall_number, hs.row_number, hs.seat_number
LIMIT 10;
