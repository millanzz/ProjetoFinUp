const dbAsync = require('./dbAsync');
const { HttpError } = require('./validators');

/** Tamanho máximo do texto de busca. */
const TEXTO_MAXIMO = 100;

/** Sem acentos e em minúsculas: "Farmácia" e "farmacia" são iguais na busca. */
const simplificar = (texto) => String(texto).normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();

/** O valor do lançamento em centavos inteiros. */
const CENTAVOS = 'CAST(ROUND(t.amount * 100) AS INTEGER)';

/**
 * Faixa de valores (em centavos) que uma palavra da busca representa, ou null
 * se ela não é um valor. Só vale o que foi digitado: "189" vai de 189,00 a
 * 189,99; "189,9", de 189,90 a 189,99; "189,90" é exato. "1.450" são mil
 * quatrocentos e cinquenta, como se escreve no Brasil.
 */
function faixaDeValor(palavra) {
  let inteiro, casas;
  if (/^\d+\.\d{1,2}$/.test(palavra)) {
    [inteiro, casas] = palavra.split('.');
  } else {
    const m = /^(\d+|\d{1,3}(?:\.\d{3})+)(?:,(\d{0,2}))?$/.exec(palavra);
    if (!m) return null;
    [inteiro, casas] = [m[1].replaceAll('.', ''), m[2] ?? ''];
  }
  if (inteiro.length > 12) return null;
  const passo = 10 ** (2 - casas.length);
  const de = Number(inteiro + casas) * passo;
  return [de, de + passo - 1];
}

/** Texto de um parâmetro que só pode vir uma vez. */
function unico(query, nome) {
  if (query[nome] !== undefined && typeof query[nome] !== 'string') {
    throw new HttpError(400, `${nome} deve aparecer uma vez só`);
  }
  return query[nome];
}

function valor(query, nome) {
  const v = unico(query, nome);
  if (v === undefined) return null;
  if (!/^\d{1,12}(\.\d{1,2})?$/.test(v)) {
    throw new HttpError(400, `${nome} deve ser um valor com até 2 casas decimais`);
  }
  return Math.round(Number(v) * 100);
}

/**
 * Lê os filtros de busca da query string e devolve o trecho SQL (tabela `t`).
 *
 *   ?q=mercado 58,30       todas as palavras precisam aparecer na descrição, na
 *                          categoria, no nome do cartão ou no valor, sem
 *                          diferenciar acentos nem maiúsculas
 *   ?categoria=Moradia     repita para mais de uma; "Sem categoria" também vale
 *   ?min=10&max=99.90      faixa de valor, incluindo as pontas
 *
 * O SQLite não sabe ignorar acentos. Por isso a comparação é feita aqui, com as
 * descrições DIFERENTES da pessoa (bem menos que os lançamentos), e o banco
 * recebe a lista das que servem.
 */
async function busca(query, userId) {
  const texto = simplificar(unico(query, 'q') ?? '').replace(/r\$/g, ' ');
  if (texto.length > TEXTO_MAXIMO) throw new HttpError(400, `q deve ter no máximo ${TEXTO_MAXIMO} caracteres`);
  const palavras = [...new Set(texto.split(/\s+/).filter(Boolean))];
  const nomes = query.categoria === undefined ? null : [query.categoria].flat();
  const partes = [];
  const params = [];

  const categorias = palavras.length || nomes
    ? await dbAsync.all('SELECT id, name AS nome FROM categories WHERE user_id = ?', [userId])
    : [];
  const daCategoria = (serve) => {
    params.push(JSON.stringify(categorias.filter((c) => serve(c.nome)).map((c) => c.id)));
    return 't.category_id IN (SELECT value FROM json_each(?))'
      + (serve('Sem categoria') ? ' OR t.category_id IS NULL' : '');
  };

  if (palavras.length) {
    const [descricoes, cartoes] = await Promise.all([
      dbAsync.all(
        `SELECT description AS nome FROM incomes WHERE user_id = ? AND description IS NOT NULL
         UNION SELECT description FROM expenses WHERE user_id = ? AND description IS NOT NULL`,
        [userId, userId]
      ),
      dbAsync.all('SELECT id, nome FROM cartoes WHERE user_id = ?', [userId]),
    ]);
    for (const lista of [descricoes, cartoes]) for (const x of lista) x.simples = simplificar(x.nome);

    for (const palavra of palavras) {
      const tem = (x) => x.simples.includes(palavra);
      const ou = ['t.description IN (SELECT value FROM json_each(?))'];
      params.push(JSON.stringify(descricoes.filter(tem).map((d) => d.nome)));
      ou.push(daCategoria((nome) => simplificar(nome).includes(palavra)));
      ou.push('t.cartao_id IN (SELECT value FROM json_each(?))');
      params.push(JSON.stringify(cartoes.filter(tem).map((c) => c.id)));
      const faixa = faixaDeValor(palavra);
      if (faixa) {
        ou.push(`${CENTAVOS} BETWEEN ? AND ?`);
        params.push(...faixa);
      }
      partes.push(`(${ou.join(' OR ')})`);
    }
  }

  if (nomes) partes.push(`(${daCategoria((nome) => nomes.includes(nome))})`);

  const [min, max] = [valor(query, 'min'), valor(query, 'max')];
  if (min !== null) { partes.push(`${CENTAVOS} >= ?`); params.push(min); }
  if (max !== null) { partes.push(`${CENTAVOS} <= ?`); params.push(max); }

  return { sql: partes.map((p) => ` AND ${p}`).join(''), params };
}

module.exports = { busca, faixaDeValor, simplificar };
