/// Lembrete diário e biometria. Só no Android; na versão web ficam escondidos.
library;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

bool get ehAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class PreferenciasAparelho {
  final bool lembreteLigado;
  final int hora;
  final int minuto;
  final bool biometriaLigada;

  /// Aviso na véspera do vencimento das faturas do cartão
  final bool avisoFaturaLigado;

  /// Aviso às 9h no dia do vencimento de cada gasto fixo que ainda não foi pago
  final bool avisoContasLigado;

  const PreferenciasAparelho({
    this.lembreteLigado = false,
    this.hora = 21,
    this.minuto = 0,
    this.biometriaLigada = false,
    this.avisoFaturaLigado = false,
    this.avisoContasLigado = false,
  });

  static Future<PreferenciasAparelho> ler() async {
    final p = await SharedPreferences.getInstance();
    return PreferenciasAparelho(
      lembreteLigado: p.getBool('lembrete_ligado') ?? false,
      hora: p.getInt('lembrete_hora') ?? 21,
      minuto: p.getInt('lembrete_minuto') ?? 0,
      biometriaLigada: p.getBool('biometria_ligada') ?? false,
      avisoFaturaLigado: p.getBool('aviso_fatura_ligado') ?? false,
      avisoContasLigado: p.getBool('aviso_contas_ligado') ?? false,
    );
  }

  Future<void> gravar() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('lembrete_ligado', lembreteLigado);
    await p.setInt('lembrete_hora', hora);
    await p.setInt('lembrete_minuto', minuto);
    await p.setBool('biometria_ligada', biometriaLigada);
    await p.setBool('aviso_fatura_ligado', avisoFaturaLigado);
    await p.setBool('aviso_contas_ligado', avisoContasLigado);
  }

  PreferenciasAparelho copiar({
    bool? lembreteLigado,
    int? hora,
    int? minuto,
    bool? biometriaLigada,
    bool? avisoFaturaLigado,
    bool? avisoContasLigado,
  }) =>
      PreferenciasAparelho(
        lembreteLigado: lembreteLigado ?? this.lembreteLigado,
        hora: hora ?? this.hora,
        minuto: minuto ?? this.minuto,
        biometriaLigada: biometriaLigada ?? this.biometriaLigada,
        avisoFaturaLigado: avisoFaturaLigado ?? this.avisoFaturaLigado,
        avisoContasLigado: avisoContasLigado ?? this.avisoContasLigado,
      );
}

// Um plugin para o app todo: lembrete diário e avisos de fatura
final _plugin = FlutterLocalNotificationsPlugin();
bool _pronto = false;

Future<void> _preparar() async {
  if (_pronto) return;
  tzdata.initializeTimeZones();
  final local = await FlutterTimezone.getLocalTimezone();
  tz.setLocalLocation(tz.getLocation(local.identifier));
  await _plugin.initialize(
    settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
  );
  _pronto = true;
}

/// Pede a permissão de notificação. Devolve false se a pessoa negou.
Future<bool> _pedirPermissao() async {
  final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  return await android?.requestNotificationsPermission() ?? false;
}

class Lembrete {
  static const _id = 1;

  /// Agenda todo dia no horário. Devolve false se a pessoa negou a permissão.
  Future<bool> agendar(int hora, int minuto) async {
    if (!ehAndroid) return false;
    await _preparar();
    if (!await _pedirPermissao()) return false;

    await _plugin.cancel(id: _id);
    final agora = tz.TZDateTime.now(tz.local);
    var quando = tz.TZDateTime(tz.local, agora.year, agora.month, agora.day, hora, minuto);
    if (!quando.isAfter(agora)) quando = quando.add(const Duration(days: 1));

    await _plugin.zonedSchedule(
      id: _id,
      scheduledDate: quando,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'lembrete_diario',
          'Lembrete diário',
          channelDescription: 'Aviso para lançar os gastos do dia',
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: 'Lançou os gastos de hoje?',
      body: 'Toque para abrir e lançar em dois toques.',
      matchDateTimeComponents: DateTimeComponents.time,
    );
    return true;
  }

