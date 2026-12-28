const express = require('express');
const router = express.Router();

const incomeController = require('../controllers/incomeController');
const auth = require('../middlewares/authMiddleware');
const { completar } = require('../utils/recorrencias');

router.use(auth);

router.post('/', incomeController.create);
router.get('/', completar, incomeController.list);
router.put('/grupo/:grupo/antecipar', incomeController.antecipar);
router.put('/grupo/:grupo/desfazer-antecipacao', incomeController.desfazerAntecipacao);
router.put('/:id', incomeController.update);
router.delete('/grupo/:grupo', incomeController.removeGrupo); // todas as parcelas
router.delete('/:id', incomeController.remove);

module.exports = router;
