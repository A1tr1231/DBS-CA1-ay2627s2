let allProducts = [];

document.addEventListener("DOMContentLoaded", () => {
  const username = localStorage.getItem("username") || "User";
  document.getElementById("navUsername").textContent = username;

  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }
  loadProducts();
});

// =============================================================
// Reviews & comments panel
// Opens when "Reviews & Comments" is clicked on a product card.
//  - Reviews:  GET /api/product/retrieve/:id
//  - Comments: GET /api/comment/retrieve?productId=  (get_comments, recursive)
// Comments come back already in thread order (sorted by sort_path) with a
// depth, so each one is simply indented by its depth.
// All rules (who may comment/reply, ownership) are checked by the stored
// procedures; the buttons shown here only make the page easier to use.
// =============================================================

let currentProductId = null;
const myMemberId = Number(localStorage.getItem("memberId"));
const MAX_INDENT = 5; // deeper replies stop indenting so the page stays readable

async function openProduct(productId) {
  currentProductId = productId;
  document.getElementById("modalMessage").className = "message hidden";
  document.getElementById("modalReviews").innerHTML = `<div class="loading">Loading reviews...</div>`;
  document.getElementById("productModal").classList.remove("hidden");
  document.body.style.overflow = "hidden";
  await refreshProduct();
}

function closeProduct() {
  document.getElementById("productModal").classList.add("hidden");
  document.body.style.overflow = "";
  currentProductId = null;
}

document.addEventListener("keydown", (e) => {
  if (e.key === "Escape" && currentProductId) closeProduct();
});

async function refreshProduct() {
  const token = localStorage.getItem("token");
  const headers = { Authorization: `Bearer ${token}` };
  try {
    const [productRes, commentRes] = await Promise.all([
      fetch(`/api/product/retrieve/${currentProductId}`, { headers }),
      fetch(`/api/comment/retrieve?productId=${currentProductId}`, { headers }),
    ]);
    const productData = await productRes.json();
    const commentData = await commentRes.json();

    if (!productData.success) return showModalMessage(productData.message);
    if (!commentData.success) return showModalMessage(commentData.message);

    renderProductDetail(productData.product, productData.reviews, commentData.comments);
  } catch (err) {
    showModalMessage("Failed to load reviews. Please try again.");
  }
}

function renderProductDetail(product, reviews, comments) {
  document.getElementById("modalTitle").textContent = product.name;
  document.getElementById("modalType").textContent = product.productType || "Bottle";
  document.getElementById("modalSub").textContent =
    `S$${parseFloat(product.unitPrice).toFixed(2)} · Made in ${product.country || "N/A"}` +
    (product.manufacturedOn ? ` · Manufactured on ${formatDate(product.manufacturedOn)}` : "") +
    ` · ${product.stockQuantity} in stock`;
  document.getElementById("modalDescription").textContent = product.description || "";

  const avg = reviews.length ? reviews.reduce((sum, r) => sum + r.rating, 0) / reviews.length : 0;
  document.getElementById("modalSummary").innerHTML = reviews.length
    ? `${starsHtml(Math.round(avg))} <strong>${avg.toFixed(1)}</strong> from ${reviews.length} review${reviews.length === 1 ? "" : "s"}`
    : "No reviews yet.";

  // Group the comments by review
  const byReview = {};
  comments.forEach((c) => (byReview[c.reviewId] = byReview[c.reviewId] || []).push(c));

  const container = document.getElementById("modalReviews");
  if (reviews.length === 0) {
    container.innerHTML = `
      <div class="empty-reviews">
        <div class="no-results-icon">📝</div>
        <p>Nobody has reviewed this product yet.</p>
      </div>`;
    return;
  }

  container.innerHTML =
    `<h3 class="reviews-heading">Reviews For This Product</h3>` +
    reviews.map((r) => renderReview(r, byReview[r.id] || [])).join("");
}

