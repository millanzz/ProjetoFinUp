import 'package:flutter/material.dart';

import '../core/app_routes.dart';
import '../core/app_theme.dart';
import '../core/categorias.dart';
import '../core/theme_controller.dart';
import '../core/transicoes.dart';
import '../services/api_client.dart';
import '../services/atalho_service.dart';
import '../services/auth_service.dart';
import '../services/lembrete_service.dart';
import '../widgets/fin_controls.dart';
import '../widgets/fin_feedback.dart';
import '../widgets/fin_layout.dart';
import '../widgets/fin_movimento.dart';
import '../widgets/fin_surface.dart';

/// Perfil — aberto pelo avatar da Início.
class PerfilScreen extends StatefulWidget {
  const PerfilScreen({super.key});

  @override
  State<PerfilScreen> createState() => _PerfilScreenState();
}

class _PerfilScreenState extends State<PerfilScreen> {
  // ── Editar perfil ────────────────────────────────────────────

  Future<void> _abrirEditarPerfil() async {
    final nomeController = TextEditingController(text: AuthService.nome);
    final emailController = TextEditingController(text: AuthService.email);
    var salvando = false;

    final ok = await showFinDialog<bool>(
      context: context,
      titulo: 'Editar perfil',
      conteudo: (ctx, _) => Column(
        children: [
          FinField(
            label: 'Nome',
            controller: nomeController,
            icon: Icons.person,
            textCapitalization: TextCapitalization.words,
          ),
          const SizedBox(height: 14),
          FinField(
            label: 'E-mail',
            controller: emailController,
            icon: Icons.mail,
            keyboardType: TextInputType.emailAddress,
          ),
        ],
      ),
      acoes: (ctx, setD) => [
        FinButton.text(
          label: 'Cancelar',
          onPressed: salvando ? null : () => Navigator.pop(ctx),
        ),
        FinButton.text(
          label: 'Salvar',
          onPressed: salvando
              ? null
              : () async {
                  final nome = nomeController.text.trim();
                  final email = emailController.text.trim();
                  if (nome.isEmpty || email.isEmpty) {
                    showFinSnack(context, 'Preencha nome e e-mail.', erro: true);
                    return;
                  }
                  setD(() => salvando = true);
                  try {
                    await AuthService.atualizarPerfil(nome: nome, email: email);
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  } on ApiException catch (e) {
                    setD(() => salvando = false);
                    if (mounted) showFinSnack(context, e.message, erro: true);
                  } catch (_) {
                    setD(() => salvando = false);
                    if (mounted) showFinSnack(context, 'Não foi possível atualizar o perfil.', erro: true);
                  }
                },
        ),
      ],
    );
    if (ok == true && mounted) showFinSnack(context, 'Perfil atualizado');
  }

  // ── Alterar senha ────────────────────────────────────────────

  Future<void> _abrirAlterarSenha() async {
    final atualController = TextEditingController();
    final novaController = TextEditingController();
    final erroAtual = FinErro(), erroNova = FinErro();
    var salvando = false;

    final ok = await showFinDialog<bool>(
      context: context,
      titulo: 'Alterar senha',
      conteudo: (ctx, _) => Column(
        children: [
          FinField(
            label: 'Senha atual',
            controller: atualController,
            erro: erroAtual,
            icon: Icons.lock,
            obscure: true,
          ),
          const SizedBox(height: 14),
          FinField(
            label: 'Nova senha',
            controller: novaController,
            erro: erroNova,
            icon: Icons.lock,
            obscure: true,
            helper: 'Mínimo de 6 caracteres',
          ),
        ],
      ),
      acoes: (ctx, setD) => [
        FinButton.text(
          label: 'Cancelar',
          onPressed: salvando ? null : () => Navigator.pop(ctx),
        ),
        FinButton.text(
          label: 'Salvar',
          onPressed: salvando
              ? null
              : () async {
                  final atual = atualController.text;
                  final nova = novaController.text;
                  if (atual.isEmpty || nova.isEmpty) {
                    if (atual.isEmpty) erroAtual.mostrar('Informe a senha atual.');
                    if (nova.isEmpty) erroNova.mostrar('Informe a nova senha.');
                    return;
                  }
                  if (nova.length < 6) {
                    erroNova.mostrar('A nova senha deve ter pelo menos 6 caracteres.');
                    return;
                  }
                  setD(() => salvando = true);
                  try {
                    await AuthService.alterarSenha(senhaAtual: atual, novaSenha: nova);
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  } on ApiException catch (e) {
                    setD(() => salvando = false);
                    if (mounted) showFinSnack(context, e.message, erro: true);
                  } catch (_) {
                    setD(() => salvando = false);
                    if (mounted) showFinSnack(context, 'Não foi possível alterar a senha.', erro: true);
                  }
                },
        ),
      ],
    );
    if (ok == true && mounted) showFinSnack(context, 'Senha alterada');
  }

