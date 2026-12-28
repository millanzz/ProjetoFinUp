const dbAsync = require('../utils/dbAsync');
const hoje = require('../utils/hoje');
const { HttpError, handleError } = require('../utils/validators');
const { TABELAS, dataDaOrdem, gerar } = require('../utils/recorrencias');

/** Exclui o que ainda não venceu nem foi pago; o que já passou fica como está. */
const excluirFuturas = (r) => dbAsync.run(
  `DELETE FROM ${TABELAS[r.tipo]} WHERE recorrencia_id = ? AND pago = 0 AND COALESCE(compra_em, date) > ?`,
  [r.id, hoje()]
);

/**
 * GET /recorrencias — o que se repete e não foi encerrado. `proxima` é o próximo
 * vencimento em aberto, de hoje em diante (null se estiver pausada). No cartão, é a
 * data da próxima cobrança, não a da fatura.
 */
exports.list = async (req, res) => {
  try {
    const proxima = (tabela) => `(SELECT MIN(COALESCE(t.compra_em, t.date)) FROM ${tabela} t
      WHERE t.recorrencia_id = r.id AND t.pago = 0 AND COALESCE(t.compra_em, t.date) >= ?)`;
    const linhas = await dbAsync.all(
      `SELECT r.id, r.tipo, r.amount, r.description, r.frequencia, r.pausada, c.name AS category_name,
              k.nome AS cartao_nome,
              CASE WHEN r.pausada = 1 THEN NULL
                   ELSE COALESCE(CASE r.tipo WHEN 'income' THEN ${proxima('incomes')}
                                             ELSE ${proxima('expenses')} END, r.proxima_data)
              END AS proxima
       FROM recorrencias r LEFT JOIN categories c ON c.id = r.category_id
       LEFT JOIN cartoes k ON k.id = r.cartao_id
       WHERE r.user_id = ? AND r.encerrada = 0
       ORDER BY r.pausada, proxima, r.id`,
      [hoje(), hoje(), req.userId]
    );
    res.json(linhas.map(({ tipo, ...r }) => ({ ...r, tipo: tipo === 'income' ? 'receita' : 'despesa' })));
  } catch (err) {
    handleError(res, err);
  }
};

/**
 * PUT /recorrencias/:id
 *   { "pausada": true }    para de criar e tira as que ainda vão vencer
 *   { "pausada": false }   volta a criar, da próxima data em diante
 *   { "encerrada": true }  encerra de vez
 */
exports.update = async (req, res) => {
  try {
    const { pausada, encerrada } = req.body || {};
    if (encerrada !== true && typeof pausada !== 'boolean') {
      throw new HttpError(400, 'Informe pausada (true ou false) ou encerrada (true)');
    }
    const r = await dbAsync.get(
      `SELECT * FROM recorrencias WHERE id = ? AND user_id = ? AND encerrada = 0`,
      [req.params.id, req.userId]
    );
    if (!r) throw new HttpError(404, 'Repetição não encontrada');

    if (encerrada === true) {
      await dbAsync.run(`UPDATE recorrencias SET encerrada = 1 WHERE id = ?`, [r.id]);
      await excluirFuturas(r);
    } else if (pausada) {
      await dbAsync.run(`UPDATE recorrencias SET pausada = 1 WHERE id = ?`, [r.id]);
      await excluirFuturas(r);
    } else if (r.pausada) {
      // As que venceram durante a pausa não são criadas.
      const dia = hoje();
      let ordem = r.ordem_inicio;
      while (dataDaOrdem(r, ordem) <= dia) ordem += 1;
      const { changes } = await dbAsync.run(
        `UPDATE recorrencias SET pausada = 0, proxima_ordem = ?, proxima_data = ?
         WHERE id = ? AND pausada = 1`,
        [ordem, dataDaOrdem(r, ordem), r.id]
      );
      if (changes) await gerar({ ...r, proxima_ordem: ordem });
    }
    res.json({ message: 'Repetição atualizada' });
  } catch (err) {
    handleError(res, err);
  }
};
