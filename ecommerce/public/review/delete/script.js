// Delete review page (/review/delete)
// Shows the review chosen on "My Reviews" and asks for confirmation.
// DELETE /api/review/:id calls the delete_review stored procedure, which
// checks ownership; the review's comments are removed by ON DELETE CASCADE.

let review;

document.addEventListener("DOMContentLoaded", () => {
  if (!requireLogin()) return;

  review = getSelectedReview();
  if (!review) {
    document.getElementById("reviewCard").style.display = "none";
    return showMessage("No review selected. Choose one from My Reviews first.");
  }

  document.getElementById("productName").textContent = `Review ID: ${review.reviewId} · ${review.productName}`;
  document.getElementById("productType").textContent = review.productType || "";
  document.getElementById("ratingStars").innerHTML = starsHtml(review.rating);
  document.getElementById("reviewText").textContent = review.reviewText;
  document.getElementById("reviewMeta").textContent = `Last Updated: ${formatDate(review.updatedAt || review.createdAt)}`;

  const n = review.commentCount;
  document.getElementById("warning").textContent =
    n > 0
      ? `⚠️ This review has ${n} comment${n === 1 ? "" : "s"}. Deleting it will also delete all of its comments and replies. This cannot be undone.`
      : "⚠️ Deleting this review cannot be undone.";

  document.getElementById("deleteBtn").addEventListener("click", deleteReview);
});

async function deleteReview() {
  const btn = document.getElementById("deleteBtn");
  btn.disabled = true;
  try {
    const { ok, data } = await api("DELETE", `/api/review/${review.reviewId}`);
    if (ok) {
      localStorage.removeItem("selectedReview");
      showMessage("Review deleted. Taking you back to your reviews...", "success");
      setTimeout(() => (window.location.href = "/review/retrieve/all"), 1200);
    } else {
      showMessage(data.message || "Could not delete the review.");
      btn.disabled = false;
    }
  } catch (err) {
    showMessage("Could not reach the server. Please try again.");
    btn.disabled = false;
  }
}
