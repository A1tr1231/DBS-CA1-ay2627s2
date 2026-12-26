const commentModel = require("../models/commentModel");
const { handleDbError } = require("../utils/dbErrorHandler");

// As with reviews, the member id always comes from the verified JWT.

// POST /api/comment/create
// body: { reviewId, commentText, parentCommentId? }
const createComment = async (req, res) => {
  const { reviewId, commentText, parentCommentId } = req.body;
  try {
    await commentModel.createComment(reviewId, req.user.id, parentCommentId, commentText);
    res.status(201).json({
      success: true,
      message: parentCommentId ? "Reply posted." : "Comment posted.",
    });
  } catch (err) {
    handleDbError(res, err);
  }
};

// GET /api/comment/retrieve?reviewId=1   or   ?productId=3
const getComments = async (req, res) => {
  const { reviewId, productId } = req.query;
  if (!reviewId === !productId) {
    return res
      .status(400)
      .json({ success: false, message: "Give either a reviewId or a productId." });
  }
  try {
    const comments = reviewId
      ? await commentModel.getCommentsByReview(reviewId)
      : await commentModel.getCommentsByProduct(productId);
    res.json({ success: true, comments });
  } catch (err) {
    handleDbError(res, err);
  }
};

// DELETE /api/comment/delete
// body: { commentId }  (or ?commentId= in the URL)
const deleteComment = async (req, res) => {
  const commentId = req.body?.commentId ?? req.query.commentId;
  try {
    await commentModel.deleteComment(commentId, req.user.id);
    res.json({ success: true, message: "Comment deleted." });
  } catch (err) {
    handleDbError(res, err);
  }
};

module.exports = { createComment, getComments, deleteComment };