  Future<void> _adicionarWidget() async {
    if (await AtalhoService.fixar() || !mounted) return;
    showFinSnack(context, 'Segure um espaço vazio da tela inicial e escolha Widgets.');
  }

  // ── Lembretes ────────────────────────────────────────────────

  Future<void> _alternarLembretes(bool ligar) async {
    try {
      if (!ligar) return await LembreteService.desativar();
      if (await LembreteService.ativar() || !mounted) return;
      showFinSnack(
        context,
        'As notificações do FinUp estão bloqueadas no aparelho.',
        erro: true,
        acao: 'Permitir',
        onAcao: _abrirPermissao,
      );
    } catch (_) {
      if (mounted) showFinSnack(context, 'Não foi possível alterar os lembretes.', erro: true);
    }
  }

  Future<void> _abrirPermissao() async {
    try {
      await LembreteService.notificador.abrirConfiguracoes();
    } catch (_) {
      if (mounted) {
        showFinSnack(context, 'Abra as configurações do aparelho e permita as notificações do FinUp.', erro: true);
      }
    }
  }

  static String _textoAntecedencia(int dias) => switch (dias) {
        0 => 'No dia do vencimento',
        1 => '1 dia antes e no dia',
        _ => '$dias dias antes e no dia',
      };

  static String _textoHora(int h) => '${h.toString().padLeft(2, '0')}:00';

