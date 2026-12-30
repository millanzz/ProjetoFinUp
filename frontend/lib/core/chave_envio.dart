import 'dart:math';

final _sorteio = Random.secure();

/// Identificador de um envio. A tela usa o mesmo em todas as tentativas de
/// salvar, e a API não grava o mesmo envio duas vezes.
String novaChaveEnvio() => [
      for (var i = 0; i < 16; i++) _sorteio.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
