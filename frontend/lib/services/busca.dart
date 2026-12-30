import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/formatters.dart';
import '../core/relogio.dart';
import '../core/texto.dart';
import '../models/lancamento_model.dart';
import 'api_client.dart';
import 'consulta_lancamentos.dart';
import 'lancamento_service.dart';

/// Períodos prontos da busca e da exportação. Como no Histórico, vão até o fim
/// do mês atual.
enum Intervalo {
  tudo('Tudo'),
  mes('Este mês'),
  tresMeses('3 meses'),
  ano('Este ano'),
  datas('Datas');

  final String rotulo;

  const Intervalo(this.rotulo);

  /// Primeiro dia (`null` em [tudo] e [datas], que não têm um fixo).
  DateTime? get inicio {
    final mes = Relogio.inicioDoMes;
    return switch (this) {
      Intervalo.mes => mes,
      Intervalo.tresMeses => DateTime(mes.year, mes.month - 2),
      Intervalo.ano => DateTime(mes.year),
      _ => null,
    };
  }
}

/// O que procurar: texto e filtros, que se somam.
@immutable
class FiltroBusca {
  final String texto;
  final TipoLancamento? tipo;
  final Set<String> categorias;
  final double? min;
  final double? max;
  final Intervalo intervalo;

  /// Só com [Intervalo.datas]; qualquer uma pode faltar.
  final DateTime? de;
  final DateTime? ate;

  const FiltroBusca({
    this.texto = '',
    this.tipo,
    this.categorias = const {},
    this.min,
    this.max,
    this.intervalo = Intervalo.tudo,
    this.de,
    this.ate,
  });

  FiltroBusca copiar({
    String? texto,
    TipoLancamento? Function()? tipo,
    Set<String>? categorias,
    double? Function()? min,
    double? Function()? max,
    Intervalo? intervalo,
    DateTime? Function()? de,
    DateTime? Function()? ate,
  }) =>
      FiltroBusca(
        texto: texto ?? this.texto,
        tipo: tipo == null ? this.tipo : tipo(),
        categorias: categorias ?? this.categorias,
        min: min == null ? this.min : min(),
        max: max == null ? this.max : max(),
        intervalo: intervalo ?? this.intervalo,
        de: de == null ? this.de : de(),
        ate: ate == null ? this.ate : ate(),
      );

  List<String> get palavras => Texto.palavras(texto);

  bool get temFiltros =>
      tipo != null ||
      categorias.isNotEmpty ||
      min != null ||
      max != null ||
      (intervalo == Intervalo.datas ? de != null || ate != null : intervalo != Intervalo.tudo);

  bool get vazio => palavras.isEmpty && !temFiltros;

  DateTime? get inicio => intervalo == Intervalo.datas ? de : intervalo.inicio;

  /// Último dia escolhido (`null` se a pessoa não disse até quando).
  DateTime? get fim => switch (intervalo) {
        Intervalo.tudo => null,
        Intervalo.datas => ate,
        _ => Relogio.fimDoMes,
      };

  /// Parâmetros de GET /lancamentos, menos o tipo e as datas.
  List<String> get parametros => [
        if (palavras.isNotEmpty) 'q=${Uri.encodeQueryComponent(texto.trim())}',
        for (final c in categorias) 'categoria=${Uri.encodeQueryComponent(c)}',
        // Lançamentos sem categoria aparecem como "Outros" nos totais do app.
        if (categorias.contains('Outros')) 'categoria=Sem+categoria',
        if (min != null) 'min=${min!.toStringAsFixed(2)}',
        if (max != null) 'max=${max!.toStringAsFixed(2)}',
      ];

  /// "busca “mercado”" ou "busca com filtros", para o arquivo exportado.
  String get titulo =>
      palavras.isEmpty ? 'busca com filtros' : 'busca “${texto.trim()}”';
}

/// Estado da tela de busca. O resultado anterior fica na tela até o novo
/// chegar, para a lista não piscar a cada letra.
class Busca extends ChangeNotifier {
  static const _pausa = Duration(milliseconds: 300);

  FiltroBusca _filtro = const FiltroBusca();
  FiltroBusca _filtroNaTela = const FiltroBusca();
  ConsultaLancamentos? _lista;
  ConsultaLancamentos? _futuros;
  bool _verFuturos = false;
  bool _buscando = false;
  Timer? _espera;
  DateTime? _fimUsado;
  int _geracao = 0;
  bool _descartada = false;

  Busca() {
    LancamentoService.revisao.addListener(_acompanharMes);
  }

  FiltroBusca get filtro => _filtro;

  /// O filtro que deu o resultado que está na tela.
  FiltroBusca get filtroNaTela => _filtroNaTela;
  ConsultaLancamentos? get lista => _lista;