  /// Folha para escolher uma das [opcoes].
  Future<void> _escolher(
    String titulo,
    List<int> opcoes,
    int atual,
    String Function(int) texto,
    Future<void> Function(int) definir,
  ) async {
    final escolha = await showFinSheet<int>(
      context: context,
      builder: (ctx, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(titulo, style: FinType.titleM.copyWith(color: ctx.fin.text)),
          const SizedBox(height: 12),
          for (final o in opcoes)
            SheetAction(
              icon: o == atual ? Icons.radio_button_checked : Icons.radio_button_off,
              label: texto(o),
              onTap: () => Navigator.pop(ctx, o),
            ),
        ],
      ),
    );
    if (escolha != null) await definir(escolha);
  }

  List<Widget> _lembretes(FinColors c) {
    final l = LembreteService.config.value;
    final bloqueado = l.ativo && LembreteService.bloqueado.value;
    return [
      _titulo(c, 'Lembretes'),
      ListCard(
        inset: 68,
        rows: [
          _Opcao(
            estilo: const EmblemaStyle(
                Icons.notifications, Color(0xffFFC98A), Color(0xffE0872F)),
            titulo: 'Lembrar de contas a pagar',
            subtitulo: bloqueado
                ? 'Bloqueado no aparelho. Toque para permitir.'
                : (l.ativo ? 'Ativado' : 'Desativado'),
            onTap: bloqueado ? _abrirPermissao : () => _alternarLembretes(!l.ativo),
            trailing: FinSwitch(value: l.ativo, onChanged: _alternarLembretes),
          ),
          if (l.ativo) ...[
            _Opcao(
              estilo: const EmblemaStyle(
                  Icons.event, Color(0xff8DB7FF), Color(0xff2F66E0)),
              titulo: 'Quando avisar',
              subtitulo: _textoAntecedencia(l.antecedencia),
              onTap: () => _escolher('Quando avisar', LembreteService.antecedencias,
                  l.antecedencia, _textoAntecedencia, LembreteService.definirAntecedencia),
            ),
            _Opcao(
              estilo: const EmblemaStyle(
                  Icons.schedule, Color(0xffC6A2FF), Color(0xff7B4FE0)),
              titulo: 'Horário',
              subtitulo: 'Por volta das ${_textoHora(l.hora)}',
              onTap: () => _escolher('Horário', LembreteService.horas, l.hora,
                  _textoHora, LembreteService.definirHora),
            ),
          ],
        ],
      ),
      const SizedBox(height: 22),
    ];
  }

  // ── Sobre ────────────────────────────────────────────────────

  void _abrirSobre() {
    showFinDialog<void>(
      context: context,
      titulo: 'Sobre o FinUp',
      conteudo: (ctx, _) => Text(
        'Sistema de Gestão Financeira\nVersão 1.0\n\n'
        'Projeto de extensão do curso de Análise e Desenvolvimento de Sistemas.\n\n'
        'Desenvolvido com Flutter, Node.js, Express e SQLite.',
        style: FinType.bodyM.copyWith(color: ctx.fin.textVar),
      ),
      acoes: (ctx, _) => [
        FinButton.text(label: 'Fechar', onPressed: () => Navigator.pop(ctx)),
      ],
    );
  }

  // ── Sair ─────────────────────────────────────────────────────

  // ── Excluir conta (LGPD; exigida pelas lojas de aplicativos) ───────

  Future<void> _abrirExcluirConta() async {
    final senhaController = TextEditingController();
    final erroSenha = FinErro();
    var excluindo = false;

    final ok = await showFinDialog<bool>(
      context: context,
      titulo: 'Excluir conta',
      conteudo: (ctx, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Sua conta e TODOS os seus dados (lançamentos, categorias e metas) '
            'serão apagados para sempre. Esta ação não pode ser desfeita.',
            style: FinType.bodyM.copyWith(color: ctx.fin.textVar),
          ),
          const SizedBox(height: 14),
          FinField(
            label: 'Senha atual',
            controller: senhaController,
            erro: erroSenha,
            icon: Icons.lock,
            obscure: true,
          ),
        ],
      ),
      acoes: (ctx, setD) => [
        FinButton.text(
          label: 'Cancelar',
          onPressed: excluindo ? null : () => Navigator.pop(ctx),
        ),
        FinButton.text(
          label: 'Excluir',
          danger: true,
          onPressed: excluindo
              ? null
              : () async {
                  if (senhaController.text.isEmpty) {
                    erroSenha.mostrar('Informe sua senha para confirmar.');
                    return;
                  }
                  setD(() => excluindo = true);
                  try {
                    await AuthService.excluirConta(senhaController.text);
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  } on ApiException catch (e) {
                    setD(() => excluindo = false);
                    if (mounted) showFinSnack(context, e.message, erro: true);
                  } catch (_) {
                    setD(() => excluindo = false);
                    if (mounted) showFinSnack(context, 'Não foi possível excluir a conta.', erro: true);
                  }
                },
        ),
      ],
    );
    if (ok != true || !mounted) return;
    showFinSnack(context, 'Conta excluída');
    Navigator.pushNamedAndRemoveUntil(context, AppRoutes.login, (route) => false);
  }

  Future<void> _confirmarSaida() async {
    final sair = await finConfirm(
      context,
      titulo: 'Sair da conta',
      mensagem: 'Tem certeza que deseja sair?',
      confirmar: 'Sair',
    );
    if (!sair || !mounted) return;
    await AuthService.logout();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, AppRoutes.login, (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fin;

    return FinScaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([
          AuthService.usuarioRevisao,
          ThemeController.mode,
          LembreteService.config,
          LembreteService.bloqueado,
        ]),
        builder: (context, _) {
          final escuro = ThemeController.mode.value == ThemeMode.system
              ? MediaQuery.platformBrightnessOf(context) == Brightness.dark
              : ThemeController.mode.value == ThemeMode.dark;

          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              const FinTopBar(title: 'Perfil', lead: Icons.arrow_back),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
                child: Column(
                  children: [
                    Hero(
                      tag: FinAvatar.heroi,
                      createRectTween: (de, ate) => RetanguloComMola(begin: de, end: ate),
                      // No caminho, o avatar grande só muda de escala.
                      flightShuttleBuilder: (_, __, ___, ____, _____) => Material(
                        type: MaterialType.transparency,
                        child: FittedBox(
                          child: FinAvatar(iniciais: AuthService.iniciais, size: 96),
                        ),
                      ),
                      child: FinAvatar(iniciais: AuthService.iniciais, size: 96),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      AuthService.nome,
                      textAlign: TextAlign.center,
                      style: FinType.titleL.copyWith(color: c.text, shadows: FinFx.emboss(c)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      AuthService.email,
                      textAlign: TextAlign.center,
                      style: FinType.bodyM.copyWith(color: c.textVar),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _titulo(c, 'Conta'),
                    ListCard(
                      inset: 68,
                      rows: [
                        _Opcao(
                          estilo: const EmblemaStyle(
                              Icons.edit, Color(0xff8DB7FF), Color(0xff2F66E0)),
                          titulo: 'Editar perfil',
                          subtitulo: 'Nome e e-mail',
                          onTap: _abrirEditarPerfil,
                        ),
                        _Opcao(
                          estilo: const EmblemaStyle(
                              Icons.lock, Color(0xffC6A2FF), Color(0xff7B4FE0)),
                          titulo: 'Alterar senha',
                          subtitulo: 'Senha de acesso',
                          onTap: _abrirAlterarSenha,
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    _titulo(c, 'Lançamentos'),
                    ListCard(
                      inset: 68,
                      rows: [
                        _Opcao(
                          estilo: Categorias.estilo('Cartão'),
                          titulo: 'Cartões',
                          subtitulo: 'Faturas, dias e limite',
                          onTap: () => Navigator.pushNamed(context, AppRoutes.cartoes),
                        ),
                        _Opcao(
                          estilo: const EmblemaStyle(
                              Icons.event_repeat, Color(0xff7FE0B8), Color(0xff1F9A6C)),
                          titulo: 'Contas que se repetem',
                          subtitulo: 'Ver, pausar ou encerrar',
                          onTap: () => Navigator.pushNamed(context, AppRoutes.repeticoes),
                        ),
                        if (AtalhoService.podeFixar.value)
                          _Opcao(
                            estilo: const EmblemaStyle(
                                Icons.widgets, Color(0xff8DB7FF), Color(0xff2F66E0)),
                            titulo: 'Widget na tela inicial',
                            subtitulo: 'Despesa ou receita em um toque',
                            onTap: _adicionarWidget,
                          ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    if (LembreteService.suportado) ..._lembretes(c),
                    _titulo(c, 'Aparência'),
                    ListCard(
                      inset: 68,
                      rows: [
                        _Opcao(
                          estilo: const EmblemaStyle(
                              Icons.dark_mode, Color(0xff9AA6FF), Color(0xff4A55D6)),
                          titulo: 'Tema escuro',
                          subtitulo: ThemeController.mode.value == ThemeMode.system
                              ? 'Seguindo o sistema'
                              : (escuro ? 'Ativado' : 'Desativado'),
                          onTap: () => ThemeController.definir(
                            escuro ? ThemeMode.light : ThemeMode.dark,
                          ),
                          trailing: FinSwitch(
                            value: escuro,
                            onChanged: (v) => ThemeController.definir(
                              v ? ThemeMode.dark : ThemeMode.light,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    _titulo(c, 'Sobre'),
                    ListCard(
                      inset: 68,
                      rows: [
                        _Opcao(
                          estilo: const EmblemaStyle(
                              Icons.info, Color(0xff74E0FA), Color(0xff1A9EC4)),
                          titulo: 'Sobre o FinUp',
                          subtitulo: 'Versão 1.0',
                          onTap: _abrirSobre,
                        ),
                        _Opcao(
                          estilo: const EmblemaStyle(
                              Icons.privacy_tip, Color(0xff9FB4FF), Color(0xff4F6BD8)),
                          titulo: 'Política de privacidade',
                          subtitulo: 'Como tratamos seus dados',
                          onTap: () => Navigator.pushNamed(context, AppRoutes.privacidade),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    ListCard(
                      inset: 68,
                      rows: [
                        _Opcao(
                          estilo: const EmblemaStyle(
                              Icons.delete_forever, Color(0xffF7A68B), Color(0xffC2410C)),
                          titulo: 'Excluir conta',
                          subtitulo: 'Apaga a conta e todos os dados',
                          perigo: true,
                          onTap: _abrirExcluirConta,
                        ),
                        _Opcao(
                          estilo: const EmblemaStyle(
                              Icons.logout, Color(0xffF7A68B), Color(0xffDC7457)),
                          titulo: 'Sair da conta',
                          perigo: true,
                          onTap: _confirmarSaida,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _titulo(FinColors c, String t) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          t,
          style: FinType.titleS.copyWith(color: c.textVar, shadows: FinFx.emboss(c)),
        ),
      );
}

class _Opcao extends StatelessWidget {
  final EmblemaStyle estilo;
  final String titulo;
  final String? subtitulo;
  final bool perigo;
  final VoidCallback onTap;
  final Widget? trailing;

  const _Opcao({
    required this.estilo,
    required this.titulo,
    required this.onTap,
    this.subtitulo,
    this.perigo = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.fin;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Emblem(estilo: estilo, size: 38),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    style: FinType.bodyL.copyWith(
                      color: perigo ? c.expense : c.text,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitulo != null)
                    Text(subtitulo!, style: FinType.bodyM.copyWith(color: c.textVar)),
                ],
              ),
            ),
            if (trailing != null)
              trailing!
            else if (!perigo)
              Icon(Icons.chevron_right, size: 22, color: c.textVar),
          ],
        ),
      ),
    );
  }
}
