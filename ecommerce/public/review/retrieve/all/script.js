// My Reviews page (/review/retrieve/all)
// Lists the logged-in member's reviews from GET /api/review, which calls
// the get_reviews database function. Each review has Update and Delete
// buttons that open the update / delete pages.

let myReviews = [];

document.addEventListener("DOMContentLoaded", () => {
  if (!requireLogin()) return;
  loadReviews();
});

async function loadReviews() {
  const countEl = document.getElementById("reviewCount");
  try {
    const { ok, data } = await api("GET", "/api/review");
    if (!ok) {
      countEl.textContent = "";
      return showMessage(data.message || "Could not load your reviews.");
    }
    myReviews = data.reviews;
    renderReviews();
  } catch (err) {
    countEl.textContent = "";
    showMessage("Could not reach the server. Please try again.");
  }
}

function renderReviews() {
  const list = document.getElementById("reviewList");
  const n = myReviews.length;
  document.getElementById("reviewCount").textContent = `You have written ${n} review${n === 1 ? "" : "s"}`;

  if (n === 0) {
    list.innerHTML = `
      <div class="card empty-state">
        <div class="icon">📝</div>
        <h3>No reviews yet</h3>
        <p style="margin:8px 0 16px">Review a product from one of your completed orders.</p>
        <a href="/review/create" class="btn btn-primary">Write a Review</a>
      </div>`;
    return;
  }

  list.innerHTML = myReviews
    .map((r, i) => {
      const comments = `${r.commentCount} comment${r.commentCount === 1 ? "" : "s"}`;
      return `
        <div class="card review-card">
          <div class="review-thumb">🍶</div>
          <div class="review-body">
            <div class="review-type">Review ID: ${r.reviewId}</div>
            <div class="review-product"><strong>Product Name:</strong> ${escapeHtml(r.productName)}</div>
            <div class="review-type">${escapeHtml(r.productType || "")}</div>
            <div style="margin-top:6px"><strong>Rating:</strong> ${starsHtml(r.rating)}</div>
            <div class="review-text"><strong>Review Text:</strong> ${escapeHtml(r.reviewText)}</div>
            <div class="review-meta">
              <span><strong>Last Updated:</strong> ${formatDate(r.updatedAt || r.createdAt)}</span>
              <span>Posted ${formatDate(r.createdAt)}</span>
              <span>💬 ${comments}</span>
            </div>
            <div class="btn-row">
              <button class="btn btn-primary btn-sm" onclick="openPage(${i}, 'update')">Update</button>
              <button class="btn btn-danger btn-sm" onclick="openPage(${i}, 'delete')">Delete</button>
            </div>
          </div>
        </div>`;
    })
    .join("");
}

// Remember which review was clicked, then open /review/update or /review/delete
function openPage(index, page) {
  localStorage.setItem("selectedReview", JSON.stringify(myReviews[index]));
  window.location.href = `/review/${page}`;
}
