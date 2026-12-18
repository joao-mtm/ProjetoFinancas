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

  /// Cartão: dias de fechamento e vencimento da fatura, e limite
  final int? diaFechamento;
  final int? diaVencimento;
  final int? limite;

  const Conta({
    required this.id,
    required this.familiaId,
    required this.donoId,
    required this.tipo,
    required this.nome,
    required this.saldoInicial,
    required this.visivelPara,
    this.arquivada = false,
    this.diaFechamento,
    this.diaVencimento,
    this.limite,
  });

  bool get daFamilia => donoId == null;

  bool get cartao => tipo == TipoConta.cartao;

  /// Cartão com fechamento e vencimento: já dá para montar as faturas
  bool get temFatura => cartao && diaFechamento != null && diaVencimento != null;

  factory Conta.fromJson(Map<String, dynamic> j) => Conta(
        id: j['id'],
        familiaId: j['familia_id'],
        donoId: j['dono_id'],
        tipo: _enum(TipoConta.values, j['tipo']),
        nome: j['nome'],
        saldoInicial: _int(j['saldo_inicial_centavos']),
        visivelPara: _enum(Visibilidade.values, j['visivel_para']),
        arquivada: j['arquivada'] ?? false,
        diaFechamento: j['dia_fechamento'] == null ? null : _int(j['dia_fechamento']),
        diaVencimento: j['dia_vencimento'] == null ? null : _int(j['dia_vencimento']),
        limite: j['limite_centavos'] == null ? null : _int(j['limite_centavos']),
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
  final bool arquivada;

  const Categoria({
    required this.id,
    required this.nome,
    required this.receita,
    required this.icone,
    required this.cor,
    this.dedutivelIr = false,
    this.ordem = 0,
    this.arquivada = false,
  });

  factory Categoria.fromJson(Map<String, dynamic> j) => Categoria(
        id: j['id'],
        nome: j['nome'],
        receita: j['tipo'] == 'receita',
        icone: j['icone'],
        cor: int.parse((j['cor'] as String).replaceFirst('#', 'FF'), radix: 16),
        dedutivelIr: j['dedutivel_ir'] ?? false,
        ordem: _int(j['ordem'] ?? 0),
        arquivada: j['arquivada'] ?? false,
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

  /// Transferência: conta que recebe o dinheiro
  final String? contaDestinoId;

  /// Compra parcelada: grupo, número da parcela e total
  final String? parcelaGrupo;
  final int? parcelaNum;
  final int? parcelaTotal;

  /// Gerado por um gasto fixo
  final String? recorrenteId;

  /// Cartão: fatura em que a compra entra, ou a fatura que o pagamento quita.
  /// Na compra quem decide é o banco; no pagamento, o app.
  final Mes? fatura;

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
    this.contaDestinoId,
    this.parcelaGrupo,
    this.parcelaNum,
    this.parcelaTotal,
    this.recorrenteId,
    this.fatura,
    this.pendente = false,
  });

  bool get parcelada => parcelaGrupo != null;

  /// "3/10" para compras parceladas
  String? get rotuloParcela => parcelada ? '$parcelaNum/$parcelaTotal' : null;

  /// Efeito no saldo de uma conta específica (transferência sai de uma e entra na outra).
  int efeitoNa(String contaId) {
    if (tipo == TipoTransacao.transferencia) {
      if (contaId == this.contaId) return -valor;
      if (contaId == contaDestinoId) return valor;
      return 0;
    }
    return contaId == this.contaId ? efeito : 0;
  }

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
        contaDestinoId: j['conta_destino_id'],
        parcelaGrupo: j['parcela_grupo'],
        parcelaNum: j['parcela_num'] == null ? null : _int(j['parcela_num']),
        parcelaTotal: j['parcela_total'] == null ? null : _int(j['parcela_total']),
        recorrenteId: j['recorrente_id'],
        fatura: j['fatura'] == null ? null : Mes.de(lerDataIso(j['fatura'])),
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
        if (contaDestinoId != null) 'conta_destino_id': contaDestinoId,
        if (parcelaGrupo != null) 'parcela_grupo': parcelaGrupo,
        if (parcelaNum != null) 'parcela_num': parcelaNum,
        if (parcelaTotal != null) 'parcela_total': parcelaTotal,
        if (recorrenteId != null) 'recorrente_id': recorrenteId,
        if (fatura != null) 'fatura': fatura!.isoInicio,
      };
}

