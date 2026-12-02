-- ============================================================
-- Review & Comment tables
-- Run AFTER CreateDbTable.sql and SeedData.sql.
-- The 5 given tables (member_role, member, product, sale_order,
-- sale_order_item) are NOT changed.
-- ============================================================

DROP TABLE IF EXISTS public.comment CASCADE;
DROP TABLE IF EXISTS public.review CASCADE;

-- ------------------------------------------------------------
-- REVIEW
-- A member's review of a product they have bought.
--
-- Design decisions:
--  * One review per member per product (UNIQUE member_id, product_id).
--    A member can buy the same product in many orders, but rates
--    the product once and updates that review if their opinion changes.
--  * The rule "only products from a COMPLETED order" depends on data
--    in other tables (sale_order, sale_order_item), so a CHECK
--    constraint cannot enforce it. It is enforced in create_review.
--  * rating is a whole number from 1 to 5.
-- ------------------------------------------------------------
CREATE TABLE public.review (
    id          SERIAL PRIMARY KEY,
    member_id   INTEGER      NOT NULL,
    product_id  INTEGER      NOT NULL,
    rating      INTEGER      NOT NULL,
    review_text TEXT         NOT NULL,
    created_at  TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at  TIMESTAMP WITHOUT TIME ZONE,

    CONSTRAINT fk_review_member  FOREIGN KEY (member_id)  REFERENCES public.member(id),
    CONSTRAINT fk_review_product FOREIGN KEY (product_id) REFERENCES public.product(id),
    CONSTRAINT uq_review_member_product UNIQUE (member_id, product_id),
    CONSTRAINT chk_review_rating CHECK (rating BETWEEN 1 AND 5),
    CONSTRAINT chk_review_text_not_blank CHECK (LENGTH(TRIM(review_text)) > 0)
);

-- ------------------------------------------------------------
-- COMMENT
-- A comment on a review, or a reply to another comment.
--
-- Design decisions:
--  * Self-referencing parent_comment_id supports nested replies
--    to any depth (an adjacency list).
--      - parent_comment_id IS NULL      -> top-level comment
--      - parent_comment_id IS NOT NULL  -> reply to that comment
--  * Every comment (including replies) stores review_id, so all
--    comments of a review can be fetched with one query and a reply
--    cannot point to a review different from its parent's
--    (checked in create_comment).
--  * ON DELETE CASCADE on review_id: deleting a review deletes all
--    its comments, as required.
--  * Deleting a comment that has replies: the comment is "soft
--    deleted" (is_deleted = TRUE, shown as "[deleted]") so the
--    replies under it keep their place in the thread. A comment with
--    no replies is removed. This is handled in delete_comment.
--  * "Review author cannot post a top-level comment on their own
--    review" needs the review's member_id, so it is enforced in
--    create_comment.
-- ------------------------------------------------------------
CREATE TABLE public.comment (
    id                SERIAL PRIMARY KEY,
    review_id         INTEGER NOT NULL,
    member_id         INTEGER NOT NULL,
    parent_comment_id INTEGER,
    comment_text      TEXT    NOT NULL,
    is_deleted        BOOLEAN NOT NULL DEFAULT FALSE,
    created_at        TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_comment_review FOREIGN KEY (review_id)
        REFERENCES public.review(id) ON DELETE CASCADE,
    CONSTRAINT fk_comment_member FOREIGN KEY (member_id)
        REFERENCES public.member(id),
    CONSTRAINT fk_comment_parent FOREIGN KEY (parent_comment_id)
        REFERENCES public.comment(id) ON DELETE CASCADE,
    CONSTRAINT chk_comment_not_own_parent CHECK (parent_comment_id IS NULL OR parent_comment_id <> id),
    CONSTRAINT chk_comment_text_not_blank CHECK (LENGTH(TRIM(comment_text)) > 0)
);

-- ------------------------------------------------------------
-- Indexes on foreign keys that are searched often
-- ------------------------------------------------------------
CREATE INDEX idx_review_product        ON public.review(product_id);
CREATE INDEX idx_comment_review        ON public.comment(review_id);
CREATE INDEX idx_comment_parent        ON public.comment(parent_comment_id);
CREATE INDEX idx_comment_member        ON public.comment(member_id);
