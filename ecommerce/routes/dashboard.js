const express = require("express");
const router = express.Router();
const dashboardController = require("../controllers/dashboardController");
const { verifyToken, verifyAdmin } = require("../middleware/auth");

// Admin dashboard: must be logged in AND be an admin (role 1)
router.use(verifyToken, verifyAdmin);

router.get("/salesOrderSummary", dashboardController.getSaleOrderSummary);

module.exports = router;
