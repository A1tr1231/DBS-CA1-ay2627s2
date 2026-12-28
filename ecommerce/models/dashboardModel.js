const { query } = require("../config/database");

// Calls the get_sale_order_summary database function.
// ALL filtering, grouping, sorting and totals happen inside the function;
// this model only passes the filters through as named parameters.
const getSaleOrderSummary = async (filters) => {
  const sql = `
    SELECT * FROM get_sale_order_summary(
      p_start_date   => $1,
      p_end_date     => $2,
      p_product_type => $3,
      p_gender       => $4,
      p_status       => $5,
      p_age_group    => $6,
      p_group_by     => $7,
      p_sort_by      => $8,
      p_limit        => $9
    )`;
  const result = await query(sql, [
    filters.startDate,
    filters.endDate,
    filters.productCategory,
    filters.gender,
    filters.status,
    filters.ageGroup,
    filters.groupBy,
    filters.sortBy,
    filters.limit,
  ]);
  return result.rows;
};

module.exports = { getSaleOrderSummary };
