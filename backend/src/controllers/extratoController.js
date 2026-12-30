const dbAsync = require('../utils/dbAsync');
const { HttpError, handleError } = require('../utils/validators');
const { periodo, pagina } = require('../utils/paginacao');
const { busca } = require('../utils/busca');

const TABELAS = new Map([['receita', 'incomes'], ['despesa', 'expenses']]);

/** Tipos pedidos em ?tipo= (receita | despesa); sem o parâmetro, os dois. */
function tipos(query) {
  if (query.tipo === undefined) return ['receita', 'despesa'];
  if (!TABELAS.has(query.tipo)) throw new HttpError(400, 'tipo deve ser receita ou despesa');
  return [query.tipo];
}

/** Filtro de ?situacao= (aberto | pago); sem o parâmetro, os dois. */
function situacao(query) {
  if (query.situacao === undefined) return '';
  if (query.situacao === 'aberto') return ' AND t.pago = 0';
  if (query.situacao === 'pago') return ' AND t.pago = 1';
  throw new HttpError(400, 'situacao deve ser aberto ou pago');
}

/** Filtro de ?cartao=ID: só as compras daquele cartão (com ?month=, uma fatura). */
function cartao(query) {
  if (query.cartao === undefined) return { sql: '', params: [] };
  if (!/^\d+$/.test(query.cartao)) throw new HttpError(400, 'cartao deve ser o número do cartão');
  return { sql: ' AND t.cartao_id = ?', params: [Number(query.cartao)] };
}

/**
 * GET /lancamentos — extrato paginado de receitas E despesas juntas.
 *
 * Query: ?tipo=receita|despesa, ?month=AAAA-MM, ?from= e ?to= (AAAA-MM-DD),
 *        ?situacao=aberto|pago, ?cartao=ID, ?limit= (0 a 1000, padrão 500; 0 = só os totais) e ?offset=.
 *        Busca: ?q=texto, ?categoria= (pode repetir), ?min= e ?max= (ver utils/busca.js).
 *        ?por_mes=1 inclui as somas de cada mês.
 *
 * Resposta:
 *   itens           a página pedida, do mais recente para o mais antigo,
 *                   cada um com `tipo` ("receita" ou "despesa") e `repete`
 *                   ("semana", "mes", "ano" ou null). Na compra no cartão, `date` é
 *                   o vencimento da fatura e `compra_em`, o dia da compra
 *   total           quantos lançamentos o filtro tem ao todo
 *   proximo_offset  offset da próxima página, ou null se esta é a última
 *   receitas, despesas, saldo   somas de TODO o filtro (não só da página),
 *                               incluindo o que está em aberto
 *   receitas_abertas, despesas_abertas   quanto dessas somas está em aberto
 *   categorias      [{ tipo, categoria, total }] de todo o filtro (só na 1ª página)
 *   meses           com ?por_mes=1, [{ mes, receitas, despesas }] de todo o filtro,
 *                   do mais recente para o mais antigo (só na 1ª página)
 *
 * Os totais são calculados pelo banco, então o app consegue mostrar o resumo
 * de um período inteiro baixando só a primeira página.
 */
