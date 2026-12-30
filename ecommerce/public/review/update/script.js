// Update review page (/review/update)
// The review to edit is chosen on "My Reviews" and passed in localStorage.
// Changes are sent to PUT /api/review/:id; the update_review stored
// procedure checks that the member owns the review.

let review;
let starPicker;

document.addEventListener("DOMContentLoaded", () => {
  if (!requireLogin()) return;

  review = getSelectedReview();
  if (!review) {
    document.getElementById("reviewForm").style.display = "none";
    return showMessage("No review selected. Choose one from My Reviews first.");
  }

  document.getElementById("productName").textContent = `Review ID: ${review.reviewId} · ${review.productName}`;
  document.getElementById("productType").textContent = review.productType || "";
  document.getElementById("reviewText").value = review.reviewText;

  starPicker = setupStarPicker("starPicker", "ratingLabel", review.rating);
  setupCharCount("reviewText", "charCount", 1000);
  document.getElementById("reviewForm").addEventListener("submit", saveChanges);
});

async function saveChanges(event) {
  event.preventDefault();
  const btn = document.getElementById("submitBtn");

  const body = {
    rating: starPicker.get() || null,
    reviewText: document.getElementById("reviewText").value,
  };

  btn.disabled = true;
  try {
    const { ok, data } = await api("PUT", `/api/review/${review.reviewId}`, body);
    if (ok) {
      localStorage.removeItem("selectedReview");
      showMessage("Review updated! Taking you back to your reviews...", "success");
      setTimeout(() => (window.location.href = "/review/retrieve/all"), 1200);
    } else {
      showMessage(data.message || "Could not update the review.");
      btn.disabled = false;
    }
  } catch (err) {
    showMessage("Could not reach the server. Please try again.");
    btn.disabled = false;
  }
}
