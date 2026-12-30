import 'package:flutter/foundation.dart';

import '../core/chave_envio.dart';
import '../core/formatters.dart';
import '../core/movimento.dart';
import '../core/relogio.dart';
import '../models/lancamento_model.dart';
import '../models/repeticao_model.dart';
import 'api_client.dart';
import 'cartao_service.dart';
import 'categoria_service.dart';

/// Serviço de lançamentos (receitas e despesas) integrado ao backend.
///
/// **Janela recente.** O cache local guarda só os lançamentos do MÊS ATUAL em
/// diante (inclui as parcelas futuras). É o que a tela Início, o Histórico
/// "Este mês" e as listas do mês corrente leem de forma síncrona
/// ([getAll], [getReceitas], [getDespesas]).
///
/// Períodos mais antigos (Histórico "3 meses", "6 meses", "Tudo" e meses
/// anteriores em Entradas/Despesas) não ficam no aparelho: são buscados
/// página por página com `ConsultaLancamentos`, e os totais desses períodos
/// vêm calculados pela API. Antes, o app baixava TODOS os lançamentos a cada
/// recarga (12 MB para quem tem 50 mil), o que deixava a abertura e a troca
/// de abas lentas para usuários com muitos registros.
///
/// [totalReceitas], [totalDespesas] e [saldo] continuam sendo de TODOS os
/// lançamentos do usuário: vêm somados pela API (GET /lancamentos?limit=0).
/// [saldoHoje] também cobre tudo, mas só com o que já foi pago ou recebido.
class LancamentoService {
  LancamentoService._();

  /// Tamanho das páginas usadas para preencher a janela.
  static const tamanhoPaginaJanela = 1000;

  static List<LancamentoModel> _lancamentos = [];

  /// Em aberto de meses anteriores, que ficam fora da janela recente.
  static List<LancamentoModel> _abertosAntigos = [];
  static bool _carregado = false;
  static DateTime? _carregadoEm;
  static DateTime _desde = Relogio.inicioDoMes;
  static double _totalReceitas = 0;
  static double _totalDespesas = 0;

  /// O que já foi pago ou recebido e NÃO está em [_lancamentos] (os meses
  /// anteriores). Separado, o saldo de hoje acompanha na hora o que muda no
  /// aparelho, mesmo que a atualização dos totais falhe.
  static double _basePaga = 0;
  static List<DateTime> _meses = [];

  /// Incrementado a cada mudança no cache. As abas (que ficam vivas num
  /// IndexedStack) escutam isto para se redesenhar; as consultas paginadas
  /// também, para recarregar depois de uma inclusão, edição ou exclusão.
  static final ValueNotifier<int> revisao = ValueNotifier<int>(0);
  static void _notificar() => revisao.value++;

  /// Se os lançamentos já foram carregados alguma vez nesta sessão. Enquanto
  /// for falso, o cache vazio NÃO significa saldo zero: as telas mostram
  /// "carregando" ou [falha] no lugar dos valores.
  static bool get carregado => _carregado;

  /// Erro da última carga, ou `null` se ela deu certo.
  static final ValueNotifier<ApiException?> falha = ValueNotifier(null);

  /// Há lançamentos depois do mês atual (parcelas a vencer, por exemplo)?
  static bool get temFuturos {
    final fim = Relogio.fimDoMes;
    return _lancamentos.any((l) => l.data.isAfter(fim));
  }

  // ── Leitura (síncrona, a partir do cache) ─────────────────────

  /// Primeiro dia coberto pelo cache local (início do mês atual).
  static DateTime get janelaDesde => _desde;

  /// Se o período que começa em [inicio] está inteiro no cache local.
  static bool cobre(DateTime inicio) => !inicio.isBefore(_desde);

  static bool _naJanela(LancamentoModel l) => !l.data.isBefore(_desde);

  /// Lançamentos da janela recente (mês atual em diante).
  static List<LancamentoModel> getAll() => List.unmodifiable(_lancamentos);

  static List<LancamentoModel> getReceitas() =>
      _lancamentos.where((l) => l.isReceita).toList();

  static List<LancamentoModel> getDespesas() =>
      _lancamentos.where((l) => !l.isReceita).toList();

