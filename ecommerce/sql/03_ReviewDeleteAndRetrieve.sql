-- ============================================================
-- Review stored procedure + function: delete_review, get_reviews
-- Run AFTER 02_ReviewProcedures.sql.
-- Same SQLSTATE codes as 02 (P0002 = not found, 42501 = not allowed).
-- ============================================================


-- ------------------------------------------------------------
-- delete_review
-- A member deletes their OWN review. All comments and replies on
-- that review are deleted with it (ON DELETE CASCADE on
-- comment.review_id).
-- Usage: CALL delete_review(1, 2);
-- ------------------------------------------------------------
CREATE OR REPLACE PROCEDURE delete_review(
    IN p_review_id INT,
    IN p_member_id INT
)
AS $$
DECLARE
    v_owner_id      INT;
    v_comment_count INT;
BEGIN
    -- 1. The review must exist (also fetch who wrote it)
    SELECT member_id INTO v_owner_id
    FROM review
    WHERE id = p_review_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review % not found.', p_review_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 2. Access control: only the author can delete it
    IF v_owner_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own reviews.'
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    -- 3. Count the comments that will be removed, for the log
    SELECT COUNT(*) INTO v_comment_count
    FROM comment
    WHERE review_id = p_review_id;

    -- 4. Delete the review; its comments are removed by the cascade
    DELETE FROM review WHERE id = p_review_id;

    RAISE NOTICE 'Review % deleted together with % comment(s).', p_review_id, v_comment_count;
END;
$$ LANGUAGE plpgsql;


-- ------------------------------------------------------------
-- get_reviews
-- Returns all reviews written by one member, newest first, with
-- the product details and the number of comments on each review,
-- so the "My Reviews" page needs no extra queries.
-- Returns a SET OF ROWS (RETURNS TABLE), so it is called with
--   SELECT * FROM get_reviews(2);
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_reviews(p_member_id INT)
RETURNS TABLE (
    review_id     INT,
    product_id    INT,
    product_name  VARCHAR(255),
    product_type  VARCHAR(50),
    image_url     VARCHAR(255),
    rating        INT,
    review_text   TEXT,
    created_at    TIMESTAMP,
    updated_at    TIMESTAMP,
    comment_count INT
)
AS $$
BEGIN
    -- The member must exist
    IF NOT EXISTS (SELECT 1 FROM member m WHERE m.id = p_member_id) THEN
        RAISE EXCEPTION 'Member % not found.', p_member_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- Columns are qualified with table aliases because the output
    -- column names (rating, review_text, ...) match the table columns.
    RETURN QUERY
    SELECT r.id,
           p.id,
           p.name,
           p.product_type,
           p.image_url,
           r.rating,
           r.review_text,
           r.created_at,
           r.updated_at,
           (COUNT(c.id) FILTER (WHERE c.is_deleted = FALSE))::INT
    FROM review r
    JOIN product p      ON p.id = r.product_id
    LEFT JOIN comment c ON c.review_id = r.id
    WHERE r.member_id = p_member_id
    GROUP BY r.id, p.id
    ORDER BY COALESCE(r.updated_at, r.created_at) DESC;
END;
$$ LANGUAGE plpgsql;
