/**
 * Contas e receitas que se repetem (B2): criação, passagem do tempo, edição,
 * pausa, encerramento, exclusão e reenvio.
 * Roda contra a API real com banco em memória e o relógio parado em 15/01/2027.
 * Uso: node --test --test-reporter=spec recorrencias.test.js
 */
const { describe, test, before, after, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

const { iniciar, cliente } = require('../02-funcionais/api/servidor');

let srv, api, u;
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
/** O tempo passa e a pessoa entra de novo (a sessão de teste dura 1 hora). */
const passarPara = async (dia) => {
  irPara(dia);
  u.token = (await api.post('/auth/login', { body: { email: u.user.email, password: u.senha } })).body.token;
};
const conta = (extra = {}) => chamar('POST', '/expenses', {
  amount: 100, description: 'Aluguel', date: '2027-01-10', category_id: u.categorias['expense:Moradia'], repetir: 'mes', ...extra,
});
/** Itens do mais antigo para o mais novo. */
const itens = async (q = '') => (await chamar('GET', `/lancamentos?${q}`)).body.itens.reverse();
const datas = async () => (await itens()).map((l) => l.date);
const resumo = async () => (await itens()).map((l) => `${l.date} ${l.amount} ${l.pago}`);
const repeticoes = async () => (await chamar('GET', '/recorrencias')).body;

describe('Contas e receitas que se repetem', () => {
  before(async () => {
    mock.timers.enable({ apis: ['Date'] });
    srv = await iniciar();
    api = cliente(srv.base);
  });
  beforeEach(async () => {
    irPara('2027-01-15');
    u = await api.novoUsuario('Repete', `repete${n++}@teste.local`);
  });
  after(() => { mock.timers.reset(); return srv.fechar(); });

  test('REC-01 cria até o fim do 3º mês seguinte; o que venceu nasce pago, o resto em aberto', async () => {
    const { status, body } = await conta();
    assert.equal(status, 201);
    assert.deepEqual([body.date, body.repete, body.pago, body.repeticoes.length], ['2027-01-10', 'mes', 1, 4]);
    assert.deepEqual(await resumo(), ['2027-01-10 100 1', '2027-02-10 100 0', '2027-03-10 100 0', '2027-04-10 100 0']);
    const [l] = await itens();
    assert.deepEqual([l.repete, l.category_name, l.tipo], ['mes', 'Moradia', 'despesa']);
    const [r] = await repeticoes();
    assert.deepEqual([r.tipo, r.proxima, r.amount, r.frequencia, r.pausada, r.category_name],
      ['despesa', '2027-02-10', 100, 'mes', 0, 'Moradia']);
  });

  test('REC-02 semana, ano e dia 31; receita sem categoria', async () => {
    await conta({ repetir: 'semana', date: '2027-04-10' });
    assert.deepEqual(await datas(), ['2027-04-10', '2027-04-17', '2027-04-24']);

    u = await api.novoUsuario('Ano', `ano${n++}@teste.local`);
    await conta({ repetir: 'ano', date: '2027-08-01' });
    assert.deepEqual(await datas(), ['2027-08-01'], 'a primeira existe mesmo longe');
    assert.equal((await repeticoes())[0].proxima, '2027-08-01');

    u = await api.novoUsuario('Dia 31', `dia31${n++}@teste.local`);
    const r = await chamar('POST', '/incomes', { amount: 3000, date: '2027-01-31', repetir: 'mes' });
    assert.equal(r.status, 201);
    assert.deepEqual(await datas(), ['2027-01-31', '2027-02-28', '2027-03-31', '2027-04-30']);
  });

  test('REC-03 situação informada vale para a primeira, como nas parcelas', async () => {
    const pagos = async (extra) => (await conta(extra)).body.repeticoes.map((r) => r.pago);
    assert.deepEqual(await pagos({ pago: false }), [0, 0, 0, 0]);
    assert.deepEqual(await pagos({ date: '2027-01-20', pago: true }), [1, 0, 0, 0]);
    assert.deepEqual(await pagos({ date: '2026-12-10', pago: true }), [1, 1, 0, 0, 0]);
  });

  test('REC-04 o tempo passa: as que faltam aparecem uma vez só, em aberto, em qualquer consulta', async () => {
    await conta();
    await passarPara('2027-06-20');
    // Várias consultas ao mesmo tempo, como o app faz ao abrir.
    const rotas = ['/lancamentos', '/lancamentos/meses', '/expenses', '/dashboard', '/recorrencias'];
    const rs = await Promise.all([...rotas, ...rotas].map((r) => chamar('GET', r)));
    assert.ok(rs.every((r) => r.status === 200));
    assert.deepEqual(await resumo(), [
      '2027-01-10 100 1', ...['02', '03', '04', '05', '06', '07', '08', '09'].map((m) => `2027-${m}-10 100 0`),
    ]);
    for (const rota of ['/lancamentos/meses', '/dashboard', '/expenses']) {
      u = await api.novoUsuario('Rota', `rota${n++}@teste.local`);
      irPara('2027-06-20'); await conta({ date: '2027-06-10' });
      await passarPara('2027-07-01');
      const { body } = await chamar('GET', rota);
      const meses = rota === '/dashboard' ? body.monthly.length : body.length;
      assert.equal(meses, 5, `${rota} já conta o mês novo`);
      irPara('2027-06-20');
    }
  });

  test('REC-05 excluir só uma não volta; excluir esta e as próximas encerra e mantém as anteriores', async () => {
    await conta();
    const fev = (await itens())[1];
    assert.equal((await chamar('DELETE', `/expenses/${fev.id}`)).status, 204);
    await passarPara('2027-02-15');
    assert.deepEqual(await datas(), ['2027-01-10', '2027-03-10', '2027-04-10', '2027-05-10']);

    const abr = (await itens())[2];
    await chamar('PUT', `/expenses/${(await itens())[3].id}`, { pago: true });
    const r = await chamar('DELETE', `/expenses/${abr.id}?alcance=proximos`);
    assert.deepEqual([r.status, r.body.removidas], [200, 1], 'a de maio já foi paga: fica');
    await passarPara('2027-09-01');
    assert.deepEqual(await datas(), ['2027-01-10', '2027-03-10', '2027-05-10']);
    assert.deepEqual(await repeticoes(), []);
    assert.equal((await itens())[0].repete, null);
  });

  test('REC-06 editar só este não muda os outros', async () => {
    await conta();
    const fev = (await itens())[1];
    assert.equal((await chamar('PUT', `/expenses/${fev.id}`, { amount: 120, date: '2027-02-12' })).status, 200);
    assert.deepEqual(await resumo(), ['2027-01-10 100 1', '2027-02-12 120 0', '2027-03-10 100 0', '2027-04-10 100 0']);
    await passarPara('2027-02-20');
    assert.equal((await resumo()).at(-1), '2027-05-10 100 0');
  });

  test('REC-07 editar este e os próximos: valor, data e os que ainda serão criados; pago vale só para este', async () => {
    await conta();
    const l = await itens();
    await chamar('PUT', `/expenses/${l[3].id}`, { pago: true }); // abril, adiantado
    const corpo = { amount: 150, description: 'Aluguel novo', date: '2027-02-05', pago: true, alcance: 'proximos' };
    for (let i = 0; i < 2; i++) { // repetir a mesma edição não muda nada
      assert.equal((await chamar('PUT', `/expenses/${l[1].id}`, corpo)).status, 200);
      assert.deepEqual(await resumo(), ['2027-01-10 100 1', '2027-02-05 150 1', '2027-03-05 150 0', '2027-04-10 100 1']);
    }
    await passarPara('2027-02-20');
    const novo = (await itens()).at(-1);
    assert.deepEqual([novo.date, novo.amount, novo.description, novo.pago], ['2027-05-05', 150, 'Aluguel novo', 0]);
  });

  test('REC-08 dia 31: editar o valor da de fevereiro não leva as outras para o dia 28', async () => {
    await conta({ date: '2027-01-31' });
    const fev = (await itens())[1];
    await chamar('PUT', `/expenses/${fev.id}`, { amount: 90, date: fev.date, alcance: 'proximos' });
    assert.deepEqual(await resumo(), ['2027-01-31 100 0', '2027-02-28 90 0', '2027-03-31 90 0', '2027-04-30 90 0']);
    await passarPara('2027-02-01');
    assert.equal((await datas()).at(-1), '2027-05-31');
  });

  test('REC-09 pausar tira as futuras e mantém as vencidas; retomar não cria as da pausa', async () => {
    await conta({ pago: false });
    const [{ id }] = await repeticoes();
    for (let i = 0; i < 2; i++) assert.equal((await chamar('PUT', `/recorrencias/${id}`, { pausada: true })).status, 200);
    assert.deepEqual(await resumo(), ['2027-01-10 100 0']);
    assert.deepEqual((await repeticoes()).map((r) => [r.pausada, r.proxima]), [[1, null]]);
    await passarPara('2027-04-20');
    assert.deepEqual(await datas(), ['2027-01-10']);
    for (let i = 0; i < 2; i++) assert.equal((await chamar('PUT', `/recorrencias/${id}`, { pausada: false })).status, 200);
    assert.deepEqual(await resumo(), ['2027-01-10 100 0', '2027-05-10 100 0', '2027-06-10 100 0', '2027-07-10 100 0']);
  });

  test('REC-10 encerrar: some da lista, tira as futuras e não volta; depois não dá para editar os próximos', async () => {
    await conta();
    const [{ id }] = await repeticoes();
    assert.equal((await chamar('PUT', `/recorrencias/${id}`, { encerrada: true })).status, 200);
    await passarPara('2027-08-01');
    assert.deepEqual(await datas(), ['2027-01-10']);
    assert.deepEqual(await repeticoes(), []);
    assert.equal((await chamar('PUT', `/recorrencias/${id}`, { pausada: false })).status, 404);
    const [l] = await itens();
    assert.equal((await chamar('PUT', `/expenses/${l.id}`, { amount: 5, alcance: 'proximos' })).status, 400);
    assert.equal((await chamar('PUT', `/expenses/${l.id}`, { amount: 5 })).status, 200);
  });

  test('REC-11 reenvio com a mesma chave não duplica, nem com as duas tentativas juntas', async () => {
    const extra = { chave_envio: randomUUID() };
    const rs = await Promise.all([conta(extra), conta(extra), conta(extra)]);
    assert.deepEqual(rs.map((r) => r.status).sort(), [200, 200, 201]);
    assert.ok(rs.every((r) => r.body.repeticoes.length === 4 && r.body.id === rs[0].body.id));
    assert.equal((await conta({ ...extra, amount: 101 })).status, 409);
    assert.equal((await conta({ ...extra, repetir: 'ano' })).status, 409);
    assert.equal((await itens()).length, 4);
    assert.equal((await repeticoes()).length, 1);
  });

  test('REC-12 desfazer (alcance=todos) apaga tudo, inclusive as pagas', async () => {
    const { body } = await conta({ date: '2026-12-10' });
    await conta({ description: 'Outra' });
    assert.equal((await chamar('DELETE', `/expenses/${body.id}?alcance=todos`)).body.removidas, 5);
    assert.deepEqual((await repeticoes()).map((r) => r.description), ['Outra']);
    assert.equal((await itens()).length, 4);
  });

  test('REC-13 dados inválidos são recusados e não gravam nada', async () => {
    for (const extra of [
      { repetir: 'dia' }, { repetir: true }, { repetir: '' }, { parcelas: 3 }, { date: '2026-01-14' },
      { amount: 10.999 }, { category_id: undefined }, { pago: 'sim' }, { chave_envio: 'curta' },
    ]) assert.equal((await conta(extra)).status, 400, JSON.stringify(extra));
    assert.equal((await conta({ date: '2026-01-15', description: 'Limite' })).status, 201);
    const [r] = await repeticoes();
    for (const corpo of [{}, { pausada: 1 }, { encerrada: false }]) {
      assert.equal((await chamar('PUT', `/recorrencias/${r.id}`, corpo)).status, 400);
    }
    const { body: simples } = await conta({ repetir: null });
    assert.equal((await chamar('PUT', `/expenses/${simples.id}`, { amount: 1, alcance: 'todos' })).status, 400);
    assert.equal((await chamar('PUT', `/expenses/${simples.id}`, { amount: 1, alcance: 'proximos' })).status, 400);
    assert.equal((await chamar('DELETE', `/expenses/${simples.id}?alcance=proximos`)).status, 400);
    assert.equal((await repeticoes()).length, 1);
  });

  test('REC-14 outra pessoa não vê nem altera; categoria em uso não sai; excluir a conta apaga tudo', async () => {
    const { body } = await conta();
    const [{ id }] = await repeticoes();
    const dono = u;
    const outra = await api.novoUsuario('Outra', `outra${n++}@teste.local`);
    assert.deepEqual((await chamar('GET', '/recorrencias', null, outra)).body, []);
    assert.equal((await chamar('PUT', `/recorrencias/${id}`, { encerrada: true }, outra)).status, 404);
    assert.equal((await chamar('DELETE', `/expenses/${body.id}?alcance=todos`, null, outra)).status, 404);
    assert.equal((await chamar('PUT', `/expenses/${body.id}`, { amount: 1, alcance: 'proximos' }, outra)).status, 404);
    assert.equal((await itens()).length, 4);

    await chamar('PUT', `/recorrencias/${id}`, { pausada: true });
    for (const l of await itens()) await chamar('DELETE', `/expenses/${l.id}`);
    const cat = `/categories/${dono.categorias['expense:Moradia']}`;
    const r = await chamar('DELETE', cat);
    assert.equal(r.status, 409);
    assert.match(r.body.error, /repetem/);
    assert.equal((await chamar('DELETE', '/users/me', { password: dono.senha })).status, 204);
    const resta = await new Promise((ok, erro) => srv.db.get(
      'SELECT COUNT(*) AS n FROM recorrencias WHERE user_id = ?', [dono.user.id], (e, l) => (e ? erro(e) : ok(l.n))));
    assert.equal(resta, 0);
  });
});
