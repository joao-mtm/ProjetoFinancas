/// Modelos lidos do Supabase. Nomes iguais às colunas do banco.
library;

import '../core/mes.dart';

enum Papel { admin, adulto, dependente }

enum TipoConta { corrente, poupanca, dinheiro, cartao, investimento, mesada }

enum Visibilidade { privada, admins, familia }

enum TipoTransacao { despesa, receita, transferencia, ajuste }

T _enum<T extends Enum>(List<T> valores, String nome) => valores.firstWhere((e) => e.name == nome);

int _int(dynamic v) => v is int ? v : int.parse(v.toString());

String rotuloPapel(Papel p) => switch (p) {
      Papel.admin => 'Administrador',
      Papel.adulto => 'Adulto',
      Papel.dependente => 'Dependente',
    };

String rotuloTipoConta(TipoConta t) => switch (t) {
      TipoConta.corrente => 'Conta corrente',
      TipoConta.poupanca => 'Poupança',
      TipoConta.dinheiro => 'Dinheiro',
      TipoConta.cartao => 'Cartão de crédito',
      TipoConta.investimento => 'Investimento',
      TipoConta.mesada => 'Mesada',
    };

String rotuloVisibilidade(Visibilidade v) => switch (v) {
      Visibilidade.privada => 'Só eu',
      Visibilidade.admins => 'Eu e administradores',
      Visibilidade.familia => 'Todos os adultos',
    };

class Familia {
  final String id;
  final String nome;
  final String criadorId;

  const Familia({required this.id, required this.nome, required this.criadorId});

  factory Familia.fromJson(Map<String, dynamic> j) =>
      Familia(id: j['id'], nome: j['nome'], criadorId: j['criador_id']);
}

class Membro {
  final String id;
  final String familiaId;
  final String usuarioId;
  final Papel papel;
  final String apelido;

  const Membro({
    required this.id,
    required this.familiaId,
    required this.usuarioId,
    required this.papel,
    required this.apelido,
  });

  bool get admin => papel == Papel.admin;

  factory Membro.fromJson(Map<String, dynamic> j) => Membro(
        id: j['id'],
        familiaId: j['familia_id'],
        usuarioId: j['usuario_id'],
        papel: _enum(Papel.values, j['papel']),
        apelido: j['apelido'],
      );
}

class Conta {
  final String id;
  final String familiaId;
  final String? donoId;
  final TipoConta tipo;
  final String nome;
  final int saldoInicial;
  final Visibilidade visivelPara;
  final bool arquivada;

  const Conta({
    required this.id,
    required this.familiaId,
    required this.donoId,
    required this.tipo,
    required this.nome,
    required this.saldoInicial,
    required this.visivelPara,
    this.arquivada = false,
  });

  bool get daFamilia => donoId == null;

  factory Conta.fromJson(Map<String, dynamic> j) => Conta(
        id: j['id'],
        familiaId: j['familia_id'],
        donoId: j['dono_id'],
        tipo: _enum(TipoConta.values, j['tipo']),
        nome: j['nome'],
        saldoInicial: _int(j['saldo_inicial_centavos']),
        visivelPara: _enum(Visibilidade.values, j['visivel_para']),
        arquivada: j['arquivada'] ?? false,
      );
}

class Categoria {
  final String id;
  final String nome;
  final bool receita;
  final String icone;
  final int cor;
  final bool dedutivelIr;
  final int ordem;

  const Categoria({
    required this.id,
    required this.nome,
    required this.receita,
    required this.icone,
    required this.cor,
    this.dedutivelIr = false,
    this.ordem = 0,
  });

  factory Categoria.fromJson(Map<String, dynamic> j) => Categoria(
        id: j['id'],
        nome: j['nome'],
        receita: j['tipo'] == 'receita',
        icone: j['icone'],
        cor: int.parse((j['cor'] as String).replaceFirst('#', 'FF'), radix: 16),
        dedutivelIr: j['dedutivel_ir'] ?? false,
        ordem: _int(j['ordem'] ?? 0),
      );
}

class Transacao {
  final String id;
  final String familiaId;
  final String contaId;
  final String? categoriaId;
  final String? autorId;
  final String? paraQuemId;
  final TipoTransacao tipo;
  final int valor;
  final DateTime data;
  final String? descricao;
  final bool daFamilia;
  final int versao;

  /// true enquanto está só na fila do celular
  final bool pendente;

  const Transacao({
    required this.id,
    required this.familiaId,
    required this.contaId,
    required this.categoriaId,
    required this.autorId,
    required this.paraQuemId,
    required this.tipo,
    required this.valor,
    required this.data,
    required this.descricao,
    required this.daFamilia,
    required this.versao,
    this.pendente = false,
  });

  /// Efeito no saldo: despesa negativa, receita positiva, ajuste com sinal.
  int get efeito => switch (tipo) {
        TipoTransacao.despesa => -valor,
        TipoTransacao.receita => valor,
        TipoTransacao.ajuste => valor,
        TipoTransacao.transferencia => 0,
      };

  factory Transacao.fromJson(Map<String, dynamic> j, {bool pendente = false}) => Transacao(
        id: j['id'],
        familiaId: j['familia_id'] ?? '',
        contaId: j['conta_id'],
        categoriaId: j['categoria_id'],
        autorId: j['autor_id'],
        paraQuemId: j['para_quem_id'],
        tipo: _enum(TipoTransacao.values, j['tipo']),
        valor: _int(j['valor_centavos']),
        data: lerDataIso(j['data']),
        descricao: j['descricao'],
        daFamilia: j['da_familia'] ?? false,
        versao: _int(j['versao'] ?? 1),
        pendente: pendente,
      );

  /// Dados para inserir (o banco define família, autor e versão).
  Map<String, dynamic> paraInserir() => {
        'id': id,
        'conta_id': contaId,
        'categoria_id': categoriaId,
        'para_quem_id': paraQuemId,
        'tipo': tipo.name,
        'valor_centavos': valor,
        'data': dataIso(data),
        'descricao': descricao,
        'da_familia': daFamilia,
      };
}