/// Gasto fixo: lançado todo mês com um toque.
class Recorrente {
  final String id;
  final String contaId;
  final String? categoriaId;
  final String? paraQuemId;
  final TipoTransacao tipo;
  final int valor;
  final int dia;
  final String descricao;
  final bool ativo;

  const Recorrente({
    required this.id,
    required this.contaId,
    required this.categoriaId,
    required this.paraQuemId,
    required this.tipo,
    required this.valor,
    required this.dia,
    required this.descricao,
    this.ativo = true,
  });

  factory Recorrente.fromJson(Map<String, dynamic> j) => Recorrente(
        id: j['id'],
        contaId: j['conta_id'],
        categoriaId: j['categoria_id'],
        paraQuemId: j['para_quem_id'],
        tipo: _enum(TipoTransacao.values, j['tipo']),
        valor: _int(j['valor_centavos']),
        dia: _int(j['dia']),
        descricao: j['descricao'],
        ativo: j['ativo'] ?? true,
      );

  /// Data em que cai no mês (dia 31 vira o último dia dos meses curtos).
  DateTime dataNoMes(int ano, int mes) {
    final ultimo = DateTime(ano, mes + 1, 0).day;
    return DateTime(ano, mes, dia > ultimo ? ultimo : dia);
  }
}

/// Meta (caixinha): reserva dinheiro sem tirar do saldo das contas.
class Meta {
  final String id;
  final String familiaId;
  final String nome;
  final int alvo;
  final DateTime? prazo;
  final String icone;
  final bool daFamilia;
  final String? donoId;
  final String? criadoPor;
  final bool arquivada;

  /// Quanto já foi guardado (soma dos movimentos).
  final int guardado;

  const Meta({
    required this.id,
    required this.familiaId,
    required this.nome,
    required this.alvo,
    required this.prazo,
    required this.icone,
    required this.daFamilia,
    required this.donoId,
    required this.criadoPor,
    this.arquivada = false,
    this.guardado = 0,
  });

  factory Meta.fromJson(Map<String, dynamic> j, {int guardado = 0}) => Meta(
        id: j['id'],
        familiaId: j['familia_id'],
        nome: j['nome'],
        alvo: _int(j['valor_alvo_centavos']),
        prazo: j['prazo'] == null ? null : lerDataIso(j['prazo']),
        icone: j['icone'] ?? 'savings',
        daFamilia: j['da_familia'] ?? true,
        donoId: j['dono_id'],
        criadoPor: j['criado_por'],
        arquivada: j['arquivada'] ?? false,
        guardado: guardado,
      );
}

/// Uma vez que alguém guardou (valor positivo) ou retirou (negativo) dinheiro de uma meta.
class MovimentoMeta {
  final String id;
  final String metaId;
  final String? membroId;
  final int valor;
  final String? contaId;
  final DateTime data;

  const MovimentoMeta({
    required this.id,
    required this.metaId,
    required this.membroId,
    required this.valor,
    required this.contaId,
    required this.data,
  });

  factory MovimentoMeta.fromJson(Map<String, dynamic> j) => MovimentoMeta(
        id: j['id'],
        metaId: j['meta_id'],
        membroId: j['membro_id'],
        valor: _int(j['valor_centavos']),
        contaId: j['conta_id'],
        data: lerDataIso(j['data']),
      );
}

/// "Estabelecimento → categoria" que o app aprendeu nas importações.
class CategoriaLembrada {
  final String id;
  final String chave;
  final String categoriaId;

  const CategoriaLembrada({required this.id, required this.chave, required this.categoriaId});

  factory CategoriaLembrada.fromJson(Map<String, dynamic> j) =>
      CategoriaLembrada(id: j['id'], chave: j['chave'], categoriaId: j['categoria_id']);
}

/// Foto de comprovante de um lançamento (o arquivo fica no armazenamento privado).
class Comprovante {
  final String id;
  final String transacaoId;
  final String caminho;

  const Comprovante({required this.id, required this.transacaoId, required this.caminho});

  factory Comprovante.fromJson(Map<String, dynamic> j) =>
      Comprovante(id: j['id'], transacaoId: j['transacao_id'], caminho: j['caminho']);
}

/// O que o banco devolve depois de uma importação.
class ResultadoImportacao {
  final String? importacaoId;
  final int importados;
  final int repetidos;

  const ResultadoImportacao({required this.importacaoId, required this.importados, required this.repetidos});
}
