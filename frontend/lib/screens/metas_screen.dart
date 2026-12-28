import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../core/categorias.dart';
import '../core/chave_envio.dart';
import '../core/formatters.dart';
import '../core/movimento.dart';
import '../models/meta_model.dart';
import '../services/api_client.dart';
import '../services/meta_service.dart';
import '../widgets/aviso_falha.dart';
import '../widgets/carpa.dart';
import '../widgets/fin_controls.dart';
import '../widgets/fin_feedback.dart';
import '../widgets/fin_layout.dart';
import '../widgets/fin_movimento.dart';
import '../widgets/fin_surface.dart';
import '../widgets/meta_card.dart';

class MetasScreen extends StatefulWidget {
  const MetasScreen({super.key});

  @override
  State<MetasScreen> createState() => _MetasScreenState();
}

class _MetasScreenState extends State<MetasScreen> {
  bool _carregando = true;

  @override
  void initState() {
    super.initState();
    _carregarMetas();
  }

  Future<void> _carregarMetas() async {
    await recarregarComAviso(
      context,
      MetaService.carregar,
      temDados: () => MetaService.carregado,
    );
    if (mounted) setState(() => _carregando = false);
  }

  bool get _podeVoltar => ModalRoute.of(context)?.canPop ?? false;

  // ── Nova meta ────────────────────────────────────────────────

