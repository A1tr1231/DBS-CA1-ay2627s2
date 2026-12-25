// Create review page (/review/create)
// Sends the review to POST /api/review. Every rule (rating 1–5, product
// bought in a COMPLETED order, one review per product) is checked by the
// create_review stored procedure; this page only shows its message.

let starPicker;

document.addEventListener("DOMContentLoaded", async () => {
  if (!requireLogin()) return;

  starPicker = setupStarPicker("starPicker", "ratingLabel");
  setupCharCount("reviewText", "charCount", 1000);
  document.getElementById("reviewForm").addEventListener("submit", submitReview);

  await loadProducts();
});

// Fill the product dropdown. If the user came from "Write a Review" on
// the products page, that product is selected for them.
async function loadProducts() {
  const select = document.getElementById("productSelect");
  try {
    const { ok, data } = await api("GET", "/api/product/retrieve/all");
    if (!ok) return showMessage(data.message || "Could not load products.");

    select.innerHTML =
      `<option value="">-- Choose a product --</option>` +
      data.products
        .map((p) => `<option value="${p.id}">${escapeHtml(p.name)} (${escapeHtml(p.productType || "Bottle")})</option>`)
        .join("");

    const preselected = localStorage.getItem("selectedProductId");
    if (preselected) {
      select.value = preselected;
      localStorage.removeItem("selectedProductId");
      localStorage.removeItem("selectedProductName");
    }
  } catch (err) {
    showMessage("Could not load products. Please try again.");
  }
}

async function submitReview(event) {
  event.preventDefault();
  const btn = document.getElementById("submitBtn");

  const body = {
    productId: document.getElementById("productSelect").value || null,
    rating: starPicker.get() || null,
    reviewText: document.getElementById("reviewText").value,
  };

  btn.disabled = true;
  try {
    const { ok, data } = await api("POST", "/api/review", body);
    if (ok) {
      showMessage("Review submitted! Taking you to your reviews...", "success");
      setTimeout(() => (window.location.href = "/review/retrieve/all"), 1200);
    } else {
      showMessage(data.message || "Could not submit the review.");
      btn.disabled = false;
    }
  } catch (err) {
    showMessage("Could not reach the server. Please try again.");
    btn.disabled = false;
  }
}
