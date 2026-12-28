const dbAsync = require('../utils/dbAsync');
const {
  HttpError,
  isPositiveNumber,
  temAteDuasCasas,
  isValidDate,
  lerChaveEnvio,
  ehEnvioRepetido,
  assertCategory,
  handleError,
} = require('../utils/validators');
const {
  MIN_PARCELAS,
  MAX_PARCELAS,
  dividirValor,
  datasParcelas,
  novoGrupo,
} = require('../utils/parcelas');
const { periodo, pagina } = require('../utils/paginacao');
const hoje = require('../utils/hoje');

/** Valor positivo e sem frações de centavo (que fariam a soma não bater com a lista). */
function validarValor(amount) {
  if (!isPositiveNumber(amount)) {
    throw new HttpError(400, 'amount deve ser um número positivo');
  }
  if (!temAteDuasCasas(amount)) {
    throw new HttpError(400, 'amount deve ter no máximo 2 casas decimais');
  }
}

const emCentavos = (v) => Math.round(v * 100);

function validarPago(pago) {
  if (typeof pago !== 'boolean') throw new HttpError(400, 'pago deve ser true ou false');
}

/**
 * Situação (1 pago, 0 em aberto) de cada data de um lançamento ou parcelamento.
 * `pago` vale para a primeira; as demais parcelas só contam como pagas se já
 * venceram. Sem `pago`, tudo segue a data. Com `false`, tudo fica em aberto.
 */
function situacoes(datas, pago) {
  const dia = hoje();
  return datas.map((d, i) => (pago !== false && (d <= dia || (i === 0 && pago === true)) ? 1 : 0));
}

/**
 * Fábrica dos controllers de receitas (/incomes) e despesas (/expenses).
 * As duas tabelas têm a mesma estrutura; a diferença é que a despesa
 * exige categoria e a receita aceita ficar sem.
 *
 * @param {object} cfg
 * @param {'incomes'|'expenses'} cfg.table
 * @param {'income'|'expense'} cfg.type     tipo de categoria aceito
 * @param {boolean} cfg.categoryRequired
 * @param {string} cfg.label                 "Receita" / "Despesa"
 */
