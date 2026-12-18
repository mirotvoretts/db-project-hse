CREATE VIEW ticket_price_dynamics AS
WITH prices AS (
    SELECT EXTRACT(ISODOW FROM starts_at)::int AS weekday_number, ticket_price,
           CASE WHEN starts_at::time < TIME '06:00' THEN 'ночь'
                WHEN starts_at::time < TIME '12:00' THEN 'утро'
                WHEN starts_at::time < TIME '18:00' THEN 'день'
                ELSE 'вечер' END AS time_of_day
    FROM screenings
)
SELECT weekday_number,
       CASE weekday_number
           WHEN 1 THEN 'понедельник' WHEN 2 THEN 'вторник' WHEN 3 THEN 'среда'
           WHEN 4 THEN 'четверг' WHEN 5 THEN 'пятница' WHEN 6 THEN 'суббота'
           ELSE 'воскресенье'
       END AS weekday, time_of_day, ROUND(AVG(ticket_price), 2) AS average_ticket_price
FROM prices
GROUP BY weekday_number, time_of_day;

CREATE VIEW genre_popularity AS
WITH genre_viewers AS (
    SELECT m.age_rating, m.genre, COUNT(*) AS viewers
    FROM movies m
    JOIN screenings s ON s.movie_id = m.movie_id
    JOIN tickets t ON t.screening_id = s.screening_id
    WHERE t.status = 'used' AND s.starts_at < CURRENT_TIMESTAMP::timestamp
    GROUP BY m.age_rating, m.genre
), ranked_genres AS (
    SELECT age_rating, genre, viewers,
           RANK() OVER (PARTITION BY age_rating ORDER BY viewers DESC) AS genre_rank
    FROM genre_viewers
)
SELECT age_rating, genre, viewers FROM ranked_genres WHERE genre_rank = 1;

CREATE VIEW optimal_schedule AS
WITH hall_sizes AS (
    SELECT hall_id, COUNT(*) AS seats FROM hall_seats GROUP BY hall_id
), screening_times AS (
    SELECT s.screening_id, s.movie_id, s.hall_id, s.starts_at, s.ticket_price, m.duration_minutes,
           CASE WHEN s.starts_at::time < TIME '06:00' THEN 'ночь'
                WHEN s.starts_at::time < TIME '12:00' THEN 'утро'
                WHEN s.starts_at::time < TIME '18:00' THEN 'день'
                ELSE 'вечер' END AS time_of_day
    FROM screenings s
    JOIN movies m ON m.movie_id = s.movie_id
), attendance AS (
    SELECT s.movie_id, s.time_of_day, COUNT(t.ticket_id) AS viewers
    FROM screening_times s
    LEFT JOIN tickets t ON t.screening_id = s.screening_id AND t.status = 'used'
    WHERE s.starts_at + make_interval(mins => s.duration_minutes) <= CURRENT_TIMESTAMP::timestamp
    GROUP BY s.screening_id, s.movie_id, s.time_of_day
), movie_demand AS (
    SELECT movie_id, AVG(viewers) AS viewers FROM attendance GROUP BY movie_id
), time_demand AS (
    SELECT movie_id, time_of_day, AVG(viewers) AS viewers FROM attendance GROUP BY movie_id, time_of_day
), future_screenings AS (
    SELECT s.*, (SELECT COUNT(*) FROM tickets t WHERE t.screening_id = s.screening_id) AS reserved_seats
    FROM screening_times s
    WHERE s.starts_at > CURRENT_TIMESTAMP::timestamp
), candidates AS (
    SELECT s.screening_id, s.movie_id AS planned_movie_id, h.hall_number, s.starts_at, s.ticket_price,
           m.movie_id, m.title,
           LEAST(hs.seats, GREATEST(s.reserved_seats, ROUND(COALESCE(td.viewers, md.viewers, 0)))) AS expected_viewers
    FROM future_screenings s
    JOIN movie_halls h ON h.hall_id = s.hall_id
    JOIN hall_sizes hs ON hs.hall_id = s.hall_id
    JOIN movies m ON m.premiere_date <= s.starts_at::date AND m.duration_minutes <= s.duration_minutes
        AND (s.reserved_seats = 0 OR m.movie_id = s.movie_id)
    LEFT JOIN movie_demand md ON md.movie_id = m.movie_id
    LEFT JOIN time_demand td ON td.movie_id = m.movie_id AND td.time_of_day = s.time_of_day
), ranked_candidates AS (
    SELECT *, expected_viewers * ticket_price AS expected_revenue,
           ROW_NUMBER() OVER (
               PARTITION BY screening_id
               ORDER BY expected_viewers * ticket_price DESC,
                        CASE WHEN movie_id = planned_movie_id THEN 0 ELSE 1 END, movie_id
           ) AS movie_rank
    FROM candidates
)
SELECT screening_id, hall_number, starts_at, movie_id, title, ticket_price, expected_viewers, expected_revenue
FROM ranked_candidates
WHERE movie_rank = 1;
