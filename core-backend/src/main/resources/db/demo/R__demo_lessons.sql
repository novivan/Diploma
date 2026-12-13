INSERT INTO content.courses (id, title) VALUES (1, 'Графы за две минуты'), (2, 'Загруженные уроки')
ON CONFLICT DO NOTHING;

INSERT INTO content.sections (id, course_id, position) VALUES (1, 1, 1), (2, 2, 1)
ON CONFLICT DO NOTHING;

INSERT INTO content.videos (id, course_id, section_id, title, description, duration_seconds, published)
VALUES
    (101, 1, 1, 'Что такое граф', 'Первый урок про вершины и рёбра.', 60, true),
    (102, 1, 1, 'Как пройти по графу', 'Второй урок про пути между вершинами.', 60, true)
ON CONFLICT DO NOTHING;

INSERT INTO content.prerequisites (course_id, video_id, prerequisite_id) VALUES (1, 102, 101)
ON CONFLICT DO NOTHING;

INSERT INTO learning.enrollments (learner_id, course_id) VALUES (1, 1), (2, 1), (2, 2)
ON CONFLICT DO NOTHING;
