/**
 * Relatórios (B4): somas por mês e categoria (GET /lancamentos/evolucao).
 * Roda contra a API real com banco em memória.
 * Uso: node --test --test-reporter=spec relatorios.test.js
 */
const { describe, test, before, after } = require('node:test');
const assert = require('node:assert/strict');

const { iniciar, cliente } = require('../02-funcionais/api/servidor');

let srv, api, u, outro;
let n = 0;
const pessoa = () => api.novoUsuario('Relatório', `relatorio${n++}@teste.local`);

const chamar = async (user, metodo, rota, corpo) => {
  const r = await fetch(srv.base + rota, {
    method: metodo,
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${user.token}` },
    body: corpo && JSON.stringify(corpo),
  });
  const texto = await r.text();
  return { status: r.status, body: texto ? JSON.parse(texto) : null };
};
const lancar = async (user, tipo, amount, date, categoria, extra = {}) => {
  const rota = tipo === 'receita' ? '/incomes' : '/expenses';
  const chave = `${tipo === 'receita' ? 'income' : 'expense'}:${categoria}`;
  assert.ok(user.categorias[chave], chave);
  const r = await chamar(user, 'POST', rota, {
    amount, date, description: categoria, category_id: user.categorias[chave], ...extra,
  });
  assert.equal(r.status, 201, JSON.stringify(r.body));
  return r.body;
};
const evolucao = (user, from, to) => chamar(user, 'GET', `/lancamentos/evolucao?from=${from}&to=${to}`);
const linhas = (r) => r.body.map((l) => `${l.mes} ${l.tipo} ${l.categoria} ${l.total} ${l.aberto}`);

describe('Evolução por mês e categoria', () => {
  before(async () => {
    srv = await iniciar();
    api = cliente(srv.base);
    u = await pessoa();
    outro = await pessoa();
    await lancar(u, 'despesa', 0.1, '2026-01-31', 'Alimentação');
    await lancar(u, 'despesa', 0.2, '2026-01-01', 'Alimentação');
    await lancar(u, 'despesa', 50, '2026-01-10', 'Moradia', { pago: false });
    await lancar(u, 'despesa', 70, '2026-02-28', 'Moradia');
    await lancar(u, 'despesa', 30, '2026-02-28', 'Moradia', { pago: false });
    await lancar(u, 'receita', 1000, '2026-02-05', 'Salário');
    await lancar(u, 'despesa', 9, '2025-12-31', 'Alimentação');
    await lancar(u, 'despesa', 8, '2026-03-01', 'Alimentação');
    await lancar(outro, 'despesa', 999, '2026-01-15', 'Moradia');
  });
  after(() => srv.fechar());

  test('REL-01 soma por mês, tipo e categoria, sem perder centavos e só da própria pessoa', async () => {
    const r = await evolucao(u, '2026-01-01', '2026-02-28');
    assert.equal(r.status, 200);
    assert.deepEqual(linhas(r), [
      '2026-01 despesa Moradia 50 50',
      '2026-01 despesa Alimentação 0.3 0',
      '2026-02 despesa Moradia 100 30',
      '2026-02 receita Salário 1000 0',
    ]);
  });

  test('REL-02 os dois dias entram; mês cortado conta só os dias do período', async () => {
    assert.deepEqual(linhas(await evolucao(u, '2026-01-10', '2026-01-31')),
      ['2026-01 despesa Moradia 50 50', '2026-01 despesa Alimentação 0.1 0']);
    assert.deepEqual(linhas(await evolucao(u, '2025-12-31', '2026-01-01')),
      ['2025-12 despesa Alimentação 9 0', '2026-01 despesa Alimentação 0.2 0']);
    assert.deepEqual((await evolucao(u, '2020-01-01', '2020-12-31')).body, []);
  });

  test('REL-03 a soma dos meses é o total do extrato do mesmo período', async () => {
    const [ev, ex] = [
      (await evolucao(u, '2025-12-01', '2026-03-31')).body,
      (await chamar(u, 'GET', '/lancamentos?from=2025-12-01&to=2026-03-31&limit=0')).body,
    ];
    const soma = (tipo, campo) =>
      Math.round(ev.filter((l) => l.tipo === tipo).reduce((s, l) => s + l[campo], 0) * 100) / 100;
    assert.equal(soma('receita', 'total'), ex.receitas);
    assert.equal(soma('despesa', 'total'), ex.despesas);
    assert.equal(soma('despesa', 'aberto'), ex.despesas_abertas);
  });

  test('REL-04 período inválido é recusado; 120 meses é o máximo; sem login, 401', async () => {
    for (const q of ['', '?from=2026-01-01', '?to=2026-01-01', '?from=2026-13-01&to=2026-12-01',
      '?from=2026-02-30&to=2026-03-01', '?from=2026-02-02&to=2026-02-01', '?from=2016-01-01&to=2026-01-01',
      "?from=2026-01-01'--&to=2026-02-01", '?from=2026-01-01&from=2026-01-02&to=2026-02-01']) {
      assert.equal((await chamar(u, 'GET', `/lancamentos/evolucao${q}`)).status, 400, q);
    }
    assert.equal((await evolucao(u, '2016-01-01', '2025-12-31')).status, 200);
    assert.equal((await chamar({ token: 'x' }, 'GET', '/lancamentos/evolucao?from=2026-01-01&to=2026-01-02')).status, 401);
  });
});
