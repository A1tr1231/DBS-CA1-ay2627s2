const reviewModel = require("../models/reviewModel");
const { handleDbError } = require("../utils/dbErrorHandler");

// The member id always comes from the verified JWT (req.user.id), never
// from the request body. A member therefore cannot act as someone else
// by sending a different id.

// POST /api/review
const createReview = async (req, res) => {
  const { productId, rating, reviewText } = req.body;
  try {
    await reviewModel.createReview(req.user.id, productId, rating, reviewText);
    res.status(201).json({ success: true, message: "Review created." });
  } catch (err) {
    handleDbError(res, err);
  }
};

// GET /api/review
const getMyReviews = async (req, res) => {
  try {
    const reviews = await reviewModel.getReviewsByMember(req.user.id);
    res.json({ success: true, reviews });
  } catch (err) {
    handleDbError(res, err);
  }
};

// PUT /api/review/:id
const updateReview = async (req, res) => {
  const { rating, reviewText } = req.body;
  try {
    await reviewModel.updateReview(req.params.id, req.user.id, rating, reviewText);
    res.json({ success: true, message: "Review updated." });
  } catch (err) {
    handleDbError(res, err);
  }
};

// DELETE /api/review/:id
const deleteReview = async (req, res) => {
  try {
    await reviewModel.deleteReview(req.params.id, req.user.id);
    res.json({ success: true, message: "Review and its comments deleted." });
  } catch (err) {
    handleDbError(res, err);
  }
};

module.exports = { createReview, getMyReviews, updateReview, deleteReview };
