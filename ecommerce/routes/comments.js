const express = require("express");
const router = express.Router();
const commentController = require("../controllers/commentController");
const { verifyToken } = require("../middleware/auth");

// Every comment route needs a logged-in member
router.use(verifyToken);

router.post("/create", commentController.createComment);   // comment or reply
router.get("/retrieve", commentController.getComments);    // ?reviewId= or ?productId=
router.delete("/delete", commentController.deleteComment); // my comment

module.exports = router;
