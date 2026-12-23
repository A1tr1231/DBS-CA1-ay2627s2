const { query } = require("../config/database");

// All validation and access checks are inside the stored procedures.
// The model only passes the values through and lets errors bubble up
// to the controller.

// Stored procedure: create_review
const createReview = async (memberId, productId, rating, reviewText) => {
  await query("CALL create_review($1, $2, $3, $4)", [memberId, productId, rating, reviewText]);
};

// Function: get_reviews (returns a set of rows)
const getReviewsByMember = async (memberId) => {
  const result = await query("SELECT * FROM get_reviews($1)", [memberId]);
  return result.rows;
};

// Stored procedure: update_review
const updateReview = async (reviewId, memberId, rating, reviewText) => {
  await query("CALL update_review($1, $2, $3, $4)", [reviewId, memberId, rating, reviewText]);
};

// Stored procedure: delete_review (its comments are deleted by the cascade)
const deleteReview = async (reviewId, memberId) => {
  await query("CALL delete_review($1, $2)", [reviewId, memberId]);
};

module.exports = { createReview, getReviewsByMember, updateReview, deleteReview };
