import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/dinheiro.dart';
import 'core/fatura.dart';
import 'core/fila_offline.dart';
import 'core/filtro.dart';
import 'core/mes.dart';
import 'core/previsao.dart';
import 'data/repositorio.dart';
import 'estado.dart';
import 'servicos/aparelho.dart';
import 'ui/escopo.dart';
import 'ui/paginas/bloqueio.dart';
import 'ui/paginas/entrar.dart';
import 'ui/paginas/familia_inicial.dart';
import 'ui/paginas/principal.dart';
import 'ui/tema.dart';

// Preenchidos com --dart-define-from-file=env.json (veja env.example.json)
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseChave = String.fromEnvironment('SUPABASE_ANON_KEY');

// Liga a árvore de acessibilidade na web para o teste e2e enxergar as telas
const _e2e = bool.fromEnvironment('E2E');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (_e2e) SemanticsBinding.instance.ensureSemantics();
  if (_supabaseUrl.isEmpty || _supabaseChave.isEmpty) {
    runApp(const _SemConfiguracao());
    return;
  }
  await Supabase.initialize(url: _supabaseUrl, publishableKey: _supabaseChave);
  final estado = EstadoApp(Repositorio(Supabase.instance.client), FilaOffline(ArmazemPreferencias()));
  final preferencias = await PreferenciasAparelho.ler();
  estado.aoRecarregar = (e) {
    _agendarAvisosDeFatura(e);
    _agendarAvisosDeContas(e);
  };
  unawaited(estado.iniciar());
  runApp(AppFinancas(estado: estado, preferencias: preferencias));
}

Future<void> _filaDeAvisos = Future.value();

/// Depois de cada recarga: avisa na véspera de cada fatura a pagar (só Android, se ligado em Ajustes).
/// Só cartões da casa e os meus. Uma recarga espera a anterior terminar de agendar.
void _agendarAvisosDeFatura(EstadoApp estado) {
  _filaDeAvisos = _filaDeAvisos.then((_) async {
    try {
      if (!ehAndroid || estado.eu == null || !(await PreferenciasAparelho.ler()).avisoFaturaLigado) return;
      final agora = DateTime.now();
      final eu = estado.eu!.id;
      await AvisoFaturas().agendar([
        for (final c in estado.contas.where((c) => c.temFatura && !c.arquivada && (c.daFamilia || c.donoId == eu)))
          for (final f in estado.faturasDe(c, hoje: agora))
            (cartao: c.nome, vence: f.vence, falta: f.falta, mes: rotuloFatura(f.mes, hoje: agora)),
      ], formatarReais);
    } catch (e) {
      debugPrint('Aviso de fatura não agendado: $e');
    }
  });
}

Future<void> _filaDeAvisosDeContas = Future.value();

/// Depois de cada recarga: avisa às 9h no dia de cada gasto fixo que falta pagar (só Android, se ligado).
void _agendarAvisosDeContas(EstadoApp estado) {
  _filaDeAvisosDeContas = _filaDeAvisosDeContas.then((_) async {
    try {
      if (!ehAndroid || estado.eu == null || !(await PreferenciasAparelho.ler()).avisoContasLigado) return;
      // O mês que está na tela pode não ser o atual: só o mês atual sabe o que já foi pago
      if (estado.mes != Mes.atual()) return;
      await AvisoContas().agendar([
        for (final c in estado.contasDoMes(visao: Visao.familia).where((c) => !c.pago && c.origem == OrigemConta.fixo && !c.noCartao))
          (nome: c.nome, vence: c.data, valor: c.valor),
      ], formatarReais);
    } catch (e) {
      debugPrint('Aviso de conta não agendado: $e');
    }
  });
}

class AppFinancas extends StatefulWidget {
  const AppFinancas({super.key, required this.estado, required this.preferencias});

  final EstadoApp estado;
  final PreferenciasAparelho preferencias;

  @override
  State<AppFinancas> createState() => _AppFinancasState();
}

class _AppFinancasState extends State<AppFinancas> with WidgetsBindingObserver {
  late bool _bloqueado = widget.preferencias.biometriaLigada && ehAndroid;
  DateTime? _saiuEm;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) async {
    if (s == AppLifecycleState.paused) _saiuEm = DateTime.now();
    if (s == AppLifecycleState.resumed) {
      unawaited(widget.estado.sincronizar());
      final prefs = await PreferenciasAparelho.ler();
      final longe = _saiuEm != null && DateTime.now().difference(_saiuEm!) > const Duration(minutes: 2);
      if (prefs.biometriaLigada && ehAndroid && longe && mounted) setState(() => _bloqueado = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Escopo(
      estado: widget.estado,
      child: MaterialApp(
        title: 'Finex',
        debugShowCheckedModeBanner: false,
        theme: criarTema(Brightness.light),
        darkTheme: criarTema(Brightness.dark),
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: _bloqueado
            ? PaginaBloqueio(aoDesbloquear: () => setState(() => _bloqueado = false))
            : const _Porta(),
      ),
    );
  }
}

/// Decide a tela pela fase: login, escolher família ou o app.
class _Porta extends StatelessWidget {
  const _Porta();

  @override
  Widget build(BuildContext context) {
    final estado = Escopo.de(context);
    return switch (estado.fase) {
      Fase.carregando => _Carregando(erro: estado.erro),
      Fase.semLogin => const PaginaEntrar(),
      Fase.semFamilia => const PaginaFamiliaInicial(),
      Fase.pronto => const PaginaPrincipal(),
    };
  }
}

class _Carregando extends StatelessWidget {
  const _Carregando({this.erro});

  final String? erro;

  @override
  Widget build(BuildContext context) {
    final c = Cores.de(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: erro == null
              ? CircularProgressIndicator(color: c.caneta)
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(erro!, textAlign: TextAlign.center, style: Texto.corpo.copyWith(color: c.tinta)),
                  const SizedBox(height: 16),
                  TextButton(onPressed: () => Escopo.ler(context).iniciar(), child: const Text('Tentar de novo')),
                ]),
        ),
      ),
    );
  }
}

class _SemConfiguracao extends StatelessWidget {
  const _SemConfiguracao();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: criarTema(Brightness.light),
      home: Builder(builder: (context) {
        final c = Cores.de(context);
        return Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Falta ligar o app ao Supabase', style: Texto.titulo.copyWith(color: c.tinta)),
                const SizedBox(height: 12),
                Text(
                  'Copie env.example.json para env.json, preencha a URL e a chave pública do seu projeto '
                  'e rode o app com --dart-define-from-file=env.json. O passo a passo está no README.',
                  style: Texto.corpo.copyWith(color: c.lapis),
                ),
              ]),
            ),
          ),
        );
      }),
    );
  }
}
