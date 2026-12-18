BEGIN;

INSERT INTO movie_halls (hall_number, screen_type, hall_type, sound_system) VALUES
    (1, 'standard', 'regular', 'Dolby Digital'),
    (2, 'imax', 'regular', 'IMAX 12-channel'),
    (3, '4dx', 'regular', 'Dolby Atmos'),
    (4, '3d', 'regular', 'Dolby Atmos'),
    (5, 'standard', 'vip', 'Dolby Atmos'),
    (6, 'standard', 'private', 'Dolby Digital');

INSERT INTO hall_seats (hall_id, row_number, seat_number)
SELECT hall_id, row_number, seat_number
FROM movie_halls
JOIN (VALUES (1, 12, 16), (2, 16, 16), (3, 10, 16), (4, 13, 16), (5, 4, 16), (6, 1, 2))
    AS layouts(hall_number, row_count, seats_per_row) USING (hall_number)
CROSS JOIN generate_series(1, row_count) AS rows(row_number)
CROSS JOIN generate_series(1, seats_per_row) AS seats(seat_number);

INSERT INTO movies (title, genre, duration_minutes, age_rating, premiere_date) VALUES
    ('Проект "Аве Мария"', 'sci-fi', 156, 12, DATE '2026-03-20'),
    ('Прыгуны', 'animation', 105, 6, DATE '2026-03-06'),
    ('Супер Марио: Галактика в кино', 'animation', 98, 6, DATE '2026-04-01'),
    ('Мандалорец и Грогу', 'sci-fi', 132, 12, DATE '2026-05-22'),
    ('История игрушек 5', 'animation', 102, 6, DATE '2026-06-19'),
    ('Голодные игры: Рассвет жатвы', 'action', 158, 16, DATE '2026-11-20'),
    ('Дюна: Часть третья', 'sci-fi', 165, 16, DATE '2026-12-18'),
    ('Мстители: Судный день', 'action', 150, 12, DATE '2026-12-18');

INSERT INTO screenings (movie_id, hall_id, starts_at, ticket_price)
SELECT m.movie_id, h.hall_id, CURRENT_DATE + day_number + starts_at,
       250 + h.hall_number * 50 + slot_number * 60 + CASE WHEN h.hall_type = 'regular' THEN 0 ELSE 400 END
FROM movie_halls h
CROSS JOIN generate_series(-180, 21) AS days(day_number)
CROSS JOIN (VALUES (1, TIME '00:30'), (2, TIME '10:00'), (3, TIME '15:00'), (4, TIME '19:30')) AS slots(slot_number, starts_at)
CROSS JOIN LATERAL (
    SELECT movie_id
    FROM movies
    WHERE premiere_date <= CURRENT_DATE + day_number
    ORDER BY CASE WHEN premiere_date = CURRENT_DATE + day_number AND movie_id % 4 + 1 = h.hall_number THEN 0 ELSE 1 END,
             (movie_id + day_number + 180 + h.hall_number + slot_number) % 8
    LIMIT 1
) m
WHERE day_number <> 0
    AND NOT (h.hall_number = 3 AND day_number BETWEEN 1 AND 7 AND slot_number = 3)
ORDER BY day_number, h.hall_number, slot_number;

INSERT INTO viewers (full_name, birth_date)
SELECT CASE WHEN viewer_number % 2 = 1
            THEN concat_ws(' ', male_names[name_number % 10 + 1], male_patronymics[name_number / 100 % 10 + 1], male_surnames[name_number / 10 % 10 + 1])
            ELSE concat_ws(' ', female_names[name_number % 10 + 1], female_patronymics[name_number / 100 % 10 + 1], female_surnames[name_number / 10 % 10 + 1]) END,
       CASE WHEN viewer_number <= 100000 THEN DATE '1965-01-01' + viewer_number * 37 % 14500
            ELSE CURRENT_DATE - 4000 + viewer_number % 365 END
FROM generate_series(1, 120000) AS viewers(viewer_number)
CROSS JOIN LATERAL (VALUES ((viewer_number - 1) / 2)) AS names(name_number)
CROSS JOIN (VALUES (
    ARRAY['Александр', 'Артём', 'Дмитрий', 'Иван', 'Сергей', 'Максим', 'Михаил', 'Илья', 'Павел', 'Тимофей'],
    ARRAY['Анна', 'Валерия', 'Дарья', 'Екатерина', 'Елена', 'Ирина', 'Ксения', 'Мария', 'Миланья', 'София'],
    ARRAY['Андреевич', 'Александрович', 'Викторович', 'Денисович', 'Иванович', 'Ильич', 'Максимович', 'Олегович', 'Павлович', 'Михайлович'],
    ARRAY['Андреевна', 'Артёмовна', 'Викторовна', 'Денисовна', 'Ивановна', 'Ильинична', 'Николаевна', 'Олеговна', 'Павловна', 'Сергеевна'],
    ARRAY['Дунаев', 'Михайловский', 'Ким', 'Бортич', 'Лебедев', 'Петров', 'Новиков', 'Орлов', 'Смирнов', 'Соколов'],
    ARRAY['Волкова', 'Зайцева', 'Ким', 'Козлова', 'Лебедева', 'Морозова', 'Новикова', 'Орлова', 'Смирнова', 'Соколова']
)) AS names_list(male_names, female_names, male_patronymics, female_patronymics, male_surnames, female_surnames)
ORDER BY viewer_number;

