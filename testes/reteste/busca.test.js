/**
 * Busca de lançamentos (B6): GET /lancamentos com q, categoria, min, max e por_mes.
 * Roda contra a API real com banco em memória.
 * Uso: node --test --test-reporter=spec busca.test.js
 */
const { describe, test, before, after } = require('node:test');
const assert = require('node:assert/strict');

const { iniciar, cliente } = require('../02-funcionais/api/servidor');
const { faixaDeValor } = require('../../backend/src/utils/busca');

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
const lancar = async (user, tipo, description, amount, date, categoria, extra = {}) => {
  const id = user.categorias[`${tipo === 'receita' ? 'income' : 'expense'}:${categoria}`];
  assert.ok(id || !categoria, categoria);
  const r = await chamar(user, 'POST', tipo === 'receita' ? '/incomes' : '/expenses', {
    amount, ...(date ? { date } : {}), description, ...(id ? { category_id: id } : {}), ...extra,
  });
  assert.equal(r.status, 201, JSON.stringify(r.body));
  return r.body;
};
const buscar = (user, filtros) => chamar(user, 'GET', `/lancamentos?${new URLSearchParams(filtros)}`);
const achados = async (filtros, user = u) => {
  const r = await buscar(user, filtros);
  assert.equal(r.status, 200, JSON.stringify(r.body));
  assert.equal(r.body.total, r.body.itens.length);
  return r.body.itens.map((i) => i.description).sort();
};

