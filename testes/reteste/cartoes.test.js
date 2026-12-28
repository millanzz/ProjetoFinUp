/**
 * Cartões e faturas (A4): em que fatura cada compra cai, parcelas, pagamento sem
 * contar duas vezes, limite, repetições no cartão e edição.
 * Roda contra a API real com banco em memória e o relógio parado em 15/01/2027.
 * Uso: node --test --test-reporter=spec cartoes.test.js
 */
const { describe, test, before, after, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');

const { iniciar, cliente } = require('../02-funcionais/api/servidor');
const { faturaDaCompra, vencimentoDe, fechamentoDe, mesMais } = require('../../backend/src/utils/cartoes');

let srv, api, u, cartao;
let n = 0;

const irPara = (dia) => mock.timers.setTime(new Date(`${dia}T15:00:00Z`).getTime());
/** Anda no tempo e entra de novo: a sessão tem validade. */
const avancar = async (dia) => {
  irPara(dia);
  u.token = (await api.post('/auth/login', { body: { email: u.user.email, password: u.senha } })).body.token;
};
const chamar = async (metodo, rota, corpo, user = u) => {
  const r = await fetch(srv.base + rota, {
    method: metodo,
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${user.token}` },
    body: corpo && JSON.stringify(corpo),
  });
  const texto = await r.text();
  return { status: r.status, body: texto ? JSON.parse(texto) : null };
};
const novoCartao = async (extra = {}) => (await chamar('POST', '/cartoes', {
  nome: 'Roxo', fechamento: 3, vencimento: 10, limite: 1000, ...extra,
})).body;
/** Despesa no cartão (sem `cartao_id: null` em `extra`). */
const comprar = async (compra_em, amount = 100, extra = {}) => (await chamar('POST', '/expenses', {
  amount, description: 'Compra', compra_em, cartao_id: cartao.id, category_id: u.categorias['expense:Lazer'], ...extra,
}));
const lista = async () => (await chamar('GET', '/expenses')).body.sort((a, b) => a.id - b.id);
const resumo = async () => (await lista()).map((l) => `${l.date} ${l.amount} ${l.pago}`);
const verCartao = async (id = cartao.id) => (await chamar('GET', '/cartoes')).body.find((c) => c.id === id);
const fatura = async (mes) => (await verCartao()).faturas.find((f) => f.mes === mes);
const pagar = (mes, corpo = { pago: true }, user) => chamar('PUT', `/cartoes/${cartao.id}/faturas/${mes}`, corpo, user);
const saldoHoje = async () => {
  const r = (await chamar('GET', '/lancamentos?limit=0')).body;
  return Math.round((r.receitas - r.receitas_abertas - (r.despesas - r.despesas_abertas)) * 100) / 100;
};

describe('Cartões e faturas', () => {
  before(async () => {
    mock.timers.enable({ apis: ['Date'] });
    srv = await iniciar();
    api = cliente(srv.base);
  });
  beforeEach(async () => {
    irPara('2027-01-15');
    u = await api.novoUsuario('Cartão', `cartao${n++}@teste.local`);
    cartao = await novoCartao();
  });
  after(() => { mock.timers.reset(); return srv.fechar(); });

  test('CAR-01 datas: fatura certa para cada dia e todo par de fechamento e vencimento', () => {
    const c = (fechamento, vencimento) => ({ fechamento, vencimento });
    // Fecha dia 3 e vence dia 10 do mesmo mês.
    assert.equal(faturaDaCompra(c(3, 10), '2027-01-02'), '2027-01');
    assert.equal(faturaDaCompra(c(3, 10), '2027-01-03'), '2027-02', 'no dia do fechamento vai para a seguinte');
    // Fecha dia 25 e vence dia 5 do mês seguinte.
    assert.equal(faturaDaCompra(c(25, 5), '2027-01-24'), '2027-02');
    assert.equal(faturaDaCompra(c(25, 5), '2027-01-25'), '2027-03');
    assert.equal(faturaDaCompra(c(25, 5), '2027-12-25'), '2028-02');
    // Meses curtos: dia 31 vira o último dia.
    assert.equal(vencimentoDe(c(20, 31), '2027-02'), '2027-02-28');
    assert.equal(vencimentoDe(c(20, 31), '2028-02'), '2028-02-29');
    assert.equal(fechamentoDe(c(31, 10), '2027-03'), '2027-02-28');
    assert.equal(faturaDaCompra(c(31, 10), '2027-02-27'), '2027-03');
    assert.equal(faturaDaCompra(c(31, 10), '2027-02-28'), '2027-04');

    // De dezembro ao começo de abril de um ano bissexto: vira o ano e passa pelo mês curto.
    const dias = Array.from({ length: 125 }, (_, i) => new Date(Date.UTC(2027, 11, 1 + i)).toISOString().slice(0, 10));
    for (let f = 1; f <= 31; f += 1) {
      for (let v = 1; v <= 31; v += 1) {
        const k = c(f, v);
        let anterior = '';
        for (const d of dias) {
          const mes = faturaDaCompra(k, d);
          const ok = fechamentoDe(k, mesMais(mes, -1)) <= d && d < fechamentoDe(k, mes)
            && fechamentoDe(k, mes) <= vencimentoDe(k, mes) && mes >= anterior;
          if (!ok) assert.fail(`fecha ${f}, vence ${v}, compra ${d}: fatura ${mes}`);
          anterior = mes;
        }
      }
    }
  });

  test('CAR-02 cadastrar, editar, validar e não duplicar', async () => {
    assert.deepEqual([cartao.nome, cartao.limite, cartao.usado, cartao.fatura_atual], ['Roxo', 1000, 0, '2027-02']);
    assert.deepEqual(cartao.faturas.map((f) => [f.mes, f.fecha, f.vence]), [['2027-02', '2027-02-03', '2027-02-10']]);
    for (const [corpo, erro] of [
      [{ nome: ' ' }, /nome/], [{ nome: 'x'.repeat(41) }, /nome/], [{ fechamento: 0 }, /fechamento/],
      [{ vencimento: 32 }, /vencimento/], [{ vencimento: '10' }, /vencimento/], [{ limite: -1 }, /limite/], [{ limite: 1.999 }, /limite/],
    ]) {
      const r = await chamar('POST', '/cartoes', { nome: 'A', fechamento: 1, vencimento: 8, ...corpo });
      assert.equal(r.status, 400, JSON.stringify(corpo));
      assert.match(r.body.error, erro);
    }
    assert.equal((await chamar('POST', '/cartoes', { nome: 'A' })).status, 400);
    const envio = { nome: 'Azul', fechamento: 25, vencimento: 5, chave_envio: 'a'.repeat(20) };
    const [a, b] = await Promise.all([chamar('POST', '/cartoes', envio), chamar('POST', '/cartoes', envio)]);
    assert.deepEqual([a.status, b.status].sort(), [200, 201]);
    assert.equal(a.body.id, b.body.id);
    assert.equal(a.body.limite, null);
    assert.equal((await chamar('POST', '/cartoes', { ...envio, nome: 'Outro' })).status, 409);
    assert.equal((await chamar('GET', '/cartoes')).body.length, 2);
    const r = await chamar('PUT', `/cartoes/${cartao.id}`, { nome: 'Roxinho', limite: null });
    assert.deepEqual([r.status, r.body.nome, r.body.limite], [200, 'Roxinho', null]);
    assert.equal((await chamar('PUT', `/cartoes/${cartao.id}`, {})).status, 400);
  });

  test('CAR-03 compra cai na fatura do dia dela, em aberto, e não mexe no saldo de hoje', async () => {
    const { status, body } = await comprar('2027-01-15');
    assert.equal(status, 201);
    assert.deepEqual([body.date, body.compra_em, body.pago], ['2027-02-10', '2027-01-15', 0]);
    await comprar('2027-02-02');
    await comprar('2027-02-03');
    assert.deepEqual(await resumo(), ['2027-02-10 100 0', '2027-02-10 100 0', '2027-03-10 100 0']);
    assert.equal(await saldoHoje(), 0);
    // Escolhida à mão, e a de uma fatura que já venceu entra como paga.
    assert.equal((await comprar('2027-01-15', 50, { fatura: '2027-03' })).body.date, '2027-03-10');
    const velha = await comprar('2026-12-20', 30);
    assert.deepEqual([velha.body.date, velha.body.pago], ['2027-01-10', 1]);
    assert.equal(await saldoHoje(), -30);
    const l = (await chamar('GET', `/lancamentos?cartao=${cartao.id}&month=2027-02`)).body;
    assert.deepEqual([l.total, l.despesas, l.itens[0].cartao_nome], [2, 200, 'Roxo']);

    for (const extra of [{ pago: true }, { compra_em: null }, { compra_em: '2027-02-30' }, { fatura: '2027-13' }, { fatura: '2029-01' }, { cartao_id: 9999 }, { cartao_id: '1' }]) {
      assert.equal((await comprar('2027-01-15', 10, extra)).status, 400, JSON.stringify(extra));
    }
    assert.equal((await chamar('POST', '/incomes', { amount: 10, compra_em: '2027-01-15', cartao_id: cartao.id })).status, 400);
  });

  test('CAR-04 parcelas: uma por fatura, sem perder centavos nem pular mês curto', async () => {
    await avancar('2027-01-21');
    cartao = await novoCartao({ nome: 'Fim do mês', fechamento: 20, vencimento: 31, limite: 500 });
    const { body } = await comprar('2027-01-19', 100, { parcelas: 3 });
    assert.deepEqual(body.parcelas.map((p) => `${p.date} ${p.amount} ${p.pago}`),
      ['2027-01-31 33.34 0', '2027-02-28 33.33 0', '2027-03-31 33.33 0']);
    assert.deepEqual([(await verCartao()).usado, (await fatura('2027-02')).total], [100, 33.33],
      'a compra inteira ocupa o limite');
    const envio = { parcelas: 2, chave_envio: 'b'.repeat(20) };
    const a = await comprar('2027-01-20', 10, envio);
    await pagar('2027-02');
    const b = await comprar('2027-01-20', 10, envio);
    assert.deepEqual([a.status, b.status, b.body.parcelas.length], [201, 200, 2], 'reenvio não duplica, mesmo com a fatura paga');
    assert.equal((await lista()).length, 5);
    assert.equal((await comprar('2027-01-21', 10, envio)).status, 409);
  });

  test('CAR-05 pagar a fatura conta o gasto uma vez só; repetir e desfazer', async () => {
    await comprar('2027-01-04', 100);
    await comprar('2027-01-15', 50);
    await comprar('2027-02-03', 70);
    const antes = (await chamar('GET', '/dashboard')).body.total_expenses;
    const { body } = await pagar('2027-02');
    assert.equal(body.alteradas.length, 2);
    assert.deepEqual((await pagar('2027-02')).body.alteradas, []);
    assert.equal(await saldoHoje(), -150);
    assert.equal((await lista()).length, 3, 'o pagamento não cria outra despesa');
    assert.equal((await chamar('GET', '/dashboard')).body.total_expenses, antes);
    assert.equal((await verCartao()).usado, 0, 'pagar libera o limite (a compra de 03/02 ainda não foi feita)');

    // Compra depois do pagamento: fica em aberto, e desfazer só mexe no 2º pagamento.
    await comprar('2027-01-15', 25);
    assert.equal((await fatura('2027-02')).aberto, 25);
    const segunda = (await pagar('2027-02')).body.alteradas;
    assert.equal(segunda.length, 1);
    await pagar('2027-02', { pago: false, ids: segunda });
    assert.equal(await saldoHoje(), -150);
    await pagar('2027-02', { pago: false });
    assert.equal(await saldoHoje(), 0);
    for (const [mes, corpo] of [['2027-2', { pago: true }], ['2027-02', {}], ['2027-02', { pago: false, ids: 'x' }]]) {
      assert.equal((await pagar(mes, corpo)).status, 400);
    }
    // Pela despesa não dá: ficaria uma fatura meio paga.
    assert.equal((await chamar('PUT', `/expenses/${segunda[0]}`, { pago: true })).status, 400);
  });

  test('CAR-06 repetir no cartão: cada cobrança na sua fatura; pausar, retomar e limite', async () => {
    await comprar('2027-01-31', 40, { repetir: 'mes' });
    assert.deepEqual((await lista()).map((l) => `${l.compra_em} ${l.date} ${l.pago}`), [
      '2027-01-31 2027-02-10 0', '2027-02-28 2027-03-10 0', '2027-03-31 2027-04-10 0', '2027-04-30 2027-05-10 0',
    ]);
    assert.deepEqual([(await verCartao()).usado, (await fatura('2027-02')).previsto], [0, 40], 'só ocupa o limite ao ser cobrada');
    assert.deepEqual((await pagar('2027-02')).body.alteradas, [], 'o que não foi cobrado não é pago');
    const [r] = (await chamar('GET', '/recorrencias')).body;
    assert.deepEqual([r.proxima, r.cartao_nome], ['2027-01-31', 'Roxo']);

    await avancar('2027-02-05');
    assert.equal((await verCartao()).usado, 40);
    await chamar('PUT', `/recorrencias/${r.id}`, { pausada: true });
    assert.deepEqual(await resumo(), ['2027-02-10 40 0'], 'a já cobrada continua na fatura');
    await chamar('PUT', `/recorrencias/${r.id}`, { pausada: false });
    assert.equal((await lista()).length, 5);
    assert.equal((await lista())[4].compra_em, '2027-05-31');
  });

  test('CAR-07 editar: data da compra e fatura, trocar, pôr e tirar do cartão', async () => {
    const { body: { id } } = await comprar('2027-01-15');
    const editar = (corpo) => chamar('PUT', `/expenses/${id}`, corpo);
    const ver = async () => { const l = (await lista())[0]; return [l.date, l.compra_em, l.pago, l.cartao_id]; };
    await editar({ amount: 90, description: 'Tênis' });
    assert.deepEqual(await ver(), ['2027-02-10', '2027-01-15', 0, cartao.id]);
    await editar({ fatura: '2027-03' });
    assert.equal((await ver())[0], '2027-03-10');
    await editar({ amount: 80 });
    assert.equal((await ver())[0], '2027-03-10', 'a fatura escolhida não volta sozinha');
    await editar({ compra_em: '2026-12-10' });
    assert.deepEqual(await ver(), ['2027-01-10', '2026-12-10', 1, cartao.id]);
    const outro = await novoCartao({ nome: 'Azul', fechamento: 25, vencimento: 5 });
    await editar({ cartao_id: outro.id, compra_em: '2027-01-15' });
    assert.deepEqual(await ver(), ['2027-02-05', '2027-01-15', 0, outro.id]);
    assert.equal((await editar({ cartao_id: null })).status, 400);
    await editar({ cartao_id: null, date: '2027-01-14', pago: true });
    assert.deepEqual(await ver(), ['2027-01-14', null, 1, null]);
    assert.equal((await editar({ cartao_id: cartao.id })).status, 400);
    await editar({ cartao_id: cartao.id, compra_em: '2027-01-14' });
    assert.deepEqual(await ver(), ['2027-02-10', '2027-01-14', 0, cartao.id]);
  });

  test('CAR-08 editar em grupo: parcelas mudam de fatura juntas, menos as pagas; repetição troca de cartão', async () => {
    const { body } = await comprar('2026-12-20', 400, { parcelas: 4 });
    assert.deepEqual(await resumo(), ['2027-01-10 100 1', '2027-02-10 100 0', '2027-03-10 100 0', '2027-04-10 100 0']);
    const segunda = body.parcelas[1].id;
    await chamar('PUT', `/expenses/${segunda}`, { fatura: '2027-03', description: 'TV', alcance: 'todos' });
    assert.deepEqual(await resumo(), ['2027-01-10 100 1', '2027-03-10 100 0', '2027-04-10 100 0', '2027-05-10 100 0']);
    assert.ok((await lista()).every((l) => l.description === 'TV' && l.compra_em === '2026-12-20'));
    assert.equal((await chamar('PUT', `/expenses/${segunda}`, { compra_em: '2027-01-01' })).status, 400);
    assert.equal((await chamar('PUT', `/expenses/${segunda}`, { cartao_id: null, date: '2027-01-01' })).status, 400);
    await chamar('DELETE', `/expenses/grupo/${body.parcela_grupo}`);

    const rep = (await comprar('2027-01-15', 40, { repetir: 'mes' })).body.repeticoes;
    const outro = await novoCartao({ nome: 'Azul', fechamento: 25, vencimento: 5 });
    await chamar('PUT', `/expenses/${rep[1].id}`, { cartao_id: outro.id, compra_em: '2027-02-15', alcance: 'proximos' });
    assert.deepEqual((await lista()).map((l) => `${l.compra_em} ${l.date} ${l.cartao_nome}`), [
      '2027-01-15 2027-02-10 Roxo', '2027-02-15 2027-03-05 Azul', '2027-03-15 2027-04-05 Azul', '2027-04-15 2027-05-05 Azul',
    ]);
    await avancar('2027-02-01');
    assert.equal((await lista())[4].cartao_nome, 'Azul', 'as criadas depois também mudam');
    await chamar('PUT', `/expenses/${rep[2].id}`, { cartao_id: null, date: '2027-03-20', alcance: 'proximos' });
    assert.deepEqual((await lista()).slice(1).map((l) => `${l.date} ${l.compra_em}`),
      ['2027-03-05 2027-02-15', '2027-03-20 null', '2027-04-20 null', '2027-05-20 null']);
  });

  test('CAR-09 antecipar no cartão traz as parcelas para a fatura atual, com desconto, e desfaz', async () => {
    const { body } = await comprar('2027-01-15', 400, { parcelas: 4 });
    const ids = body.parcelas.map((p) => p.id);
    const acao = (nome, corpo) => chamar('PUT', `/expenses/grupo/${body.parcela_grupo}/${nome}`, corpo);
    assert.equal((await acao('antecipar', { ids: [ids[0]] })).status, 409, 'a 1ª já está na fatura atual');
    for (let i = 0; i < 2; i += 1) assert.equal((await acao('antecipar', { ids: ids.slice(2), valor: 180 })).status, 200);
    assert.deepEqual(await resumo(), ['2027-02-10 100 0', '2027-03-10 100 0', '2027-02-10 90 0', '2027-02-10 90 0']);
    assert.deepEqual([await saldoHoje(), (await fatura('2027-02')).aberto], [0, 280]);
    await acao('desfazer-antecipacao', { ids: ids.slice(2) });
    assert.deepEqual(await resumo(), ['2027-02-10 100 0', '2027-03-10 100 0', '2027-04-10 100 0', '2027-05-10 100 0']);
  });

  test('CAR-10 mudar os dias do cartão, arquivar e excluir', async () => {
    await comprar('2026-12-20', 10, { parcelas: 3 });
    const { body: antigo } = await chamar('PUT', `/cartoes/${cartao.id}`, { vencimento: 31, fechamento: 25 });
    assert.equal(antigo.vencimento, 31);
    assert.deepEqual((await resumo()).map((l) => l.slice(0, 10)), ['2027-01-10', '2027-02-28', '2027-03-31'],
      'o vencimento muda no mesmo mês, só nas que vão vencer');
    assert.equal((await comprar('2027-01-15')).body.date, '2027-01-31', 'o fechamento novo vale para as próximas');

    assert.deepEqual((await chamar('DELETE', `/cartoes/${cartao.id}`)).body, { arquivado: true });
    assert.equal((await comprar('2027-01-15')).status, 400);
    assert.equal((await lista()).length, 4);
    assert.equal((await pagar('2027-02')).body.alteradas.length, 1, 'a fatura do arquivado ainda pode ser paga');
    await chamar('PUT', `/cartoes/${cartao.id}`, { arquivado: false });
    assert.equal((await comprar('2027-01-15')).status, 201);
    const vazio = await novoCartao({ nome: 'Vazio' });
    assert.deepEqual((await chamar('DELETE', `/cartoes/${vazio.id}`)).body, { arquivado: false });
    assert.equal((await chamar('GET', '/cartoes')).body.length, 1);
  });

  test('CAR-11 cada pessoa só vê e mexe nos próprios cartões; excluir a conta apaga', async () => {
    await comprar('2027-01-15');
    const outra = await api.novoUsuario('Outra', `cartao${n++}@teste.local`);
    assert.deepEqual((await chamar('GET', '/cartoes', undefined, outra)).body, []);
    for (const [m, rota, corpo] of [
      ['PUT', '', { nome: 'X' }], ['DELETE', ''], ['PUT', '/faturas/2027-02', { pago: true }],
    ]) assert.equal((await chamar(m, `/cartoes/${cartao.id}${rota}`, corpo, outra)).status, 404);
    const r = await chamar('POST', '/expenses', {
      amount: 5, compra_em: '2027-01-15', cartao_id: cartao.id, category_id: outra.categorias['expense:Lazer'],
    }, outra);
    assert.equal(r.status, 400);
    assert.equal((await chamar('GET', `/lancamentos?cartao=${cartao.id}`, undefined, outra)).body.total, 0);
    assert.equal((await fatura('2027-02')).aberto, 100);
    assert.equal((await fetch(`${srv.base}/cartoes`)).status, 401);
    assert.equal((await chamar('DELETE', '/users/me', { password: u.senha ?? 'senha123' })).status, 204);
  });
});
