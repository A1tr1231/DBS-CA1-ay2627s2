const express = require("express");
const router = express.Router();
const reviewController = require("../controllers/reviewController");
const { verifyToken } = require("../middleware/auth");

// Every review route needs a logged-in member
router.use(verifyToken);

router.post("/", reviewController.createReview);      // create a review
router.get("/", reviewController.getMyReviews);       // all my reviews
router.put("/:id", reviewController.updateReview);    // update my review
router.delete("/:id", reviewController.deleteReview); // delete my review (+ its comments)

module.exports = router;
