import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'lembrete_service.dart';

/// Notificações agendadas no próprio aparelho (não passam por servidor).
/// Os testes trocam por uma versão falsa em [LembreteService.notificador].
class Notificador {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static Future<void>? _inicio;

  static NotificationDetails _detalhes(Lembrete l) => NotificationDetails(
        android: AndroidNotificationDetails(
          'vencimentos',
          'Contas a pagar',
          channelDescription: 'Aviso das contas em aberto perto do vencimento',
          category: AndroidNotificationCategory.reminder,
          timeoutAfter: l.validade?.inMilliseconds,
        ),
        iOS: const DarwinNotificationDetails(),
      );

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();

  bool get suportado =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  // Não pede permissão ao iniciar: só quando a pessoa liga os lembretes.
  Future<void> _iniciar() => _inicio ??= _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notificacao'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      );

  /// O aparelho deixa o FinUp mostrar notificações?
  Future<bool> permitido() async {
    await _iniciar();
    return await _android?.areNotificationsEnabled() ??
        (await _ios?.checkPermissions())?.isEnabled ??
        false;
  }

  Future<bool> pedirPermissao() async {
    await _iniciar();
    return await _android?.requestNotificationsPermission() ??
        await _ios?.requestPermissions(alert: true, sound: true) ??
        false;
  }

  Future<void> abrirConfiguracoes() async {
    await _iniciar();
    await _plugin.openAppNotificationSettings();
  }

  /// Troca tudo o que estava agendado por [lembretes].
  Future<void> reagendar(List<Lembrete> lembretes) async {
    await _iniciar();
    // Sem nada a lembrar, tira também os avisos que já estão na tela.
    if (lembretes.isEmpty) return _plugin.cancelAll();
    await _plugin.cancelAllPendingNotifications();
    for (final l in lembretes) {
      await _plugin.zonedSchedule(
        id: l.id,
        title: l.titulo,
        body: l.texto,
        // Só o instante importa, então UTC evita carregar a base de fusos.
        scheduledDate: tz.TZDateTime.from(l.quando, tz.UTC),
        notificationDetails: _detalhes(l),
        // Pode atrasar alguns minutos, mas dispensa a permissão de alarme exato.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
