const crypto = require('crypto');

const MIN_PARCELAS = 2;
const MAX_PARCELAS = 48;

/**
 * Divide o valor total em `n` parcelas, em centavos, sem perder nenhum.
 * A sobra da divisão vai para a primeira parcela.
 *   dividirValor(100, 3) -> [33.34, 33.33, 33.33]
 */
function dividirValor(total, n) {
  const centavos = Math.round(total * 100);
  const base = Math.floor(centavos / n);
  const sobra = centavos - base * n;
  return Array.from({ length: n }, (_, i) => (base + (i === 0 ? sobra : 0)) / 100);
}

/**
 * Divide `total` entre parcelas na proporção de `valores`, em centavos, sem
 * perder nenhum: é o que foi pago por cada uma ao antecipar com desconto.
 *   ratear(90, [50, 50]) -> [45, 45]
 */
function ratear(total, valores) {
  const centavos = valores.map((v) => Math.round(v * 100));
  const soma = centavos.reduce((s, v) => s + v, 0);
  const alvo = Math.round(total * 100);
  let acumulado = 0;
  let anterior = 0;
  return centavos.map((v) => {
    acumulado += v;
    const ate = Math.round((alvo * acumulado) / soma);
    const parte = (ate - anterior) / 100;
    anterior = ate;
    return parte;
  });
}

/** `data` (AAAA-MM-DD) mais `n` meses; sem aquele dia no mês, usa o último. */
function dataMaisMeses(data, n) {
  const [ano, mes, dia] = data.split('-').map(Number);
  const m0 = mes - 1 + n; // mês zero-based, pode passar de 11
  const a = ano + Math.floor(m0 / 12);
  const m = (((m0 % 12) + 12) % 12) + 1; // também para `n` negativo
  const ultimoDia = new Date(Date.UTC(a, m, 0)).getUTCDate();
  const d = Math.min(dia, ultimoDia);
  return `${a}-${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
}

/**
 * Datas das parcelas, uma por mês a partir de `dataInicial` (AAAA-MM-DD).
 * Se o dia não existe no mês (ex.: 31 em fevereiro), usa o último dia.
 *   datasParcelas('2026-01-31', 3) -> ['2026-01-31', '2026-02-28', '2026-03-31']
 */
function datasParcelas(dataInicial, n) {
  return Array.from({ length: n }, (_, i) => dataMaisMeses(dataInicial, i));
}

const novoGrupo = () => crypto.randomUUID();

module.exports = { MIN_PARCELAS, MAX_PARCELAS, dividirValor, ratear, dataMaisMeses, datasParcelas, novoGrupo };