module.exports = function lancamentoController({ table, type, categoryRequired, label }) {
  const notFound = `${label} não encontrada`;

  /** Valida categoria (se veio) e devolve o valor a gravar. */
  async function resolveCategory(categoryId, userId) {
    if (categoryId === undefined || categoryId === null) {
      if (categoryRequired) throw new HttpError(400, 'category_id é obrigatório');
      return null;
    }
    await assertCategory(categoryId, userId, type);
    return categoryId;
  }

  /** Lançamentos já gravados com esta chave de envio (vazio se nenhum). */
  function buscarEnvio(chave, userId) {
    return dbAsync.all(
      `SELECT * FROM ${table} WHERE user_id = ? AND chave_envio = ? ORDER BY parcela_numero`,
      [userId, chave]
    );
  }

  /**
   * Responde a um envio repetido com o que já está gravado, no mesmo formato da
   * criação, mas com status 200. Se os dados mudaram desde a primeira tentativa,
   * recusa (409): gravar duplicaria, e ignorar perderia a alteração sem avisar.
   */
  function responderRepetido(res, linhas, { amount, description, date, categoryId, n, pagos }) {
    const [primeira] = linhas;
    const total = linhas.reduce((s, l) => s + emCentavos(l.amount), 0);
    const igual = total === emCentavos(amount)
      && linhas.length === n
      && primeira.date === date
      && primeira.pago === pagos[0]
      && primeira.category_id === categoryId
      && (primeira.description || null) === (description || null);
    if (!igual) {
      throw new HttpError(
        409,
        'Este lançamento já foi salvo na tentativa anterior, com outros dados. Feche esta tela e edite-o na lista.'
      );
    }
    if (n === 1) return res.json(primeira);
    return res.json({
      ...primeira,
      valor_total: amount,
      parcelas: linhas.map((l) => ({
        id: l.id, amount: l.amount, date: l.date, parcela_numero: l.parcela_numero, pago: l.pago,
      })),
    });
  }

  /**
   * Cria uma compra/receita parcelada: `amount` é o valor TOTAL, dividido
   * em `n` lançamentos mensais ligados pelo mesmo parcela_grupo.
   *
   * Todas as parcelas vão num ÚNICO INSERT (várias linhas), que o SQLite grava
   * de forma atômica: ou entram todas, ou nenhuma. Antes era usado BEGIN/COMMIT
   * na conexão única compartilhada por todas as requisições, e compras
   * parceladas simultâneas falhavam com erro 500 (DEF-16).
   */
  async function criarParcelado(req, res, { amount, description, datas, categoryId, n, chave, pagos }) {
    const grupo = novoGrupo();
    const valores = dividirValor(amount, n);

    const linhas = valores.map(() => '(?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?)').join(', ');
    const params = valores.flatMap((v, i) => [
      v, description || null, datas[i], categoryId, req.userId, grupo, i + 1, n, chave, pagos[i],
    ]);
    await dbAsync.run(
      `INSERT INTO ${table}
         (amount, description, date, category_id, parcelado, user_id,
          parcela_grupo, parcela_numero, parcela_total, chave_envio, pago)
       VALUES ${linhas}`,
      params
    );
    const ids = await dbAsync.all(
      `SELECT id, parcela_numero FROM ${table} WHERE parcela_grupo = ? ORDER BY parcela_numero`,
      [grupo]
    );
    const criadas = ids.map((r, i) => ({
      id: r.id, amount: valores[i], date: datas[i], parcela_numero: r.parcela_numero, pago: pagos[i],
    }));

    res.status(201).json({
      ...criadas[0],
      description: description || null,
      category_id: categoryId,
      parcelado: 1,
      user_id: req.userId,
      parcela_grupo: grupo,
      parcela_total: n,
      valor_total: amount,
      parcelas: criadas,
    });
  }

  // POST /
  // Campo opcional `parcelas` (2 a 48): divide `amount` em parcelas mensais.
  // Campo opcional `pago` (true/false): sem ele, vale a data (até hoje = pago).
  // Campo opcional `chave_envio`: repetir o mesmo envio não grava de novo.
  async function create(req, res) {
    try {
      const { amount, description, date, category_id, parcelado, parcelas } = req.body;
      const pago = req.body.pago ?? undefined;

      if (amount === undefined || amount === null || !date) {
        throw new HttpError(400, 'amount e date são obrigatórios');
      }
      validarValor(amount);
      const chave = lerChaveEnvio(req.body);
      if (pago !== undefined) validarPago(pago);
      if (!isValidDate(date)) {
        throw new HttpError(400, 'date deve estar no formato AAAA-MM-DD');
      }
      if (description != null && (typeof description !== 'string' || description.length > 200)) {
        throw new HttpError(400, 'description deve ser um texto de até 200 caracteres');
      }
      if (parcelas !== undefined && parcelas !== null && parcelas !== 1) {
        if (!Number.isInteger(parcelas) || parcelas < MIN_PARCELAS || parcelas > MAX_PARCELAS) {
          throw new HttpError(
            400,
            `parcelas deve ser um número inteiro de ${MIN_PARCELAS} a ${MAX_PARCELAS}`
          );
        }
        if (amount < parcelas * 0.01) {
          throw new HttpError(400, 'amount é pequeno demais para tantas parcelas');
        }
      }
      const categoryId = await resolveCategory(category_id, req.userId);

      const n = Number.isInteger(parcelas) && parcelas >= MIN_PARCELAS ? parcelas : 1;
      const datas = n > 1 ? datasParcelas(date, n) : [date];
      const envio = {
        amount, description, date, datas, categoryId, n, chave, pagos: situacoes(datas, pago),
      };

      if (chave) {
        const linhas = await buscarEnvio(chave, req.userId);
        if (linhas.length > 0) return responderRepetido(res, linhas, envio);
      }

      try {
        if (n > 1) return await criarParcelado(req, res, envio);
        return await criarSimples(req, res, envio, parcelado);
      } catch (err) {
        // As duas tentativas chegaram juntas: o índice único barrou a segunda.
        if (!chave || !ehEnvioRepetido(err)) throw err;
        return responderRepetido(res, await buscarEnvio(chave, req.userId), envio);
      }
    } catch (err) {
      handleError(res, err);
    }
  }

  async function criarSimples(req, res, { amount, description, date, categoryId, chave, pagos }, parcelado) {
    const { lastID } = await dbAsync.run(
      `INSERT INTO ${table} (amount, description, date, category_id, parcelado, user_id, chave_envio, pago)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      [amount, description || null, date, categoryId, parcelado ? 1 : 0, req.userId, chave, pagos[0]]
    );

    res.status(201).json({
      id: lastID,
      amount,
      description: description || null,
      date,
      category_id: categoryId,
      parcelado: parcelado ? 1 : 0,
      pago: pagos[0],
      user_id: req.userId,
    });
  }

  // GET /   aceita ?month=AAAA-MM, ?from=, ?to= (AAAA-MM-DD), ?limit= e ?offset=
  //
  // A lista é PAGINADA: devolve no máximo `limit` itens (padrão 500, máximo
  // 1000), do mais recente para o mais antigo. O total de itens do filtro vai no
  // cabeçalho X-Total-Count e, quando há mais páginas, X-Next-Offset traz o
  // offset da próxima. Antes a rota devolvia todos os lançamentos do usuário de
  // uma vez (12 MB para quem tem 50 mil).
  async function list(req, res) {
    try {
      const filtro = periodo(req.query, 't.date');
      const { limit, offset } = pagina(req.query);
      const params = [req.userId, ...filtro.params];

      const [{ n }, rows] = await Promise.all([
        dbAsync.get(`SELECT COUNT(*) AS n FROM ${table} t WHERE t.user_id = ?${filtro.sql}`, params),
        limit === 0
          ? Promise.resolve([])
          : dbAsync.all(
            `SELECT t.*, c.name AS category_name
             FROM ${table} t
             LEFT JOIN categories c ON c.id = t.category_id
             WHERE t.user_id = ?${filtro.sql}
             ORDER BY t.date DESC, t.id DESC
             LIMIT ? OFFSET ?`,
            [...params, limit, offset]
          ),
      ]);

      res.set('X-Total-Count', String(n));
      if (offset + rows.length < n && limit > 0) res.set('X-Next-Offset', String(offset + rows.length));
      res.json(rows);
    } catch (err) {
      handleError(res, err);
    }
  }

  // PUT /:id
  async function update(req, res) {
    try {
      const { id } = req.params;
      const { amount, description, date, category_id, parcelado, pago } = req.body;

      const fields = [];
      const params = [];

      if (amount !== undefined) {
        validarValor(amount);
        fields.push('amount = ?');
        params.push(amount);
      }
      if (description !== undefined) {
        if (description !== null && (typeof description !== 'string' || description.length > 200)) {
          throw new HttpError(400, 'description deve ser um texto de até 200 caracteres');
        }
        fields.push('description = ?');
        params.push(description);
      }
      if (date !== undefined) {
        if (!isValidDate(date)) {
          throw new HttpError(400, 'date deve estar no formato AAAA-MM-DD');
        }
        fields.push('date = ?');
        params.push(date);
      }
      if (category_id !== undefined) {
        fields.push('category_id = ?');
        params.push(await resolveCategory(category_id, req.userId));
      }
      if (parcelado !== undefined) {
        fields.push('parcelado = ?');
        params.push(parcelado ? 1 : 0);
      }
      if (pago !== undefined) {
        validarPago(pago);
        fields.push('pago = ?');
        params.push(pago ? 1 : 0);
      }

      if (fields.length === 0) {
        throw new HttpError(400, 'Nenhum campo para atualizar');
      }

      params.push(id, req.userId);
      const { changes } = await dbAsync.run(
        `UPDATE ${table} SET ${fields.join(', ')} WHERE id = ? AND user_id = ?`,
        params
      );
      if (changes === 0) throw new HttpError(404, notFound);

      res.json({ message: `${label} atualizada` });
    } catch (err) {
      handleError(res, err);
    }
  }

  // DELETE /:id
  async function remove(req, res) {
    try {
      const { changes } = await dbAsync.run(
        `DELETE FROM ${table} WHERE id = ? AND user_id = ?`,
        [req.params.id, req.userId]
      );
      if (changes === 0) throw new HttpError(404, notFound);
      res.status(204).send();
    } catch (err) {
      handleError(res, err);
    }
  }

  // DELETE /grupo/:grupo - exclui todas as parcelas de uma compra/receita
  async function removeGrupo(req, res) {
    try {
      const { changes } = await dbAsync.run(
        `DELETE FROM ${table} WHERE parcela_grupo = ? AND user_id = ?`,
        [req.params.grupo, req.userId]
      );
      if (changes === 0) throw new HttpError(404, 'Parcelamento não encontrado');
      res.json({ removidas: changes });
    } catch (err) {
      handleError(res, err);
    }
  }

  return { create, list, update, remove, removeGrupo };
};
