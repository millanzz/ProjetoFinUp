const dbAsync = require('../utils/dbAsync');
const hoje = require('../utils/hoje');
const {
  HttpError, handleError, isPositiveNumber, temAteDuasCasas, isTexto, isValidMonth,
  lerChaveEnvio, ehEnvioRepetido,
} = require('../utils/validators');
const { inicioDoMesSeguinte } = require('../utils/paginacao');
const { vencimentoDe, fechamentoDe, faturaDaCompra } = require('../utils/cartoes');

/** Só o que veio no corpo, já validado. */
function lerCampos(corpo) {
  const campos = {};
  if (corpo.nome !== undefined) {
    if (!isTexto(corpo.nome, 40)) throw new HttpError(400, 'nome deve ser um texto de até 40 caracteres');
    campos.nome = corpo.nome.trim();
  }
  for (const c of ['fechamento', 'vencimento']) {
    if (corpo[c] === undefined) continue;
    if (!Number.isInteger(corpo[c]) || corpo[c] < 1 || corpo[c] > 31) {
      throw new HttpError(400, `${c} deve ser um dia de 1 a 31`);
    }
    campos[c] = corpo[c];
  }
  if (corpo.limite !== undefined) {
    if (corpo.limite !== null && !(isPositiveNumber(corpo.limite) && temAteDuasCasas(corpo.limite))) {
      throw new HttpError(400, 'limite deve ser um número positivo com até 2 casas decimais');
    }
    campos.limite = corpo.limite;
  }
  return campos;
}

async function buscar(req) {
  const c = await dbAsync.get(
    `SELECT * FROM cartoes WHERE id = ? AND user_id = ?`, [req.params.id, req.userId]
  );
  if (!c) throw new HttpError(404, 'Cartão não encontrado');
  return c;
}

/**
 * Faturas de um cartão. `total` soma todas as compras; `aberto`, o que falta pagar
 * do que já foi comprado; `previsto`, o que ainda vai ser cobrado (assinaturas).
 */
async function faturasDe(c) {
  const linhas = await dbAsync.all(
    `SELECT substr(date, 1, 7) AS mes, COUNT(*) AS compras, MAX(date) AS vence,
            ROUND(SUM(amount), 2) AS total,
            ROUND(COALESCE(SUM(CASE WHEN pago = 0 AND compra_em <= ? THEN amount END), 0), 2) AS aberto,
            ROUND(COALESCE(SUM(CASE WHEN pago = 0 AND compra_em > ? THEN amount END), 0), 2) AS previsto
     FROM expenses WHERE cartao_id = ? GROUP BY mes ORDER BY mes`,
    [hoje(), hoje(), c.id]
  );
  return linhas.map((f) => ({ ...f, fecha: fechamentoDe(c, f.mes) }));
}

/** O cartão como o app recebe: com o limite usado e todas as faturas. */
async function detalhar({ chave_envio: _, user_id: __, created_at: ___, ...c }) {
  const faturas = await faturasDe(c);
  // Parcelas futuras ocupam o limite desde a compra; assinaturas, só ao ser cobradas.
  const usado = faturas.reduce((s, f) => s + Math.round(f.aberto * 100), 0) / 100;
  const atual = faturaDaCompra(c, hoje());
  if (!faturas.some((f) => f.mes === atual)) {
    faturas.push({
      mes: atual, compras: 0, vence: vencimentoDe(c, atual), total: 0, aberto: 0, previsto: 0,
      fecha: fechamentoDe(c, atual),
    });
    faturas.sort((a, b) => (a.mes < b.mes ? -1 : 1));
  }
  return { ...c, usado, fatura_atual: atual, faturas };
}

// GET /cartoes
exports.list = async (req, res) => {
  try {
    const cartoes = await dbAsync.all(
      `SELECT * FROM cartoes WHERE user_id = ? ORDER BY arquivado, id`, [req.userId]
    );
    res.json(await Promise.all(cartoes.map(detalhar)));
  } catch (err) {
    handleError(res, err);
  }
};

// POST /cartoes   { nome, fechamento, vencimento, limite?, chave_envio? }
exports.create = async (req, res) => {
  try {
    const corpo = req.body || {};
    const campos = lerCampos(corpo);
    if (!campos.nome || !campos.fechamento || !campos.vencimento) {
      throw new HttpError(400, 'nome, fechamento e vencimento são obrigatórios');
    }
    const { nome, fechamento, vencimento, limite = null } = campos;
    const chave = lerChaveEnvio(corpo);
    let status = 201;
    try {
      await dbAsync.run(
        `INSERT INTO cartoes (user_id, nome, fechamento, vencimento, limite, chave_envio)
         VALUES (?, ?, ?, ?, ?, ?)`,
        [req.userId, nome, fechamento, vencimento, limite, chave]
      );
    } catch (err) {
      if (!chave || !ehEnvioRepetido(err)) throw err;
      status = 200;
    }
    const c = await dbAsync.get(
      `SELECT * FROM cartoes WHERE user_id = ? ${chave ? 'AND chave_envio = ?' : ''} ORDER BY id DESC LIMIT 1`,
      chave ? [req.userId, chave] : [req.userId]
    );
    const igual = c.nome === nome && c.fechamento === fechamento
      && c.vencimento === vencimento && c.limite === limite;
    if (status === 200 && !igual) {
      throw new HttpError(409, 'Este cartão já foi salvo na tentativa anterior, com outros dados. Feche esta tela e edite-o na lista.');
    }
    res.status(status).json(await detalhar(c));
  } catch (err) {
    handleError(res, err);
  }
};

