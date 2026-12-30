const express = require('express');
const router = express.Router();

const dashboardController = require('../controllers/dashboardController');
const auth = require('../middlewares/authMiddleware');
const { completar } = require('../utils/recorrencias');

router.use(auth);

// GET /dashboard  (aceita ?month=YYYY-MM)
router.get('/', completar, dashboardController.summary);

module.exports = router;