function renderReview(review, comments) {
  const isMine = review.memberId === myMemberId;
  const count = comments.filter((c) => !c.isDeleted).length;

  // The review author cannot post top-level comments on their own review
  const commentBox = isMine
    ? `<div class="note">This is your review. You can't comment on it, but you can reply to other members' comments.</div>`
    : `<div class="comment-form">
         <textarea id="comment-text-${review.id}" maxlength="1000" placeholder="Write a comment..."></textarea>
         <button class="btn-small btn-primary" onclick="window.createComment(${review.id})">Post Comment</button>
       </div>`;

  return `
    <div class="review-block">
      <div class="review-head">
        <span class="review-author">Member Username: ${escapeHtml(review.memberUsername)}${isMine ? ' <span class="you-badge">You</span>' : ""}</span>
        ${starsHtml(review.rating)}
      </div>
      <div class="review-date">Last Updated: ${formatDate(review.updatedAt || review.createdAt)}</div>
      <div class="review-content"><strong>Review Text:</strong> ${escapeHtml(review.reviewText)}</div>

      <div class="comments">
        <div class="comments-title">💬 ${count} comment${count === 1 ? "" : "s"}</div>
        ${comments.map((c) => renderComment(c, review.id)).join("")}
        ${commentBox}
      </div>
    </div>`;
}

function renderComment(c, reviewId) {
  const indent = Math.min(c.depth, MAX_INDENT) * 24;

  if (c.isDeleted) {
    return `
      <div class="comment deleted" style="margin-left:${indent}px">
        <div class="comment-text">[deleted]</div>
      </div>`;
  }

  const isMine = c.memberId === myMemberId;
  const actions = isMine
    ? `<button class="link-btn danger" onclick="deleteComment(${c.commentId})">Delete</button>`
    : `<button class="link-btn" onclick="toggleReply(${c.commentId})">Reply</button>`;

  return `
    <div class="comment${c.depth > 0 ? " reply" : ""}" style="margin-left:${indent}px">
      <div class="comment-head">
        <span class="comment-author">${escapeHtml(c.memberUsername)}${isMine ? ' <span class="you-badge">You</span>' : ""}</span>
        <span class="comment-date">${formatDate(c.createdAt)}</span>
      </div>
      <div class="comment-text">${escapeHtml(c.commentText)}</div>
      <div class="comment-actions">${actions}</div>
      <div class="comment-form reply-form hidden" id="reply-form-${c.commentId}">
        <textarea id="reply-text-${c.commentId}" maxlength="1000" placeholder="Reply to ${escapeHtml(c.memberUsername)}..."></textarea>
        <button class="btn-small btn-primary" onclick="window.createComment(${reviewId}, ${c.commentId})">Post Reply</button>
        <button class="btn-small" onclick="toggleReply(${c.commentId})">Cancel</button>
      </div>
    </div>`;
}

function toggleReply(commentId) {
  const form = document.getElementById(`reply-form-${commentId}`);
  form.classList.toggle("hidden");
  if (!form.classList.contains("hidden")) document.getElementById(`reply-text-${commentId}`).focus();
}

// =============================================================
// Create a comment (parentCommentId = null) or a reply.
// NOTE: buttons call it as window.createComment(...). Inside an inline
// onclick, the name "createComment" would find the built-in
// document.createComment() first, and the button would do nothing.
// Sends POST /api/comment/create, which calls create_comment.
// =============================================================
async function createComment(reviewId, parentCommentId = null) {
  const textarea = parentCommentId
    ? document.getElementById(`reply-text-${parentCommentId}`)
    : document.getElementById(`comment-text-${reviewId}`);

  const token = localStorage.getItem("token");
  try {
    const res = await fetch("/api/comment/create", {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
      body: JSON.stringify({ reviewId, parentCommentId, commentText: textarea.value }),
    });
    const data = await res.json();
    if (data.success) {
      await refreshProduct();
      showModalMessage(data.message, "success");
    } else {
      showModalMessage(data.message);
    }
  } catch (err) {
    showModalMessage("Could not post the comment. Please try again.");
  }
}

// =============================================================
// Delete my comment.
// Sends DELETE /api/comment/delete, which calls delete_comment.
// A comment with replies is kept as "[deleted]" so the replies stay.
// =============================================================
async function deleteComment(commentId) {
  if (!confirm("Delete this comment?")) return;

  const token = localStorage.getItem("token");
  try {
    const res = await fetch("/api/comment/delete", {
      method: "DELETE",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
      body: JSON.stringify({ commentId }),
    });
    const data = await res.json();
    if (data.success) {
      await refreshProduct();
      showModalMessage(data.message, "success");
    } else {
      showModalMessage(data.message);
    }
  } catch (err) {
    showModalMessage("Could not delete the comment. Please try again.");
  }
}

