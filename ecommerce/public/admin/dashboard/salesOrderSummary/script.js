// Basic instructions are provided to guide students.
// Students are required to implement any additional code deem necessary
// for their app to work.
document.addEventListener("DOMContentLoaded", () => {
  const token = localStorage.getItem("token");
  const role = localStorage.getItem("role");

  // Redirect non-admins away
  if (!token || parseInt(role) !== 1) {
    window.location.href = "/auth/login";
    return;
  }

  const username = localStorage.getItem("username") || "Admin";
  document.getElementById("navUsername").textContent = username;

  // Dates start empty, which means "all dates" (the sample orders are
  // older than six months, so a 6-month default would show nothing).
  document.getElementById("groupBy").addEventListener("change", loadSummary);
  loadSummary();
});

function formatDate(date) {
  return date.toISOString().split("T")[0];
}

// =============================================================
// Columns for each "Group By" level. get_sale_order_summary returns
// the same set of columns for every grouping (unused ones are null),
// so the page only has to choose which ones to show.
// =============================================================
const COLUMNS = {
  order_item: [
    { label: "Order ID", key: "groupLabel" },
    { label: "Order Date", key: "orderDate", type: "date" },
    { label: "Customer Name", key: "customerName" },
    { label: "Gender", key: "gender", type: "gender" },
    { label: "Product Name", key: "productName" },
    { label: "Category", key: "category", type: "category" },
    { label: "Qty", key: "totalQuantity", type: "int" },
    { label: "Unit Price", key: "unitPrice", type: "money" },
    { label: "Total Amount", key: "totalAmount", type: "money" },
    { label: "Status", key: "status", type: "status" },
  ],
  product: [
    { label: "Rank", key: "revenueRank", type: "rank" },
    { label: "Product Name", key: "productName" },
    { label: "Category", key: "category", type: "category" },
    { label: "Unit Price", key: "unitPrice", type: "money" },
    { label: "Orders", key: "orderCount", type: "int" },
    { label: "Customers", key: "customerCount", type: "int" },
    { label: "Units Sold", key: "totalQuantity", type: "int" },
    { label: "Total Revenue", key: "totalAmount", type: "money" },
    { label: "Latest Order", key: "orderDate", type: "date" },
  ],
  member: [
    { label: "Rank", key: "revenueRank", type: "rank" },
    { label: "Customer Name", key: "customerName" },
    { label: "Gender", key: "gender", type: "gender" },
    { label: "Age Group", key: "ageGroup" },
    { label: "Orders", key: "orderCount", type: "int" },
    { label: "Units Bought", key: "totalQuantity", type: "int" },
    { label: "Total Spending", key: "totalAmount", type: "money" },
    { label: "Avg Order Value", key: "avgOrderValue", type: "money" },
    { label: "Latest Order", key: "orderDate", type: "date" },
  ],
  age_group: [
    { label: "Rank", key: "revenueRank", type: "rank" },
    { label: "Age Group", key: "ageGroup" },
    { label: "Customers", key: "customerCount", type: "int" },
    { label: "Orders", key: "orderCount", type: "int" },
    { label: "Units Bought", key: "totalQuantity", type: "int" },
    { label: "Total Spending", key: "totalAmount", type: "money" },
    { label: "Avg Order Value", key: "avgOrderValue", type: "money" },
  ],
  category: [
    { label: "Rank", key: "revenueRank", type: "rank" },
    { label: "Category", key: "groupLabel", type: "category" },
    { label: "Orders", key: "orderCount", type: "int" },
    { label: "Customers", key: "customerCount", type: "int" },
    { label: "Units Sold", key: "totalQuantity", type: "int" },
    { label: "Total Revenue", key: "totalAmount", type: "money" },
    { label: "Avg Order Value", key: "avgOrderValue", type: "money" },
  ],
  month: [
    { label: "Month", key: "groupLabel", type: "month" },
    { label: "Orders", key: "orderCount", type: "int" },
    { label: "Customers", key: "customerCount", type: "int" },
    { label: "Units Sold", key: "totalQuantity", type: "int" },
    { label: "Total Revenue", key: "totalAmount", type: "money" },
    { label: "Avg Order Value", key: "avgOrderValue", type: "money" },
  ],
};

