import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/formatters.dart';
import '../core/relogio.dart';
import '../models/lancamento_model.dart';
import 'auth_service.dart';
import 'lancamento_service.dart';
import 'notificador.dart';

/// Um aviso a mostrar: reúne todas as contas que vencem no mesmo dia.
class Lembrete {
  final int id;
  final DateTime quando;
  final String titulo;
  final String texto;

  /// Quando o aviso antecipado some da tela (chega o do próprio dia).
  final Duration? validade;

  const Lembrete(this.id, this.quando, this.titulo, this.texto, {this.validade});

  @override
  String toString() => '$id|$quando|$titulo|$texto';
}

class LembreteConfig {
  final bool ativo;

  /// Avisa no dia do vencimento e, se maior que zero, também estes dias antes.
  final int antecedencia;
  final int hora;

  const LembreteConfig({this.ativo = false, this.antecedencia = 1, this.hora = 9});

  LembreteConfig com({bool? ativo, int? antecedencia, int? hora}) => LembreteConfig(
        ativo: ativo ?? this.ativo,
        antecedencia: antecedencia ?? this.antecedencia,
        hora: hora ?? this.hora,
      );
}

/// Lembretes das contas a pagar em aberto.
///
/// Ficam agendados no aparelho, então chegam com o app fechado e sem internet.
/// São refeitos sempre que os lançamentos mudam ([LancamentoService.revisao]):
/// uma conta paga ou excluída deixa de avisar.
class LembreteService {
  LembreteService._();

  static const antecedencias = [0, 1, 3];
  static const horas = [8, 9, 12, 18, 20];

  /// O iOS guarda no máximo 64 notificações agendadas por app.
  static const maximo = 60;

  static const _kAtivo = 'lembrete_ativo';
  static const _kAntecedencia = 'lembrete_antecedencia';
  static const _kHora = 'lembrete_hora';

  static Notificador notificador = Notificador();

  static final config = ValueNotifier(const LembreteConfig());

  /// Ligado no app, mas com as notificações bloqueadas no aparelho.
  static final bloqueado = ValueNotifier(false);

  static bool get suportado => notificador.suportado;

  static String? _agendados;
  static Future<void>? _emCurso;
  static bool _mudou = false;

  /// Lê a configuração e passa a acompanhar os lançamentos.
  static Future<void> iniciar() async {
    if (!suportado) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      config.value = LembreteConfig(
        ativo: prefs.getBool(_kAtivo) ?? false,
        antecedencia: prefs.getInt(_kAntecedencia) ?? 1,
        hora: prefs.getInt(_kHora) ?? 9,
      );
    } catch (_) {}
    LancamentoService.revisao
      ..removeListener(sincronizar)
      ..addListener(sincronizar);
  }

  /// Liga os lembretes, pedindo a permissão do aparelho se faltar.
  /// Devolve false se a pessoa não permitir.
  static Future<bool> ativar() async {
    if (!await notificador.pedirPermissao()) return false;
    await _definir(config.value.com(ativo: true));
    return true;
  }

  static Future<void> desativar() => _definir(config.value.com(ativo: false));

  static Future<void> definirAntecedencia(int dias) =>
      _definir(config.value.com(antecedencia: dias));

  static Future<void> definirHora(int hora) => _definir(config.value.com(hora: hora));

  static Future<void> _definir(LembreteConfig nova) async {
    final eraAtivo = config.value.ativo;
    config.value = nova;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kAtivo, nova.ativo);
    await prefs.setInt(_kAntecedencia, nova.antecedencia);
    await prefs.setInt(_kHora, nova.hora);
    if (eraAtivo && !nova.ativo) {
      bloqueado.value = false;
      _agendados = null;
      await _emCurso;
      await notificador.reagendar(const []);
    } else {
      await sincronizar();
    }
  }

  /// Refaz os agendamentos se algo mudou. Chamadas durante um agendamento
  /// viram uma só, no fim dele.
  static Future<void> sincronizar() {
    if (!config.value.ativo) return Future.value();
    _mudou = true;
    return _emCurso ??= _agendar().whenComplete(() => _emCurso = null);
  }

  static Future<void> _agendar() async {
    while (_mudou && config.value.ativo) {
      _mudou = false;
      try {
        // Saiu da conta: nada dela pode continuar avisando.
        final saiu = !AuthService.isLogged();
        final permitido = await notificador.permitido();
        bloqueado.value = !permitido;
        if (!permitido && !saiu) {
          _agendados = null;
          continue;
        }
        // Abriu sem conexão: vale o que já estava agendado.
        if (!saiu && !LancamentoService.carregado) continue;
        final c = config.value;
        final plano = saiu
            ? const <Lembrete>[]
            : planejar(
                LancamentoModel.juntarFaturas(LancamentoService.getDespesas()),
                antecedencia: c.antecedencia,
                hora: c.hora,
                agora: Relogio.agora(),
              );
        final resumo = plano.join('\n');
        if (resumo == _agendados) continue;
        _agendados = null;
        await notificador.reagendar(plano);
        _agendados = resumo;
      } catch (e) {
        debugPrint('Lembretes: não foi possível agendar ($e)');
      }
    }
  }

  /// Avisos futuros das [contas] em aberto (cada fatura de cartão é uma conta só), do mais próximo ao mais distante.
  static List<Lembrete> planejar(
    Iterable<LancamentoModel> contas, {
    required int antecedencia,
    required int hora,
    required DateTime agora,
  }) {
    final porDia = <DateTime, List<LancamentoModel>>{};
    for (final l in contas) {
      if (!l.isReceita && !l.pago) porDia.putIfAbsent(l.data, () => []).add(l);
    }

    final avisos = <Lembrete>[
      for (final MapEntry(key: dia, value: doDia) in porDia.entries)
        for (final antes in {0, antecedencia})
          Lembrete(
            DateTime.utc(dia.year, dia.month, dia.day).millisecondsSinceEpoch ~/
                    Duration.millisecondsPerDay * 10 +
                antes,
            DateTime(dia.year, dia.month, dia.day - antes, hora),
            _titulo(doDia.length, antes, dia),
            _texto(doDia),
            validade: antes > 0 ? Duration(days: antes) : null,
          ),
    ]
      ..removeWhere((a) => !a.quando.isAfter(agora))
      ..sort((a, b) => a.quando.compareTo(b.quando));
    return avisos.sublist(0, min(maximo, avisos.length));
  }

  /// Com a data, para continuar certo se for lido só no dia seguinte.
  static String _titulo(int n, int antes, DateTime dia) {
    final data = Fmt.dataCurta(dia).substring(0, 5);
    final quando = switch (antes) {
      0 => 'hoje, $data',
      1 => 'amanhã, $data',
      _ => 'em $antes dias, $data',
    };
    return n == 1 ? 'Conta vence $quando' : '$n contas vencem $quando';
  }

  static String _texto(List<LancamentoModel> contas) {
    final ordem = [...contas]..sort((a, b) => b.valor.compareTo(a.valor));
    final total = Fmt.brl(ordem.fold(0, (s, l) => s + l.valor));
    if (ordem.length == 1) return '${ordem.first.titulo} · $total';
    final nomes = ordem.length == 2
        ? '${ordem[0].titulo} e ${ordem[1].titulo}'
        : '${ordem[0].titulo}, ${ordem[1].titulo} e mais ${ordem.length - 2}';
    return '$nomes · $total no total';
  }
}
