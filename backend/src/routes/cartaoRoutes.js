const express = require('express');
const router = express.Router();

const cartaoController = require('../controllers/cartaoController');
const auth = require('../middlewares/authMiddleware');
const { completar } = require('../utils/recorrencias');

router.use(auth);

router.get('/', completar, cartaoController.list);
router.post('/', cartaoController.create);
router.put('/:id/faturas/:mes', cartaoController.pagarFatura);
router.put('/:id', cartaoController.update);
router.delete('/:id', cartaoController.remove);

module.exports = router;
