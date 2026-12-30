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
  dataMaisMeses,
  ratear,
  novoGrupo,
} = require('../utils/parcelas');
const { periodo, pagina } = require('../utils/paginacao');
const { FREQUENCIAS, somarRepeticoes, dataDaOrdem, gerar } = require('../utils/recorrencias');
const {
  mesMais, vencimentoDe, faturaDaCompra, lerFatura, cartaoDoLancamento, situacaoNasFaturas,
} = require('../utils/cartoes');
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

const JA_SALVO =
  'Este lançamento já foi salvo na tentativa anterior, com outros dados. Feche esta tela e edite-o na lista.';

/** Quanto tempo atrás uma repetição pode começar. */
const MAX_ANOS_ATRAS = 1;

const PAGA_NA_FATURA = 'Compra no cartão é paga junto com a fatura';

/** Lê `compra_em`, a data da compra no cartão. */
function lerCompraEm(data) {
  if (!isValidDate(data)) throw new HttpError(400, 'compra_em deve estar no formato AAAA-MM-DD');
  return data;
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

/** Lê `alcance` (até onde vale a edição ou exclusão de um lançamento que se repete). */
function lerAlcance(alcance, aceitos) {
  if (alcance === undefined) return 'este';
  if (!aceitos.includes(alcance)) {
    throw new HttpError(400, `alcance deve ser ${aceitos.join(', ')}`);
  }
  return alcance;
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

  /** Cartão do corpo (null se não veio). Só despesa aceita. */
  async function lerCartao(id, userId) {
    if (id === undefined || id === null) return null;
    if (type !== 'expense') throw new HttpError(400, 'Só despesas podem ser no cartão');
    return cartaoDoLancamento(id, userId);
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
  function responderRepetido(res, linhas, { amount, description, date, categoryId, n, pagos, cartao, compraEm }) {
    const [primeira] = linhas;
    const total = linhas.reduce((s, l) => s + emCentavos(l.amount), 0);
    const igual = total === emCentavos(amount)
      && linhas.length === n
      && primeira.date === date
      // No cartão a situação é a da fatura, que pode ter sido paga entre as tentativas.
      && (cartao ? primeira.compra_em === compraEm : primeira.pago === pagos[0])
      && primeira.cartao_id === (cartao?.id ?? null)
      && primeira.category_id === categoryId
      && (primeira.description || null) === (description || null);
    if (!igual) {
      throw new HttpError(409, JA_SALVO);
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
  async function criarParcelado(req, res, { amount, description, datas, categoryId, n, chave, pagos, cartao, compraEm }) {
    const grupo = novoGrupo();
    const valores = dividirValor(amount, n);

    const linhas = valores.map(() => '(?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?, ?)').join(', ');
    const params = valores.flatMap((v, i) => [
      v, description || null, datas[i], categoryId, req.userId, grupo, i + 1, n, chave, pagos[i],
      cartao?.id ?? null, compraEm,
    ]);
    await dbAsync.run(
      `INSERT INTO ${table}
         (amount, description, date, category_id, parcelado, user_id,
          parcela_grupo, parcela_numero, parcela_total, chave_envio, pago, cartao_id, compra_em)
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
      cartao_id: cartao?.id ?? null,
      compra_em: compraEm,
      valor_total: amount,
      parcelas: criadas,
    });
  }

  /**
   * Cria algo que se repete: grava o modelo e, a partir dele, os lançamentos até
   * o fim do 3º mês seguinte. Se cair no meio, a próxima consulta completa.
   * Reenviado com a mesma chave, responde o que já existe. No cartão, `date` é a
   * data da compra: cada repetição cai na fatura do dia dela.
   */
  async function criarRepeticao(
    req, res, { amount, description, date, categoryId, chave, cartao }, frequencia, pago
  ) {
    const cartaoId = cartao?.id ?? null;
    // Até que data as repetições já nascem pagas (mesma regra das parcelas).
    const dia = hoje();
    let pagoAte = pago === false ? '' : dia;
    if (pago === true && date > dia) pagoAte = date;

    const buscar = () => dbAsync.get(
      `SELECT * FROM recorrencias WHERE user_id = ? AND tipo = ? AND chave_envio = ?`,
      [req.userId, type, chave]
    );
    let r = chave ? await buscar() : undefined;
    let repetido = Boolean(r);
    if (!r) {
      try {
        const { lastID } = await dbAsync.run(
          `INSERT INTO recorrencias (user_id, tipo, amount, description, category_id, frequencia,
                                     inicio, proxima_data, pago_ate, chave_envio, cartao_id)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
          [req.userId, type, amount, description || null, categoryId, frequencia, date, date, pagoAte,
            chave, cartaoId]
        );
        r = await dbAsync.get(`SELECT * FROM recorrencias WHERE id = ?`, [lastID]);
      } catch (err) {
        if (!chave || !ehEnvioRepetido(err)) throw err;
        r = await buscar();
        repetido = true;
      }
    }
    await gerar(r);

    const linhas = await dbAsync.all(
      `SELECT id, amount, description, date, category_id, parcelado, pago, user_id, cartao_id, compra_em
       FROM ${table} WHERE recorrencia_id = ? ORDER BY recorrencia_ordem`,
      [r.id]
    );
    const igual = linhas.length > 0
      && emCentavos(r.amount) === emCentavos(amount)
      && r.inicio === date
      && r.frequencia === frequencia
      && r.category_id === categoryId
      && r.cartao_id === cartaoId
      && (date <= r.pago_ate) === (date <= pagoAte)
      && (r.description || null) === (description || null);
    if (repetido && !igual) throw new HttpError(409, JA_SALVO);

    res.status(repetido ? 200 : 201).json({
      ...linhas[0],
      recorrencia_id: r.id,
      repete: r.frequencia,
      repeticoes: linhas.map((l) => ({
        id: l.id, amount: l.amount, date: l.date, pago: l.pago, compra_em: l.compra_em,
      })),
    });
  }

  // POST /
  // Campo opcional `repetir` (semana, mes ou ano): repete o lançamento sem data para acabar.
  // Campo opcional `parcelas` (2 a 48): divide `amount` em parcelas mensais.
  // Campo opcional `pago` (true/false): sem ele, vale a data (até hoje = pago).
  // Campo opcional `cartao_id` (só despesa): compra no cartão. No lugar de `date` e
  // `pago` vem `compra_em`; a fatura é calculada, ou a de `fatura` (AAAA-MM). As
  // parcelas caem uma em cada fatura, a partir dessa.
  // Campo opcional `chave_envio`: repetir o mesmo envio não grava de novo.
  async function create(req, res) {
    try {
      const { amount, description, category_id, parcelado, parcelas } = req.body;
      const pago = req.body.pago ?? undefined;
      const cartao = await lerCartao(req.body.cartao_id, req.userId);
      let { date } = req.body;
      let compraEm = null;
      let fatura;
      if (cartao) {
        if (cartao.arquivado) throw new HttpError(400, 'Este cartão está arquivado');
        if (pago !== undefined) throw new HttpError(400, PAGA_NA_FATURA);
        compraEm = lerCompraEm(req.body.compra_em);
        fatura = lerFatura(req.body.fatura, faturaDaCompra(cartao, compraEm));
        date = vencimentoDe(cartao, fatura);
      }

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
      const repetir = req.body.repetir ?? null;
      if (repetir !== null) {
        if (!FREQUENCIAS.includes(repetir)) {
          throw new HttpError(400, `repetir deve ser ${FREQUENCIAS.join(', ')}`);
        }
        if (Number.isInteger(parcelas) && parcelas >= MIN_PARCELAS) {
          throw new HttpError(400, 'Use parcelas ou repetir, não os dois');
        }
        if ((compraEm ?? date) < somarRepeticoes(hoje(), 'ano', -MAX_ANOS_ATRAS)) {
          throw new HttpError(400, 'A repetição pode começar no máximo 1 ano atrás.');
        }
      }
      const categoryId = await resolveCategory(category_id, req.userId);

      if (repetir !== null) {
        return await criarRepeticao(req, res, { amount, description, date: compraEm ?? date, categoryId, chave, cartao }, repetir, pago);
      }

      const n = Number.isInteger(parcelas) && parcelas >= MIN_PARCELAS ? parcelas : 1;
      let datas = [date];
      if (n > 1) {
        datas = cartao
          ? Array.from({ length: n }, (_, i) => vencimentoDe(cartao, mesMais(fatura, i)))
          : datasParcelas(date, n);
      }
      const pagos = cartao ? await situacaoNasFaturas(cartao.id, datas) : situacoes(datas, pago);
      const envio = {
        amount, description, date, datas, categoryId, n, chave, pagos, cartao, compraEm,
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

  async function criarSimples(
    req, res, { amount, description, date, categoryId, chave, pagos, cartao, compraEm }, parcelado
  ) {
    const { lastID } = await dbAsync.run(
      `INSERT INTO ${table} (amount, description, date, category_id, parcelado, user_id, chave_envio, pago,
                             cartao_id, compra_em)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [amount, description || null, date, categoryId, parcelado ? 1 : 0, req.userId, chave, pagos[0],
        cartao?.id ?? null, compraEm]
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
      cartao_id: cartao?.id ?? null,
      compra_em: compraEm,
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
            `SELECT t.*, c.name AS category_name, r.frequencia AS repete, k.nome AS cartao_nome
             FROM ${table} t
             LEFT JOIN categories c ON c.id = t.category_id
             LEFT JOIN recorrencias r ON r.id = t.recorrencia_id AND r.encerrada = 0
             LEFT JOIN cartoes k ON k.id = t.cartao_id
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

  /**
   * Muda um lançamento que se repete e os próximos ainda em aberto. O modelo muda
   * primeiro, para o que for criado depois já nascer certo; os lançamentos mudam
   * num comando só. Repetir a mesma edição depois de uma falha dá o mesmo resultado.
   *
   * `cartao` é o que vale depois da edição (null fora do cartão). Nele, a data que
   * se repete é a da compra, e cada uma cai na fatura calculada para o dia dela.
   */
  async function atualizarProximos(l, campos, cartao) {
    const r = l.recorrencia_id && await dbAsync.get(
      `SELECT * FROM recorrencias WHERE id = ? AND encerrada = 0`, [l.recorrencia_id]
    );
    if (!r) throw new HttpError(400, 'Este lançamento não se repete mais');
    if (Object.keys(campos).length === 0) return;

    const { date, compra_em: compraEm, pago: _, ...comuns } = campos;
    const mudaDatas = compraEm !== undefined || comuns.cartao_id !== undefined
      || (date !== undefined && !cartao);
    const modelo = { ...comuns };
    const lancamentos = Object.keys(comuns).map((c) => `${c} = ?`);
    const params = Object.values(comuns);

    if (mudaDatas) {
      const inicio = cartao ? compraEm ?? l.compra_em : date ?? l.date;
      const novo = { frequencia: r.frequencia, inicio, ordem_inicio: l.recorrencia_ordem };
      const datas = [];
      for (let o = l.recorrencia_ordem; o < Math.max(r.proxima_ordem, l.recorrencia_ordem + 1); o += 1) {
        const dia = dataDaOrdem(novo, o);
        datas.push([o, cartao ? vencimentoDe(cartao, faturaDaCompra(cartao, dia)) : dia, cartao ? dia : null]);
      }
      Object.assign(modelo, {
        inicio,
        ordem_inicio: l.recorrencia_ordem,
        proxima_data: dataDaOrdem(novo, r.proxima_ordem),
      });
      lancamentos.push(`(date, compra_em) = (SELECT v.column2, v.column3
        FROM (VALUES ${datas.map(() => '(?, ?, ?)').join(', ')}) v
        WHERE v.column1 = recorrencia_ordem)`);
      params.push(...datas.flat());
    }

    if (lancamentos.length === 0) return;
    await dbAsync.run(
      `UPDATE recorrencias SET ${Object.keys(modelo).map((c) => `${c} = ?`).join(', ')} WHERE id = ?`,
      [...Object.values(modelo), r.id]
    );
    await dbAsync.run(
      `UPDATE ${table} SET ${lancamentos.join(', ')}
       WHERE recorrencia_id = ? AND (id = ? OR (recorrencia_ordem > ? AND pago = 0))`,
      [...params, r.id, l.id, l.recorrencia_ordem]
    );
  }

  /**
   * Aplica às outras parcelas da compra o que mudou em `l`: nas seguintes em
   * aberto ("proximos") ou em todas, inclusive as pagas ("todos").
   *
   * Numa parcela antecipada, valor e data são os do pagamento: os dela não passam
   * para as outras, e os das outras mudam nela só no valor e vencimento originais.
   *
   * No cartão, mudar a fatura leva as outras junto, uma por mês, menos as que estão
   * em faturas já pagas.
   */
  async function atualizarParcelas(l, campos, alcance, cartao) {
    const { date, amount, pago: _, ...sets } = campos;
    const colunas = Object.keys(sets).map((c) => `${c} = ?`);
    const params = Object.values(sets);
    const vencimento = (coluna, original, valor, ps) => {
      colunas.push(
        `${coluna} = CASE WHEN antecipada_de IS NULL THEN ${valor} ELSE ${coluna} END`,
        `${original} = CASE WHEN antecipada_de IS NULL THEN NULL ELSE ${valor} END`
      );
      params.push(...ps, ...ps);
    };
    if (!l.antecipada_de) {
      if (amount !== undefined) vencimento('amount', 'antecipada_valor', '?', [amount]);
      if (date !== undefined) {
        const datas = Array.from({ length: l.parcela_total }, (_, i) => [
          i + 1,
          cartao
            ? vencimentoDe(cartao, mesMais(date.slice(0, 7), i + 1 - l.parcela_numero))
            : dataMaisMeses(date, i + 1 - l.parcela_numero),
        ]);
        vencimento('date', 'antecipada_de', `(SELECT CASE WHEN ${cartao ? 'pago' : '0'} THEN COALESCE(antecipada_de, date) ELSE v.column2 END
          FROM (VALUES ${datas.map(() => '(?, ?)').join(', ')}) v WHERE v.column1 = parcela_numero)`, datas.flat());
      }
    }
    if (colunas.length === 0) return;

    await dbAsync.run(
      `UPDATE ${table} SET ${colunas.join(', ')}
       WHERE parcela_grupo = ? AND user_id = ? AND id <> ?
         ${alcance === 'proximos' ? 'AND parcela_numero > ? AND pago = 0' : ''}`,
      [...params, l.parcela_grupo, l.user_id, l.id, ...(alcance === 'proximos' ? [l.parcela_numero] : [])]
    );
  }

  /** Lançamento da pessoa, ou 404. */
  async function buscar(id, userId) {
    const l = await dbAsync.get(`SELECT * FROM ${table} WHERE id = ? AND user_id = ?`, [id, userId]);
    if (!l) throw new HttpError(404, notFound);
    return l;
  }

  // PUT /:id
  // Campo opcional `alcance`, para lançamento que se repete ou parcela: "proximos"
  // muda também os seguintes em aberto (e as repetições que ainda serão criadas);
  // "todos", só em parcela, muda a compra inteira. Só passa adiante o que mudou de
  // fato neste: a 1ª parcela pode ter 1 centavo a mais, e corrigir a descrição não
  // pode mexer no valor das outras. `pago` vale sempre só para este.
  // `cartao_id` põe, troca ou tira (null) o cartão, menos em parcela. No cartão valem
  // `compra_em` e `fatura` no lugar de `date` e `pago`.
  async function update(req, res) {
    try {
      const { id } = req.params;
      const { amount, description, date, category_id, parcelado, pago } = req.body;

      const alcance = lerAlcance(req.body.alcance, ['este', 'proximos', 'todos']);

      const campos = {};
      if (amount !== undefined) {
        validarValor(amount);
        campos.amount = amount;
      }
      if (description !== undefined) {
        if (description !== null && (typeof description !== 'string' || description.length > 200)) {
          throw new HttpError(400, 'description deve ser um texto de até 200 caracteres');
        }
        campos.description = description;
      }
      if (date !== undefined) {
        if (!isValidDate(date)) {
          throw new HttpError(400, 'date deve estar no formato AAAA-MM-DD');
        }
        campos.date = date;
      }
      if (category_id !== undefined) {
        campos.category_id = await resolveCategory(category_id, req.userId);
      }
      if (pago !== undefined) validarPago(pago);

      const l = await buscar(id, req.userId);
      const cartao = await lerCartao(req.body.cartao_id === undefined ? l.cartao_id : req.body.cartao_id, req.userId);
      const trocou = (cartao?.id ?? null) !== l.cartao_id;
      if (trocou && l.parcela_grupo) {
        throw new HttpError(400, 'Para trocar o cartão de uma compra parcelada, exclua e cadastre de novo.');
      }
      if (cartao) {
        if (pago !== undefined) throw new HttpError(400, PAGA_NA_FATURA);
        delete campos.date;
        const compraEm = req.body.compra_em === undefined && !trocou
          ? l.compra_em : lerCompraEm(req.body.compra_em);
        const novaCompra = compraEm !== l.compra_em;
        if (novaCompra && l.parcela_grupo) {
          throw new HttpError(400, 'A data da compra parcelada não muda. Troque a fatura.');
        }
        if (trocou) campos.cartao_id = cartao.id;
        if (novaCompra) campos.compra_em = compraEm;
        const atual = l.date.slice(0, 7);
        const calculada = trocou || novaCompra ? faturaDaCompra(cartao, compraEm) : atual;
        const fatura = lerFatura(req.body.fatura, calculada);
        // Mudou de fatura: o vencimento e a situação passam a ser os da nova.
        if (trocou || fatura !== atual) {
          campos.date = vencimentoDe(cartao, fatura);
          [campos.pago] = await situacaoNasFaturas(cartao.id, [campos.date]);
        }
      } else if (trocou) {
        if (date === undefined) throw new HttpError(400, 'date é obrigatório ao tirar do cartão');
        campos.cartao_id = null;
        campos.compra_em = null;
        if (pago === undefined) [campos.pago] = situacoes([date]);
      }
      if (alcance !== 'este') {
        const mudou = Object.fromEntries(
          Object.entries(campos).filter(([c, v]) => (v || null) !== (l[c] || null))
        );
        if (l.parcela_grupo) {
          await atualizarParcelas(l, mudou, alcance, cartao);
        } else if (alcance === 'proximos') {
          await atualizarProximos(l, mudou, cartao);
        } else {
          throw new HttpError(400, 'alcance "todos" só vale para parcelas');
        }
      }
      // Voltar uma parcela antecipada para em aberto devolve valor e vencimento.
      if (pago === false && l.antecipada_de) {
        if ((campos.date ?? l.date) === l.date) campos.date = l.antecipada_de;
        if ((campos.amount ?? l.amount) === l.amount) campos.amount = l.antecipada_valor;
        campos.antecipada_de = null;
        campos.antecipada_valor = null;
      }

      if (parcelado !== undefined) campos.parcelado = parcelado ? 1 : 0;
      if (pago !== undefined) campos.pago = pago ? 1 : 0;
      const colunas = Object.keys(campos);
      if (colunas.length === 0) throw new HttpError(400, 'Nenhum campo para atualizar');

      const { changes } = await dbAsync.run(
        `UPDATE ${table} SET ${colunas.map((c) => `${c} = ?`).join(', ')} WHERE id = ? AND user_id = ?`,
        [...Object.values(campos), id, req.userId]
      );
      if (changes === 0) throw new HttpError(404, notFound);

      res.json({ message: `${label} atualizada` });
    } catch (err) {
      handleError(res, err);
    }
  }

  // DELETE /:id
  // Num lançamento que se repete, ?alcance=proximos encerra a repetição e exclui
  // também os seguintes em aberto; ?alcance=todos exclui a repetição inteira.
  async function remove(req, res) {
    try {
      const alcance = lerAlcance(req.query.alcance, ['este', 'proximos', 'todos']);
      if (alcance !== 'este') {
        const l = await buscar(req.params.id, req.userId);
        if (!l.recorrencia_id) throw new HttpError(400, 'Este lançamento não se repete');
        // Encerra antes de excluir: assim nada é criado de novo no meio.
        await dbAsync.run(`UPDATE recorrencias SET encerrada = 1 WHERE id = ?`, [l.recorrencia_id]);
        const { changes } = await dbAsync.run(
          alcance === 'todos'
            ? `DELETE FROM ${table} WHERE recorrencia_id = ?`
            : `DELETE FROM ${table}
               WHERE recorrencia_id = ? AND (id = ? OR (recorrencia_ordem > ? AND pago = 0))`,
          alcance === 'todos' ? [l.recorrencia_id] : [l.recorrencia_id, l.id, l.recorrencia_ordem]
        );
        if (alcance === 'todos') {
          await dbAsync.run(`DELETE FROM recorrencias WHERE id = ?`, [l.recorrencia_id]);
        }
        return res.json({ removidas: changes });
      }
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

  /** Lê `ids` do corpo: de 1 a MAX_PARCELAS números, sem repetir. */
  function lerIds(ids) {
    const valido = Array.isArray(ids) && ids.length > 0 && ids.length <= MAX_PARCELAS
      && ids.every((id) => Number.isInteger(id) && id > 0) && new Set(ids).size === ids.length;
    if (!valido) throw new HttpError(400, 'ids deve ser a lista das parcelas');
    return ids;
  }

  /** As parcelas pedidas, que precisam ser todas da pessoa e desta compra. */
  async function buscarParcelas(req, ids) {
    const linhas = await dbAsync.all(
      `SELECT * FROM ${table} WHERE parcela_grupo = ? AND user_id = ? AND id IN (${ids.map(() => '?')})
       ORDER BY parcela_numero`,
      [req.params.grupo, req.userId, ...ids]
    );
    if (linhas.length !== ids.length) throw new HttpError(404, 'Parcela não encontrada');
    return linhas;
  }

  // PUT /grupo/:grupo/antecipar   { ids, valor }
  // Paga hoje parcelas que ainda vão vencer. `valor` é o total pago, com o desconto
  // já aplicado; sem ele, a soma das parcelas. Repetir o pedido não muda nada.
  // No cartão, em vez de pagar hoje, traz as parcelas para a fatura atual.
  async function antecipar(req, res) {
    try {
      const ids = lerIds(req.body?.ids);
      const linhas = await buscarParcelas(req, ids);
      const cartao = linhas[0].cartao_id
        ? await cartaoDoLancamento(linhas[0].cartao_id, req.userId) : null;
      // Dia em que as antecipadas passam a contar, e se já saem pagas.
      const dia = cartao ? vencimentoDe(cartao, faturaDaCompra(cartao, hoje())) : hoje();
      const soma = linhas.reduce((s, l) => s + emCentavos(l.amount), 0);
      const { valor = soma / 100 } = req.body;
      validarValor(valor);

      const pagos = ratear(valor, linhas.map((l) => l.amount));
      const abertas = linhas.every((l) => !l.pago && l.date > dia);
      if (abertas) {
        if (emCentavos(valor) > soma) {
          throw new HttpError(400, 'O valor pago não pode ser maior que a soma das parcelas');
        }
        if (pagos.some((v) => v <= 0)) {
          throw new HttpError(400, 'O valor pago é pequeno demais para tantas parcelas');
        }
        // Um comando só, e só se todas continuam em aberto: ou antecipa todas, ou nenhuma.
        const { changes } = await dbAsync.run(
          `UPDATE ${table}
           SET antecipada_de = date, antecipada_valor = amount, date = ?, amount = v.column2, pago = ?
           FROM (VALUES ${linhas.map(() => '(?, ?)').join(', ')}) v
           WHERE ${table}.id = v.column1
             AND ? = (SELECT COUNT(*) FROM ${table} t
                      WHERE t.id IN (${ids.map(() => '?')}) AND t.pago = 0 AND t.date > ?)`,
          [dia, cartao ? 0 : 1, ...linhas.flatMap((l, i) => [l.id, pagos[i]]), ids.length, ...ids, dia]
        );
        if (changes === ids.length) return res.json({ antecipadas: changes });
      }

      const agora = await buscarParcelas(req, ids);
      const repetido = agora.every((l) => l.antecipada_de && (cartao ? l.date === dia : l.pago))
        && agora.reduce((s, l) => s + emCentavos(l.amount), 0) === emCentavos(valor);
      if (!repetido) {
        throw new HttpError(409, 'Alguma dessas parcelas já foi paga ou venceu. Feche esta tela e tente de novo.');
      }
      res.json({ antecipadas: ids.length });
    } catch (err) {
      handleError(res, err);
    }
  }

  // PUT /grupo/:grupo/desfazer-antecipacao   { ids }
  // Devolve o vencimento e o valor originais, em aberto.
  async function desfazerAntecipacao(req, res) {
    try {
      const ids = lerIds(req.body?.ids);
      await buscarParcelas(req, ids);
      const { changes } = await dbAsync.run(
        `UPDATE ${table}
         SET date = antecipada_de, amount = antecipada_valor, pago = 0,
             antecipada_de = NULL, antecipada_valor = NULL
         WHERE id IN (${ids.map(() => '?')}) AND antecipada_de IS NOT NULL`,
        ids
      );
      res.json({ desfeitas: changes });
    } catch (err) {
      handleError(res, err);
    }
  }

  return { create, list, update, remove, removeGrupo, antecipar, desfazerAntecipacao };
};