  Future<void> _abrirNovaMeta() async {
    final tituloController = TextEditingController();
    final valorMetaController = TextEditingController();
    final valorInicialController = TextEditingController();
    var icone = 'flag';
    final erroTitulo = FinErro(), erroValor = FinErro(), erroInicial = FinErro();
    var salvando = false, concluido = false;
    final envio = _Envio();

    final criada = await showFinSheet<bool>(
      context: context,
      builder: (ctx, setSheet) {
        final c = ctx.fin;

        Future<void> criar() async {
          final titulo = tituloController.text.trim();
          final valorMeta = Fmt.parseValor(valorMetaController.text);
          final textoInicial = valorInicialController.text.trim();
          final valorInicial = textoInicial.isEmpty ? 0.0 : Fmt.parseValor(textoInicial);

          if (titulo.isEmpty) {
            erroTitulo.mostrar('Informe o título da meta.');
            return;
          }
          if (valorMeta == null || valorMeta <= 0) {
            erroValor.mostrar('Informe um valor de meta válido.');
            return;
          }
          if (valorInicial == null) {
            erroInicial.mostrar('Informe um valor válido ou deixe em branco.');
            return;
          }

          setSheet(() => salvando = true);
          try {
            await MetaService.criar(
              titulo: titulo,
              valorMeta: valorMeta,
              valorInicial: valorInicial,
              icone: icone,
              chaveEnvio: envio.chave,
            );
            envio.incerto = false;
            if (!ctx.mounted) return;
            HapticFeedback.mediumImpact();
            setSheet(() => concluido = true);
            await Future<void>.delayed(Movimento.de(ctx, Movimento.verConfirmacao));
            if (ctx.mounted) Navigator.pop(ctx, true);
          } catch (e) {
            if (ctx.mounted) setSheet(() => salvando = false);
            _falhouAoSalvar(e, envio, 'Não foi possível criar a meta.');
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Nova meta',
              style: FinType.titleL.copyWith(color: c.text, shadows: FinFx.emboss(c)),
            ),
            const SizedBox(height: 16),
            FinField(
              label: 'Título',
              hint: 'Ex.: Viagem de férias',
              controller: tituloController,
              erro: erroTitulo,
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 16),
            FinField(
              label: 'Valor da meta',
              hint: 'R\$ 0,00',
              controller: valorMetaController,
              erro: erroValor,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: 16),
            FinField(
              label: 'Valor inicial (opcional)',
              hint: 'R\$ 0,00',
              controller: valorInicialController,
              erro: erroInicial,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: 16),
            Text('Ícone', style: FinType.titleS.copyWith(color: c.text)),
            const SizedBox(height: 16),
            Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                for (final (i, k) in MetaIcones.chaves.indexed)
                  EmSequencia(
                    indice: i,
                    child: _IconeOpcao(
                      chave: k,
                      selecionado: k == icone,
                      onTap: () => setSheet(() => icone = k),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            FinButton(
              label: 'Criar meta',
              height: 56,
              expand: true,
              loading: salvando,
              concluido: concluido,
              onPressed: criar,
            ),
          ],
        );
      },
    );

    _fechou(envio);
    if (criada == true && mounted) showFinSnack(context, 'Meta criada');
  }

  void _falhouAoSalvar(Object erro, _Envio envio, String padrao) {
    if (!mounted) return;
    showFinSnack(context, erro is ApiException ? erro.message : padrao, erro: true);
    envio.incerto = erro is ApiException && erro.podeTerGravado;
    if (envio.fechado && envio.incerto) _carregarMetas();
  }

  /// Se a pessoa desistiu sem saber se gravou, busca a lista de novo: sem ver
  /// a meta ou o aporte, ela faria tudo outra vez.
  void _fechou(_Envio envio) {
    envio.fechado = true;
    if (envio.incerto && mounted) _carregarMetas();
  }

  // ── Aporte ───────────────────────────────────────────────────

  Future<void> _abrirAporte(MetaModel meta) async {
    final valorController = TextEditingController();
    final erroValor = FinErro();
    var salvando = false;
    final envio = _Envio();

    final ok = await showFinDialog<bool>(
      context: context,
      titulo: meta.titulo,
      conteudo: (ctx, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Emblem.meta(meta.icone, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${Fmt.brl(meta.valorAtual)} de ${Fmt.brl(meta.valorMeta)}',
                  style: FinType.bodyM.copyWith(color: ctx.fin.textVar),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FinField(
            label: 'Valor do aporte',
            hint: 'R\$ 0,00',
            controller: valorController,
            erro: erroValor,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
        ],
      ),
      acoes: (ctx, setD) => [
        FinButton.text(
          label: 'Cancelar',
          onPressed: salvando ? null : () => Navigator.pop(ctx),
        ),
        FinButton.text(
          label: 'Confirmar',
          onPressed: salvando
              ? null
              : () async {
                  final valor = Fmt.parseValor(valorController.text);
                  if (valor == null || valor <= 0) {
                    erroValor.mostrar('Informe um valor válido.');
                    return;
                  }
                  setD(() => salvando = true);
                  try {
                    await MetaService.aportar(meta, valor, chaveEnvio: envio.chave);
                    envio.incerto = false;
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  } catch (e) {
                    if (ctx.mounted) setD(() => salvando = false);
                    _falhouAoSalvar(e, envio, 'Não foi possível registrar o aporte.');
                  }
                },
        ),
      ],
    );

    _fechou(envio);
    if (ok == true && mounted) showFinSnack(context, 'Aporte registrado');
  }

  // ── Excluir ──────────────────────────────────────────────────

  Future<void> _confirmarExclusao(MetaModel meta) async {
    final confirmar = await finConfirm(
      context,
      titulo: 'Excluir meta',
      mensagem: 'Deseja excluir a meta "${meta.titulo}"?',
      confirmar: 'Excluir',
    );
    if (!confirmar || !mounted) return;

    try {
      await ListasVivas.retirar(context, [meta.chave], () => MetaService.remover(meta.id));
      if (mounted) showFinSnack(context, 'Meta excluída');
    } catch (_) {
      if (mounted) showFinSnack(context, 'Não foi possível excluir a meta.', erro: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([MetaService.revisao, MetaService.falha]),
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final c = context.fin;
    final metas = MetaService.metas;
    final guardado = metas.fold<double>(0, (s, m) => s + m.valorAtual);
    final alvo = metas.fold<double>(0, (s, m) => s + m.valorMeta);
    final falha = MetaService.falha.value;
    final concluidas = metas.where((m) => m.concluida).length;

    return FinScaffold(
      safeBottom: false,
      floatingActionButton: FinFab(label: 'Nova meta', onTap: (_) => _abrirNovaMeta()),
      body: CarpaRefresh(
        onRefresh: _carregarMetas,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 110),
          children: [
            FinTopBar(title: 'Metas', lead: _podeVoltar ? Icons.arrow_back : null),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: _carregando && metas.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 60),
                      child: Center(child: CircularProgressIndicator(color: c.primary)),
                    )
                  : !MetaService.carregado && falha != null
                  ? AvisoFalha(falha: falha, tentarDeNovo: _carregarMetas)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FinGradCard(
                          tone: FinTone.primary,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Guardado nas metas',
                                style: FinType.bodyM.copyWith(
                                  color: const Color(0xffEEF4FF),
                                  shadows: FinFx.textOnColor(0.45),
                                ),
                              ),
                              const SizedBox(height: 4),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: ContaValor(
                                  valor: guardado,
                                  formato: Fmt.brl,
                                  style: FinType.displayS.copyWith(
                                    color: Colors.white,
                                    shadows: FinFx.textOnColor(0.3),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'de ${Fmt.brl(alvo)} · $concluidas de ${metas.length} '
                                '${concluidas == 1 ? 'concluída' : 'concluídas'}',
                                style: FinType.bodyS.copyWith(
                                  color: Colors.white.withValues(alpha: 0.85),
                                ),
                              ),
                              const SizedBox(height: 14),
                              _ProgressoGeral(valor: alvo <= 0 ? 0 : guardado / alvo),
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                        SectionHead(
                          title: 'Minhas metas',
                          trailing: metas.isEmpty
                              ? null
                              : Text(
                                  'Toque e segure para excluir',
                                  style: FinType.bodyS.copyWith(color: c.textVar),
                                ),
                        ),
                        const SizedBox(height: 16),
                        if (metas.isEmpty)
                          EmptyCard(
                            icon: Icons.flag,
                            texto: 'Nenhuma meta ainda.\nCrie sua primeira meta financeira!',
                            acao: FinButton.text(
                              label: 'Nova meta',
                              icon: Icons.add,
                              onPressed: _abrirNovaMeta,
                            ),
                          )
                        else
                          for (final meta in metas)
                            LinhaViva(
                              chave: meta.chave,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: MetaCard(
                                  meta: meta,
                                  onAporte: () => _abrirAporte(meta),
                                  onLongPress: () => _confirmarExclusao(meta),
                                ),
                              ),
                            ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Uma janela de criar meta ou aportar: a chave é a mesma em todas as tentativas.
class _Envio {
  final chave = novaChaveEnvio();

  /// A última tentativa falhou sem dizer se o servidor gravou.
  bool incerto = false;
  bool fechado = false;
}

/// Barra branca de progresso dentro do card azul.
class _ProgressoGeral extends StatelessWidget {
  final double valor;

  const _ProgressoGeral({required this.valor});

  @override
  Widget build(BuildContext context) {
    final f = valor.isNaN ? 0.0 : valor.clamp(0.0, 1.0);
    return Container(
      height: 12,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(6),
      ),
      alignment: Alignment.centerLeft,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: f),
        duration: Movimento.de(context, Movimento.barra),
        curve: Movimento.suave,
        builder: (_, v, child) => FractionallySizedBox(widthFactor: v, child: child),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.white, Color(0xffDCE8FF)],
            ),
            boxShadow: [
              BoxShadow(color: Colors.white.withValues(alpha: 0.6), blurRadius: 6),
            ],
          ),
        ),
      ),
    );
  }
}

class _IconeOpcao extends StatelessWidget {
  final String chave;
  final bool selecionado;
  final VoidCallback onTap;

  const _IconeOpcao({required this.chave, required this.selecionado, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final icon = MetaIcones.estilo(chave).icon;
    const r = BorderRadius.all(Radius.circular(18));
    return Semantics(
      button: true,
      selected: selecionado,
      child: Ligado(
        ligado: selecionado,
        builder: (context, t, _) => FinSurface.convex(
          width: 56,
          height: 56,
          depth: 4,
          borderRadius: r,
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CorCheia(t: t, raio: r),
              Center(
                child: Pulinho(
                  ativo: selecionado,
                  altura: 9,
                  child: Icon(
                    icon,
                    size: 24,
                    color: Color.lerp(context.fin.textVar, Colors.white, t),
                    shadows: t >= 0.5 ? FinFx.textOnColor(0.25) : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
