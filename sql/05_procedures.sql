CREATE PROCEDURE check_ticket_sale(IN p_screening_id INT, IN p_viewer_id INT, OUT result TEXT)
LANGUAGE plpgsql AS $$
DECLARE
    screening_hall_id INT;
    screening_date DATE;
    minimum_age INT;
    viewer_birth_date DATE;
BEGIN
    SELECT s.hall_id, s.starts_at::date, m.age_rating
    INTO screening_hall_id, screening_date, minimum_age
    FROM screenings s JOIN movies m ON m.movie_id = s.movie_id
    WHERE s.screening_id = p_screening_id;

    IF NOT FOUND THEN
        result := 'Сеанс не найден';
        RETURN;
    END IF;

    SELECT birth_date INTO viewer_birth_date FROM viewers WHERE viewer_id = p_viewer_id;

    IF NOT FOUND THEN
        result := 'Зритель не найден';
        RETURN;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM hall_seats hs
        WHERE hs.hall_id = screening_hall_id AND NOT EXISTS (
            SELECT 1 FROM tickets t WHERE t.screening_id = p_screening_id AND t.seat_id = hs.seat_id
        )
    ) THEN
        result := 'Нет свободных мест';
    ELSIF screening_date < viewer_birth_date + make_interval(years => minimum_age) THEN
        result := 'Зритель малолетка';
    ELSIF EXISTS (
        SELECT 1 FROM tickets WHERE screening_id = p_screening_id AND viewer_id = p_viewer_id AND status = 'booked'
    ) THEN
        result := 'У зрителя уже есть активная бронь на этот сеанс';
    ELSE
        result := 'можно продать';
    END IF;
END;
$$;

CREATE PROCEDURE adjust_schedule(OUT added INT, OUT removed INT, OUT moved INT)
LANGUAGE plpgsql AS $$
DECLARE
    checked_at TIMESTAMP := LOCALTIMESTAMP;
    week_ago TIMESTAMP := checked_at - INTERVAL '7 days';
    week_ahead TIMESTAMP := checked_at + INTERVAL '7 days';
    popular_movie_id INT;
    unpopular_movie_id INT;
    popular_sales NUMERIC;
    unpopular_sales NUMERIC;
    popular_price NUMERIC;
    popular_duration INTERVAL;
BEGIN
    added := 0;
    removed := 0;
    moved := 0;

    LOCK TABLE screenings IN SHARE ROW EXCLUSIVE MODE;
    LOCK TABLE tickets IN SHARE MODE;

    WITH screening_sales AS (
        SELECT s.screening_id, s.movie_id, s.ticket_price, count(t.ticket_id) AS sales
        FROM screenings s
        LEFT JOIN tickets t ON t.screening_id = s.screening_id AND t.status IN ('paid', 'used')
            AND t.paid_at >= week_ago AND t.paid_at < checked_at
        WHERE s.starts_at >= week_ago AND s.starts_at < checked_at
        GROUP BY s.screening_id
    ), movie_sales AS (
        SELECT movie_id, avg(sales) AS sales, round(avg(ticket_price), 2) AS price
        FROM screening_sales GROUP BY movie_id
    )
    SELECT best.movie_id, worst.movie_id, best.sales, worst.sales, best.price
    INTO popular_movie_id, unpopular_movie_id, popular_sales, unpopular_sales, popular_price
    FROM (SELECT * FROM movie_sales ORDER BY sales DESC, movie_id LIMIT 1) best
    CROSS JOIN (SELECT * FROM movie_sales ORDER BY sales, movie_id LIMIT 1) worst;

    IF NOT FOUND OR popular_sales = 0 THEN
        RETURN;
    END IF;

    SELECT make_interval(mins => duration_minutes) INTO popular_duration
    FROM movies WHERE movie_id = popular_movie_id;

    IF unpopular_sales < popular_sales THEN
        DELETE FROM screenings WHERE screening_id = (
            SELECT s.screening_id FROM screenings s
            WHERE s.movie_id = unpopular_movie_id AND s.starts_at > checked_at AND s.starts_at < week_ahead
                AND NOT EXISTS (SELECT 1 FROM tickets t WHERE t.screening_id = s.screening_id)
            ORDER BY s.starts_at, s.screening_id LIMIT 1
        );
        GET DIAGNOSTICS removed = ROW_COUNT;
    END IF;

    WITH hall_sizes AS (
        SELECT hall_id, count(*) AS capacity FROM hall_seats GROUP BY hall_id
    ), better_hall AS (
        SELECT s.screening_id, target_hall.hall_id
        FROM screenings s
        JOIN hall_sizes current_hall ON current_hall.hall_id = s.hall_id
        JOIN movie_halls original ON original.hall_id = s.hall_id
        JOIN movie_halls target ON target.hall_type = original.hall_type AND target.hall_id <> original.hall_id
        JOIN hall_sizes target_hall ON target_hall.hall_id = target.hall_id
        WHERE s.movie_id = popular_movie_id AND s.starts_at > checked_at AND s.starts_at < week_ahead
            AND target_hall.capacity >= popular_sales
            AND abs(target_hall.capacity - popular_sales) < abs(current_hall.capacity - popular_sales)
            AND NOT EXISTS (SELECT 1 FROM tickets t WHERE t.screening_id = s.screening_id)
            AND NOT EXISTS (
                SELECT 1 FROM screenings other JOIN movies m ON m.movie_id = other.movie_id
                WHERE other.hall_id = target_hall.hall_id AND other.starts_at < s.starts_at + popular_duration
                    AND other.starts_at + make_interval(mins => m.duration_minutes) > s.starts_at
            )
        ORDER BY s.starts_at, target_hall.capacity, s.screening_id, target_hall.hall_id LIMIT 1
    )
    UPDATE screenings s SET hall_id = b.hall_id FROM better_hall b WHERE s.screening_id = b.screening_id;
    GET DIAGNOSTICS moved = ROW_COUNT;

    WITH hall_sizes AS (
        SELECT hs.hall_id, count(*) AS capacity FROM hall_seats hs
        JOIN movie_halls h ON h.hall_id = hs.hall_id
        WHERE h.hall_type = 'regular' GROUP BY hs.hall_id
    )
    INSERT INTO screenings (movie_id, hall_id, starts_at, ticket_price)
    SELECT popular_movie_id, h.hall_id, slot.starts_at, popular_price
    FROM hall_sizes h
    CROSS JOIN generate_series(date_trunc('hour', checked_at) + INTERVAL '1 hour', week_ahead, INTERVAL '1 hour') AS slot(starts_at)
    WHERE h.capacity >= popular_sales AND slot.starts_at::time BETWEEN TIME '10:00' AND TIME '22:00'
        AND NOT EXISTS (
            SELECT 1 FROM screenings other JOIN movies m ON m.movie_id = other.movie_id
            WHERE other.hall_id = h.hall_id AND other.starts_at < slot.starts_at + popular_duration
                AND other.starts_at + make_interval(mins => m.duration_minutes) > slot.starts_at
        )
    ORDER BY slot.starts_at, h.capacity, h.hall_id LIMIT 1;
    GET DIAGNOSTICS added = ROW_COUNT;
END;
$$;
