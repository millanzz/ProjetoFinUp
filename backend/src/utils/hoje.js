const FORMATO = new Intl.DateTimeFormat('sv-SE', { timeZone: 'America/Sao_Paulo' });

/**
 * Dia de hoje no Brasil (AAAA-MM-DD). Um servidor em UTC já estaria no dia
 * seguinte a partir das 21h, e uma conta de amanhã contaria como vencida.
 */
module.exports = () => FORMATO.format(new Date());
