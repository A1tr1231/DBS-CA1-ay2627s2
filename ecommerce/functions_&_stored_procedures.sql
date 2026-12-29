--
-- PostgreSQL database dump
--

\restrict 5eBLyYoeoX9Zfb2fo4QhxFqvYKA4jhVlqtHJvogEUf4gs71FjuDEHtCpFe2v9ST

-- Dumped from database version 16.16 (Ubuntu 16.16-0ubuntu0.24.04.1)
-- Dumped by pg_dump version 16.16 (Ubuntu 16.16-0ubuntu0.24.04.1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: create_comment(integer, integer, integer, text); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.create_comment(IN p_review_id integer, IN p_member_id integer, IN p_parent_comment_id integer, IN p_comment_text text)
    LANGUAGE plpgsql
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
$$;


--
-- Name: create_review(integer, integer, integer, text); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.create_review(IN p_member_id integer, IN p_product_id integer, IN p_rating integer, IN p_review_text text)
    LANGUAGE plpgsql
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
$$;


--
-- Name: delete_comment(integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.delete_comment(IN p_comment_id integer, IN p_member_id integer)
    LANGUAGE plpgsql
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
$$;


--
-- Name: delete_review(integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.delete_review(IN p_review_id integer, IN p_member_id integer)
    LANGUAGE plpgsql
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
$$;


--
-- Name: get_comments(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_comments(p_review_id integer DEFAULT NULL::integer, p_product_id integer DEFAULT NULL::integer) RETURNS TABLE(comment_id integer, review_id integer, parent_comment_id integer, member_id integer, member_username character varying, comment_text text, is_deleted boolean, created_at timestamp without time zone, depth integer, reply_count integer, sort_path integer[])
    LANGUAGE plpgsql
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
$$;


--
-- Name: get_reviews(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_reviews(p_member_id integer) RETURNS TABLE(review_id integer, product_id integer, product_name character varying, product_type character varying, image_url character varying, rating integer, review_text text, created_at timestamp without time zone, updated_at timestamp without time zone, comment_count integer)
    LANGUAGE plpgsql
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
$$;


--
-- Name: get_sale_order_summary(date, date, character varying, character, character varying, character varying, character varying, character varying, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_sale_order_summary(p_start_date date DEFAULT NULL::date, p_end_date date DEFAULT NULL::date, p_product_type character varying DEFAULT NULL::character varying, p_gender character DEFAULT NULL::bpchar, p_status character varying DEFAULT NULL::character varying, p_age_group character varying DEFAULT NULL::character varying, p_group_by character varying DEFAULT 'order_item'::character varying, p_sort_by character varying DEFAULT 'order_date'::character varying, p_limit integer DEFAULT NULL::integer) RETURNS TABLE(group_label text, order_id integer, order_date timestamp without time zone, customer_name character varying, gender character, age_group text, product_name character varying, category character varying, status character varying, unit_price numeric, order_count integer, customer_count integer, total_quantity numeric, total_amount numeric, avg_order_value numeric, revenue_rank integer, overall_orders integer, overall_revenue numeric, overall_customers integer, overall_avg_order numeric)
    LANGUAGE plpgsql
    AS $$
BEGIN
    -- 1. Validate the parameters
    IF p_start_date IS NOT NULL AND p_end_date IS NOT NULL AND p_start_date > p_end_date THEN
        RAISE EXCEPTION 'Start date (%) must be on or before end date (%).', p_start_date, p_end_date
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_gender IS NOT NULL AND p_gender NOT IN ('M', 'F') THEN
        RAISE EXCEPTION 'Gender must be M or F.'
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_status IS NOT NULL AND p_status NOT IN ('COMPLETED', 'PACKING', 'CANCELLED') THEN
        RAISE EXCEPTION 'Status must be COMPLETED, PACKING or CANCELLED.'
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_age_group IS NOT NULL
       AND p_age_group NOT IN ('Under 18', '18-24', '25-34', '35-44', '45-54', '55 and above') THEN
        RAISE EXCEPTION 'Unknown age group: %.', p_age_group
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_group_by NOT IN ('order_item', 'product', 'member', 'age_group', 'category', 'month') THEN
        RAISE EXCEPTION 'Cannot group by "%".', p_group_by
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_sort_by NOT IN ('order_date', 'total_amount', 'order_count', 'quantity', 'customer_name', 'status') THEN
        RAISE EXCEPTION 'Cannot sort by "%".', p_sort_by
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_limit IS NOT NULL AND p_limit < 1 THEN
        RAISE EXCEPTION 'Limit must be at least 1.'
            USING ERRCODE = 'check_violation';
    END IF;

    -- 2. Build the summary
    RETURN QUERY
    WITH
    -- 2a. JOIN the four tables into one row per order line and
    --     work out age, age group and line amount
    order_lines AS (
        SELECT so.id                         AS order_id,
               so.order_datetime,
               so.status,
               m.id                          AS member_id,
               m.username,
               m.gender,
               DATE_PART('year', AGE(CURRENT_DATE, m.dob))::INT AS age,
               p.id                          AS product_id,
               p.name                        AS product_name,
               p.product_type,
               p.unit_price,
               soi.quantity,
               soi.quantity * p.unit_price   AS line_amount
        FROM sale_order so
        JOIN member m            ON m.id = so.member_id
        JOIN sale_order_item soi ON soi.sale_order_id = so.id
        JOIN product p           ON p.id = soi.product_id
    ),
    with_age_group AS (
        SELECT ol.*,
               CASE
                   WHEN ol.age < 18 THEN 'Under 18'
                   WHEN ol.age < 25 THEN '18-24'
                   WHEN ol.age < 35 THEN '25-34'
                   WHEN ol.age < 45 THEN '35-44'
                   WHEN ol.age < 55 THEN '45-54'
                   ELSE '55 and above'
               END AS age_band
        FROM order_lines ol
    ),
    -- 2b. FILTER (a NULL parameter means "no filter")
    filtered AS (
        SELECT w.*,
               -- the key that decides which rows are grouped together
               CASE p_group_by
                   WHEN 'order_item' THEN w.order_id || '-' || w.product_id
                   WHEN 'product'    THEN w.product_id::TEXT
                   WHEN 'member'     THEN w.member_id::TEXT
                   WHEN 'age_group'  THEN w.age_band
                   WHEN 'category'   THEN COALESCE(w.product_type, 'Uncategorised')
                   WHEN 'month'      THEN TO_CHAR(w.order_datetime, 'YYYY-MM')
               END AS group_key
        FROM with_age_group w
        WHERE (p_start_date   IS NULL OR w.order_datetime >= p_start_date)
          AND (p_end_date     IS NULL OR w.order_datetime <  p_end_date + 1)   -- include the whole end day
          AND (p_product_type IS NULL OR w.product_type = p_product_type)
          AND (p_gender       IS NULL OR w.gender = p_gender)
          AND (p_status       IS NULL OR w.status = p_status)
          AND (p_age_group    IS NULL OR w.age_band = p_age_group)
    ),
    -- 2c. Stat-card totals over the whole filtered set
    totals AS (
        SELECT COUNT(DISTINCT f.order_id)::INT   AS t_orders,
               COALESCE(SUM(f.line_amount), 0)   AS t_revenue,
               COUNT(DISTINCT f.member_id)::INT  AS t_customers
        FROM filtered f
    ),
    -- 2d. GROUP and AGGREGATE at the chosen level. Columns that do not
    --     make sense for a grouping (e.g. customer name when grouping by
    --     product) are left NULL.
    grouped AS (
        SELECT
            CASE p_group_by
                WHEN 'order_item' THEN '#' || MIN(f.order_id)
                WHEN 'product'    THEN MIN(f.product_name)
                WHEN 'member'     THEN MIN(f.username)
                WHEN 'age_group'  THEN MIN(f.age_band)
                WHEN 'category'   THEN MIN(f.group_key)
                WHEN 'month'      THEN MIN(f.group_key)
            END                                                        AS g_label,
            CASE WHEN p_group_by = 'order_item' THEN MIN(f.order_id) END AS g_order_id,
            MAX(f.order_datetime)                                      AS g_order_date,
            CASE WHEN p_group_by IN ('order_item', 'member')
                 THEN MIN(f.username) END                              AS g_customer,
            CASE WHEN p_group_by IN ('order_item', 'member')
                 THEN MIN(f.gender) END                                AS g_gender,
            CASE WHEN p_group_by IN ('order_item', 'member', 'age_group')
                 THEN MIN(f.age_band) END                              AS g_age_group,
            CASE WHEN p_group_by IN ('order_item', 'product')
                 THEN MIN(f.product_name) END                          AS g_product,
            CASE WHEN p_group_by IN ('order_item', 'product', 'category')
                 THEN MIN(f.product_type) END                          AS g_category,
            CASE WHEN p_group_by = 'order_item'
                 THEN MIN(f.status) END                                AS g_status,
            CASE WHEN p_group_by IN ('order_item', 'product')
                 THEN MIN(f.unit_price) END                            AS g_unit_price,
            COUNT(DISTINCT f.order_id)::INT                            AS g_order_count,
            COUNT(DISTINCT f.member_id)::INT                           AS g_customer_count,
            SUM(f.quantity)                                            AS g_quantity,
            SUM(f.line_amount)                                         AS g_amount,
            ROUND(SUM(f.line_amount) / COUNT(DISTINCT f.order_id), 2)  AS g_avg_order
        FROM filtered f
        GROUP BY f.group_key
    )
    -- 2e. Rank, attach the totals and SORT
    SELECT g.g_label,
           g.g_order_id,
           g.g_order_date,
           g.g_customer::VARCHAR(50),
           g.g_gender::CHAR(1),
           g.g_age_group,
           g.g_product::VARCHAR(255),
           g.g_category::VARCHAR(50),
           g.g_status::VARCHAR(10),
           g.g_unit_price,
           g.g_order_count,
           g.g_customer_count,
           g.g_quantity,
           g.g_amount,
           g.g_avg_order,
           RANK() OVER (ORDER BY g.g_amount DESC)::INT,
           t.t_orders,
           t.t_revenue,
           t.t_customers,
           CASE WHEN t.t_orders > 0 THEN ROUND(t.t_revenue / t.t_orders, 2) ELSE 0 END
    FROM grouped g
    CROSS JOIN totals t
    ORDER BY
        CASE WHEN p_sort_by = 'order_date'    THEN g.g_order_date    END DESC NULLS LAST,
        CASE WHEN p_sort_by = 'total_amount'  THEN g.g_amount        END DESC NULLS LAST,
        CASE WHEN p_sort_by = 'order_count'   THEN g.g_order_count   END DESC NULLS LAST,
        CASE WHEN p_sort_by = 'quantity'      THEN g.g_quantity      END DESC NULLS LAST,
        CASE WHEN p_sort_by = 'customer_name' THEN g.g_customer      END ASC  NULLS LAST,
        CASE WHEN p_sort_by = 'status'        THEN g.g_status        END ASC  NULLS LAST,
        -- tie-breakers so the order is always the same
        g.g_order_date DESC,
        g.g_label
    LIMIT p_limit;
END;
$$;


--
-- Name: update_review(integer, integer, integer, text); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.update_review(IN p_review_id integer, IN p_member_id integer, IN p_rating integer, IN p_review_text text)
    LANGUAGE plpgsql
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
$$;


--
-- Name: comment; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.comment (
    id integer NOT NULL,
    review_id integer NOT NULL,
    member_id integer NOT NULL,
    parent_comment_id integer,
    comment_text text NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT chk_comment_not_own_parent CHECK (((parent_comment_id IS NULL) OR (parent_comment_id <> id))),
    CONSTRAINT chk_comment_text_not_blank CHECK ((length(TRIM(BOTH FROM comment_text)) > 0))
);


--
-- Name: comment_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.comment_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: comment_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.comment_id_seq OWNED BY public.comment.id;


--
-- Name: member; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.member (
    id integer NOT NULL,
    username character varying(50) NOT NULL,
    email character varying(50) NOT NULL,
    dob date NOT NULL,
    password character varying(255) NOT NULL,
    role integer NOT NULL,
    gender character(1) NOT NULL
);


--
-- Name: member_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.member_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: member_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.member_id_seq OWNED BY public.member.id;


--
-- Name: member_role; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.member_role (
    id integer NOT NULL,
    name character varying(25)
);


--
-- Name: member_role_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.member_role_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: member_role_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.member_role_id_seq OWNED BY public.member_role.id;


--
-- Name: product; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.product (
    id integer NOT NULL,
    name character varying(255),
    description text,
    unit_price numeric NOT NULL,
    stock_quantity numeric DEFAULT 0 NOT NULL,
    country character varying(100),
    product_type character varying(50),
    image_url character varying(255) DEFAULT '/images/product.png'::character varying,
    manufactured_on timestamp without time zone
);


--
-- Name: product_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.product_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: product_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.product_id_seq OWNED BY public.product.id;


--
-- Name: review; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.review (
    id integer NOT NULL,
    member_id integer NOT NULL,
    product_id integer NOT NULL,
    rating integer NOT NULL,
    review_text text NOT NULL,
    created_at timestamp without time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp without time zone,
    CONSTRAINT chk_review_rating CHECK (((rating >= 1) AND (rating <= 5))),
    CONSTRAINT chk_review_text_not_blank CHECK ((length(TRIM(BOTH FROM review_text)) > 0))
);


--
-- Name: review_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.review_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: review_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.review_id_seq OWNED BY public.review.id;


--
-- Name: sale_order; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sale_order (
    id integer NOT NULL,
    member_id integer,
    order_datetime timestamp without time zone NOT NULL,
    status character varying(10)
);


--
-- Name: sale_order_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sale_order_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: sale_order_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sale_order_id_seq OWNED BY public.sale_order.id;


--
-- Name: sale_order_item; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sale_order_item (
    id integer NOT NULL,
    sale_order_id integer NOT NULL,
    product_id integer NOT NULL,
    quantity numeric NOT NULL
);


--
-- Name: sale_order_item_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sale_order_item_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: sale_order_item_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sale_order_item_id_seq OWNED BY public.sale_order_item.id;


--
-- Name: comment id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment ALTER COLUMN id SET DEFAULT nextval('public.comment_id_seq'::regclass);


--
-- Name: member id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member ALTER COLUMN id SET DEFAULT nextval('public.member_id_seq'::regclass);


--
-- Name: member_role id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member_role ALTER COLUMN id SET DEFAULT nextval('public.member_role_id_seq'::regclass);


--
-- Name: product id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.product ALTER COLUMN id SET DEFAULT nextval('public.product_id_seq'::regclass);


--
-- Name: review id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review ALTER COLUMN id SET DEFAULT nextval('public.review_id_seq'::regclass);


--
-- Name: sale_order id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order ALTER COLUMN id SET DEFAULT nextval('public.sale_order_id_seq'::regclass);


--
-- Name: sale_order_item id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order_item ALTER COLUMN id SET DEFAULT nextval('public.sale_order_item_id_seq'::regclass);


--
-- Name: comment comment_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT comment_pkey PRIMARY KEY (id);


--
-- Name: member member_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member
    ADD CONSTRAINT member_email_key UNIQUE (email);


--
-- Name: member member_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member
    ADD CONSTRAINT member_pkey PRIMARY KEY (id);


--
-- Name: member_role member_role_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member_role
    ADD CONSTRAINT member_role_pkey PRIMARY KEY (id);


--
-- Name: member member_username_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member
    ADD CONSTRAINT member_username_key UNIQUE (username);


--
-- Name: product product_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.product
    ADD CONSTRAINT product_pkey PRIMARY KEY (id);


--
-- Name: review review_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review
    ADD CONSTRAINT review_pkey PRIMARY KEY (id);


--
-- Name: sale_order_item sale_order_item_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order_item
    ADD CONSTRAINT sale_order_item_pkey PRIMARY KEY (id);


--
-- Name: sale_order sale_order_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order
    ADD CONSTRAINT sale_order_pkey PRIMARY KEY (id);


--
-- Name: review uq_review_member_product; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review
    ADD CONSTRAINT uq_review_member_product UNIQUE (member_id, product_id);


--
-- Name: idx_comment_member; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_comment_member ON public.comment USING btree (member_id);


--
-- Name: idx_comment_parent; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_comment_parent ON public.comment USING btree (parent_comment_id);


--
-- Name: idx_comment_review; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_comment_review ON public.comment USING btree (review_id);


--
-- Name: idx_review_product; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_review_product ON public.review USING btree (product_id);


--
-- Name: comment fk_comment_member; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT fk_comment_member FOREIGN KEY (member_id) REFERENCES public.member(id);


--
-- Name: comment fk_comment_parent; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT fk_comment_parent FOREIGN KEY (parent_comment_id) REFERENCES public.comment(id) ON DELETE CASCADE;


--
-- Name: comment fk_comment_review; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT fk_comment_review FOREIGN KEY (review_id) REFERENCES public.review(id) ON DELETE CASCADE;


--
-- Name: member fk_member_role_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member
    ADD CONSTRAINT fk_member_role_id FOREIGN KEY (role) REFERENCES public.member_role(id);


--
-- Name: review fk_review_member; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review
    ADD CONSTRAINT fk_review_member FOREIGN KEY (member_id) REFERENCES public.member(id);


--
-- Name: review fk_review_product; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review
    ADD CONSTRAINT fk_review_product FOREIGN KEY (product_id) REFERENCES public.product(id);


--
-- Name: sale_order_item fk_sale_order_item_product; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order_item
    ADD CONSTRAINT fk_sale_order_item_product FOREIGN KEY (product_id) REFERENCES public.product(id);


--
-- Name: sale_order_item fk_sale_order_item_sale_order; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order_item
    ADD CONSTRAINT fk_sale_order_item_sale_order FOREIGN KEY (sale_order_id) REFERENCES public.sale_order(id);


--
-- Name: sale_order fk_sale_order_member; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order
    ADD CONSTRAINT fk_sale_order_member FOREIGN KEY (member_id) REFERENCES public.member(id);


--
-- PostgreSQL database dump complete
--

\unrestrict 5eBLyYoeoX9Zfb2fo4QhxFqvYKA4jhVlqtHJvogEUf4gs71FjuDEHtCpFe2v9ST

