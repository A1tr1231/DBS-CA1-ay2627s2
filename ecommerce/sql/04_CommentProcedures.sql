-- ============================================================
-- Comment stored procedures + function:
--   create_comment, get_comments, delete_comment
-- Run AFTER 03_ReviewDeleteAndRetrieve.sql.
--
-- SQLSTATE codes (same as the review procedures):
--   P0002 no_data_found          -> 404
--   42501 insufficient_privilege -> 403
--   23514 check_violation        -> 400
-- ============================================================


-- ------------------------------------------------------------
-- create_comment
-- Adds a top-level comment to a review, or a reply to a comment.
--   p_parent_comment_id NULL     -> top-level comment on the review
--   p_parent_comment_id NOT NULL -> reply to that comment
--
-- Rules (from the brief):
--   * The review author may NOT post a top-level comment on their
--     own review, but MAY reply to other members' comments on it.
--   * Every other member may post top-level comments and replies.
-- Extra rules for consistent threads:
--   * A reply must be on the same review as the comment it replies to.
--   * You cannot reply to a comment that has been deleted.
--   * You cannot reply to your own comment (start a new one instead).
--
-- Usage:
--   CALL create_comment(1, 3, NULL, 'Is it dishwasher safe?');  -- top level
--   CALL create_comment(1, 2, 5,    'Yes, top rack only.');     -- reply
-- ------------------------------------------------------------
CREATE OR REPLACE PROCEDURE create_comment(
    IN p_review_id         INT,
    IN p_member_id         INT,
    IN p_parent_comment_id INT,
    IN p_comment_text      TEXT
)
AS $$
DECLARE
    v_review_author INT;
    v_parent        RECORD;
BEGIN
    -- 1. Input checks
    IF p_comment_text IS NULL OR LENGTH(TRIM(p_comment_text)) = 0 THEN
        RAISE EXCEPTION 'Comment cannot be empty.'
            USING ERRCODE = 'check_violation';
    END IF;

    IF LENGTH(TRIM(p_comment_text)) > 1000 THEN
        RAISE EXCEPTION 'Comment is too long (maximum 1000 characters).'
            USING ERRCODE = 'check_violation';
    END IF;

    -- 2. The member and the review must exist
    IF NOT EXISTS (SELECT 1 FROM member WHERE id = p_member_id) THEN
        RAISE EXCEPTION 'Member % not found.', p_member_id
            USING ERRCODE = 'no_data_found';
    END IF;

    SELECT member_id INTO v_review_author
    FROM review
    WHERE id = p_review_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review % not found.', p_review_id
            USING ERRCODE = 'no_data_found';
    END IF;

    IF p_parent_comment_id IS NULL THEN
        -- 3a. Top-level comment: not allowed for the review's author
        IF v_review_author = p_member_id THEN
            RAISE EXCEPTION 'You cannot comment on your own review, but you can reply to comments from other members.'
                USING ERRCODE = 'insufficient_privilege';
        END IF;
    ELSE
        -- 3b. Reply: the parent comment must exist, be on the same
        --     review, not be deleted, and not be the member's own
        SELECT id, review_id, member_id, is_deleted INTO v_parent
        FROM comment
        WHERE id = p_parent_comment_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'The comment you are replying to (%) was not found.', p_parent_comment_id
                USING ERRCODE = 'no_data_found';
        END IF;

        IF v_parent.review_id <> p_review_id THEN
            RAISE EXCEPTION 'A reply must be on the same review as the comment it replies to.'
                USING ERRCODE = 'check_violation';
        END IF;

        IF v_parent.is_deleted THEN
            RAISE EXCEPTION 'You cannot reply to a deleted comment.'
                USING ERRCODE = 'check_violation';
        END IF;

        IF v_parent.member_id = p_member_id THEN
            RAISE EXCEPTION 'You cannot reply to your own comment.'
                USING ERRCODE = 'insufficient_privilege';
        END IF;
    END IF;

    -- 4. All checks passed
    INSERT INTO comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (p_review_id, p_member_id, p_parent_comment_id, TRIM(p_comment_text));
END;
$$ LANGUAGE plpgsql;