/**
 * PUT /cartoes/:id   { nome?, fechamento?, vencimento?, limite?, arquivado? }
 *
 * O fechamento novo vale para as próximas compras: as que já foram lançadas ficam
 * na fatura em que estão. O vencimento novo muda também as faturas em aberto que
 * ainda vão vencer, no mesmo mês.
 */
exports.update = async (req, res) => {
  try {
    const c = await buscar(req);
    const campos = lerCampos(req.body || {});
    const { arquivado } = req.body || {};
    if (arquivado !== undefined) {
      if (typeof arquivado !== 'boolean') throw new HttpError(400, 'arquivado deve ser true ou false');
      campos.arquivado = arquivado ? 1 : 0;
    }
    if (Object.keys(campos).length === 0) throw new HttpError(400, 'Nenhum campo para atualizar');

    await dbAsync.run(
      `UPDATE cartoes SET ${Object.keys(campos).map((k) => `${k} = ?`).join(', ')} WHERE id = ?`,
      [...Object.values(campos), c.id]
    );
    const mudado = { ...c, ...campos };
    if (mudado.vencimento !== c.vencimento) {
      const dia = hoje();
      const meses = await dbAsync.all(
        `SELECT DISTINCT substr(date, 1, 7) AS mes FROM expenses
         WHERE cartao_id = ? AND pago = 0 AND date > ?`, [c.id, dia]
      );
      const datas = meses.map(({ mes }) => [mes, vencimentoDe(mudado, mes)]).filter(([, d]) => d > dia);
      if (datas.length > 0) {
        await dbAsync.run(
          `UPDATE expenses SET date = v.column2
           FROM (VALUES ${datas.map(() => '(?, ?)').join(', ')}) v
           WHERE cartao_id = ? AND pago = 0 AND date > ? AND substr(date, 1, 7) = v.column1`,
          [...datas.flat(), c.id, dia]
        );
      }
    }
    res.json(await detalhar(mudado));
  } catch (err) {
    handleError(res, err);
  }
};

/**
 * DELETE /cartoes/:id — sem nenhuma compra, exclui. Com compras, arquiva: ele some
 * das novas compras, e as faturas continuam. Responde { arquivado }.
 */
exports.remove = async (req, res) => {
  try {
    const c = await buscar(req);
    // As duas condições num comando só: uma compra que chegue no meio não é perdida.
    const { changes } = await dbAsync.run(
      `DELETE FROM cartoes WHERE id = ?1
         AND NOT EXISTS (SELECT 1 FROM expenses WHERE cartao_id = ?1)
         AND NOT EXISTS (SELECT 1 FROM recorrencias WHERE cartao_id = ?1)`, [c.id]
    );
    if (changes === 0) await dbAsync.run(`UPDATE cartoes SET arquivado = 1 WHERE id = ?`, [c.id]);
    res.json({ arquivado: changes === 0 });
  } catch (err) {
    handleError(res, err);
  }
};

/**
 * PUT /cartoes/:id/faturas/:mes   { pago, ids? }
 *
 * Marca como pagas as compras da fatura já feitas (o que ainda vai ser cobrado
 * fica em aberto), ou volta para em aberto. `ids` limita às compras informadas:
 * o "Desfazer" só mexe no que aquele pagamento mudou. Devolve as que mudaram.
 */
exports.pagarFatura = async (req, res) => {
  try {
    const { pago, ids } = req.body || {};
    const { mes } = req.params;
    if (typeof pago !== 'boolean') throw new HttpError(400, 'pago deve ser true ou false');
    if (!isValidMonth(mes)) throw new HttpError(400, 'a fatura deve estar no formato AAAA-MM');
    if (ids !== undefined && !(Array.isArray(ids) && ids.every(Number.isInteger))) {
      throw new HttpError(400, 'ids deve ser a lista das compras');
    }
    const c = await buscar(req);
    const linhas = await dbAsync.all(
      `UPDATE expenses SET pago = ?
       WHERE cartao_id = ? AND date >= ? AND date < ? AND pago = ?
         ${pago ? 'AND compra_em <= ?' : ''}
         ${ids ? 'AND id IN (SELECT value FROM json_each(?))' : ''}
       RETURNING id`,
      [pago ? 1 : 0, c.id, `${mes}-01`, inicioDoMesSeguinte(mes), pago ? 0 : 1,
        ...(pago ? [hoje()] : []), ...(ids ? [JSON.stringify(ids)] : [])]
    );
    res.json({ alteradas: linhas.map((l) => l.id) });
  } catch (err) {
    handleError(res, err);
  }
};
