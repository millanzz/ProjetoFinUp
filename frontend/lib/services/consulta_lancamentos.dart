import 'package:flutter/foundation.dart';

import '../core/formatters.dart';
import '../models/lancamento_model.dart';
import 'api_client.dart';
import 'busca.dart';
import 'lancamento_service.dart';

/// Consulta paginada de lançamentos de um período que NÃO está no cache local
/// (ver [LancamentoService]): Histórico "3 meses", "6 meses" e "Tudo", meses
/// anteriores em Entradas/Despesas, busca e exportação.
///
/// Baixa uma página por vez (GET /lancamentos). Os totais, a quantidade e a
/// soma por categoria são do período INTEIRO e vêm calculados pela API, então
/// o resumo aparece certo já com a primeira página. A tela chama
/// [carregarMais] quando o fim da lista aparece.
///
/// Quando um lançamento é incluído, editado ou excluído
/// ([LancamentoService.revisao] muda), recarrega a mesma quantidade de itens
/// que já estava na tela.
class ConsultaLancamentos extends ChangeNotifier {
  static const tamanhoPagina = 100;

  /// Só receitas, só despesas, ou `null` para as duas.
  final TipoLancamento? tipo;

  /// Primeiro dia do período (`null` = desde o início).
  final DateTime? de;

  /// Último dia do período, inclusive (`null` = sem limite).
  final DateTime? ate;

  /// Texto, categorias e valores procurados. O tipo e as datas são os daqui.
  final FiltroBusca? filtro;

  /// Só a quantidade e as somas, sem baixar os itens.
  final bool soTotais;

  ConsultaLancamentos({this.tipo, this.de, this.ate, this.filtro, this.soTotais = false}) {
    LancamentoService.revisao.addListener(_recarregar);
    primeiraPagina = _buscar(0, _quantos);
  }

  /// Completa quando a primeira página (e os totais) chegam.
  late final Future<void> primeiraPagina;

  final List<LancamentoModel> _itens = [];
  int? _proximo;
  bool _carregando = false;
  bool _descartada = false;
  int _geracao = 0;

  /// Itens já baixados, do mais recente para o mais antigo.
  List<LancamentoModel> get itens => List.unmodifiable(_itens);

  /// Quantidade de lançamentos do período inteiro.
  int total = 0;
  double receitas = 0;
  double despesas = 0;

  /// Quanto de [receitas] e [despesas] ainda está em aberto.
  double receitasAbertas = 0;
  double despesasAbertas = 0;

  /// Soma por categoria do período inteiro (receitas e despesas separadas).
  Map<String, double> categoriasReceita = const {};
  Map<String, double> categoriasDespesa = const {};

  /// Entradas menos saídas de cada mês ("2026-12") do período; só na busca.
  Map<String, double> saldoPorMes = const {};

  /// A primeira resposta ainda não chegou.
  bool pronta = false;
  ApiException? erro;

  bool get temMais => _proximo != null;
  bool get carregando => _carregando;

  String _rota(int offset, int limit) {
    final q = <String>[
      'limit=$limit',
      'offset=$offset',
      if (tipo != null) 'tipo=${tipo == TipoLancamento.receita ? 'receita' : 'despesa'}',
      if (de != null) 'from=${LancamentoService.dia(de!)}',
      if (ate != null) 'to=${LancamentoService.dia(ate!)}',
      if (filtro != null) ...[...filtro!.parametros, if (!soTotais) 'por_mes=1'],
    ];
    return '/lancamentos?${q.join('&')}';
  }

  Future<void> _buscar(int offset, int limit) async {
    final geracao = _geracao;
    _carregando = true;
    if (!_descartada) notifyListeners();
    try {
      final r = await ApiClient.get(_rota(offset, limit)) as Map;
      if (_descartada || geracao != _geracao) return;
      if (offset == 0) {
        _itens.clear();
        total = (r['total'] as num).toInt();
        receitas = Fmt.centavos((r['receitas'] as num).toDouble());
        despesas = Fmt.centavos((r['despesas'] as num).toDouble());
        receitasAbertas = (r['receitas_abertas'] as num).toDouble();
        despesasAbertas = (r['despesas_abertas'] as num).toDouble();
        final rec = <String, double>{}, des = <String, double>{};
        for (final c in (r['categorias'] as List? ?? const [])) {
          final nome = c['categoria'] == 'Sem categoria' ? 'Outros' : c['categoria'].toString();
          final alvo = c['tipo'] == 'receita' ? rec : des;
          alvo[nome] = (alvo[nome] ?? 0) + (c['total'] as num).toDouble();
        }
        categoriasReceita = rec;
        categoriasDespesa = des;
        saldoPorMes = {
          for (final m in (r['meses'] as List? ?? const []))
            m['mes'].toString():
                Fmt.centavos((m['receitas'] as num).toDouble() - (m['despesas'] as num).toDouble()),
        };
      }
      _itens.addAll((r['itens'] as List).map((m) => LancamentoService.doExtrato(m as Map)));
      _proximo = (r['proximo_offset'] as num?)?.toInt();
      erro = null;
      pronta = true;
    } on ApiException catch (e) {
      if (_descartada || geracao != _geracao) return;
      erro = e;
      pronta = true;
    } finally {
      if (geracao == _geracao) _carregando = false;
      if (!_descartada) notifyListeners();
    }
  }

  /// Busca a próxima página (não faz nada se já está buscando ou acabou).
  Future<void> carregarMais() async {
    if (_carregando || _proximo == null) return;
    await _buscar(_proximo!, tamanhoPagina);
  }

  /// Todos os lançamentos do período, inclusive os que ainda não estão na tela.
  /// Lança [ApiException] se a rede falhar: um arquivo pela metade enganaria.
  Future<List<LancamentoModel>> baixarTodos() async {
    for (var tentativa = 1;; tentativa++) {
      final todos = <String, LancamentoModel>{};
      int? offset = 0;
      var esperados = 0;
      while (offset != null) {
        final r = await ApiClient.get(_rota(offset, _maximo)) as Map;
        for (final m in r['itens'] as List) {
          final l = LancamentoService.doExtrato(m as Map);
          todos[l.chave] = l;
        }
        esperados = (r['total'] as num).toInt();
        offset = (r['proximo_offset'] as num?)?.toInt();
      }
      // Algo mudou no servidor entre uma página e outra: começa de novo.
      if (todos.length == esperados) return todos.values.toList();
      if (tentativa == 3) {
        throw ApiException('Os lançamentos mudaram durante a exportação. Tente de novo.');
      }
    }
  }

  static const _maximo = 1000;

  /// Quantos itens buscar para manter os que já estavam na tela.
  int get _quantos => soTotais ? 0 : _itens.length.clamp(tamanhoPagina, _maximo);

  /// Começa de novo mantendo quantos itens já estavam na tela.
  void _recarregar() {
    _geracao++;
    _buscar(0, _quantos);
  }

  /// Puxar a lista para baixo.
  Future<void> recarregar() {
    _geracao++;
    return _buscar(0, _quantos);
  }

  /// Como [recarregar], mas lança o erro se a busca falhar.
  Future<void> recarregarOuFalhar() async {
    await recarregar();
    if (erro != null) throw erro!;
  }

  @override
  void dispose() {
    _descartada = true;
    LancamentoService.revisao.removeListener(_recarregar);
    super.dispose();
  }
}
