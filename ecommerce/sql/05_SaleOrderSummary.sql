-- ============================================================
-- Admin dashboard: get_sale_order_summary
-- Run AFTER 04_CommentProcedures.sql.
--
-- ONE function does all the retrieval logic for the dashboard:
--   JOIN      member + sale_order + sale_order_item + product
--   FILTER    date range, product category, gender, order status, age group
--   GROUP     p_group_by chooses the level of summary:
--               'order_item' - one row per product in each order (default)
--               'product'    - top-selling products
--               'member'     - spending per customer (avg order value)
--               'age_group'  - total spending per age group
--               'category'   - sales per product category
--               'month'      - sales per month
--   AGGREGATE COUNT DISTINCT orders/customers, SUM quantity/amount,
--             average order value, latest order date, revenue rank
--   SORT      p_sort_by: order_date | total_amount | order_count |
--             quantity | customer_name | status   (+ optional top N)
--   TOTALS    the dashboard's stat cards (total orders, revenue,
--             customers, avg order value) for the whole filtered set,
--             repeated on every row, so the front-end calculates nothing.
-- All of these can be combined in one call.
--
-- Errors use SQLSTATE 23514 (check_violation) -> HTTP 400 in the app.
--
-- Examples:
--   -- every order line, latest first
--   SELECT * FROM get_sale_order_summary();
--   -- top 5 products bought by women aged 25-34 in 2025, by revenue
--   SELECT * FROM get_sale_order_summary(
--       p_start_date => '2025-01-01', p_end_date => '2025-12-31',
--       p_gender => 'F', p_age_group => '25-34',
--       p_group_by => 'product', p_sort_by => 'total_amount', p_limit => 5);
--   -- total spending per age group for completed orders
--   SELECT * FROM get_sale_order_summary(p_status => 'COMPLETED', p_group_by => 'age_group');
-- ============================================================

DROP FUNCTION IF EXISTS get_sale_order_summary(DATE, DATE, VARCHAR, CHAR, VARCHAR, VARCHAR, VARCHAR, VARCHAR, INT);

CREATE OR REPLACE FUNCTION get_sale_order_summary(
    p_start_date   DATE    DEFAULT NULL,   -- orders on or after this date
    p_end_date     DATE    DEFAULT NULL,   -- orders on or before this date (whole day)
    p_product_type VARCHAR DEFAULT NULL,   -- e.g. 'Insulated Bottle'
    p_gender       CHAR(1) DEFAULT NULL,   -- 'M' or 'F'
    p_status       VARCHAR DEFAULT NULL,   -- 'COMPLETED', 'PACKING', 'CANCELLED'
    p_age_group    VARCHAR DEFAULT NULL,   -- 'Under 18', '18-24', '25-34', '35-44', '45-54', '55 and above'
    p_group_by     VARCHAR DEFAULT 'order_item',
    p_sort_by      VARCHAR DEFAULT 'order_date',
    p_limit        INT     DEFAULT NULL    -- top N rows (NULL = all)
)
RETURNS TABLE (
    group_label       TEXT,          -- what the row is: '#12', a product, a customer, '25-34', ...
    order_id          INT,           -- order_item grouping only
    order_date        TIMESTAMP,     -- latest order date in the group
    customer_name     VARCHAR(50),   -- order_item / member groupings
    gender            CHAR(1),
    age_group         TEXT,
    product_name      VARCHAR(255),  -- order_item / product groupings
    category          VARCHAR(50),   -- order_item / product / category groupings
    status            VARCHAR(10),   -- order_item grouping only
    unit_price        NUMERIC,
    order_count       INT,
    customer_count    INT,
    total_quantity    NUMERIC,
    total_amount      NUMERIC,
    avg_order_value   NUMERIC,
    revenue_rank      INT,           -- 1 = highest total_amount
    overall_orders    INT,           -- stat cards: totals for the whole filtered set
    overall_revenue   NUMERIC,
    overall_customers INT,
    overall_avg_order NUMERIC
)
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
$$ LANGUAGE plpgsql;