exports.list = async (req, res) => {
  try {
    const ts = tipos(req.query);
    const filtro = periodo(req.query, 't.date');
    const doCartao = cartao(req.query);
    const { limit, offset } = pagina(req.query);
    const daBusca = await busca(req.query, req.userId);
    filtro.sql += situacao(req.query) + doCartao.sql + daBusca.sql;
    filtro.params.push(...doCartao.params, ...daBusca.params);
    const base = [req.userId, ...filtro.params];

    const somas = Promise.all(ts.map((tipo) => dbAsync.get(
      `SELECT COUNT(*) AS n, ROUND(COALESCE(SUM(t.amount), 0), 2) AS soma,
              ROUND(COALESCE(SUM(CASE WHEN t.pago = 0 THEN t.amount END), 0), 2) AS aberto
       FROM ${TABELAS.get(tipo)} t WHERE t.user_id = ?${filtro.sql}`, base)));

    const categorias = offset > 0 ? Promise.resolve(null) : Promise.all(ts.map((tipo) => dbAsync.all(
      `SELECT '${tipo}' AS tipo, COALESCE(c.name, 'Sem categoria') AS categoria,
              ROUND(SUM(t.amount), 2) AS total
       FROM ${TABELAS.get(tipo)} t LEFT JOIN categories c ON c.id = t.category_id
       WHERE t.user_id = ?${filtro.sql}
       GROUP BY c.name ORDER BY total DESC`, base))).then((ls) => ls.flat());

    const meses = offset > 0 || req.query.por_mes !== '1' ? null : dbAsync.all(
      `SELECT mes, ROUND(SUM(receita), 2) AS receitas, ROUND(SUM(despesa), 2) AS despesas
       FROM (${ts.map((tipo) => `
         SELECT substr(t.date, 1, 7) AS mes, ${tipo === 'receita' ? 't.amount' : '0'} AS receita,
                ${tipo === 'despesa' ? 't.amount' : '0'} AS despesa
         FROM ${TABELAS.get(tipo)} t WHERE t.user_id = ?${filtro.sql}`).join(' UNION ALL ')})
       GROUP BY mes ORDER BY mes DESC`, ts.flatMap(() => base));

    // Cada tabela devolve no máximo offset + limit linhas já ordenadas pelo
    // índice; a união só ordena essas e corta a página.
    const itens = limit === 0 ? Promise.resolve([]) : dbAsync.all(
      `SELECT * FROM (${ts.map((tipo) => `SELECT * FROM (
          SELECT t.*, c.name AS category_name, r.frequencia AS repete,
                 k.nome AS cartao_nome, '${tipo}' AS tipo
          FROM ${TABELAS.get(tipo)} t LEFT JOIN categories c ON c.id = t.category_id
          LEFT JOIN recorrencias r ON r.id = t.recorrencia_id AND r.encerrada = 0
          LEFT JOIN cartoes k ON k.id = t.cartao_id
          WHERE t.user_id = ?${filtro.sql}
          ORDER BY t.date DESC, t.id DESC LIMIT ?)`).join(' UNION ALL ')})
       ORDER BY date DESC, tipo DESC, id DESC
       LIMIT ? OFFSET ?`,
      [...ts.flatMap(() => [...base, offset + limit]), limit, offset]);

    const [s, cats, porMes, linhas] = await Promise.all([somas, categorias, meses, itens]);
    const total = s.reduce((acc, r) => acc + r.n, 0);
    const soma = (tipo, campo = 'soma') => (ts.includes(tipo) ? s[ts.indexOf(tipo)][campo] : 0);
    const receitas = soma('receita');
    const despesas = soma('despesa');

    res.json({
      itens: linhas,
      total,
      proximo_offset: limit > 0 && offset + linhas.length < total ? offset + linhas.length : null,
      receitas,
      despesas,
      saldo: Math.round((receitas - despesas) * 100) / 100 || 0,
      receitas_abertas: soma('receita', 'aberto'),
      despesas_abertas: soma('despesa', 'aberto'),
      ...(cats ? { categorias: cats } : {}),
      ...(porMes ? { meses: porMes } : {}),
    });
  } catch (err) {
    handleError(res, err);
  }
};

/**
 * GET /lancamentos/meses — meses (AAAA-MM) que têm algum lançamento, do mais
 * recente para o mais antigo. Serve para o seletor de mês do app sem precisar
 * baixar os lançamentos.
 */
exports.meses = async (req, res) => {
  try {
    const rows = await dbAsync.all(
      `SELECT DISTINCT substr(date, 1, 7) AS mes FROM incomes WHERE user_id = ?
       UNION
       SELECT DISTINCT substr(date, 1, 7) AS mes FROM expenses WHERE user_id = ?
       ORDER BY mes DESC`,
      [req.userId, req.userId]
    );
    res.json(rows.map((r) => r.mes));
  } catch (err) {
    handleError(res, err);
  }
};

/** Maior período aceito em /evolucao, em meses. */
const MESES_MAXIMOS = 120;

/**
 * GET /lancamentos/evolucao?from=AAAA-MM-DD&to=AAAA-MM-DD — quanto entrou e saiu
 * em cada mês do período, por categoria. Serve para os relatórios do app
 * (evolução e comparação) sem baixar os lançamentos.
 *
 * Resposta: [{ mes, tipo, categoria, total, aberto }], só com o que tem
 * lançamento, por mês e do maior para o menor. `aberto` é a parte ainda não paga
 * (ou não recebida). Os dois dias são obrigatórios e incluídos; num mês cortado
 * pelo período, só contam os dias dentro dele.
 */
exports.evolucao = async (req, res) => {
  try {
    const { from, to } = req.query;
    if (from === undefined || to === undefined) throw new HttpError(400, 'Informe from e to');
    const filtro = periodo({ from, to }, 't.date');
    if (to < from) throw new HttpError(400, 'to deve ser igual ou depois de from');
    const [a1, m1, a2, m2] = [from, to].flatMap((d) => d.split('-').slice(0, 2).map(Number));
    if ((a2 - a1) * 12 + m2 - m1 >= MESES_MAXIMOS) {
      throw new HttpError(400, `O período deve ter no máximo ${MESES_MAXIMOS} meses`);
    }

    const linhas = await dbAsync.all(
      [...TABELAS].map(([tipo, tabela]) => `
        SELECT substr(t.date, 1, 7) AS mes, '${tipo}' AS tipo,
               COALESCE(c.name, 'Sem categoria') AS categoria,
               ROUND(SUM(t.amount), 2) AS total,
               ROUND(COALESCE(SUM(CASE WHEN t.pago = 0 THEN t.amount END), 0), 2) AS aberto
        FROM ${tabela} t LEFT JOIN categories c ON c.id = t.category_id
        WHERE t.user_id = ?${filtro.sql}
        GROUP BY mes, c.name`).join(' UNION ALL ') + ' ORDER BY mes, tipo, total DESC, categoria',
      [...TABELAS].flatMap(() => [req.userId, ...filtro.params])
    );
    res.json(linhas);
  } catch (err) {
    handleError(res, err);
  }
};