  /// Em aberto até o fim deste mês, inclusive os atrasados de meses anteriores,
  /// do vencimento mais antigo para o mais recente.
  static List<LancamentoModel> get emAberto {
    final fim = Relogio.fimDoMes;
    return [
      ..._abertosAntigos,
      ..._lancamentos.where((l) => !l.pago && !l.data.isAfter(fim)),
    ]..sort((a, b) => a.data.compareTo(b.data));
  }

  /// A janela recente mais os atrasados de meses anteriores.
  static List<LancamentoModel> get comAtrasados => [..._abertosAntigos, ..._lancamentos];

  /// Meses (dia 1) que têm algum lançamento, do mais recente ao mais antigo.
  static List<DateTime> get meses => List.unmodifiable(_meses);

  // Totais de TODOS os lançamentos, somados pela API e arredondados (DEF-01/02).
  static double get totalReceitas => _totalReceitas;

  static double get totalDespesas => _totalDespesas;

  static double get saldo => Fmt.centavos(_totalReceitas - _totalDespesas);

  /// Tudo o que já foi recebido menos tudo o que já foi pago, desde o começo.
  static double get saldoHoje => Fmt.centavos(_basePaga + _pagoNaJanela);

  static double get _pagoNaJanela =>
      _lancamentos.where((l) => l.pago).fold(0.0, (s, l) => s + _comSinal(l));

  static double _comSinal(LancamentoModel l) => l.isReceita ? l.valor : -l.valor;

  // ── Sincronização com a API ───────────────────────────────────

