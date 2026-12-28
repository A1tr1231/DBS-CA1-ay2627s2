const dashboardModel = require("../models/dashboardModel");
const { handleDbError } = require("../utils/dbErrorHandler");

// An empty filter box in the form arrives as "" - turn it into null,
// which the database function treats as "no filter".
const orNull = (value) => (value === undefined || value === "" ? null : value);

// GET /api/admin/dashboard/salesOrderSummary
//   ?startDate=&endDate=&productCategory=&gender=&status=&ageGroup=
//   &groupBy=&sortBy=&limit=
// Admin only (verifyToken + verifyAdmin on the route).
const getSaleOrderSummary = async (req, res) => {
  const q = req.query;
  const filters = {
    startDate: orNull(q.startDate),
    endDate: orNull(q.endDate),
    productCategory: orNull(q.productCategory),
    gender: orNull(q.gender),
    status: orNull(q.status),
    ageGroup: orNull(q.ageGroup),
    groupBy: orNull(q.groupBy) ?? "order_item",
    sortBy: orNull(q.sortBy) ?? "order_date",
    limit: orNull(q.limit),
  };

  try {
    const rows = await dashboardModel.getSaleOrderSummary(filters);
    res.json({ success: true, rows });
  } catch (err) {
    handleDbError(res, err);
  }
};

module.exports = { getSaleOrderSummary };
