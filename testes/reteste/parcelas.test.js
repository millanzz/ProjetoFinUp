/**
 * Parcelas (B2): editar esta, as próximas ou todas; antecipar e desfazer.
 * Roda contra a API real com banco em memória e o relógio parado em 15/01/2027.
 * Uso: node --test --test-reporter=spec parcelas.test.js
 */
const { describe, test, before, after, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');

const { iniciar, cliente } = require('../02-funcionais/api/servidor');
const { ratear, dataMaisMeses } = require('../../backend/src/utils/parcelas');

let srv, api, u, grupo;
let n = 0;

const irPara = (dia) => mock.timers.setTime(new Date(`${dia}T15:00:00Z`).getTime());
const chamar = async (metodo, rota, corpo, user = u) => {
  const r = await fetch(srv.base + rota, {
    method: metodo,
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${user.token}` },
    body: corpo && JSON.stringify(corpo),
  });
  const texto = await r.text();
  return { status: r.status, body: texto ? JSON.parse(texto) : null };
};
/** Compra de 100,00 em 4x (ou o que vier em `extra`), a 1ª em 10/01 e já paga. */
const comprar = async (extra = {}) => {
  const { body } = await chamar('POST', '/expenses', {
    amount: 100, description: 'Sofá', date: '2027-01-10', category_id: u.categorias['expense:Moradia'], parcelas: 4, ...extra,
  });
  grupo = body.parcela_grupo;
  return body.parcelas.map((p) => p.id);
};
const linhas = async () => (await chamar('GET', '/expenses')).body
  .filter((l) => l.parcela_grupo === grupo).sort((a, b) => a.parcela_numero - b.parcela_numero);
const resumo = async () => (await linhas()).map((l) => `${l.date} ${l.amount} ${l.pago}`);
const editar = (id, corpo, user) => chamar('PUT', `/expenses/${id}`, corpo, user);
const antecipar = (ids, valor, user) => chamar('PUT', `/expenses/grupo/${grupo}/antecipar`, { ids, valor }, user);
const desfazer = (ids, user) => chamar('PUT', `/expenses/grupo/${grupo}/desfazer-antecipacao`, { ids }, user);

describe('Parcelas: editar em grupo e antecipar', () => {
  before(async () => {
    mock.timers.enable({ apis: ['Date'] });
    srv = await iniciar();
    api = cliente(srv.base);
  });
  beforeEach(async () => {
    irPara('2027-01-15');
    u = await api.novoUsuario('Parcela', `parcela${n++}@teste.local`);
  });
  after(() => { mock.timers.reset(); return srv.fechar(); });

  test('PAR-01 contas: rateio sem perder centavos e meses para trás', () => {
    assert.deepEqual(ratear(90, [50, 50]), [45, 45]);
    for (const [total, valores] of [[100, [33.34, 33.33, 33.33]], [80.01, [33.34, 33.33, 33.33]], [0.05, [1, 1, 1, 1, 1]], [7.77, [0.1, 1000]]]) {
      const partes = ratear(total, valores);
      assert.equal(Math.round(partes.reduce((s, v) => s + v, 0) * 100), Math.round(total * 100));
      assert.ok(partes.every((v) => Number(v.toFixed(2)) === v));
    }
    assert.equal(dataMaisMeses('2027-03-31', -1), '2027-02-28');
    assert.equal(dataMaisMeses('2027-01-10', -1), '2026-12-10');
    assert.equal(dataMaisMeses('2027-12-28', -12), '2026-12-28');
  });

  test('PAR-02 este, próximos e todos: alcançam só o que devem; pago vale só para a editada', async () => {
    const ids = await comprar();
    await editar(ids[3], { pago: true });
    await editar(ids[1], { amount: 30, pago: true, alcance: 'proximos' });
    assert.deepEqual(await resumo(), ['2027-01-10 25 1', '2027-02-10 30 1', '2027-03-10 30 0', '2027-04-10 25 1']);
    await editar(ids[2], { amount: 31 });
    assert.deepEqual((await linhas()).map((l) => l.amount), [25, 30, 31, 25]);
    await editar(ids[2], { amount: 40, description: 'Sofá novo', category_id: u.categorias['expense:Lazer'], alcance: 'todos' });
    assert.deepEqual((await linhas()).map((l) => [l.amount, l.description, l.category_name, l.pago]),
      [1, 1, 0, 1].map((p) => [40, 'Sofá novo', 'Lazer', p]));
  });

  test('PAR-03 mudar a data leva as outras junto, mês a mês, com dia 31', async () => {
    const ids = await comprar();
    const corpo = { date: '2027-02-28', alcance: 'proximos' };
    for (let i = 0; i < 2; i++) assert.equal((await editar(ids[1], corpo)).status, 200);
    assert.deepEqual((await linhas()).map((l) => l.date), ['2027-01-10', '2027-02-28', '2027-03-28', '2027-04-28']);
    await editar(ids[2], { date: '2027-03-31', alcance: 'todos' });
    assert.deepEqual((await linhas()).map((l) => l.date), ['2027-01-31', '2027-02-28', '2027-03-31', '2027-04-30']);
    // Reenviar a mesma data (como o app faz) ao mudar outra coisa não mexe nas datas.
    await editar(ids[1], { date: '2027-02-28', description: 'X', alcance: 'todos' });
    assert.deepEqual((await linhas()).map((l) => l.date), ['2027-01-31', '2027-02-28', '2027-03-31', '2027-04-30']);
  });

  test('PAR-04 mudar só a descrição da 1ª (33,34) não muda o valor das outras (33,33)', async () => {
    const ids = await comprar({ parcelas: 3 });
    await editar(ids[0], { amount: 33.34, description: 'Mesa', date: '2027-01-10', alcance: 'todos' });
    const ls = await linhas();
    assert.deepEqual(ls.map((l) => l.amount), [33.34, 33.33, 33.33]);
    assert.ok(ls.every((l) => l.description === 'Mesa'));
  });

  test('PAR-05 antecipar com desconto: paga hoje, guarda o original, e repetir não muda nada', async () => {
    const ids = await comprar();
    for (let i = 0; i < 2; i++) {
      const r = await antecipar([ids[3], ids[2]], 45.01);
      assert.deepEqual([r.status, r.body.antecipadas], [200, 2]);
      assert.deepEqual(await resumo(), ['2027-01-10 25 1', '2027-02-10 25 0', '2027-01-15 22.51 1', '2027-01-15 22.5 1']);
    }
    assert.deepEqual((await linhas()).map((l) => [l.antecipada_de, l.antecipada_valor]),
      [[null, null], [null, null], ['2027-03-10', 25], ['2027-04-10', 25]]);
    assert.equal((await antecipar([ids[3], ids[2]], 44)).status, 409, 'outro valor não passa por cima');

    for (let i = 0; i < 2; i++) assert.equal((await desfazer([ids[2], ids[3]])).status, 200);
    assert.deepEqual(await resumo(), ['2027-01-10 25 1', '2027-02-10 25 0', '2027-03-10 25 0', '2027-04-10 25 0']);
    assert.ok((await linhas()).every((l) => l.antecipada_de === null && l.antecipada_valor === null));
  });

  test('PAR-06 sem valor, paga a soma; pedidos juntos antecipam uma vez só; receita também', async () => {
    const ids = await comprar();
    const rs = await Promise.all([1, 2, 3].map(() => antecipar(ids.slice(1))));
    assert.ok(rs.every((r) => r.status === 200));
    assert.deepEqual(await resumo(), ['2027-01-10 25 1', ...Array(3).fill('2027-01-15 25 1')]);
    const { body } = await chamar('POST', '/incomes', { amount: 90, date: '2027-01-20', parcelas: 3 });
    const r = await chamar('PUT', `/incomes/grupo/${body.parcela_grupo}/antecipar`, { ids: body.parcelas.map((p) => p.id), valor: 80 });
    assert.equal(r.status, 200);
    const total = (await chamar('GET', '/lancamentos?limit=0&tipo=receita&situacao=pago')).body;
    assert.equal(total.receitas, 80);
  });

  test('PAR-07 ou antecipa todas, ou nenhuma: paga, vencida, de outra compra ou de outra pessoa', async () => {
    const outra = await comprar({ description: 'Outra' });
    const ids = await comprar();
    const antes = await resumo();
    assert.equal((await antecipar([ids[0], ids[3]])).status, 409, 'a 1ª já foi paga');
    assert.equal((await antecipar([outra[3], ids[3]])).status, 404);
    const terceiro = await api.novoUsuario('Terceiro', `terceiro${n++}@teste.local`);
    assert.equal((await antecipar([ids[3]], 1, terceiro)).status, 404);
    assert.equal((await desfazer([ids[3]], terceiro)).status, 404);
    for (const corpo of [{}, { ids: [] }, { ids: [ids[3], ids[3]] }, { ids: ['1'] }, { ids: [ids[3]], valor: 25.01 },
      { ids: [ids[3]], valor: 0 }, { ids: [ids[3]], valor: 1.999 }, { ids: ids.slice(1), valor: 0.02 }]) {
      const r = await chamar('PUT', `/expenses/grupo/${grupo}/antecipar`, corpo);
      assert.equal(r.status, 400, JSON.stringify(corpo));
    }
    assert.deepEqual(await resumo(), antes);
    irPara('2027-02-12');
    u.token = (await api.post('/auth/login', { body: { email: u.user.email, password: u.senha } })).body.token;
    assert.equal((await antecipar([ids[1], ids[3]])).status, 409, 'a 2ª já venceu');
    assert.deepEqual(await resumo(), antes);
  });

  test('PAR-08 voltar a antecipada para em aberto devolve valor e vencimento, pelo botão ou pelo formulário', async () => {
    const ids = await comprar();
    await antecipar([ids[2], ids[3]], 40);
    await editar(ids[3], { pago: false });
    assert.equal((await resumo())[3], '2027-04-10 25 0');
    // O formulário manda todos os campos, com os valores que estavam na tela.
    await editar(ids[2], { pago: false, amount: 20, date: '2027-01-15', description: 'Sofá' });
    assert.equal((await resumo())[2], '2027-03-10 25 0');
    assert.ok((await linhas()).every((l) => l.antecipada_de === null));
  });

  test('PAR-09 editar todas com uma antecipada: o pago por ela fica, e o original acompanha', async () => {
    const ids = await comprar();
    await antecipar([ids[3]], 20);
    await editar(ids[1], { amount: 30, date: '2027-02-05', alcance: 'todos' });
    assert.deepEqual(await resumo(), ['2027-01-05 30 1', '2027-02-05 30 0', '2027-03-05 30 0', '2027-01-15 20 1']);
    // Corrigir o valor pago da antecipada não passa para as outras; a descrição passa.
    await editar(ids[3], { amount: 19, description: 'Sofá azul', alcance: 'todos' });
    assert.deepEqual((await linhas()).map((l) => l.amount), [30, 30, 30, 19]);
    assert.ok((await linhas()).every((l) => l.description === 'Sofá azul'));
    await desfazer([ids[3]]);
    assert.equal((await resumo())[3], '2027-04-05 30 0');
  });

  test('PAR-10 no que se repete, só o que mudou passa adiante', async () => {
    const { body } = await chamar('POST', '/expenses', {
      amount: 100, description: 'Luz', date: '2027-01-10', category_id: u.categorias['expense:Moradia'], repetir: 'mes',
    });
    const fev = body.repeticoes[1].id;
    await editar(fev, { amount: 120 });
    assert.equal((await editar(fev, { amount: 120, description: 'Energia', date: '2027-02-10', alcance: 'proximos' })).status, 200);
    const ls = (await chamar('GET', '/expenses')).body.reverse();
    assert.deepEqual(ls.map((l) => `${l.description} ${l.amount}`), ['Luz 100', 'Energia 120', 'Energia 100', 'Energia 100']);
    assert.equal((await editar(fev, { amount: 1, alcance: 'todos' })).status, 400);
    const velho = await chamar('POST', '/expenses', {
      amount: 1, date: '2026-01-14', category_id: u.categorias['expense:Moradia'], repetir: 'ano',
    });
    assert.equal(velho.status, 400, 'limite de 1 ano');
  });
});
