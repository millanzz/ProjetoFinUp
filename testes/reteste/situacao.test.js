/**
 * Pago ou em aberto (B3): criação, alteração, parcelas, filtro, totais e banco antigo.
 * Roda contra a API real com banco em memória.
 * Uso: node --test --test-reporter=spec situacao.test.js
 */
const { describe, test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

const { iniciar, cliente } = require('../02-funcionais/api/servidor');
const hoje = require('../../backend/src/utils/hoje');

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
/** Hoje mais `n` dias (AAAA-MM-DD). */
const dia = (n) => {
  const [a, m, d] = hoje().split('-').map(Number);
  return new Date(Date.UTC(a, m - 1, d + n)).toISOString().slice(0, 10);
};
const despesa = async (user, extra = {}) => chamar(user, 'POST', '/expenses', {
  amount: 80, description: 'Luz', date: hoje(), category_id: user.categorias['expense:Alimentação'], ...extra,
});
const extrato = async (user, q = '') => (await chamar(user, 'GET', `/lancamentos?${q}`)).body;
let n = 0;
const pessoa = () => api.novoUsuario('Situação', `situacao${n++}@teste.local`);

describe('Pago ou em aberto', () => {
  before(async () => {
    srv = await iniciar();
    api = cliente(srv.base);
    outro = await pessoa();
  });
  after(() => srv.fechar());

  test('SIT-01 sem informar, vale a data: até hoje pago, depois em aberto; informado, vale o informado', async () => {
    u = await pessoa();
    for (const [data, pago, esperado] of [
      [dia(-3), undefined, 1], [hoje(), undefined, 1], [dia(1), undefined, 0], [dia(1), null, 0],
      [dia(-3), false, 0], [dia(5), true, 1],
    ]) {
      const r = await despesa(u, { date: data, pago });
      assert.deepEqual([r.status, r.body.pago], [201, esperado], `${data} ${pago}`);
      const gravado = (await extrato(u)).itens.find((l) => l.id === r.body.id);
      assert.equal(gravado.pago, esperado);
    }
    const receita = await chamar(u, 'POST', '/incomes', { amount: 10, date: dia(2) });
    assert.equal(receita.body.pago, 0);
  });

  test('SIT-02 marcar e desmarcar muda só a situação; valor inválido é recusado; outra pessoa não alcança', async () => {
    u = await pessoa();
    const { body: l } = await despesa(u, { date: dia(-3), pago: false });
    const antes = (await extrato(u)).itens[0];
    for (const pago of [true, true, false]) {
      assert.equal((await chamar(u, 'PUT', `/expenses/${l.id}`, { pago })).status, 200);
      assert.deepEqual((await extrato(u)).itens[0], { ...antes, pago: pago ? 1 : 0 });
    }
    for (const pago of [1, 0, 'true', null]) {
      assert.equal((await chamar(u, 'PUT', `/expenses/${l.id}`, { pago })).status, 400, String(pago));
    }
    assert.equal((await despesa(u, { pago: 'sim' })).status, 400);
    assert.equal((await chamar(outro, 'PUT', `/expenses/${l.id}`, { pago: true })).status, 404);
    // Editar outro campo não mexe na situação.
    await chamar(u, 'PUT', `/expenses/${l.id}`, { amount: 90 });
    assert.equal((await extrato(u)).itens[0].pago, 0);
  });

  test('SIT-03 parcelas: a 1ª segue o informado e as futuras ficam em aberto', async () => {
    u = await pessoa();
    const pagos = async (extra) => (await despesa(u, { amount: 300, parcelas: 3, ...extra })).body.parcelas.map((p) => p.pago);
    assert.deepEqual(await pagos({ pago: true }), [1, 0, 0]);
    assert.deepEqual(await pagos({ pago: false }), [0, 0, 0]);
    assert.deepEqual(await pagos({}), [1, 0, 0]);
    assert.deepEqual(await pagos({ date: dia(10), pago: true }), [1, 0, 0]);
    assert.deepEqual(await pagos({ date: dia(-400) }), [1, 1, 1], 'compra antiga: todas já venceram');
  });

  test('SIT-04 totais separam o que está em aberto, e ?situacao= filtra', async () => {
    u = await pessoa();
    await despesa(u, { amount: 100.1 });
    await despesa(u, { amount: 50.2, date: dia(-40), pago: false });
    await despesa(u, { amount: 0.1, date: dia(40) });
    await chamar(u, 'POST', '/incomes', { amount: 1000, date: hoje() });
    await chamar(u, 'POST', '/incomes', { amount: 200, date: dia(40) });

    const tudo = await extrato(u);
    assert.deepEqual(
      [tudo.receitas, tudo.despesas, tudo.saldo, tudo.receitas_abertas, tudo.despesas_abertas],
      [1200, 150.4, 1049.6, 200, 50.3]
    );
    const abertos = await extrato(u, `situacao=aberto&to=${hoje()}`);
    assert.deepEqual([abertos.total, abertos.itens.map((l) => l.amount)], [1, [50.2]]);
    assert.equal((await extrato(u, 'situacao=pago')).total, 2);
    assert.equal((await extrato(u, 'situacao=aberto&tipo=receita')).total, 1);
    assert.equal((await chamar(u, 'GET', '/lancamentos?situacao=vencido')).status, 400);
  });

  test('SIT-05 envio repetido: mesma situação não duplica; situação diferente é recusada (409)', async () => {
    u = await pessoa();
    const extra = { pago: false, chave_envio: randomUUID() };
    assert.deepEqual([(await despesa(u, extra)).status, (await despesa(u, extra)).status], [201, 200]);
    assert.equal((await despesa(u, { ...extra, pago: true })).status, 409);
    assert.equal((await extrato(u)).total, 1);
  });

  test('SIT-06 lançamento gravado antes da coluna: ao subir, passado fica pago e futuro em aberto', async () => {
    const fs = require('node:fs'), path = require('node:path'), os = require('node:os');
    const { execFileSync } = require('node:child_process');
    const pasta = fs.mkdtempSync(path.join(os.tmpdir(), 'finup-sit-'));
    const arq = path.join(pasta, 'antigo.db');
    const back = path.join(__dirname, '../../backend');
    const node = (js) => execFileSync(process.execPath, ['-e', js], {
      cwd: back, encoding: 'utf8', env: { ...process.env, DB_PATH: arq },
    });
    try {
      node(`const s=require('sqlite3');const d=new s.Database(process.env.DB_PATH);d.serialize(()=>{
        d.run("CREATE TABLE expenses (id INTEGER PRIMARY KEY, amount REAL, description TEXT, date DATE, category_id INTEGER, user_id INTEGER)");
        d.run("INSERT INTO expenses (amount, date, category_id, user_id) VALUES (1,'${dia(-1)}',1,1),(2,'${hoje()}',1,1),(3,'${dia(1)}',1,1)");d.close()})`);
      const ler = `const db=require('./src/database/db');db.serialize(()=>{
        db.all('SELECT amount, pago FROM expenses ORDER BY id',(e,r)=>{console.log('R'+JSON.stringify(e?String(e):r));db.close()})})`;
      const linhas = (saida) => JSON.parse(saida.split('\n').find((l) => l.startsWith('R')).slice(1));
      const esperado = [{ amount: 1, pago: 1 }, { amount: 2, pago: 1 }, { amount: 3, pago: 0 }];
      assert.deepEqual(linhas(node(ler)), esperado);
      node(`const s=require('sqlite3');const d=new s.Database(process.env.DB_PATH);d.run('UPDATE expenses SET pago=0 WHERE id=1',()=>d.close())`);
      assert.deepEqual(linhas(node(ler)), [{ amount: 1, pago: 0 }, ...esperado.slice(1)], 'subir de novo não muda a escolha');
    } finally {
      fs.rmSync(pasta, { recursive: true, force: true });
    }
  });
});
