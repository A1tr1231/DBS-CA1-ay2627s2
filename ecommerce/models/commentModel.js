const { query } = require("../config/database");

// All rules (who may comment or reply, ownership, empty text, ...) are
// enforced inside the stored procedures. The model only passes values on.

// Stored procedure: create_comment
// parentCommentId = null -> top-level comment; otherwise a reply
const createComment = async (reviewId, memberId, parentCommentId, commentText) => {
  await query("CALL create_comment($1, $2, $3, $4)", [
    reviewId,
    memberId,
    parentCommentId ?? null,
    commentText,
  ]);
};

// Function: get_comments (recursive; returns the nested thread in order)
const getCommentsByReview = async (reviewId) => {
  const result = await query("SELECT * FROM get_comments(p_review_id => $1)", [reviewId]);
  return result.rows;
};

const getCommentsByProduct = async (productId) => {
  const result = await query("SELECT * FROM get_comments(p_product_id => $1)", [productId]);
  return result.rows;
};

// Stored procedure: delete_comment (soft delete when it has replies)
const deleteComment = async (commentId, memberId) => {
  await query("CALL delete_comment($1, $2)", [commentId, memberId]);
};

module.exports = { createComment, getCommentsByReview, getCommentsByProduct, deleteComment };
