const dbAsync = require('./dbAsync');
const hoje = require('./hoje');
const { dataMaisMeses } = require('./parcelas');
const { vencimentoDe, faturaDaCompra, situacaoNasFaturas } = require('./cartoes');

/**
 * Contas e receitas que se repetem (B2).
 *
 * A tabela `recorrencias` guarda o modelo (valor, categoria, frequência…). Cada
 * repetição é um lançamento comum em incomes/expenses, ligado ao modelo por
 * recorrencia_id e numerado por recorrencia_ordem. Assim saldo, previsão,
 * lembretes e "pago ou em aberto" valem para ela sem regra à parte.
 *
 * Os lançamentos são criados até o fim do 3º mês seguinte. O restante é criado
 * conforme o tempo passa, quando a pessoa consulta os lançamentos.
 */
const FREQUENCIAS = ['semana', 'mes', 'ano'];
const MESES_A_FRENTE = 3;
const TABELAS = { income: 'incomes', expense: 'expenses' };

/** Dia que fica `n` repetições depois de `data` (AAAA-MM-DD). */
function somarRepeticoes(data, frequencia, n) {
  if (frequencia === 'semana') {
    const [a, m, d] = data.split('-').map(Number);
    return new Date(Date.UTC(a, m - 1, d + 7 * n)).toISOString().slice(0, 10);
  }
  return dataMaisMeses(data, frequencia === 'ano' ? 12 * n : n);
}

/** Data da repetição número `ordem` da recorrência `r`. */
const dataDaOrdem = (r, ordem) => somarRepeticoes(r.inicio, r.frequencia, ordem - r.ordem_inicio);

/** Último dia até onde as repetições são criadas. */
function horizonte() {
  const [a, m] = hoje().split('-').map(Number);
  return new Date(Date.UTC(a, m + MESES_A_FRENTE, 0)).toISOString().slice(0, 10);
}

/**
 * Cria os lançamentos que faltam de `r` até o horizonte. A primeira repetição é
 * criada sempre, mesmo que comece depois dele.
 *
 * Pode rodar ao mesmo tempo em duas requisições: o INSERT só vale para as ordens
 * que ainda não foram geradas (proxima_ordem é lida no próprio comando) e o
 * índice único barra a repetida. Uma repetição que a pessoa excluiu não volta.
 * Só nasce paga a repetição com data até r.pago_ate, definida no cadastro. No
 * cartão, a repetição é uma compra naquele dia, e a situação segue a fatura.
 */
async function gerar(r) {
  const limite = horizonte();
  const novas = [];
  let ordem = r.proxima_ordem;
  let data = dataDaOrdem(r, ordem);
  while (data <= limite || ordem === 0) {
    novas.push([ordem, data, data <= r.pago_ate ? 1 : 0]);
    ordem += 1;
    data = dataDaOrdem(r, ordem);
  }
  if (novas.length === 0) return;

  const cartao = r.cartao_id
    && await dbAsync.get(`SELECT * FROM cartoes WHERE id = ?`, [r.cartao_id]);
  if (cartao) {
    const datas = novas.map(([, compra]) => vencimentoDe(cartao, faturaDaCompra(cartao, compra)));
    const pagos = await situacaoNasFaturas(cartao.id, datas);
    novas.forEach((l, i) => l.splice(1, 2, datas[i], pagos[i], l[1]));
  } else {
    novas.forEach((l) => l.push(null));
  }

  await dbAsync.run(
    `INSERT INTO ${TABELAS[r.tipo]}
       (amount, description, date, category_id, parcelado, user_id, pago, recorrencia_id, recorrencia_ordem,
        compra_em, cartao_id)
     SELECT r.amount, r.description, v.column2, r.category_id, 0, r.user_id, v.column3, r.id, v.column1,
            v.column4, r.cartao_id
     FROM (VALUES ${novas.map(() => '(?, ?, ?, ?)').join(', ')}) v JOIN recorrencias r ON r.id = ?
     WHERE v.column1 >= r.proxima_ordem AND r.pausada = 0 AND r.encerrada = 0
     ON CONFLICT DO NOTHING`,
    [...novas.flat(), r.id]
  );
  await dbAsync.run(
    `UPDATE recorrencias SET proxima_ordem = ?, proxima_data = ? WHERE id = ? AND proxima_ordem < ?`,
    [ordem, data, r.id, ordem]
  );
}

/** Cria o que falta de todas as repetições ativas da pessoa. */
async function gerarPendentes(userId) {
  const pendentes = await dbAsync.all(
    `SELECT * FROM recorrencias
     WHERE user_id = ? AND pausada = 0 AND encerrada = 0 AND proxima_data <= ?`,
    [userId, horizonte()]
  );
  for (const r of pendentes) await gerar(r);
}

/** Middleware das consultas: garante as repetições antes de listar ou somar. */
async function completar(req, res, next) {
  try {
    await gerarPendentes(req.userId);
    next();
  } catch (err) {
    next(err);
  }
}

module.exports = {
  FREQUENCIAS, TABELAS, somarRepeticoes, dataDaOrdem, horizonte, gerar, gerarPendentes, completar,
};