  /// Totais do que ainda vai vencer depois deste mês (`null` se não se aplica).
  ConsultaLancamentos? get futuros => (_futuros?.total ?? 0) > 0 ? _futuros : null;
  bool get verFuturos => _verFuturos;
  bool get buscando => _buscando;

  /// Há resultado do filtro atual, e não de uma tentativa anterior.
  bool get pronta => !_buscando && _lista != null && _lista!.erro == null;

  void mudar(FiltroBusca novo, {bool digitando = false}) {
    _filtro = novo;
    _verFuturos = false;
    _buscar(digitando ? _pausa : Duration.zero);
  }

  void alternarFuturos() {
    _verFuturos = !_verFuturos;
    _buscar(Duration.zero);
  }

  Future<void> tentarDeNovo() => _lista == null ? _executar() : _lista!.recarregar();

  void _buscar(Duration pausa) {
    _espera?.cancel();
    _geracao++;
    if (_filtro.vazio) {
      _trocar(null, null);
      _buscando = false;
      notifyListeners();
      return;
    }
    _buscando = true;
    notifyListeners();
    if (pausa == Duration.zero) {
      _executar();
    } else {
      _espera = Timer(pausa, _executar);
    }
  }

  Future<void> _executar() async {
    final geracao = ++_geracao;
    final f = _filtro;
    final fimDoMes = _fimUsado = Relogio.fimDoMes;
    final amanha = DateTime(fimDoMes.year, fimDoMes.month + 1);
    final aberto = f.fim == null;
    final lista = ConsultaLancamentos(
      tipo: f.tipo,
      de: f.inicio,
      ate: aberto && !_verFuturos ? fimDoMes : f.fim,
      filtro: f,
    );
    final futuros = !aberto
        ? null
        : ConsultaLancamentos(
            tipo: f.tipo,
            de: f.inicio != null && f.inicio!.isAfter(amanha) ? f.inicio : amanha,
            filtro: f,
            soTotais: true,
          );
    await Future.wait([lista.primeiraPagina, if (futuros != null) futuros.primeiraPagina]);
    if (_descartada || geracao != _geracao) {
      lista.dispose();
      futuros?.dispose();
      return;
    }
    _filtroNaTela = f;
    _buscando = false;
    _trocar(lista, futuros);
    notifyListeners();
  }

  void _trocar(ConsultaLancamentos? lista, ConsultaLancamentos? futuros) {
    _lista?.dispose();
    _futuros?.dispose();
    _lista = lista?..addListener(notifyListeners);
    _futuros = futuros?..addListener(notifyListeners);
  }

  /// O mês virou com o app aberto: "este mês" agora é outro.
  void _acompanharMes() {
    if (_lista != null && _fimUsado != Relogio.fimDoMes) _executar();
  }

  /// Guarda o texto entre as buscas recentes, se ele achou alguma coisa. Depois
  /// de sair da conta não: a tela pode fechar só então.
  void lembrar() {
    if (!ApiClient.temToken) return;
    final texto = _filtro.texto.trim();
    if (pronta && texto.length > 2 && _lista!.total > 0) BuscasRecentes.guardar(texto);
  }

  @override
  void dispose() {
    lembrar();
    _descartada = true;
    _espera?.cancel();
    LancamentoService.revisao.removeListener(_acompanharMes);
    _trocar(null, null);
    super.dispose();
  }
}

/// Últimas buscas, guardadas só neste aparelho e apagadas ao sair da conta.
class BuscasRecentes {
  BuscasRecentes._();

  static const _chave = 'buscas_recentes';
  static const maximo = 5;
  static final ValueNotifier<List<String>> lista = ValueNotifier(const []);

  static Future<void> carregar() async {
    final prefs = await SharedPreferences.getInstance();
    lista.value = prefs.getStringList(_chave) ?? const [];
  }

  static bool _iguais(String a, String b) => Texto.simplificar(a) == Texto.simplificar(b);

  static Future<void> guardar(String texto) => _gravar(
      [texto, ...lista.value.where((t) => !_iguais(t, texto))].take(maximo).toList());

  static Future<void> remover(String texto) =>
      _gravar(lista.value.where((t) => t != texto).toList());

  static Future<void> _gravar(List<String> nova) async {
    lista.value = nova;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_chave, nova);
  }

  static Future<void> limpar() async {
    lista.value = const [];
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_chave);
  }
}

/// "Desde 01/10/2026", "Até 15/12/2026" ou "01/10/2026 a 15/12/2026"
/// (`null` sem nenhuma das duas).
String? rotuloDatas(DateTime? de, DateTime? ate) => switch ((de, ate)) {
      (null, null) => null,
      (final d?, null) => 'Desde ${Fmt.dataCurta(d)}',
      (null, final a?) => 'Até ${Fmt.dataCurta(a)}',
      (final d?, final a?) =>
        d == a ? Fmt.dataCurta(d) : '${Fmt.dataCurta(d)} a ${Fmt.dataCurta(a)}',
    };