describe('Busca de lançamentos', () => {
  before(async () => {
    srv = await iniciar();
    api = cliente(srv.base);
    u = await api.novoUsuario('Busca', 'busca@teste.local');
    outro = await api.novoUsuario('Outro', 'outro-busca@teste.local');
    const cartao = await chamar(u, 'POST', '/cartoes', { nome: 'Cartão Azul', fechamento: 3, vencimento: 10 });
    assert.equal(cartao.status, 201, JSON.stringify(cartao.body));
    await lancar(u, 'despesa', 'Farmácia São João', 36.5, '2026-01-14', 'Saúde');
    await lancar(u, 'despesa', 'Mercado da esquina', 189, '2026-01-06', 'Alimentação');
    await lancar(u, 'despesa', 'mercado municipal', 189.9, '2026-02-06', 'Alimentação');
    await lancar(u, 'despesa', 'Aluguel', 1450, '2026-02-10', 'Moradia');
    await lancar(u, 'despesa', '100% suco_natural', 19, '2026-02-11', 'Alimentação');
    await lancar(u, 'receita', 'Salário', 5200, '2026-02-05', 'Salário');
    await lancar(u, 'receita', 'Venda no mercado', 64.1, '2026-02-07', 'Freelance');
    await lancar(u, 'receita', 'Presente da avó', 50, '2026-02-08', '');
    await lancar(u, 'despesa', 'Tênis', 279.9, null, 'Compras', { cartao_id: cartao.body.id, compra_em: '2026-02-20' });
    await lancar(outro, 'despesa', 'Mercado de outra pessoa', 189, '2026-02-06', 'Alimentação');
  });
  after(() => srv.fechar());

  test('BUS-01 acha por parte da descrição, sem ligar para acento e maiúscula, só da própria pessoa', async () => {
    assert.deepEqual(await achados({ q: 'MERCADO' }), ['Mercado da esquina', 'Venda no mercado', 'mercado municipal']);
    assert.deepEqual(await achados({ q: 'farmacia sao' }), ['Farmácia São João']);
    assert.deepEqual(await achados({ q: 'FARMÁCIA' }), ['Farmácia São João']);
    assert.deepEqual(await achados({ q: 'farma\u0301cia' }), ['Farmácia São João'], 'acento separado da letra');
    assert.deepEqual(await achados({ q: 'avo' }), ['Presente da avó']);
    assert.deepEqual(await achados({ q: 'mercado' }, outro), ['Mercado de outra pessoa']);
    assert.deepEqual(await achados({ q: 'zzz' }), []);
    assert.equal((await achados({ q: '   ' })).length, 9, 'texto vazio não filtra');
  });

  test('BUS-02 acha por categoria e cartão, e todas as palavras precisam bater', async () => {
    assert.deepEqual(await achados({ q: 'alimentacao mercado' }), ['Mercado da esquina', 'mercado municipal']);
    assert.deepEqual(await achados({ q: 'cartao azul' }), ['Tênis']);
    assert.deepEqual(await achados({ q: 'saude' }), ['Farmácia São João']);
    assert.deepEqual(await achados({ q: 'sem categoria' }), ['Presente da avó']);
    assert.deepEqual(await achados({ q: 'mercado 189,90' }), ['mercado municipal']);
  });

  test('BUS-03 número procura o valor', async () => {
    assert.deepEqual(await achados({ q: '189' }), ['Mercado da esquina', 'mercado municipal']);
    assert.deepEqual(await achados({ q: '189,90' }), ['mercado municipal']);
    assert.deepEqual(await achados({ q: 'R$ 1.450,00' }), ['Aluguel']);
    assert.deepEqual(await achados({ q: 'r$1450' }), ['Aluguel']);
    assert.deepEqual(await achados({ q: '64.10' }), ['Venda no mercado']);
    assert.deepEqual(faixaDeValor('189'), [18900, 18999]);
    assert.deepEqual(faixaDeValor('189,'), [18900, 18999]);
    assert.deepEqual(faixaDeValor('189,9'), [18990, 18999]);
    assert.deepEqual(faixaDeValor('189,90'), [18990, 18990]);
    assert.deepEqual(faixaDeValor('1.450'), [145000, 145099]);
    assert.deepEqual(faixaDeValor('0,05'), [5, 5]);
    for (const x of ['12/10', '1.45', '1.4500', '12,345', 'x9', ',', '9'.repeat(13)]) {
      assert.equal(faixaDeValor(x) === null, x !== '1.45', x);
    }
  });

  test('BUS-04 o que a pessoa digita é texto, não comando', async () => {
    assert.deepEqual(await achados({ q: '%' }), ['100% suco_natural']);
    assert.deepEqual(await achados({ q: '_' }), ['100% suco_natural']);
    assert.deepEqual(await achados({ q: '100' }), ['100% suco_natural']);
    assert.deepEqual(await achados({ q: "' OR 1=1 --" }), []);
  });

  test('BUS-05 filtros de categoria, valor, tipo e data se somam ao texto', async () => {
    const cats = new URLSearchParams([['categoria', 'Moradia'], ['categoria', 'Saúde']]);
    assert.deepEqual(await achados(cats), ['Aluguel', 'Farmácia São João']);
    assert.deepEqual(await achados({ categoria: 'Sem categoria' }), ['Presente da avó']);
    assert.deepEqual(await achados({ categoria: 'Não existe' }), []);
    assert.deepEqual(await achados({ min: '189', max: '279.90' }), ['Mercado da esquina', 'Tênis', 'mercado municipal']);
    assert.deepEqual(await achados({ q: 'mercado', max: '188.99' }), ['Venda no mercado']);
    assert.deepEqual(await achados({ q: 'mercado', tipo: 'receita' }), ['Venda no mercado']);
    assert.deepEqual(await achados({ q: 'mercado', tipo: 'despesa', from: '2026-02-01' }), ['mercado municipal']);
  });

  test('BUS-06 somas, categorias e meses são do resultado inteiro, mesmo com páginas', async () => {
    const r = await buscar(u, { q: 'mercado', por_mes: 1, limit: 1 });
    assert.equal(r.body.total, 3);
    assert.equal(r.body.proximo_offset, 1);
    assert.deepEqual([r.body.receitas, r.body.despesas, r.body.saldo], [64.1, 378.9, -314.8]);
    assert.deepEqual(r.body.meses, [
      { mes: '2026-02', receitas: 64.1, despesas: 189.9 },
      { mes: '2026-01', receitas: 0, despesas: 189 },
    ]);
    assert.deepEqual(r.body.categorias.map((c) => `${c.categoria} ${c.total}`), ['Freelance 64.1', 'Alimentação 378.9']);
    const vistos = [r.body.itens[0].description];
    for (let o = 1; o !== null;) {
      const p = await buscar(u, { q: 'mercado', por_mes: 1, limit: 1, offset: o });
      assert.equal(p.body.meses, undefined, 'só na primeira página');
      vistos.push(...p.body.itens.map((i) => i.description));
      o = p.body.proximo_offset;
    }
    assert.deepEqual(vistos, ['Venda no mercado', 'mercado municipal', 'Mercado da esquina']);
    assert.equal((await buscar(u, { q: 'mercado' })).body.meses, undefined, 'só quando pedido');
  });

  test('BUS-07 parâmetros inválidos são recusados', async () => {
    for (const q of ['q=a&q=b', 'min=-1', 'min=abc', 'max=1.234', 'max=1,5', 'min=1&min=2', `q=${'a'.repeat(101)}`]) {
      const r = await chamar(u, 'GET', `/lancamentos?${q}`);
      assert.equal(r.status, 400, q);
      assert.ok(r.body.error);
    }
    assert.equal((await fetch(`${srv.base}/lancamentos?q=mercado`)).status, 401);
  });
});
