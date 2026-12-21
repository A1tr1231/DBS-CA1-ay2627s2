-- ============================================================
-- Review stored procedures: create_review, update_review
-- Run AFTER 01_CreateReviewCommentTables.sql.
--
-- All validation is done here in the database, not in the app.
-- Each error uses a specific SQLSTATE (ERRCODE) so the Node.js
-- app can tell the kinds of error apart and return the right
-- HTTP status:
--   P0002 no_data_found          -> 404  (member / product / review not found)
--   42501 insufficient_privilege -> 403  (not allowed: not bought, not owner)
--   23505 unique_violation       -> 409  (already reviewed this product)
--   23514 check_violation        -> 400  (bad input: rating, blank text)
-- ============================================================


-- ------------------------------------------------------------
-- create_review
-- A member reviews a product they bought in a COMPLETED order.
-- Usage: CALL create_review(2, 1, 5, 'Great bottle!');
-- ------------------------------------------------------------
CREATE OR REPLACE PROCEDURE create_review(
    IN p_member_id   INT,
    IN p_product_id  INT,
    IN p_rating      INT,
    IN p_review_text TEXT
)
AS $$
BEGIN
    -- 1. Input checks
    IF p_rating IS NULL OR p_rating NOT BETWEEN 1 AND 5 THEN
        RAISE EXCEPTION 'Rating must be a whole number from 1 to 5.'
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_review_text IS NULL OR LENGTH(TRIM(p_review_text)) = 0 THEN
        RAISE EXCEPTION 'Review text cannot be empty.'
            USING ERRCODE = 'check_violation';
    END IF;

    -- 2. The member and product must exist
    IF NOT EXISTS (SELECT 1 FROM member WHERE id = p_member_id) THEN
        RAISE EXCEPTION 'Member % not found.', p_member_id
            USING ERRCODE = 'no_data_found';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM product WHERE id = p_product_id) THEN
        RAISE EXCEPTION 'Product % not found.', p_product_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 3. Business rule: the member must have bought this product
    --    in an order that is COMPLETED.
    IF NOT EXISTS (
        SELECT 1
        FROM sale_order so
        JOIN sale_order_item soi ON soi.sale_order_id = so.id
        WHERE so.member_id   = p_member_id
          AND soi.product_id = p_product_id
          AND so.status      = 'COMPLETED'
    ) THEN
        RAISE EXCEPTION 'You can only review products from a completed order.'
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    -- 4. Business rule: one review per member per product
    IF EXISTS (
        SELECT 1 FROM review
        WHERE member_id = p_member_id AND product_id = p_product_id
    ) THEN
        RAISE EXCEPTION 'You have already reviewed this product. Update your existing review instead.'
            USING ERRCODE = 'unique_violation';
    END IF;

    -- 5. All checks passed
    INSERT INTO review (member_id, product_id, rating, review_text)
    VALUES (p_member_id, p_product_id, p_rating, TRIM(p_review_text));
END;
$$ LANGUAGE plpgsql;


-- ------------------------------------------------------------
-- update_review
-- A member updates the rating and text of their OWN review.
-- Usage: CALL update_review(1, 2, 4, 'Still good after a month.');
-- ------------------------------------------------------------
CREATE OR REPLACE PROCEDURE update_review(
    IN p_review_id   INT,
    IN p_member_id   INT,
    IN p_rating      INT,
    IN p_review_text TEXT
)
AS $$
DECLARE
    v_owner_id INT;
BEGIN
    -- 1. Input checks
    IF p_rating IS NULL OR p_rating NOT BETWEEN 1 AND 5 THEN
        RAISE EXCEPTION 'Rating must be a whole number from 1 to 5.'
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_review_text IS NULL OR LENGTH(TRIM(p_review_text)) = 0 THEN
        RAISE EXCEPTION 'Review text cannot be empty.'
            USING ERRCODE = 'check_violation';
    END IF;

    -- 2. The review must exist (also fetch who wrote it)
    SELECT member_id INTO v_owner_id
    FROM review
    WHERE id = p_review_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review % not found.', p_review_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 3. Access control: only the author can update it
    IF v_owner_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only update your own reviews.'
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    -- 4. All checks passed
    UPDATE review
    SET rating      = p_rating,
        review_text = TRIM(p_review_text),
        updated_at  = CURRENT_TIMESTAMP
    WHERE id = p_review_id;
END;
$$ LANGUAGE plpgsql;