let currentRows = [];
let currentGroupBy = "order_item";

function currentColumns() {
  return COLUMNS[currentGroupBy] || COLUMNS.order_item;
}

// =============================================================
// Load the sales order summary
// 1. Read the filter values from the form
// 2. GET /api/admin/dashboard/salesOrderSummary (calls get_sale_order_summary)
// 3. Show the rows in the table
// 4. Update the stat cards
// =============================================================
async function loadSummary() {
  const messageEl = document.getElementById("message");
  const filters = {
    startDate: document.getElementById("startDate").value,
    endDate: document.getElementById("endDate").value,
    productCategory: document.getElementById("productCategory").value,
    gender: document.getElementById("genderFilter").value,
    status: document.getElementById("statusFilter").value,
    ageGroup: document.getElementById("ageGroupFilter").value,
    groupBy: document.getElementById("groupBy").value,
    sortBy: document.getElementById("sortBy").value,
    limit: document.getElementById("limitFilter").value,
  };

  // Only send the filters that have a value
  const params = new URLSearchParams();
  Object.entries(filters).forEach(([key, value]) => value && params.append(key, value));

  messageEl.className = "message hidden";
  document.getElementById("resultCount").textContent = "Loading...";

  try {
    const res = await fetch(`/api/admin/dashboard/salesOrderSummary?${params.toString()}`, {
      headers: { Authorization: `Bearer ${localStorage.getItem("token")}` },
    });
    if (res.status === 401) return logout();

    const data = await res.json();
    if (!data.success) {
      clearTable();
      return showMessage(messageEl, data.message || "Could not load the summary.", "error");
    }

    currentGroupBy = filters.groupBy;
    currentRows = data.rows;
    renderTable(currentRows);
    updateStatCards(currentRows);
  } catch (err) {
    clearTable();
    showMessage(messageEl, "Could not reach the server. Please try again.", "error");
  }
}

// =============================================================
// Render the table for the current "Group By" level
// =============================================================
function renderTable(rows) {
  const columns = currentColumns();
  const thead = document.getElementById("summaryTableHead");
  const tbody = document.getElementById("summaryTableBody");
  const countEl = document.getElementById("resultCount");

  thead.innerHTML = `<tr>${columns.map((c) => `<th>${c.label}</th>`).join("")}</tr>`;

  if (rows.length === 0) {
    countEl.textContent = "0 results";
    tbody.innerHTML = `
      <tr>
        <td colspan="${columns.length}" class="table-placeholder">
          <div class="placeholder-content">
            <div class="placeholder-icon">🔍</div>
            <p>No orders match these filters.</p>
          </div>
        </td>
      </tr>`;
    return;
  }

  countEl.textContent = `${rows.length} result${rows.length === 1 ? "" : "s"}`;
  tbody.innerHTML = rows
    .map((row) => `<tr>${columns.map((c) => `<td>${formatCell(row[c.key], c.type)}</td>`).join("")}</tr>`)
    .join("");
}

// Turns a value into HTML for the table, by column type
function formatCell(value, type) {
  if (value === null || value === undefined) return "–";
  switch (type) {
    case "money":
      return `S$${Number(value).toFixed(2)}`;
    case "int":
      return Number(value).toLocaleString();
    case "date":
      return new Date(value).toLocaleDateString("en-SG", { day: "2-digit", month: "short", year: "numeric" });
    case "month": {
      const [y, m] = String(value).split("-");
      return new Date(Number(y), Number(m) - 1, 1).toLocaleDateString("en-SG", { month: "long", year: "numeric" });
    }
    case "gender":
      return value === "M" ? "Male" : value === "F" ? "Female" : escapeHtml(value);
    case "category":
      return `<span class="status-badge" style="background:#e8f4fd;color:#1b6ca8;">${escapeHtml(value)}</span>`;
    case "status":
      return `<span class="status-badge status-${String(value).toLowerCase()}">${escapeHtml(value)}</span>`;
    case "rank":
      return Number(value) <= 3 ? ["🥇", "🥈", "🥉"][Number(value) - 1] : `#${value}`;
    default:
      return escapeHtml(value);
  }
}

