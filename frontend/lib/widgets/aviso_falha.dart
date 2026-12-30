import 'package:flutter/material.dart';

import '../core/app_routes.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import 'fin_controls.dart';
import 'fin_feedback.dart';
import 'fin_layout.dart';

/// Os dados não puderam ser carregados. Aparece no lugar dos valores, para
/// uma falha de rede nunca parecer saldo zerado ou lista vazia.
class AvisoFalha extends StatelessWidget {
  final ApiException falha;
  final VoidCallback tentarDeNovo;

  const AvisoFalha({super.key, required this.falha, required this.tentarDeNovo});

  Future<void> _entrarDeNovo(BuildContext context) async {
    await AuthService.logout();
    if (!context.mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, AppRoutes.login, (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    if (falha.statusCode == 401) {
      return EmptyCard(
        icon: Icons.lock_outline,
        texto: 'Sua sessão terminou. Entre de novo para ver seus dados.',
        acao: FinButton.text(
          label: 'Entrar',
          icon: Icons.login,
          onPressed: () => _entrarDeNovo(context),
        ),
      );
    }
    return EmptyCard(
      icon: Icons.cloud_off,
      texto: falha.message,
      acao: FinButton.text(
        label: 'Tentar de novo',
        icon: Icons.refresh,
        onPressed: tentarDeNovo,
      ),
    );
  }
}

/// Executa uma recarga pedida pela pessoa. Se falhar com dados já na tela,
/// avisa que eles podem estar desatualizados.
Future<void> recarregarComAviso(
  BuildContext context,
  Future<void> Function() recarregar, {
  required bool Function() temDados,
}) async {
  try {
    await recarregar();
  } catch (_) {
    if (context.mounted && temDados()) {
      showFinSnack(
        context,
        'Não foi possível atualizar. Os valores podem estar desatualizados.',
        erro: true,
      );
    }
  }
}
