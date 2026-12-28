const dbAsync = require('./dbAsync');
const hoje = require('./hoje');
const { HttpError, isValidMonth } = require('./validators');
const { dataMaisMeses } = require('./parcelas');

/**
 * Cartões e faturas (A4).
 *
 * Uma compra no cartão é uma despesa comum com três diferenças: `cartao_id`,
 * `compra_em` (o dia da compra) e `date`, que é o VENCIMENTO da fatura em que ela
 * caiu. Ela fica em aberto até a fatura ser paga. Pagar a fatura só marca as
 * compras dela como pagas, sem criar outra despesa: por isso o gasto nunca conta
 * duas vezes no saldo.
 *
 * A fatura é identificada pelo cartão e pelo mês do vencimento (AAAA-MM).
 */

const mesMais = (mes, n) => dataMaisMeses(`${mes}-01`, n).slice(0, 7);

/** Dia `dia` do mês, ou o último dia se o mês for mais curto. */
const noMes = (mes, dia) => dataMaisMeses(`2024-01-${String(dia).padStart(2, '0')}`, mesesDesde(mes));
function mesesDesde(mes) {
  const [a, m] = mes.split('-').map(Number);
  return (a - 2024) * 12 + m - 1;
}

/** Vencimento da fatura `mes`. */
const vencimentoDe = (c, mes) => noMes(mes, c.vencimento);

/** Fechamento da fatura `mes`: no mesmo mês ou, se vier depois do vencimento, no anterior. */
const fechamentoDe = (c, mes) =>
  noMes(c.fechamento < c.vencimento ? mes : mesMais(mes, -1), c.fechamento);

/** Fatura em que cai uma compra. No dia do fechamento, já vai para a seguinte. */
function faturaDaCompra(c, compraEm) {
  let mes = compraEm.slice(0, 7);
  while (fechamentoDe(c, mes) <= compraEm) mes = mesMais(mes, 1);
  return mes;
}

/** Lê `fatura` do corpo: escolha da pessoa, até 12 meses da calculada. */
function lerFatura(fatura, calculada) {
  if (fatura === undefined || fatura === null) return calculada;
  if (!isValidMonth(fatura)) throw new HttpError(400, 'fatura deve estar no formato AAAA-MM');
  if (Math.abs(mesesDesde(fatura) - mesesDesde(calculada)) > 12) {
    throw new HttpError(400, 'fatura está longe demais da data da compra');
  }
  return fatura;
}

/** Cartão da pessoa, ou 400 (é um campo do lançamento). */
async function cartaoDoLancamento(id, userId) {
  const c = Number.isInteger(id)
    && await dbAsync.get(`SELECT * FROM cartoes WHERE id = ? AND user_id = ?`, [id, userId]);
  if (!c) throw new HttpError(400, 'Cartão não encontrado para este usuário');
  return c;
}

/**
 * Situação (1 pago, 0 em aberto) de compras que entram em faturas com estes
 * vencimentos. Fatura já vencida conta como paga, como em qualquer lançamento
 * antigo, a não ser que ainda tenha compras em aberto.
 */
async function situacaoNasFaturas(cartaoId, vencimentos) {
  const dia = hoje();
  if (vencimentos.every((d) => d >= dia)) return vencimentos.map(() => 0);
  const abertas = await dbAsync.all(
    `SELECT DISTINCT substr(date, 1, 7) AS mes FROM expenses
     WHERE cartao_id = ? AND pago = 0 AND date < ?`,
    [cartaoId, dia]
  );
  const meses = new Set(abertas.map((l) => l.mes));
  return vencimentos.map((d) => (d < dia && !meses.has(d.slice(0, 7)) ? 1 : 0));
}

module.exports = {
  mesMais, vencimentoDe, fechamentoDe, faturaDaCompra, lerFatura, cartaoDoLancamento, situacaoNasFaturas,
};
