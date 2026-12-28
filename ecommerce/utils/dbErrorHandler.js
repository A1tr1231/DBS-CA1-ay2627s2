// Turns errors raised by the stored procedures / functions into HTTP responses.
//
// The validation lives in the database. Each RAISE EXCEPTION uses a
// specific SQLSTATE (ERRCODE), so here we only need to map that code to
// an HTTP status and pass the database's own message to the front-end.
// See: https://www.postgresql.org/docs/current/errcodes-appendix.html

const SQL_ERROR_STATUS = {
  P0002: 404, // no_data_found          -> review / product / member not found
  42501: 403, // insufficient_privilege -> not the owner, product not bought
  23505: 409, // unique_violation       -> already reviewed this product
  23514: 400, // check_violation        -> bad rating, empty text
  23503: 400, // foreign_key_violation  -> refers to a row that does not exist
  "22P02": 400, // invalid_text_representation -> e.g. "abc" given as a number
  22007: 400, // invalid_datetime_format     -> e.g. "2025-13-45" as a date
  22008: 400, // datetime_field_overflow     -> date out of range
};

// Codes where the database's own message is too technical to show
const GENERIC_INPUT_ERRORS = ["22P02", "22007", "22008"];

const handleDbError = (res, err) => {
  const status = SQL_ERROR_STATUS[err.code];

  if (status) {
    const message =
      GENERIC_INPUT_ERRORS.includes(err.code)
        ? "Invalid input: please check the values entered."
        : err.message;
    return res.status(status).json({ success: false, message });
  }

  // Anything else is unexpected: log it and hide the details from the user
  console.error(err);
  return res.status(500).json({ success: false, message: "Server error." });
};

module.exports = { handleDbError };
