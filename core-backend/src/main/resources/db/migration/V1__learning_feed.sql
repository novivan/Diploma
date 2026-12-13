CREATE SCHEMA content;
CREATE SCHEMA learning;

CREATE TABLE content.courses (
    id bigint PRIMARY KEY,
    title text NOT NULL
);

CREATE TABLE content.sections (
    id bigint PRIMARY KEY,
    course_id bigint NOT NULL REFERENCES content.courses,
    position integer NOT NULL CHECK (position > 0),
    UNIQUE (course_id, position),
    UNIQUE (id, course_id)
);

CREATE TABLE content.videos (
    id bigint PRIMARY KEY,
    course_id bigint NOT NULL REFERENCES content.courses,
    section_id bigint NOT NULL,
    title text NOT NULL,
    description text NOT NULL,
    duration_seconds integer NOT NULL CHECK (duration_seconds BETWEEN 1 AND 120),
    published boolean NOT NULL DEFAULT false,
    FOREIGN KEY (section_id, course_id) REFERENCES content.sections (id, course_id),
    UNIQUE (id, course_id)
);

CREATE TABLE content.prerequisites (
    course_id bigint NOT NULL,
    video_id bigint NOT NULL,
    prerequisite_id bigint NOT NULL,
    PRIMARY KEY (video_id, prerequisite_id),
    FOREIGN KEY (video_id, course_id) REFERENCES content.videos (id, course_id),
    FOREIGN KEY (prerequisite_id, course_id) REFERENCES content.videos (id, course_id),
    CHECK (video_id <> prerequisite_id)
);

CREATE TABLE learning.enrollments (
    learner_id bigint NOT NULL,
    course_id bigint NOT NULL REFERENCES content.courses,
    PRIMARY KEY (learner_id, course_id)
);

CREATE TABLE learning.video_progress (
    learner_id bigint NOT NULL,
    video_id bigint NOT NULL REFERENCES content.videos,
    watched_seconds integer NOT NULL CHECK (watched_seconds >= 0),
    PRIMARY KEY (learner_id, video_id)
);
