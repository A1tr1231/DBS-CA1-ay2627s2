// Helpers shared by the review pages.

// Redirect to login if there is no token; fill in the navbar username.
function requireLogin() {
  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return null;
  }
  const nav = document.getElementById("navUsername");
  if (nav) nav.textContent = localStorage.getItem("username") || "User";
  return token;
}

// Call the API with the login token. Returns { ok, status, data }.
// An expired/invalid token sends the user back to the login page.
async function api(method, url, body) {
  const options = {
    method,
    headers: { Authorization: `Bearer ${localStorage.getItem("token")}` },
  };
  if (body !== undefined) {
    options.headers["Content-Type"] = "application/json";
    options.body = JSON.stringify(body);
  }
  const res = await fetch(url, options);
  const data = await res.json().catch(() => ({}));
  if (res.status === 401 || (res.status === 403 && data.message === "Invalid or expired token.")) {
    localStorage.clear();
    window.location.href = "/auth/login";
  }
  return { ok: res.ok, status: res.status, data };
}

// Show a success / error message. The text comes straight from the
// database's RAISE EXCEPTION message (passed through by the API).
function showMessage(text, type = "error") {
  const el = document.getElementById("message");
  el.textContent = text;
  el.className = `message ${type}`;
  el.scrollIntoView({ behavior: "smooth", block: "nearest" });
}

// Escape user-written text before putting it into HTML (stops XSS).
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
  return `<span class="stars" aria-label="${n} out of 5">${"★".repeat(n)}<span class="off">${"★".repeat(5 - n)}</span></span>`;
}

function formatDate(value) {
  if (!value) return "";
  return new Date(value).toLocaleString("en-SG", {
    day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit",
  });
}

const RATING_LABELS = ["", "Poor", "Fair", "Good", "Very good", "Excellent"];

// Turns <div class="star-picker" id="..."> into a 1–5 star input.
// Returns { get(), set(n) }.
function setupStarPicker(containerId, labelId, initial = 0) {
  const container = document.getElementById(containerId);
  const label = document.getElementById(labelId);
  let value = initial;

  container.innerHTML = [1, 2, 3, 4, 5]
    .map((n) => `<button type="button" data-value="${n}" aria-label="${n} star${n > 1 ? "s" : ""}">★</button>`)
    .join("");

  const paint = (n) => {
    container.querySelectorAll("button").forEach((b) => b.classList.toggle("on", Number(b.dataset.value) <= n));
    label.textContent = n ? `${n}/5 – ${RATING_LABELS[n]}` : "Click a star to rate";
  };

  container.querySelectorAll("button").forEach((b) => {
    b.addEventListener("click", () => { value = Number(b.dataset.value); paint(value); });
    b.addEventListener("mouseenter", () => paint(Number(b.dataset.value)));
  });
  container.addEventListener("mouseleave", () => paint(value));
  paint(value);

  return { get: () => value, set: (n) => { value = n; paint(n); } };
}

// Live character counter for a textarea.
function setupCharCount(textareaId, counterId, max) {
  const ta = document.getElementById(textareaId);
  const counter = document.getElementById(counterId);
  const update = () => { counter.textContent = `${ta.value.length} / ${max}`; };
  ta.addEventListener("input", update);
  update();
}

// The review chosen on "My Reviews" is passed to the update/delete
// pages through localStorage.
function getSelectedReview() {
  try {
    return JSON.parse(localStorage.getItem("selectedReview"));
  } catch {
    return null;
  }
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}
