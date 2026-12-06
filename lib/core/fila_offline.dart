/// Fila de lançamentos feitos sem internet.
/// Cada item tem um id gerado no celular; o banco ignora repetidos,
/// então reenviar depois de uma queda é seguro.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

abstract class ArmazemFila {
  Future<String?> ler();
  Future<void> gravar(String conteudo);
}

class ArmazemNaMemoria implements ArmazemFila {
  String? conteudo;
  @override
  Future<String?> ler() async => conteudo;
  @override
  Future<void> gravar(String c) async => conteudo = c;
}

enum ResultadoEnvio {
  /// Gravado no servidor (ou já estava lá).
  enviado,

  /// O servidor recusou (conta apagada, sem permissão): vai para "Revisar".
  recusado,

  /// Sem conexão: para e tenta de novo depois.
  semConexao,
}

class ItemFila {
  final String id;
  final Map<String, dynamic> dados;
  final DateTime criadoEm;
  final String? motivo;

  const ItemFila({required this.id, required this.dados, required this.criadoEm, this.motivo});

  ItemFila comMotivo(String m) => ItemFila(id: id, dados: dados, criadoEm: criadoEm, motivo: m);

  Map<String, dynamic> toJson() =>
      {'id': id, 'dados': dados, 'criadoEm': criadoEm.toIso8601String(), 'motivo': motivo};

  factory ItemFila.fromJson(Map<String, dynamic> j) => ItemFila(
        id: j['id'] as String,
        dados: Map<String, dynamic>.from(j['dados'] as Map),
        criadoEm: DateTime.parse(j['criadoEm'] as String),
        motivo: j['motivo'] as String?,
      );
}

typedef Enviar = Future<(ResultadoEnvio, String?)> Function(Map<String, dynamic> dados);

class FilaOffline extends ChangeNotifier {
  FilaOffline(this._armazem);

  final ArmazemFila _armazem;
  final List<ItemFila> _pendentes = [];
  final List<ItemFila> _revisar = [];
  bool _enviando = false;

  List<ItemFila> get pendentes => List.unmodifiable(_pendentes);
  List<ItemFila> get revisar => List.unmodifiable(_revisar);
  bool get enviando => _enviando;

  Future<void> carregar() async {
    final bruto = await _armazem.ler();
    _pendentes.clear();
    _revisar.clear();
    if (bruto != null && bruto.isNotEmpty) {
      final j = jsonDecode(bruto) as Map<String, dynamic>;
      _pendentes.addAll((j['pendentes'] as List).map((e) => ItemFila.fromJson(Map<String, dynamic>.from(e))));
      _revisar.addAll((j['revisar'] as List).map((e) => ItemFila.fromJson(Map<String, dynamic>.from(e))));
    }
    notifyListeners();
  }

  Future<void> _salvar() async {
    await _armazem.gravar(jsonEncode({
      'pendentes': _pendentes.map((e) => e.toJson()).toList(),
      'revisar': _revisar.map((e) => e.toJson()).toList(),
    }));
    notifyListeners();
  }

  /// [dados] precisa ter 'id'.
  Future<void> adicionar(Map<String, dynamic> dados, {DateTime? agora}) async {
    final id = dados['id'] as String;
    _pendentes.add(ItemFila(id: id, dados: dados, criadoEm: agora ?? DateTime.now()));
    await _salvar();
  }

  /// Enquanto não subiu, o lançamento pode ser corrigido à vontade.
  Future<void> editar(String id, Map<String, dynamic> dados) async {
    for (final lista in [_pendentes, _revisar]) {
      final i = lista.indexWhere((e) => e.id == id);
      if (i >= 0) {
        lista[i] = ItemFila(id: id, dados: {...dados, 'id': id}, criadoEm: lista[i].criadoEm);
      }
    }
    await _salvar();
  }

  Future<void> remover(String id) async {
    _pendentes.removeWhere((e) => e.id == id);
    _revisar.removeWhere((e) => e.id == id);
    await _salvar();
  }

  /// Item revisado volta para o fim da fila.
  Future<void> tentarDeNovo(String id) async {
    final i = _revisar.indexWhere((e) => e.id == id);
    if (i < 0) return;
    final item = _revisar.removeAt(i);
    _pendentes.add(ItemFila(id: item.id, dados: item.dados, criadoEm: item.criadoEm));
    await _salvar();
  }

  /// Envia em ordem. Para no primeiro "sem conexão". Devolve quantos subiram.
  Future<int> enviarPendentes(Enviar enviar) async {
    if (_enviando) return 0;
    _enviando = true;
    notifyListeners();
    var enviados = 0;
    try {
      while (_pendentes.isNotEmpty) {
        final item = _pendentes.first;
        final (resultado, motivo) = await enviar(item.dados);
        if (resultado == ResultadoEnvio.semConexao) break;
        _pendentes.removeAt(0);
        if (resultado == ResultadoEnvio.enviado) {
          enviados++;
        } else {
          _revisar.add(item.comMotivo(motivo ?? 'O servidor recusou este lançamento.'));
        }
        await _salvar();
      }
    } finally {
      _enviando = false;
      notifyListeners();
    }
    return enviados;
  }
}
