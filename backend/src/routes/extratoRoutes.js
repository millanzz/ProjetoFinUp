const express = require('express');
const router = express.Router();

const extratoController = require('../controllers/extratoController');
const auth = require('../middlewares/authMiddleware');
const { completar } = require('../utils/recorrencias');

router.use(auth);

router.get('/', completar, extratoController.list);
router.get('/meses', completar, extratoController.meses);
router.get('/evolucao', completar, extratoController.evolucao);

module.exports = router;
