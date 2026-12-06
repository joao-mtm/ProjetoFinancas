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

  const PreferenciasAparelho({
    this.lembreteLigado = false,
    this.hora = 21,
    this.minuto = 0,
    this.biometriaLigada = false,
  });

  static Future<PreferenciasAparelho> ler() async {
    final p = await SharedPreferences.getInstance();
    return PreferenciasAparelho(
      lembreteLigado: p.getBool('lembrete_ligado') ?? false,
      hora: p.getInt('lembrete_hora') ?? 21,
      minuto: p.getInt('lembrete_minuto') ?? 0,
      biometriaLigada: p.getBool('biometria_ligada') ?? false,
    );
  }

  Future<void> gravar() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('lembrete_ligado', lembreteLigado);
    await p.setInt('lembrete_hora', hora);
    await p.setInt('lembrete_minuto', minuto);
    await p.setBool('biometria_ligada', biometriaLigada);
  }

  PreferenciasAparelho copiar({bool? lembreteLigado, int? hora, int? minuto, bool? biometriaLigada}) =>
      PreferenciasAparelho(
        lembreteLigado: lembreteLigado ?? this.lembreteLigado,
        hora: hora ?? this.hora,
        minuto: minuto ?? this.minuto,
        biometriaLigada: biometriaLigada ?? this.biometriaLigada,
      );
}

class Lembrete {
  static const _id = 1;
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

  /// Agenda todo dia no horário. Devolve false se a pessoa negou a permissão.
  Future<bool> agendar(int hora, int minuto) async {
    if (!ehAndroid) return false;
    await _preparar();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final permitido = await android?.requestNotificationsPermission() ?? false;
    if (!permitido) return false;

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
