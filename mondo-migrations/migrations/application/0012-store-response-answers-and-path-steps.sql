ALTER TABLE mondo.responses ADD COLUMN projected_save_count bigint CHECK (projected_save_count >= 0);
ALTER TABLE mondo.responses ALTER COLUMN projected_save_count SET DEFAULT 0;

CREATE TABLE mondo.response_answers (
    response_id text NOT NULL,
    instrument_id text NOT NULL,
    revision bigint NOT NULL CHECK (revision > 0),
    question_id text NOT NULL,
    answer jsonb NOT NULL,
    PRIMARY KEY (response_id, question_id)
);
CREATE INDEX response_answers_instrument_question
    ON mondo.response_answers (instrument_id, revision, question_id, response_id);

CREATE TABLE mondo.response_path_steps (
    response_id text NOT NULL,
    instrument_id text NOT NULL,
    revision bigint NOT NULL CHECK (revision > 0),
    question_id text NOT NULL,
    asked boolean NOT NULL,
    PRIMARY KEY (response_id, question_id)
);
CREATE INDEX response_path_steps_instrument_question
    ON mondo.response_path_steps (instrument_id, revision, question_id, response_id);