// Plain-text version of a cell, for the CSV file
function plainCell(value, type) {
  if (value === null || value === undefined) return "";
  switch (type) {
    case "money":
      return Number(value).toFixed(2);
    case "date":
      return new Date(value).toLocaleDateString("en-SG", { day: "numeric", month: "short", year: "2-digit" });
    case "gender":
      return value === "M" ? "Male" : value === "F" ? "Female" : value;
    case "month":
      return value;
    default:
      return String(value);
  }
}

// =============================================================
// Update the stat cards.
// The totals are calculated by get_sale_order_summary (overall_* columns,
// the same on every row), so the page does no maths here.
// =============================================================
function updateStatCards(rows) {
  const first = rows[0];
  const money = (n) => `S$${Number(n || 0).toFixed(2)}`;

  document.getElementById("statTotalOrders").textContent = first ? first.overallOrders : 0;
  document.getElementById("statTotalRevenue").textContent = money(first && first.overallRevenue);
  document.getElementById("statTotalCustomers").textContent = first ? first.overallCustomers : 0;
  document.getElementById("statAvgOrder").textContent = money(first && first.overallAvgOrder);
}

function escapeHtml(value) {
  return String(value ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function clearTable() {
  const tbody = document.getElementById("summaryTableBody");
  const countEl = document.getElementById("resultCount");
  countEl.textContent = "No data loaded";
  tbody.innerHTML = `
    <tr>
      <td colspan="${currentColumns().length}" class="table-placeholder">
        <div class="placeholder-content">
          <div class="placeholder-icon">📊</div>
          <p>Use the filters above and click <strong>Search</strong> to load data.</p>
        </div>
      </td>
    </tr>`;

  // Reset stat cards
  ["statTotalOrders", "statTotalRevenue", "statTotalCustomers", "statAvgOrder"]
    .forEach((id) => {
      document.getElementById(id).textContent = "–";
    });
}

function resetFilters() {
  document.getElementById("startDate").value = "";
  document.getElementById("endDate").value = "";
  document.getElementById("productCategory").value = "";
  document.getElementById("ageGroupFilter").value = "";
  document.getElementById("groupBy").value = "order_item";
  document.getElementById("limitFilter").value = "";
  document.getElementById("sortBy").value = "order_date";
  document.getElementById("genderFilter").value = "";
  document.getElementById("statusFilter").value = "";

  document.getElementById("message").className = "message hidden";
  loadSummary();
}

// =============================================================
// Export the results as a CSV file
// Uses the same columns as the table, so the file matches what is shown.
// =============================================================
function exportCSV() {
  const messageEl = document.getElementById("message");
  if (currentRows.length === 0) {
    return showMessage(messageEl, "Nothing to export. Search first, then export.", "error");
  }

  const columns = currentColumns();
  const csvValue = (text) => {
    const s = String(text);
    return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };

  const lines = [
    columns.map((c) => csvValue(c.label.toUpperCase())).join(","),
    ...currentRows.map((row) => columns.map((c) => csvValue(plainCell(row[c.key], c.type))).join(",")),
  ];

  // "\uFEFF" lets Excel open the file with the right character encoding
  const blob = new Blob(["\uFEFF" + lines.join("\r\n")], { type: "text/csv;charset=utf-8" });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = `sales_order_summary_${currentGroupBy}_${formatDate(new Date())}.csv`;
  document.body.appendChild(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
}

function showMessage(el, msg, type) {
  el.textContent = msg;
  el.className = `message ${type}`;
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}