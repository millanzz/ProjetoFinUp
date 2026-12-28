const express = require('express');
const router = express.Router();

const expenseController = require('../controllers/expenseController');
const auth = require('../middlewares/authMiddleware');
const { completar } = require('../utils/recorrencias');

router.use(auth);

router.post('/', expenseController.create);
router.get('/', completar, expenseController.list);
router.put('/grupo/:grupo/antecipar', expenseController.antecipar);
router.put('/grupo/:grupo/desfazer-antecipacao', expenseController.desfazerAntecipacao);
router.put('/:id', expenseController.update);
router.delete('/grupo/:grupo', expenseController.removeGrupo); // todas as parcelas
router.delete('/:id', expenseController.remove);

module.exports = router;
