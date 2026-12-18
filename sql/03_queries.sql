WITH hall_sizes AS (
    SELECT hall_id, COUNT(*) AS seats FROM hall_seats GROUP BY hall_id
), attendance AS (
    SELECT s.screening_id, s.hall_id, COUNT(t.ticket_id) AS viewers
    FROM screenings s
    LEFT JOIN tickets t ON t.screening_id = s.screening_id AND t.status = 'used'
    WHERE s.starts_at >= date_trunc('week', CURRENT_DATE::timestamp) - INTERVAL '1 week'
        AND s.starts_at < date_trunc('week', CURRENT_DATE::timestamp)
    GROUP BY s.screening_id, s.hall_id
)
SELECT h.hall_number, ROUND(AVG(a.viewers::numeric / hs.seats) * 100, 2) AS average_occupancy
FROM attendance a
JOIN movie_halls h ON h.hall_id = a.hall_id
JOIN hall_sizes hs ON hs.hall_id = a.hall_id
GROUP BY h.hall_number
HAVING AVG(a.viewers::numeric / hs.seats) > 0.9
ORDER BY average_occupancy DESC, h.hall_number;

WITH run_dates AS (
    SELECT movie_id, MIN(starts_at::date) AS first_day, MAX(starts_at::date) AS last_day
    FROM screenings WHERE starts_at < CURRENT_TIMESTAMP::timestamp
    GROUP BY movie_id
)
SELECT m.title, ROUND(AVG(r.rating), 2) AS average_rating
FROM movies m
JOIN run_dates d ON d.movie_id = m.movie_id
JOIN screenings s ON s.movie_id = m.movie_id
JOIN tickets t ON t.screening_id = s.screening_id
JOIN reviews r ON r.ticket_id = t.ticket_id
WHERE d.last_day - d.first_day > 30 AND s.starts_at < CURRENT_TIMESTAMP::timestamp
GROUP BY m.movie_id, m.title
HAVING AVG(r.rating) < 5
ORDER BY average_rating, m.title;

WITH daily_attendance AS (
    SELECT s.starts_at::date AS screening_day, COUNT(t.ticket_id) AS viewers
    FROM screenings s
    LEFT JOIN tickets t ON t.screening_id = s.screening_id AND t.status = 'used'
    WHERE s.starts_at < CURRENT_DATE
    GROUP BY s.starts_at::date
)
SELECT CASE EXTRACT(ISODOW FROM screening_day)
           WHEN 1 THEN 'понедельник' WHEN 2 THEN 'вторник' WHEN 3 THEN 'среда'
           WHEN 4 THEN 'четверг' WHEN 5 THEN 'пятница' WHEN 6 THEN 'суббота'
           ELSE 'воскресенье'
       END AS weekday, ROUND(AVG(viewers), 2) AS average_viewers
FROM daily_attendance
GROUP BY EXTRACT(ISODOW FROM screening_day)
ORDER BY AVG(viewers) DESC, EXTRACT(ISODOW FROM screening_day);

SELECT hs.row_number, hs.seat_number, COUNT(*) AS bookings
FROM tickets t
JOIN hall_seats hs ON hs.seat_id = t.seat_id
WHERE t.booked_at IS NOT NULL
GROUP BY hs.row_number, hs.seat_number
ORDER BY bookings DESC, hs.row_number, hs.seat_number
LIMIT 10;
