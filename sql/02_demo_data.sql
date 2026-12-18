BEGIN;

INSERT INTO movie_halls (hall_number, screen_type, hall_type, sound_system) VALUES
    (1, 'standard', 'regular', 'Dolby Digital'),
    (2, 'imax', 'regular', 'IMAX 12-channel'),
    (3, '4dx', 'regular', 'Dolby Atmos'),
    (4, '3d', 'regular', 'Dolby Atmos'),
    (5, 'standard', 'vip', 'Dolby Atmos'),
    (6, 'standard', 'private', 'Dolby Digital');

WITH layouts (hall_number, row_count, seats_per_row) AS (
    VALUES (1, 12, 16), (2, 16, 16), (3, 10, 16), (4, 13, 16), (5, 4, 16), (6, 1, 2)
)
INSERT INTO hall_seats (hall_id, row_number, seat_number)
SELECT hall_id, row_number, seat_number
FROM movie_halls
JOIN layouts USING (hall_number)
CROSS JOIN generate_series(1, 16) AS rows(row_number)
CROSS JOIN generate_series(1, 16) AS seats(seat_number)
WHERE row_number <= row_count AND seat_number <= seats_per_row;

INSERT INTO movies (title, genre, duration_minutes, age_rating, premiere_date) VALUES
    ('Проект "Аве Мария"', 'sci-fi', 156, 12, DATE '2026-03-20'),
    ('Прыгуны', 'animation', 105, 6, DATE '2026-03-06'),
    ('Супер Марио: Галактика в кино', 'animation', 98, 6, DATE '2026-04-01'),
    ('Мандалорец и Грогу', 'sci-fi', 132, 12, DATE '2026-05-22'),
    ('История игрушек 5', 'animation', 102, 6, DATE '2026-06-19'),
    ('Голодные игры: Рассвет жатвы', 'action', 158, 16, DATE '2026-11-20'),
    ('Дюна: Часть третья', 'sci-fi', 165, 16, DATE '2026-12-18'),
    ('Мстители: Судный день', 'action', 150, 12, DATE '2026-12-18');

WITH slots (slot_number, starts_at) AS (
    VALUES (1, TIME '00:30'), (2, TIME '10:00'), (3, TIME '15:00'), (4, TIME '19:30')
), schedule AS (
    SELECT h.hall_id, h.hall_number, day_number, slot_number, CURRENT_DATE + day_number + starts_at AS starts_at,
           250 + h.hall_number * 50 + slot_number * 60 + CASE WHEN h.hall_type = 'regular' THEN 0 ELSE 400 END AS ticket_price,
           (
               SELECT movie_id FROM movies
               WHERE premiere_date <= CURRENT_DATE + day_number
               ORDER BY CASE WHEN premiere_date = CURRENT_DATE + day_number AND movie_id % 4 + 1 = h.hall_number THEN 0 ELSE 1 END,
                        (movie_id + day_number + 180 + h.hall_number + slot_number) % 8
               LIMIT 1
           ) AS movie_id
    FROM movie_halls h
    CROSS JOIN generate_series(-180, 21) AS days(day_number)
    CROSS JOIN slots
    WHERE day_number <> 0
        AND NOT (h.hall_number = 3 AND day_number BETWEEN 1 AND 7 AND slot_number = 3)
)
INSERT INTO screenings (movie_id, hall_id, starts_at, ticket_price)
SELECT movie_id, hall_id, starts_at, ticket_price FROM schedule
WHERE movie_id IS NOT NULL
ORDER BY day_number, hall_number, slot_number;

WITH name_parts (part_number, male_name, female_name, male_patronymic, female_patronymic, male_surname, female_surname) AS (
    VALUES
        (0, 'Александр', 'Анна', 'Андреевич', 'Андреевна', 'Дунаев', 'Волкова'),
        (1, 'Артём', 'Валерия', 'Александрович', 'Артёмовна', 'Михайловский', 'Зайцева'),
        (2, 'Дмитрий', 'Дарья', 'Викторович', 'Викторовна', 'Ким', 'Ким'),
        (3, 'Иван', 'Екатерина', 'Денисович', 'Денисовна', 'Бортич', 'Козлова'),
        (4, 'Сергей', 'Елена', 'Иванович', 'Ивановна', 'Лебедев', 'Лебедева'),
        (5, 'Максим', 'Ирина', 'Ильич', 'Ильинична', 'Петров', 'Морозова'),
        (6, 'Михаил', 'Ксения', 'Максимович', 'Николаевна', 'Новиков', 'Новикова'),
        (7, 'Илья', 'Мария', 'Олегович', 'Олеговна', 'Орлов', 'Орлова'),
        (8, 'Павел', 'Миланья', 'Павлович', 'Павловна', 'Смирнов', 'Смирнова'),
        (9, 'Тимофей', 'София', 'Михайлович', 'Сергеевна', 'Соколов', 'Соколова')
), viewer_numbers AS (
    SELECT viewer_number, (viewer_number - 1) / 2 AS name_number
    FROM generate_series(1, 120000) AS viewers(viewer_number)
)
INSERT INTO viewers (full_name, birth_date)
SELECT CASE WHEN viewer_number % 2 = 1
            THEN n.male_name || ' ' || p.male_patronymic || ' ' || s.male_surname
            ELSE n.female_name || ' ' || p.female_patronymic || ' ' || s.female_surname END,
       CASE WHEN viewer_number <= 100000 THEN DATE '1965-01-01' + viewer_number * 37 % 14500
            ELSE CURRENT_DATE - 4000 + viewer_number % 365 END
FROM viewer_numbers
JOIN name_parts n ON n.part_number = name_number % 10
JOIN name_parts p ON p.part_number = name_number / 100 % 10
JOIN name_parts s ON s.part_number = name_number / 10 % 10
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
       CASE WHEN status = 'booked' THEN CURRENT_TIMESTAMP::timestamp
            WHEN seat_position % 4 <> 0 THEN LEAST(starts_at - INTERVAL '2 hours', CURRENT_TIMESTAMP::timestamp) END,
       CASE WHEN status <> 'booked' THEN LEAST(starts_at - INTERVAL '1 hour', CURRENT_TIMESTAMP::timestamp) END,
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

INSERT INTO loyalty_transactions (ticket_id, points)
SELECT ticket_id, -1 FROM tickets
WHERE status = 'paid' AND viewer_id IN (SELECT viewer_id FROM tickets WHERE status = 'used')
ORDER BY ticket_id LIMIT 1;

UPDATE tickets SET paid_price = paid_price - 10
WHERE ticket_id = (SELECT ticket_id FROM loyalty_transactions WHERE points = -1);

COMMIT;
