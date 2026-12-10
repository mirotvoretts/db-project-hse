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