WITH hall_capacities AS (
    SELECT hall_id, count(*) AS capacity FROM hall_seats GROUP BY hall_id
), screening_seats AS (
    SELECT s.screening_id, s.starts_at, s.ticket_price, h.hall_number, hs.seat_id, hc.capacity,
           (hs.row_number - 1) * 16 + hs.seat_number AS seat_position, m.age_rating
    FROM screenings s
    JOIN movies m ON m.movie_id = s.movie_id
    JOIN movie_halls h ON h.hall_id = s.hall_id
    JOIN hall_seats hs ON hs.hall_id = s.hall_id
    JOIN hall_capacities hc ON hc.hall_id = s.hall_id
), seed_tickets AS (
    SELECT *,
           CASE WHEN starts_at >= CURRENT_DATE AND hall_number = 2 THEN 80 + seat_position
                ELSE 1 + (screening_id * 79 + seat_position) % CASE WHEN age_rating <= 6 THEN 120000 ELSE 100000 END END AS viewer_id,
           CASE WHEN starts_at < CURRENT_DATE THEN 'used'
                WHEN hall_number = 1 THEN 'booked' ELSE 'paid' END AS status
    FROM screening_seats
    WHERE (starts_at < CURRENT_DATE AND seat_position <= CASE WHEN hall_number = 1 THEN 184
        ELSE capacity * (45 + EXTRACT(ISODOW FROM starts_at)::int * 4 + screening_id % 9) / 100 END)
        OR (starts_at::date = CURRENT_DATE + 1 AND starts_at::time = TIME '19:30' AND hall_number < 3 AND seat_position <= 3)
)
INSERT INTO tickets (screening_id, seat_id, viewer_id, sales_channel, ticket_type, status, booked_at, paid_at, paid_price)
SELECT screening_id, seat_id, viewer_id,
       CASE WHEN status = 'booked' OR seat_position % 4 <> 0 THEN 'online' ELSE 'box_office' END,
       CASE WHEN viewer_id > 100000 THEN 'child' WHEN seat_position % 7 = 0 THEN 'discounted' ELSE 'adult' END,
       status,
       CASE WHEN status = 'booked' THEN LOCALTIMESTAMP WHEN seat_position % 4 <> 0 THEN LEAST(starts_at - INTERVAL '2 hours', LOCALTIMESTAMP) END,
       CASE WHEN status <> 'booked' THEN LEAST(starts_at - INTERVAL '1 hour', LOCALTIMESTAMP) END,
       CASE WHEN status <> 'booked' THEN ticket_price - CASE WHEN viewer_id > 100000 THEN 100 WHEN seat_position % 7 = 0 THEN 50 ELSE 0 END END
FROM seed_tickets;

INSERT INTO reviews (ticket_id, rating, review_text)
SELECT t.ticket_id, CASE WHEN s.movie_id = 1 THEN 3 + t.ticket_id % 2 ELSE 6 + t.ticket_id % 5 END,
       CASE WHEN s.movie_id = 1 THEN 'Сюжет затянут, концовку слили' ELSE 'Саша Бортич отлично сыграла стакан' END
FROM tickets t
JOIN screenings s ON s.screening_id = t.screening_id
WHERE t.status = 'used' AND t.ticket_id % 5 = 0;

INSERT INTO bar_products (product_name, category, price) VALUES
    ('Сырный попкорн', 'food', 255),
    ('Карамельный попкорн', 'food', 290),
    ('Начос', 'food', 256),
    ('Чипсики', 'food', 228),
    ('Вода', 'drink', 100),
    ('Липтон', 'drink', 67),
    ('Добрый Кола', 'drink', 150);

INSERT INTO bar_sales (product_id, sold_at, quantity, unit_price)
SELECT p.product_id, s.starts_at - INTERVAL '15 minutes', 1 + s.screening_id % 3, p.price
FROM screenings s
JOIN bar_products p ON p.product_id = 1 + s.screening_id % 5
WHERE s.starts_at < CURRENT_DATE;

INSERT INTO loyalty_transactions (ticket_id, points)
SELECT ticket_id, 1
FROM tickets
WHERE status = 'used';

WITH redemption AS (
    UPDATE tickets SET paid_price = paid_price - 10
    WHERE ticket_id = (
        SELECT ticket_id FROM tickets
        WHERE status = 'paid' AND viewer_id IN (SELECT viewer_id FROM tickets WHERE status = 'used')
        ORDER BY ticket_id LIMIT 1
    )
    RETURNING ticket_id
)
INSERT INTO loyalty_transactions (ticket_id, points)
SELECT ticket_id, -1 FROM redemption;

COMMIT;