  Future<void> cancelar() async {
    if (!ehAndroid) return;
    await _preparar();
    await _plugin.cancel(id: _id);
  }
}

/// Fatura que precisa de aviso: nome do cartão, dia do vencimento e quanto falta.
typedef FaturaParaAvisar = ({String cartao, DateTime vence, int falta, String mes});

/// Avisa na véspera do vencimento de cada fatura com valor a pagar, às 9h.
/// É reagendado a cada recarga dos dados, então acompanha compras e pagamentos.
class AvisoFaturas {
  static const _primeiroId = 100;
  static const _maximo = 40;

  /// Pede a permissão. Devolve false se a pessoa negou.
  Future<bool> ligar() async {
    if (!ehAndroid) return false;
    await _preparar();
    return _pedirPermissao();
  }

  Future<void> cancelar() async {
    if (!ehAndroid) return;
    await _preparar();
    for (var i = 0; i < _maximo; i++) {
      await _plugin.cancel(id: _primeiroId + i);
    }
  }

  Future<void> agendar(List<FaturaParaAvisar> faturas, String Function(int) formatar) async {
    if (!ehAndroid) return;
    await cancelar();
    final agora = tz.TZDateTime.now(tz.local);
    var id = _primeiroId;
    for (final f in faturas) {
      if (f.falta <= 0 || id >= _primeiroId + _maximo) continue;
      final vespera = f.vence.subtract(const Duration(days: 1));
      final quando = tz.TZDateTime(tz.local, vespera.year, vespera.month, vespera.day, 9);
      if (!quando.isAfter(agora)) continue;
      await _plugin.zonedSchedule(
        id: id++,
        scheduledDate: quando,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'vencimento_fatura',
            'Vencimento da fatura',
            channelDescription: 'Aviso na véspera do vencimento da fatura do cartão',
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: 'Fatura do ${f.cartao} vence amanhã',
        body: 'Fatura de ${f.mes}: faltam ${formatar(f.falta)} para pagar.',
      );
    }
  }
}

/// Gasto fixo que precisa de aviso: nome, dia do vencimento e valor.
typedef ContaParaAvisar = ({String nome, DateTime vence, int valor});

/// Avisa às 9h do dia do vencimento de cada gasto fixo ainda não pago.
/// É reagendado a cada recarga dos dados, então acompanha o que for sendo pago.
class AvisoContas {
  static const _primeiroId = 200;
  static const _maximo = 40;

  /// Pede a permissão. Devolve false se a pessoa negou.
  Future<bool> ligar() async {
    if (!ehAndroid) return false;
    await _preparar();
    return _pedirPermissao();
  }

  Future<void> cancelar() async {
    if (!ehAndroid) return;
    await _preparar();
    for (var i = 0; i < _maximo; i++) {
      await _plugin.cancel(id: _primeiroId + i);
    }
  }

  Future<void> agendar(List<ContaParaAvisar> contas, String Function(int) formatar) async {
    if (!ehAndroid) return;
    await cancelar();
    final agora = tz.TZDateTime.now(tz.local);
    var id = _primeiroId;
    for (final c in contas) {
      if (id >= _primeiroId + _maximo) break;
      final quando = tz.TZDateTime(tz.local, c.vence.year, c.vence.month, c.vence.day, 9);
      if (!quando.isAfter(agora)) continue;
      await _plugin.zonedSchedule(
        id: id++,
        scheduledDate: quando,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'vencimento_conta',
            'Contas a pagar',
            channelDescription: 'Aviso no dia do vencimento dos gastos fixos',
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: '${c.nome} vence hoje',
        body: '${formatar(c.valor)}. Toque para abrir e marcar como pago.',
      );
    }
  }
}

class Biometria {
  final _auth = LocalAuthentication();

  Future<bool> disponivel() async {
    if (!ehAndroid) return false;
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  Future<bool> desbloquear() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'Desbloqueie para ver as finanças da família',
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }
}