function showModalMessage(msg, type = "error") {
  const el = document.getElementById("modalMessage");
  el.textContent = msg;
  el.className = `message ${type}`;
}

// ---------- small helpers ----------
function escapeHtml(value) {
  return String(value ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function starsHtml(rating) {
  const n = Number(rating) || 0;
  return `<span class="stars">${"★".repeat(n)}<span class="off">${"★".repeat(5 - n)}</span></span>`;
}

function formatDate(value) {
  if (!value) return "";
  return new Date(value).toLocaleString("en-SG", {
    day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit",
  });
}

async function loadProducts() {
  const token = localStorage.getItem("token");
  try {
    const res = await fetch("/api/product/retrieve/all", {
      headers: { Authorization: `Bearer ${token}` },
    });
    const data = await res.json();
    if (data.success) {
      allProducts = data.products;
      renderProducts(allProducts);
    } else {
      showError(data.message);
    }
  } catch (err) {
    showError("Failed to load products. Please try again.");
  }
}

function renderProducts(products) {
  const grid = document.getElementById("productGrid");
  const countEl = document.getElementById("productCount");

  countEl.textContent = `Showing ${products.length} product${products.length !== 1 ? "s" : ""}`;

  if (products.length === 0) {
    grid.innerHTML = `
      <div class="no-results">
        <div class="no-results-icon">🔍</div>
        <h3>No products found</h3>
        <p>Try adjusting your search or filter.</p>
      </div>`;
    return;
  }

  grid.innerHTML = products.map((p) => {
    const stockClass = p.stockQuantity === 0 ? "out" : p.stockQuantity < 20 ? "low" : "";
    const stockLabel = p.stockQuantity === 0 ? "Out of Stock" : `${p.stockQuantity} in stock`;
    return `
      <div class="product-card">
        <div class="product-image-wrapper">
          <div class="product-image-placeholder">🍶</div>
          <span class="product-type-badge">${p.productType || "Bottle"}</span>
        </div>
        <div class="product-body">
          <div class="product-name">${p.name}</div>
          <div class="product-description">${p.description || "No description available."}</div>
          <div class="product-country">🌏 Made in ${p.country || "N/A"}</div>
          <div class="product-meta">
            <span class="product-price">S$${parseFloat(p.unitPrice).toFixed(2)}</span>
            <span class="product-stock ${stockClass}">${stockLabel}</span>
          </div>
          <div class="card-actions">
            <button class="btn-review btn-outline" onclick="openProduct(${p.id})">
              💬 Reviews &amp; Comments
            </button>
            <button class="btn-review" onclick="goToReview(${p.id}, '${encodeURIComponent(p.name)}')">
              ✍️ Write a Review
            </button>
          </div>
        </div>
      </div>`;
  }).join("");
}

function filterProducts() {
  const search = document.getElementById("searchInput").value.toLowerCase();
  const category = document.getElementById("categoryFilter").value;
  const sort = document.getElementById("sortFilter").value;

  let filtered = allProducts.filter((p) => {
    const matchSearch =
      p.name.toLowerCase().includes(search) ||
      (p.description && p.description.toLowerCase().includes(search));
    const matchCategory = !category || p.productType === category;
    return matchSearch && matchCategory;
  });

  if (sort === "price-asc") filtered.sort((a, b) => a.unitPrice - b.unitPrice);
  else if (sort === "price-desc") filtered.sort((a, b) => b.unitPrice - a.unitPrice);
  else if (sort === "name-asc") filtered.sort((a, b) => a.name.localeCompare(b.name));

  renderProducts(filtered);
}

function goToReview(productId, productName) {
  localStorage.setItem("selectedProductId", productId);
  localStorage.setItem("selectedProductName", decodeURIComponent(productName));
  window.location.href = "/review/create";
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}

function showError(msg) {
  const el = document.getElementById("message");
  el.textContent = msg;
  el.className = "message error";
}