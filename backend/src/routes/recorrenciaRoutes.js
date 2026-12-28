const express = require('express');
const router = express.Router();

const recorrenciaController = require('../controllers/recorrenciaController');
const auth = require('../middlewares/authMiddleware');
const { completar } = require('../utils/recorrencias');

router.use(auth);

router.get('/', completar, recorrenciaController.list);
router.put('/:id', recorrenciaController.update);

module.exports = router;
