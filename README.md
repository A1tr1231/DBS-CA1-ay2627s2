# HydroMax Shop – ST0525 Database Systems CA1

An e-commerce web app for stainless steel bottles, built with **Node.js / Express** and **PostgreSQL**.
On top of the provided shop (login, register, products), this project adds:

- **Product reviews** – members review products they bought in a completed order (create, view, update, delete).
- **Comments** – members comment on reviews and reply to each other in nested threads.
- **Admin sales dashboard** – filter, group, sort and export sales data.

All validation and business rules are written in the database as **stored procedures and functions**.
The Node.js code only passes values through and turns database errors into HTTP responses.

---

## Prerequisites

| Software | Version used |
|---|---|
| [Node.js](https://nodejs.org/) | 18 or newer (includes npm) |
| [PostgreSQL](https://www.postgresql.org/download/) | 15 or newer |
| pgAdmin 4 | any recent version (to run the SQL files) |

npm packages (installed by `npm install`): `express`, `pg`, `bcrypt`, `jsonwebtoken`, `dotenv`, and `nodemon` (dev).

---

## Setup

### 1. Create the database

In pgAdmin, create a database called **`ecommerce`**. Then open the Query Tool on it and run these
files **in this order**:

| # | File | What it does |
|---|---|---|
| 1 | `ecommerce/CreateDbTable.sql` | Creates the 5 given tables (member, product, sale_order, ...) |
| 2 | `ecommerce/SeedData.sql` | Sample members, products and orders |
| 3 | `ecommerce/sql/01_CreateReviewCommentTables.sql` | `review` and `comment` tables |
| 4 | `ecommerce/sql/02_ReviewProcedures.sql` | `create_review`, `update_review` |
| 5 | `ecommerce/sql/03_ReviewDeleteAndRetrieve.sql` | `delete_review`, `get_reviews` |
| 6 | `ecommerce/sql/04_CommentProcedures.sql` | `create_comment`, `get_comments`, `delete_comment` |
| 7 | `ecommerce/sql/05_SaleOrderSummary.sql` | `get_sale_order_summary` (admin dashboard) |

**Shortcut:** on an *empty* `ecommerce` database, run **`ecommerce/functions_&_stored_procedures.sql`**
(a schema-only export of the final database: all 7 tables plus every function and procedure), then
**`ecommerce/SeedData.sql`** for the sample data. This gives the same result as steps 1–7.

> The export was made with PostgreSQL 18's `pg_dump` (pgAdmin Backup, Plain, "Only schemas"), so it starts with a
> `\restrict` line. Load it with `psql -U postgres -d ecommerce -f "functions_&_stored_procedures.sql"`;
> pgAdmin's Query Tool cannot run that line.

### 2. Configure the environment

Edit **`ecommerce/.env`** with your own PostgreSQL details:

```
PORT=3000
DB_HOST=localhost
DB_PORT=5432
DB_USER=postgres
DB_PASSWORD=your_postgres_password
DB_NAME=ecommerce
JWT_SECRET=your_jwt_secret_key
JWT_EXPIRES_IN=24h
```

### 3. Install and run

```bash
cd ecommerce
npm install
npm run dev        # or: npm start
```

Open **http://localhost:3000** in your browser.

---

## Sample accounts

Every sample account has the password **`password`**.

> Note: the comment in `SeedData.sql` and `generateHash.js` say `Password1!`, but the bcrypt hashes in the
> seed file are actually for `password`. (Checked with `bcrypt.compare`.)

| Username | Role | Good for testing |
|---|---|---|
| `admin` | Admin | The sales order summary dashboard |
| `johnsmith` | Member | Has completed orders, so can write reviews (e.g. product 1) |
| `janetaylor` | Member | Commenting on other members' reviews |

---

## Features and where to find them

### Reviews (member)
| Page | URL |
|---|---|
| Write a review | `/review/create` (or "✍️ Write a Review" on a product) |
| My reviews (with Update / Delete) | `/review/retrieve/all` |
| Update a review | `/review/update` (opened from My Reviews) |
| Delete a review | `/review/delete` (opened from My Reviews) |

Rules enforced by the stored procedures:
- A member can only review a product from one of their **COMPLETED** orders.
- One review per member per product (update it instead of posting again).
- Rating must be 1–5 and the text cannot be empty.
- Only the author can update or delete a review. Deleting a review also deletes all its comments.

### Comments (member)
On the products page, click **"💬 Reviews & Comments"** on any product to see its reviews and their comment threads.

- The **review author cannot post a top-level comment** on their own review, but **can reply** to other members' comments.
- Replies can be nested to any depth (`get_comments` uses a recursive CTE).
- Only the author can delete a comment. A comment that has replies is shown as **"[deleted]"**
  so the replies keep their place. Once its last reply is gone, it is removed too.

### Admin dashboard (admin only)
`/admin/dashboard/salesOrderSummary`

- **Filters:** date range, product category, gender, order status, age group.
- **Group by:** order items, product (top sellers), customer (spending, average order value), age group, category, month.
- **Sort by:** order date, total amount, number of orders, quantity, customer name, status; optionally show only the top 5/10/20.
- **Stat cards** (total orders, revenue, customers, average order value) are calculated by the database function.
- **Export CSV** downloads the current results.

---

## API endpoints

All endpoints need a JWT in the header: `Authorization: Bearer <token>` (from `POST /api/auth/login`).

| Method | Endpoint | Calls | Notes |
|---|---|---|---|
| POST | `/api/review` | `create_review` | body: `productId`, `rating`, `reviewText` |
| GET | `/api/review` | `get_reviews` | the logged-in member's reviews |
| PUT | `/api/review/:id` | `update_review` | body: `rating`, `reviewText` |
| DELETE | `/api/review/:id` | `delete_review` | also deletes its comments |
| POST | `/api/comment/create` | `create_comment` | body: `reviewId`, `commentText`, optional `parentCommentId` |
| GET | `/api/comment/retrieve` | `get_comments` | query: `reviewId` **or** `productId` |
| DELETE | `/api/comment/delete` | `delete_comment` | body: `commentId` |
| GET | `/api/admin/dashboard/salesOrderSummary` | `get_sale_order_summary` | admin only; query: `startDate`, `endDate`, `productCategory`, `gender`, `status`, `ageGroup`, `groupBy`, `sortBy`, `limit` |

The member id is always taken from the verified JWT, never from the request body.

### Error handling
Each stored procedure raises errors with a specific SQLSTATE code. `utils/dbErrorHandler.js` maps them to
HTTP status codes and passes the database's message to the page:

| SQLSTATE | Meaning | HTTP |
|---|---|---|
| `P0002` no_data_found | review / product / member / comment not found | 404 |
| `42501` insufficient_privilege | not the owner, product not bought, own-review comment | 403 |
| `23505` unique_violation | already reviewed this product | 409 |
| `23514` check_violation | bad input (rating, empty text, invalid filter) | 400 |
| `22P02`, `22007`, `22008` | value of the wrong type / invalid date | 400 |

---

## Project structure

```
ecommerce/
├── app.js                       # Express app and routes
├── config/database.js           # PostgreSQL pool (+ snake_case -> camelCase)
├── controllers/                 # request handling
├── models/                      # call the stored procedures / functions
├── routes/                      # API routes
├── middleware/auth.js           # JWT check, admin check
├── utils/dbErrorHandler.js      # SQLSTATE -> HTTP status
├── public/                      # HTML, CSS and JavaScript pages
├── sql/01 … 05_*.sql            # review, comment and dashboard SQL
├── functions_&_stored_procedures.sql   # schema-only export of the final database
├── CreateDbTable.sql            # given tables
└── SeedData.sql                 # given sample data
```

## Fixes made to the provided code
- `config/database.js`: the camelCase converter turned `Date` values into `{}`; dates are now kept as they are.
- `models/productModel.js`: product reviews now sort newest first (reviews that were never edited have no `updated_at`).
- `public/product/retrieve/script.js`: buttons call `window.createComment(...)`. In an inline `onclick`, the name
  `createComment` finds the browser's built-in `document.createComment()` first, so the button did nothing.