  /// Data no formato da API (AAAA-MM-DD).
  static String dia(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Converte um item de GET /lancamentos (que traz o campo `tipo`).
  static LancamentoModel doExtrato(Map m) => LancamentoModel.fromApi(
        Map<String, dynamic>.from(m),
        m['tipo'] == 'receita' ? TipoLancamento.receita : TipoLancamento.despesa,
      );

  /// Busca no backend a janela recente (página por página), os totais gerais
  /// e a lista de meses, e atualiza o cache.
  static Future<void> carregar({bool force = false}) async {
    if (_carregado && !force) return;
    try {
      await _carregar();
      falha.value = null;
    } on ApiException catch (e) {
      falha.value = e;
      rethrow;
    } catch (_) {
      falha.value = ApiException('Não foi possível carregar seus lançamentos.');
      rethrow;
    }
  }

  static Future<void> _carregar() async {
    final desde = Relogio.inicioDoMes;
    final vespera = DateTime(desde.year, desde.month, 0);
    final [itens as List<LancamentoModel>, abertos as List<LancamentoModel>, resumo, meses] =
        await Future.wait<dynamic>([
      _todasAsPaginas('from=${dia(desde)}'),
      _todasAsPaginas('situacao=aberto&to=${dia(vespera)}'),
      ApiClient.get('/lancamentos?limit=0'),
      ApiClient.get('/lancamentos/meses'),
    ]);

    _desde = desde;
    _lancamentos = itens..sort((a, b) => b.data.compareTo(a.data));
    _abertosAntigos = abertos;
    _aplicarResumo(resumo as Map);
    _meses = [
      for (final m in meses as List) DateTime.parse('$m-01'),
    ];

    _carregado = true;
    _carregadoEm = DateTime.now();
    _notificar();
  }

  static Future<List<LancamentoModel>> _todasAsPaginas(String filtro) async {
    final itens = <LancamentoModel>[];
    Object? offset = 0;
    while (offset != null) {
      final pagina = await ApiClient.get(
        '/lancamentos?$filtro&limit=$tamanhoPaginaJanela&offset=$offset',
      ) as Map;
      itens.addAll((pagina['itens'] as List).map((m) => doExtrato(m as Map)));
      offset = pagina['proximo_offset'];
    }
    return itens;
  }

  /// Chamar depois de atualizar [_lancamentos]: a base é o total pago menos o
  /// que já está no aparelho.
  static void _aplicarResumo(Map r) {
    double v(String campo) => (r[campo] as num).toDouble();
    _totalReceitas = Fmt.centavos(v('receitas'));
    _totalDespesas = Fmt.centavos(v('despesas'));
    final pago = (v('receitas') - v('receitas_abertas')) - (v('despesas') - v('despesas_abertas'));
    _basePaga = Fmt.centavos(pago - _pagoNaJanela);
  }

  /// Depois de uma inclusão, edição ou exclusão: atualiza os totais gerais
  /// (somados pela API) e a lista de meses. Uma falha aqui não desfaz a
  /// operação, que já foi gravada; os totais se acertam na próxima recarga,
  /// que a troca de abas passa a fazer.
  static Future<void> _atualizarResumo(Iterable<DateTime> datas) async {
    for (final d in datas) {
      final mes = DateTime(d.year, d.month);
      if (!_meses.contains(mes)) {
        _meses = [..._meses, mes]..sort((a, b) => b.compareTo(a));
      }
    }
    try {
      _aplicarResumo(await ApiClient.get('/lancamentos?limit=0') as Map);
    } catch (_) {
      marcarDesatualizado();
    }
  }

  /// Recarrega só se o cache tiver mais de [idadeMaxima]. Usado na troca de
  /// abas: antes, cada toque baixava e reprocessava TODOS os lançamentos (DEF-09).
  /// Puxar a lista para baixo continua forçando a recarga.
  static Future<void> carregarSeDesatualizado({
    Duration idadeMaxima = const Duration(minutes: 1),
  }) {
    final em = _carregadoEm;
    if (_carregado && em != null && DateTime.now().difference(em) < idadeMaxima) {
      return Future.value();
    }
    return carregar(force: true);
  }

  /// A categoria guardada no cache pode ter sido excluída em outro aparelho.
  /// Nesse caso a API responde 400 "Categoria não encontrada…": recarrega as
  /// categorias (o que recria a que falta) e tenta uma vez de novo (DEF-05).
  static Future<T> _comCategoriaAtualizada<T>(
    LancamentoModel lancamento,
    Future<T> Function(int? categoryId) enviar,
  ) async {
    try {
      return await enviar(await _resolverCategoria(lancamento));
    } on ApiException catch (e) {
      if (e.statusCode != 400 || !e.message.contains('Categoria não encontrada')) rethrow;
      await CategoriaService.carregar(force: true);
      return enviar(await _resolverCategoria(lancamento));
    }
  }

  /// Resolve o id da categoria a partir do nome.
  /// A despesa exige categoria no backend, por isso o fallback "Outros".
  static Future<int?> _resolverCategoria(LancamentoModel lancamento) async {
    final nomeCategoria =
        lancamento.categoria ?? (lancamento.isReceita ? null : 'Outros');
    if (nomeCategoria == null) return null;

    return CategoriaService.obterOuCriarId(nomeCategoria, lancamento.tipo);
  }

  /// Cria o lançamento no backend e insere no cache local.
  ///
  /// Com [parcelas] ≥ 2, o valor é o TOTAL e o backend cria uma parcela
  /// por mês. Nesse caso devolve a 1ª parcela (com o grupo preenchido,
  /// para o "Desfazer" poder remover todas).
  ///
  /// Com [repetir], o backend cria este e os próximos meses, e devolve o 1º.
  ///
  /// Para tentar de novo depois de uma falha, passe a mesma [chaveEnvio]: a
  /// primeira tentativa pode ter sido gravada sem a resposta chegar.
  static Future<LancamentoModel> adicionar(
    LancamentoModel lancamento, {
    int? parcelas,
    Frequencia? repetir,
    String? chaveEnvio,
  }) async {
    final chave = chaveEnvio ?? novaChaveEnvio();
    final rota = lancamento.isReceita ? '/incomes' : '/expenses';
    final dados = await _comCategoriaAtualizada(
      lancamento,
      (categoryId) => ApiClient.post(
        rota,
        lancamento.toApiJson(
          categoryId: categoryId,
          parcelas: parcelas,
          repetir: repetir,
          chaveEnvio: chave,
        ),
      ),
    );

    final categoria = lancamento.categoria ?? (lancamento.isReceita ? null : 'Outros');
    // No cartão, a data e a situação vêm da fatura.
    DateTime? compraEm(Map m) => DateTime.tryParse('${m['compra_em']}');

    if (dados['parcelas'] is List) {
      final grupo = dados['parcela_grupo'].toString();
      final total = (dados['parcela_total'] as num).toInt();
      final criadas = [
        for (final p in dados['parcelas'] as List)
          LancamentoModel(
            id: p['id'].toString(),
            titulo: lancamento.titulo,
            valor: (p['amount'] as num).toDouble(),
            data: DateTime.parse(p['date'].toString()),
            tipo: lancamento.tipo,
            categoria: categoria,
            parcelado: true,
            pago: p['pago'] != 0,
            parcelaGrupo: grupo,
            parcelaNumero: (p['parcela_numero'] as num).toInt(),
            parcelaTotal: total,
            cartaoId: lancamento.cartaoId,
            cartaoNome: lancamento.cartaoNome,
            compraEm: compraEm(dados as Map),
          ),
      ];
      _incluirNoCache(criadas);
      ListasVivas.marcarNovos(criadas.map((l) => l.chave));
      await _atualizarResumo(criadas.map((l) => l.data));
      _notificar();
      return criadas.first;
    }

    if (dados['repeticoes'] is List) {
      final repeticoes = dados['repeticoes'] as List;
      final criadas = [
        for (final (i, r) in repeticoes.indexed)
          LancamentoModel(
            id: r['id'].toString(),
            titulo: lancamento.titulo,
            valor: (r['amount'] as num).toDouble(),
            data: DateTime.parse(r['date'].toString()),
            tipo: lancamento.tipo,
            categoria: categoria,
            pago: r['pago'] != 0,
            repete: repetir,
            recorrenciaId: dados['recorrencia_id'].toString(),
            recorrenciaOrdem: i,
            cartaoId: lancamento.cartaoId,
            cartaoNome: lancamento.cartaoNome,
            compraEm: compraEm(r as Map),
          ),
      ];
      _incluirNoCache(criadas);
      ListasVivas.marcarNovos(criadas.map((l) => l.chave));
      await _atualizarResumo(criadas.map((l) => l.data));
      _notificar();
      return criadas.first;
    }

    final criado = LancamentoModel(
      id: dados['id'].toString(),
      titulo: lancamento.titulo,
      valor: lancamento.valor,
      data: lancamento.noCartao ? DateTime.parse(dados['date'].toString()) : lancamento.data,
      tipo: lancamento.tipo,
      categoria: categoria,
      parcelado: lancamento.parcelado,
      pago: lancamento.noCartao ? dados['pago'] != 0 : lancamento.pago,
      cartaoId: lancamento.cartaoId,
      cartaoNome: lancamento.cartaoNome,
      compraEm: compraEm(dados as Map),
    );

    ListasVivas.marcarNovos([criado.chave]);
    _incluirNoCache([criado]);
    await _atualizarResumo([criado.data]);
    _notificar();
    return criado;
  }

  /// Um envio repetido devolve o que já estava gravado, e uma recarga pode tê-lo
  /// trazido antes: troca pela chave em vez de somar. O que está fora da janela
  /// só fica no aparelho se estiver em aberto.
  static void _incluirNoCache(List<LancamentoModel> novos) {
    final chaves = {for (final l in novos) l.chave};
    _tirarDoCache((l) => chaves.contains(l.chave));
    _lancamentos
      ..addAll(novos.where(_naJanela))
      ..sort((a, b) => b.data.compareTo(a.data));
    _abertosAntigos.addAll(novos.where((l) => !_naJanela(l) && !l.pago));
  }

  static void _tirarDoCache(bool Function(LancamentoModel) teste) {
    _lancamentos.removeWhere(teste);
    _abertosAntigos.removeWhere(teste);
  }

  /// O que está no cache pode não refletir o servidor (ex.: um envio sem
  /// resposta): a próxima [carregarSeDesatualizado] recarrega.
  static void marcarDesatualizado() => _carregadoEm = null;

  /// Atualiza o lançamento no backend (PUT /incomes/:id ou /expenses/:id)
  /// e substitui a versão antiga no cache local.
  ///
  /// O [lancamento] precisa manter o mesmo `id` e o mesmo `tipo` do
  /// registro original — só os demais campos são alterados.
  ///
  /// Com [alcance], numa parcela ou no que se repete, o que mudou vale também
  /// para os seguintes em aberto (e as repetições que ainda serão criadas) ou
  /// para todas as parcelas.
  ///
  /// Com [recarregar], busca de novo em vez de confiar no que foi enviado: no
  /// cartão, quem decide a situação é o servidor.
  static Future<void> editar(
    LancamentoModel lancamento, {
    Alcance alcance = Alcance.este,
    bool recarregar = false,
  }) async {
    if (lancamento.id.isEmpty) {
      throw ApiException('Lançamento sem id: não é possível editar.');
    }

    final rota = lancamento.isReceita
        ? '/incomes/${lancamento.id}'
        : '/expenses/${lancamento.id}';

    await _comCategoriaAtualizada(
      lancamento,
      (categoryId) => ApiClient.put(rota, {
        ...lancamento.toApiJson(categoryId: categoryId),
        if (alcance != Alcance.este) 'alcance': alcance.name,
      }),
    );

    final atualizado = LancamentoModel(
      id: lancamento.id,
      titulo: lancamento.titulo,
      valor: lancamento.valor,
      data: lancamento.data,
      tipo: lancamento.tipo,
      categoria: lancamento.categoria ?? (lancamento.isReceita ? null : 'Outros'),
      parcelado: lancamento.parcelado,
      pago: lancamento.pago,
      parcelaGrupo: lancamento.parcelaGrupo,
      parcelaNumero: lancamento.parcelaNumero,
      parcelaTotal: lancamento.parcelaTotal,
      antecipadaDe: lancamento.antecipadaDe,
      repete: lancamento.repete,
      recorrenciaId: lancamento.recorrenciaId,
      recorrenciaOrdem: lancamento.recorrenciaOrdem,
      cartaoId: lancamento.cartaoId,
      cartaoNome: lancamento.cartaoNome,
      compraEm: lancamento.compraEm,
    );

    // A data pode ter mudado: o lançamento entra, continua ou sai da janela.
    _incluirNoCache([atualizado]);
    if (recarregar || lancamento.noCartao || alcance != Alcance.este || _voltaAoVencimento(lancamento)) {
      return recarregarDepoisDeGravar();
    }
    await _atualizarResumo([atualizado.data]);
    _notificar();
  }

  /// Depois de uma mudança já gravada que mexe em vários lançamentos. Uma falha
  /// aqui não é falha da operação: a próxima troca de abas recarrega.
  static Future<void> recarregarDepoisDeGravar() async {
    try {
      await carregar(force: true);
    } catch (_) {
      marcarDesatualizado();
      _notificar();
    }
  }

  /// Marca como pago (ou recebido), ou volta para em aberto. Só a situação é
  /// enviada, então repetir ou editar em outro aparelho não perde nada.
  static Future<void> marcarPago(LancamentoModel lancamento, bool pago) async {
    final base = lancamento.isReceita ? '/incomes' : '/expenses';
    await ApiClient.put('$base/${lancamento.id}', {'pago': pago});
    final atualizado = lancamento.copiar(pago: pago);
    if (_voltaAoVencimento(atualizado)) return recarregarDepoisDeGravar();
    // Os de meses anteriores só ficam no aparelho enquanto estão em aberto.
    if (!_naJanela(lancamento)) {
      final estavaPago = !_abertosAntigos.any((l) => l.chave == lancamento.chave);
      if (estavaPago != pago) {
        _basePaga += pago ? _comSinal(lancamento) : -_comSinal(lancamento);
      }
    }
    final i = _lancamentos.indexWhere((l) => l.chave == lancamento.chave);
    // No mesmo lugar: a linha não pula de posição ao ser marcada.
    i >= 0 ? _lancamentos[i] = atualizado : _incluirNoCache([atualizado]);
    _notificar();
  }

  /// Remove o lançamento no backend e no cache local.
  static Future<void> remover(LancamentoModel lancamento) async {
    final rota = lancamento.isReceita
        ? '/incomes/${lancamento.id}'
        : '/expenses/${lancamento.id}';

    await ApiClient.delete(rota);

    _tirarDoCache((l) => l.chave == lancamento.chave);
    await _atualizarResumo(const []);
    _notificar();
  }

  /// Remove todas as parcelas do mesmo parcelamento de [lancamento].
  static Future<int> removerParcelamento(LancamentoModel lancamento) async {
    final grupo = lancamento.parcelaGrupo;
    if (grupo == null) {
      await remover(lancamento);
      return 1;
    }

    final base = lancamento.isReceita ? '/incomes' : '/expenses';
    final dados = await ApiClient.delete('$base/grupo/${Uri.encodeComponent(grupo)}');

    _tirarDoCache((l) => l.parcelaGrupo == grupo && l.tipo == lancamento.tipo);
    await _atualizarResumo(const []);
    _notificar();
    return (dados is Map && dados['removidas'] is num)
        ? (dados['removidas'] as num).toInt()
        : 0;
  }

  /// Uma parcela antecipada que volta para em aberto recupera, no servidor, o
  /// valor e o vencimento originais.
  static bool _voltaAoVencimento(LancamentoModel l) => l.antecipadaDe != null && !l.pago;

  /// Parcelas da mesma compra que dá para antecipar, da próxima para a última: as
  /// que ainda vão vencer ou, no cartão, as das faturas depois da atual.
  static List<LancamentoModel> parcelasAVencer(LancamentoModel l) {
    if (!l.isParcela) return [];
    var depoisDe = Relogio.hoje;
    if (l.noCartao) {
      final cartao = CartaoService.porId(l.cartaoId);
      if (cartao == null) return [];
      depoisDe = cartao.venceEm(cartao.faturaDe(Relogio.hoje));
    }
    return [
      for (final x in _lancamentos)
        if (x.parcelaGrupo == l.parcelaGrupo &&
            x.tipo == l.tipo &&
            !x.pago &&
            x.data.isAfter(depoisDe))
          x,
    ]..sort((a, b) => a.parcelaNumero!.compareTo(b.parcelaNumero!));
  }

  /// Paga hoje [parcelas] da mesma compra que ainda vão vencer, por [valor] no
  /// total. No cartão, traz para a fatura atual. Repetir depois de uma falha não paga de novo.
  static Future<void> antecipar(List<LancamentoModel> parcelas, double valor) =>
      _antecipacao('antecipar', parcelas, {'valor': valor});

  /// Devolve o valor e o vencimento originais, em aberto.
  static Future<void> desfazerAntecipacao(List<LancamentoModel> parcelas) =>
      _antecipacao('desfazer-antecipacao', parcelas, const {});

  static Future<void> _antecipacao(
      String acao, List<LancamentoModel> parcelas, Map<String, dynamic> corpo) async {
    final p = parcelas.first;
    final base = p.isReceita ? '/incomes' : '/expenses';
    await ApiClient.put('$base/grupo/${Uri.encodeComponent(p.parcelaGrupo!)}/$acao', {
      'ids': [for (final x in parcelas) int.parse(x.id)],
      ...corpo,
    });
    await recarregarDepoisDeGravar();
  }

  /// Os que saem junto com [l] quando ele e os próximos são excluídos.
  static bool saiComOsProximos(LancamentoModel x, LancamentoModel l) =>
      x.chave == l.chave ||
      (_mesmaRepeticao(x, l) &&
          !x.pago &&
          (x.recorrenciaOrdem ?? 0) > (l.recorrenciaOrdem ?? 0));

  static bool _mesmaRepeticao(LancamentoModel x, LancamentoModel l) =>
      l.recorrenciaId != null && x.recorrenciaId == l.recorrenciaId && x.tipo == l.tipo;

  /// Num lançamento que se repete, encerra a repetição e remove este e os
  /// próximos em aberto. Com [todos], remove também os anteriores.
  static Future<void> removerRepeticao(LancamentoModel l, {bool todos = false}) async {
    final base = l.isReceita ? '/incomes' : '/expenses';
    await ApiClient.delete('$base/${l.id}?alcance=${todos ? 'todos' : 'proximos'}');

    _tirarDoCache((x) => todos ? _mesmaRepeticao(x, l) : saiComOsProximos(x, l));
    LancamentoModel encerrar(LancamentoModel x) =>
        _mesmaRepeticao(x, l) ? x.copiar(semRepeticao: true) : x;
    _lancamentos = _lancamentos.map(encerrar).toList();
    _abertosAntigos = _abertosAntigos.map(encerrar).toList();
    await _atualizarResumo(const []);
    _notificar();
  }

  static void limpar() {
    _lancamentos = [];
    _abertosAntigos = [];
    _carregado = false;
    _carregadoEm = null;
    _totalReceitas = 0;
    _totalDespesas = 0;
    _basePaga = 0;
    _meses = [];
    falha.value = null;
    _notificar();
  }
}