-- ------------------------------------------------------------
-- get_comments
-- Returns the comments of ONE review (p_review_id) or of ALL the
-- reviews of a product (p_product_id), as a nested thread.
-- Pass exactly one of the two.
--
-- A recursive CTE walks the thread from the top-level comments down
-- through their replies, so each row also has:
--   depth      0 = top-level, 1 = reply, 2 = reply to a reply, ...
--   sort_path  array of ids from the top-level comment down; ordering
--              by it lists every reply directly under its parent.
--   reply_count number of direct replies.
-- A deleted comment that still has replies is returned as
-- '[deleted]' with no author, so the thread stays readable.
--
-- Usage:
--   SELECT * FROM get_comments(p_review_id => 1);
--   SELECT * FROM get_comments(p_product_id => 3);
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_comments(
    p_review_id  INT DEFAULT NULL,
    p_product_id INT DEFAULT NULL
)
RETURNS TABLE (
    comment_id        INT,
    review_id         INT,
    parent_comment_id INT,
    member_id         INT,
    member_username   VARCHAR(50),
    comment_text      TEXT,
    is_deleted        BOOLEAN,
    created_at        TIMESTAMP,
    depth             INT,
    reply_count       INT,
    sort_path         INT[]
)
AS $$
BEGIN
    -- Exactly one filter must be given
    IF (p_review_id IS NULL) = (p_product_id IS NULL) THEN
        RAISE EXCEPTION 'Give either a review id or a product id.'
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_review_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM review r WHERE r.id = p_review_id) THEN
        RAISE EXCEPTION 'Review % not found.', p_review_id
            USING ERRCODE = 'no_data_found';
    END IF;

    IF p_product_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM product p WHERE p.id = p_product_id) THEN
        RAISE EXCEPTION 'Product % not found.', p_product_id
            USING ERRCODE = 'no_data_found';
    END IF;

    RETURN QUERY
    WITH RECURSIVE thread AS (
        -- Anchor: top-level comments of the chosen review(s)
        SELECT c.id, c.review_id, c.parent_comment_id, c.member_id,
               c.comment_text, c.is_deleted, c.created_at,
               0 AS depth,
               ARRAY[c.id] AS sort_path
        FROM comment c
        JOIN review r ON r.id = c.review_id
        WHERE c.parent_comment_id IS NULL
          AND (c.review_id = p_review_id OR r.product_id = p_product_id)

        UNION ALL

        -- Recursive step: replies to the rows found so far
        SELECT c.id, c.review_id, c.parent_comment_id, c.member_id,
               c.comment_text, c.is_deleted, c.created_at,
               t.depth + 1,
               t.sort_path || c.id
        FROM comment c
        JOIN thread t ON c.parent_comment_id = t.id
    )
    SELECT t.id,
           t.review_id,
           t.parent_comment_id,
           CASE WHEN t.is_deleted THEN NULL ELSE t.member_id END,
           CASE WHEN t.is_deleted THEN NULL ELSE m.username END,
           CASE WHEN t.is_deleted THEN '[deleted]' ELSE t.comment_text END,
           t.is_deleted,
           t.created_at,
           t.depth,
           (SELECT COUNT(*)::INT FROM comment x WHERE x.parent_comment_id = t.id),
           t.sort_path
    FROM thread t
    JOIN member m ON m.id = t.member_id
    ORDER BY t.review_id, t.sort_path;
END;
$$ LANGUAGE plpgsql;


-- ------------------------------------------------------------
-- delete_comment
-- A member deletes their OWN comment.
--   * No replies  -> the row is removed.
--   * Has replies -> "soft delete": is_deleted = TRUE, so the replies
--                    keep their place and get_comments shows it as
--                    '[deleted]'.
-- Afterwards, any soft-deleted parent that has no replies left is
-- removed too (walking up the thread), so empty '[deleted]' rows
-- don't pile up.
-- Usage: CALL delete_comment(5, 3);
-- ------------------------------------------------------------
CREATE OR REPLACE PROCEDURE delete_comment(
    IN p_comment_id INT,
    IN p_member_id  INT
)
AS $$
DECLARE
    v_comment   RECORD;
    v_parent_id INT;
BEGIN
    -- 1. The comment must exist and not already be deleted
    SELECT id, member_id, parent_comment_id, is_deleted INTO v_comment
    FROM comment
    WHERE id = p_comment_id;

    IF NOT FOUND OR v_comment.is_deleted THEN
        RAISE EXCEPTION 'Comment % not found.', p_comment_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 2. Access control: only the author can delete it
    IF v_comment.member_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own comments.'
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    -- 3. Soft delete if it has replies, otherwise remove it
    IF EXISTS (SELECT 1 FROM comment WHERE parent_comment_id = p_comment_id) THEN
        UPDATE comment SET is_deleted = TRUE WHERE id = p_comment_id;
        RETURN;
    END IF;

    DELETE FROM comment WHERE id = p_comment_id;

    -- 4. Clean up: remove soft-deleted parents that now have no replies
    v_parent_id := v_comment.parent_comment_id;
    WHILE v_parent_id IS NOT NULL LOOP
        SELECT id, parent_comment_id, is_deleted INTO v_comment
        FROM comment
        WHERE id = v_parent_id;

        EXIT WHEN NOT FOUND
              OR NOT v_comment.is_deleted
              OR EXISTS (SELECT 1 FROM comment WHERE parent_comment_id = v_parent_id);

        DELETE FROM comment WHERE id = v_parent_id;
        v_parent_id := v_comment.parent_comment_id;
    END LOOP;
END;
$$ LANGUAGE plpgsql;
