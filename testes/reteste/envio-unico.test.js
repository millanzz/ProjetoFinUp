/**
 * Envio repetido não duplica lançamento, meta nem aporte (chave_envio) e valores só com centavos.
 * Roda contra a API real com banco em memória.
 * Uso: node --test --test-reporter=spec envio-unico.test.js
 */
const { describe, test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

const { iniciar, cliente } = require('../02-funcionais/api/servidor');

let srv, api, u, outro;

const chamar = async (user, metodo, rota, corpo) => {
  const r = await fetch(srv.base + rota, {
    method: metodo,
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${user.token}` },
    body: corpo && JSON.stringify(corpo),
  });
  const texto = await r.text();
  return { status: r.status, body: texto ? JSON.parse(texto) : null };
};
const total = async (user, tipo = 'despesa') => (await chamar(user, 'GET', `/lancamentos?limit=0&tipo=${tipo}`)).body;
const despesa = (user, extra = {}) => ({
  amount: 80, description: 'Mercado', date: '2026-12-10', category_id: user.categorias['expense:Alimentação'], ...extra,
});

describe('Envio único e centavos', () => {
  before(async () => {
    srv = await iniciar();
    api = cliente(srv.base);
    u = await api.novoUsuario('Envio', 'envio@teste.local');
    outro = await api.novoUsuario('Outro', 'outro-envio@teste.local');
  });
  after(() => srv.fechar());

  test('ENV-01 repetir a mesma despesa devolve a já gravada (200) e não duplica', async () => {
    const corpo = despesa(u, { chave_envio: randomUUID() });
    const antes = (await total(u)).total;
    const a = await chamar(u, 'POST', '/expenses', corpo);
    const b = await chamar(u, 'POST', '/expenses', corpo);
    assert.equal(a.status, 201);
    assert.equal(b.status, 200);
    assert.equal(b.body.id, a.body.id);
    assert.equal((await total(u)).total, antes + 1);
  });

  test('ENV-02 compra parcelada repetida devolve as mesmas parcelas', async () => {
    const corpo = despesa(u, { amount: 100, parcelas: 3, chave_envio: randomUUID() });
    const antes = await total(u);
    const a = await chamar(u, 'POST', '/expenses', corpo);
    const b = await chamar(u, 'POST', '/expenses', corpo);
    assert.equal(b.status, 200);
    assert.deepEqual(b.body.parcelas, a.body.parcelas);
    for (const k of ['id', 'parcela_grupo', 'parcela_total', 'valor_total', 'description', 'category_id']) {
      assert.deepEqual(b.body[k], a.body[k], k);
    }
    const depois = await total(u);
    assert.equal(depois.total, antes.total + 3);
    assert.equal(depois.despesas, antes.despesas + 100);
  });

  test('ENV-03 10 envios iguais ao mesmo tempo gravam um só (simples e parcelado)', async () => {
    for (const extra of [{}, { parcelas: 4 }]) {
      const corpo = despesa(u, { ...extra, chave_envio: randomUUID() });
      const antes = (await total(u)).total;
      const rs = await Promise.all(Array.from({ length: 10 }, () => chamar(u, 'POST', '/expenses', corpo)));
      assert.deepEqual(rs.map((r) => r.status).sort(), [...Array(9).fill(200), 201]);
      assert.equal(new Set(rs.map((r) => r.body.id)).size, 1);
      assert.equal((await total(u)).total, antes + (extra.parcelas ?? 1));
    }
  });

  test('ENV-04 mesma chave com dados diferentes é recusada (409), sem gravar nem perder em silêncio', async () => {
    const corpo = despesa(u, { chave_envio: randomUUID() });
    await chamar(u, 'POST', '/expenses', corpo);
    const antes = await total(u);
    for (const mudanca of [{ amount: 90 }, { date: '2026-12-11' }, { description: 'Feira' }, { parcelas: 2 }]) {
      const r = await chamar(u, 'POST', '/expenses', { ...corpo, ...mudanca });
      assert.equal(r.status, 409, JSON.stringify(mudanca));
    }
    assert.deepEqual(await total(u), antes);
  });

  test('ENV-05 dois gastos iguais de verdade (chaves diferentes ou sem chave) são gravados', async () => {
    const antes = (await total(u)).total;
    for (const extra of [{ chave_envio: randomUUID() }, { chave_envio: randomUUID() }, {}, {}]) {
      assert.equal((await chamar(u, 'POST', '/expenses', despesa(u, extra))).status, 201);
    }
    assert.equal((await total(u)).total, antes + 4);
  });

  test('ENV-06 a chave de uma pessoa não alcança os lançamentos de outra', async () => {
    const chave = randomUUID();
    const a = await chamar(u, 'POST', '/expenses', despesa(u, { chave_envio: chave }));
    const b = await chamar(outro, 'POST', '/expenses', despesa(outro, { chave_envio: chave }));
    assert.equal(b.status, 201);
    assert.notEqual(b.body.id, a.body.id);
  });

  test('ENV-07 frações de centavo e chave malformada são recusadas (400)', async () => {
    const antes = await total(u);
    for (const amount of [10.999, 0.001, 0.1 + 0.2]) {
      assert.equal((await chamar(u, 'POST', '/expenses', despesa(u, { amount }))).status, 400, String(amount));
    }
    for (const chave_envio of ['curta', 123, 'x'.repeat(65), "'; DROP TABLE expenses;--"]) {
      assert.equal((await chamar(u, 'POST', '/expenses', despesa(u, { chave_envio }))).status, 400);
    }
    assert.deepEqual(await total(u), antes);
    for (const amount of [0.01, 0.07, 1.1, 19.99, 1234567.89]) {
      const r = await chamar(u, 'POST', '/expenses', despesa(u, { amount }));
      assert.equal(r.status, 201, String(amount));
      assert.equal((await chamar(u, 'PUT', `/expenses/${r.body.id}`, { amount: 5.555 })).status, 400);
    }
  });

  const metas = async (user) => (await chamar(user, 'GET', '/goals')).body;
  const novaMeta = async (user, extra = {}) =>
    (await chamar(user, 'POST', '/goals', { title: 'Viagem', target_amount: 5000, ...extra })).body;
  const guardado = async (user, id) => (await metas(user)).find((m) => m.id === id).current_amount;

  test('ENV-08 meta repetida (em seguida ou 10 ao mesmo tempo) é criada uma vez só', async () => {
    const corpo = { title: ' Carro ', target_amount: 30000.5, current_amount: 0.1, icon: 'car', chave_envio: randomUUID() };
    const antes = (await metas(u)).length;
    const a = await chamar(u, 'POST', '/goals', corpo);
    const b = await chamar(u, 'POST', '/goals', corpo);
    assert.deepEqual([a.status, b.status, b.body.id], [201, 200, a.body.id]);
    const junto = { ...corpo, chave_envio: randomUUID() };
    const rs = await Promise.all(Array.from({ length: 10 }, () => chamar(u, 'POST', '/goals', junto)));
    assert.deepEqual(rs.map((r) => r.status).sort(), [...Array(9).fill(200), 201]);
    assert.equal((await metas(u)).length, antes + 2);
  });

  test('ENV-09 meta com a mesma chave e outros dados é recusada (409); sem chave ou de outra pessoa, criada', async () => {
    const corpo = { title: 'Casa', target_amount: 900, chave_envio: randomUUID() };
    await chamar(u, 'POST', '/goals', corpo);
    const antes = (await metas(u)).length;
    for (const m of [{ title: 'Apê' }, { target_amount: 901 }, { current_amount: 5 }, { icon: 'home' }]) {
      assert.equal((await chamar(u, 'POST', '/goals', { ...corpo, ...m })).status, 409, JSON.stringify(m));
    }
    assert.equal((await metas(u)).length, antes);
    assert.equal((await chamar(outro, 'POST', '/goals', corpo)).status, 201);
    for (let i = 0; i < 2; i++) await novaMeta(u);
    assert.equal((await metas(u)).length, antes + 2);
  });

  test('ENV-10 aporte repetido (em seguida ou 10 ao mesmo tempo) soma uma vez só', async () => {
    const { id } = await novaMeta(u, { current_amount: 100 });
    const corpo = { amount: 50.25, chave_envio: randomUUID() };
    for (let i = 0; i < 2; i++) {
      const r = await chamar(u, 'POST', `/goals/${id}/aportes`, corpo);
      assert.deepEqual([r.status, r.body.id, r.body.current_amount], [200, id, 150.25]);
    }
    const junto = { amount: 10, chave_envio: randomUUID() };
    const rs = await Promise.all(Array.from({ length: 10 }, () => chamar(u, 'POST', `/goals/${id}/aportes`, junto)));
    assert.ok(rs.every((r) => r.status === 200 && r.body.current_amount === 160.25));
    // Um aporte igual de verdade (outra chave, ou sem chave) continua somando.
    await chamar(u, 'POST', `/goals/${id}/aportes`, { amount: 10, chave_envio: randomUUID() });
    await chamar(u, 'POST', `/goals/${id}/aportes`, { amount: 10 });
    await chamar(u, 'POST', `/goals/${id}/aportes`, { amount: 10 });
    assert.equal(await guardado(u, id), 190.25);
  });

  test('ENV-11 aporte: outro valor (409), chave malformada (400), meta alheia ou excluída (404) não somam', async () => {
    const { id } = await novaMeta(u);
    const chave_envio = randomUUID();
    const rota = `/goals/${id}/aportes`;
    await chamar(u, 'POST', rota, { amount: 20, chave_envio });
    assert.equal((await chamar(u, 'POST', rota, { amount: 30, chave_envio })).status, 409);
    assert.equal((await chamar(u, 'POST', rota, { amount: 30, chave_envio: 'curta' })).status, 400);
    assert.equal((await chamar(u, 'POST', '/goals', { title: 'X', target_amount: 1, chave_envio: 7 })).status, 400);
    assert.equal((await chamar(outro, 'POST', rota, { amount: 20, chave_envio })).status, 404);
    assert.equal(await guardado(u, id), 20);
    assert.equal((await chamar(u, 'DELETE', `/goals/${id}`)).status, 204);
    assert.equal((await chamar(u, 'POST', rota, { amount: 20, chave_envio })).status, 404);
  });
});
