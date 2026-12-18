/// Tudo que o app pede ao Supabase passa por aqui.
library;

import 'dart:async';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/fila_offline.dart';
import '../core/mes.dart';
import '../core/orcamento.dart';
import '../core/relatorio.dart';
import 'modelos.dart';

/// Erro com texto pronto para mostrar na tela.
class ErroApp implements Exception {
  final String mensagem;
  const ErroApp(this.mensagem);
  @override
  String toString() => mensagem;
}

/// Resultado de editar: ok, ou a versão que outra pessoa salvou antes.
class ResultadoEdicao {
  final bool ok;
  final Transacao atual;
  const ResultadoEdicao(this.ok, this.atual);
}

bool _semConexao(Object e) =>
    e is SocketException ||
    e is TimeoutException ||
    e.toString().contains('Failed host lookup') ||
    e.toString().contains('ClientException') ||
    e.toString().contains('XMLHttpRequest');

/// Traduz erros do banco e da rede para frases da interface.
ErroApp traduzirErro(Object e) {
  if (_semConexao(e)) return const ErroApp('Sem conexão. Tente de novo quando a internet voltar.');
  if (e is AuthException) {
    final m = e.message.toLowerCase();
    if (m.contains('invalid login')) return const ErroApp('E-mail ou senha incorretos.');
    if (m.contains('already registered')) return const ErroApp('Este e-mail já tem cadastro. Entre com a sua senha.');
    if (m.contains('password')) return const ErroApp('A senha precisa ter pelo menos 6 caracteres.');
    if (m.contains('email')) return const ErroApp('Confira o e-mail digitado.');
    return ErroApp(e.message);
  }
  if (e is PostgrestException) {
    // Mensagens escritas nas funções do banco já estão em português
    if (e.code == 'P0001' || e.code == 'P0002' || e.code == '42501') return ErroApp(e.message);
    if (e.code == '23505' && e.message.contains('recorrente')) {
      return const ErroApp('Este gasto fixo já foi lançado neste mês.');
    }
    if (e.message.contains('row-level security')) {
      return const ErroApp('Você não tem permissão para isso nesta família.');
    }
    return ErroApp('O servidor recusou: ${e.message}');
  }
  return ErroApp(e.toString());
}

class Repositorio {
  Repositorio(this._db);

  final SupabaseClient _db;

  User? get usuario => _db.auth.currentUser;
  Stream<AuthState> get mudancasDeLogin => _db.auth.onAuthStateChange;

  Future<T> _chamar<T>(Future<T> Function() f) async {
    try {
      return await f().timeout(const Duration(seconds: 15));
    } catch (e) {
      throw traduzirErro(e);
    }
  }

  // ---- Login --------------------------------------------------------------

  Future<void> entrar(String email, String senha) =>
      _chamar(() => _db.auth.signInWithPassword(email: email.trim(), password: senha));

  Future<void> cadastrar(String nome, String email, String senha) => _chamar(
      () => _db.auth.signUp(email: email.trim(), password: senha, data: {'nome': nome.trim()}));

  Future<void> sair() => _db.auth.signOut();

  // ---- Família ------------------------------------------------------------

  /// Membros do usuário logado (uma linha por família).
  Future<List<Membro>> minhasParticipacoes() => _chamar(() async {
        final r = await _db.from('membro').select().eq('usuario_id', usuario!.id);
        return r.map(Membro.fromJson).toList();
      });

  Future<Familia> familia(String id) => _chamar(() async =>
      Familia.fromJson(await _db.from('familia').select().eq('id', id).single()));

  Future<void> renomearFamilia(String id, String nome) =>
      _chamar(() => _db.from('familia').update({'nome': nome.trim()}).eq('id', id));

  Future<String> criarFamilia(String nome, String apelido) => _chamar(() async =>
      await _db.rpc('criar_familia', params: {'p_nome': nome, 'p_apelido': apelido}) as String);

  Future<String> aceitarConvite(String codigo, String apelido) => _chamar(() async =>
      await _db.rpc('aceitar_convite', params: {'p_codigo': codigo, 'p_apelido': apelido}) as String);

  Future<String> criarConvite(String familiaId, Papel papel, String apelido) => _chamar(() async =>
      await _db.rpc('criar_convite',
          params: {'p_familia': familiaId, 'p_papel': papel.name, 'p_apelido': apelido}) as String);

  Future<List<Membro>> membros(String familiaId) => _chamar(() async {
        final r = await _db.from('membro').select().eq('familia_id', familiaId).order('criado_em', ascending: true);
        return r.map(Membro.fromJson).toList();
      });

  Future<void> mudarPapel(String membroId, Papel papel) => _chamar(
      () => _db.rpc('mudar_papel', params: {'p_membro': membroId, 'p_papel': papel.name}));

  Future<void> removerMembro(String membroId) =>
      _chamar(() => _db.rpc('remover_membro', params: {'p_membro': membroId}));

  /// Convites ainda não usados (só administradores enxergam).
  Future<List<Map<String, dynamic>>> convitesAbertos(String familiaId) => _chamar(() async {
        final r = await _db
            .from('convite')
            .select('id, codigo, papel, apelido, expira_em')
            .eq('familia_id', familiaId)
            .isFilter('aceito_em', null)
            .gt('expira_em', DateTime.now().toUtc().toIso8601String())
            .order('expira_em', ascending: true);
        return List<Map<String, dynamic>>.from(r);
      });

  Future<void> cancelarConvite(String id) => _chamar(() => _db.from('convite').delete().eq('id', id));

  // ---- Contas e categorias ------------------------------------------------

  Future<List<Conta>> contas(String familiaId) => _chamar(() async {
        final r = await _db.from('conta').select().eq('familia_id', familiaId).order('criado_em', ascending: true);
        return r.map(Conta.fromJson).toList();
      });

  Future<Map<String, int>> saldos() => _chamar(() async {
        final r = await _db.from('saldo_conta').select();
        return {for (final l in r) l['conta_id'] as String: (l['saldo_centavos'] as num).toInt()};
      });

  Future<void> criarConta({
    required String familiaId,
    required String? donoId,
    required TipoConta tipo,
    required String nome,
    required Visibilidade visivelPara,
    int? diaFechamento,
    int? diaVencimento,
    int? limite,
  }) =>
      // Sem .select(): a regra de leitura da conta ainda não enxerga a linha nova
      _chamar(() => _db.from('conta').insert({
            'familia_id': familiaId,
            'dono_id': donoId,
            'tipo': tipo.name,
            'nome': nome.trim(),
            'visivel_para': visivelPara.name,
            if (tipo == TipoConta.cartao) ...{
              'dia_fechamento': diaFechamento,
              'dia_vencimento': diaVencimento,
              'limite_centavos': limite,
            },
          }));

  /// Nome, quem vê e, no cartão, dias e limite.
  Future<void> editarConta(
    Conta conta, {
    required String nome,
    required Visibilidade visivelPara,
    int? diaFechamento,
    int? diaVencimento,
    int? limite,
  }) =>
      _chamar(() => _db.from('conta').update({
            'nome': nome.trim(),
            'visivel_para': visivelPara.name,
            if (conta.cartao) ...{
              'dia_fechamento': diaFechamento,
              'dia_vencimento': diaVencimento,
              'limite_centavos': limite,
            },
          }).eq('id', conta.id));

  Future<void> arquivarConta(String contaId, bool arquivar) =>
      _chamar(() => _db.from('conta').update({'arquivada': arquivar}).eq('id', contaId));

  Future<int> ajustarSaldo(String contaId, int saldoReal) => _chamar(() async => ((await _db.rpc(
          'ajustar_saldo',
          params: {'p_conta': contaId, 'p_saldo_real_centavos': saldoReal})) as num)
      .toInt());

  Future<List<Categoria>> categorias(String familiaId) => _chamar(() async {
        final r = await _db
            .from('categoria')
            .select()
            .eq('familia_id', familiaId)
            .order('ordem', ascending: true);
        return r.map(Categoria.fromJson).toList();
      });

  // ---- Lançamentos --------------------------------------------------------

  Future<List<Transacao>> transacoesDoMes(String familiaId, Mes mes) => _chamar(() async {
        final r = await _db
            .from('transacao')
            .select()
            .eq('familia_id', familiaId)
            .gte('data', dataIso(mes.inicio))
            .lt('data', dataIso(mes.fimExclusivo))
            .order('data', ascending: false)
            .order('criado_em', ascending: false);
        return r.map((j) => Transacao.fromJson(j)).toList();
      });

  /// Usado pela fila offline. Repetir o mesmo id não duplica.
  Future<(ResultadoEnvio, String?)> enviarLancamento(Map<String, dynamic> dados) async {
    try {
      await _db.from('transacao').upsert(dados, onConflict: 'id', ignoreDuplicates: true)
          .timeout(const Duration(seconds: 15));
      return (ResultadoEnvio.enviado, null);
    } catch (e) {
      if (_semConexao(e)) return (ResultadoEnvio.semConexao, null);
      return (ResultadoEnvio.recusado, traduzirErro(e).mensagem);
    }
  }

  Future<ResultadoEdicao> editarLancamento(Transacao t) => _chamar(() async {
        final r = Map<String, dynamic>.from(await _db.rpc('editar_transacao', params: {
          'p_id': t.id,
          'p_versao': t.versao,
          'p_valor_centavos': t.valor,
          'p_categoria_id': t.categoriaId,
          'p_data': dataIso(t.data),
          'p_descricao': t.descricao ?? '',
          'p_para_quem_id': t.paraQuemId,
          'p_da_familia': t.daFamilia,
        }) as Map);
        return ResultadoEdicao(r['ok'] == true, Transacao.fromJson(Map<String, dynamic>.from(r['atual'])));
      });

  Future<void> apagarLancamento(String id) => _chamar(() => _db.from('transacao').delete().eq('id', id));

  /// Apaga todas as parcelas de uma compra.
  Future<void> apagarParcelas(String grupo) =>
      _chamar(() => _db.from('transacao').delete().eq('parcela_grupo', grupo));

  /// Lançamentos de meses que ainda não chegaram (parcelas do cartão).
  Future<List<Transacao>> futuros(String familiaId, DateTime aPartirDe) => _chamar(() async {
        final r = await _db
            .from('transacao')
            .select()
            .eq('familia_id', familiaId)
            .eq('tipo', 'despesa')
            .gte('data', dataIso(aPartirDe))
            .order('data', ascending: true);
        return r.map((j) => Transacao.fromJson(j)).toList();
      });

  /// Todas as compras com fatura e todas as transferências (onde estão os pagamentos
  /// de fatura). Sem corte de data: os pagamentos são abatidos da fatura mais antiga
  /// para a mais nova, então o histórico inteiro precisa estar aqui.
  Future<List<Transacao>> lancamentosDeFaturas(String familiaId) => _chamar(() async {
        final r = await Future.wait([
          _db.from('transacao').select().eq('familia_id', familiaId).not('fatura', 'is', null),
          _db.from('transacao').select().eq('familia_id', familiaId).eq('tipo', 'transferencia'),
        ]);
        final porId = <String, Transacao>{};
        for (final j in [...r[0], ...r[1]]) {
          final t = Transacao.fromJson(j);
          porId[t.id] = t;
        }
        return porId.values.toList();
      });

  // ---- Gastos fixos -------------------------------------------------------

  Future<List<Recorrente>> recorrentes(String familiaId) => _chamar(() async {
        final r = await _db.from('recorrente').select().eq('familia_id', familiaId).order('dia', ascending: true);
        return r.map(Recorrente.fromJson).toList();
      });

  Future<void> salvarRecorrente({
    String? id,
    required String contaId,
    required String? categoriaId,
    required String? paraQuemId,
    required TipoTransacao tipo,
    required int valor,
    required int dia,
    required String descricao,
    bool ativo = true,
  }) =>
      _chamar(() async {
        final dados = {
          'conta_id': contaId,
          'categoria_id': categoriaId,
          'para_quem_id': paraQuemId,
          'tipo': tipo.name,
          'valor_centavos': valor,
          'dia': dia,
          'descricao': descricao.trim(),
          'ativo': ativo,
        };
        if (id == null) {
          await _db.from('recorrente').insert(dados);
        } else {
          await _db.from('recorrente').update(dados).eq('id', id);
        }
      });

  Future<void> apagarRecorrente(String id) => _chamar(() => _db.from('recorrente').delete().eq('id', id));

  // ---- Importar, exportar e comprovantes ------------------------------------

  /// Lançamentos entre duas datas (a data final não entra), de todas as contas que a pessoa vê.
  /// O servidor devolve no máximo 1000 por pedido, então busca em páginas.
  Future<List<Transacao>> lancamentosEntre(String familiaId, DateTime de, DateTime ate, {String? contaId}) =>
      _chamar(() async {
        final todos = <Transacao>[];
        for (var inicio = 0;; inicio += 1000) {
          var q = _db
              .from('transacao')
              .select()
              .eq('familia_id', familiaId)
              .gte('data', dataIso(de))
              .lt('data', dataIso(ate));
          if (contaId != null) q = q.or('conta_id.eq.$contaId,conta_destino_id.eq.$contaId');
          final r = await q
              .order('data', ascending: false)
              .order('criado_em', ascending: false)
              .order('id')
              .range(inicio, inicio + 999);
          todos.addAll(r.map((j) => Transacao.fromJson(j)));
          if (r.length < 1000) return todos;
        }
      });

  /// Dos códigos do banco dados, quais já foram importados nesta conta.
  Future<Set<String>> codigosImportados(String contaId, List<String> codigos) => _chamar(() async {
        final achados = <String>{};
        for (var i = 0; i < codigos.length; i += 200) {
          final r = await _db
              .from('transacao')
              .select('codigo_externo')
              .eq('conta_id', contaId)
              .inFilter('codigo_externo', codigos.sublist(i, i + 200 > codigos.length ? codigos.length : i + 200));
          achados.addAll([for (final l in r) l['codigo_externo'] as String]);
        }
        return achados;
      });

  /// itens: data, valor (negativo é saída), descrição, categoria e código do banco.
  Future<ResultadoImportacao> importar(String contaId, String arquivo, List<Map<String, dynamic>> itens) =>
      _chamar(() async {
        final r = Map<String, dynamic>.from(await _db.rpc('importar_lancamentos',
            params: {'p_conta': contaId, 'p_arquivo': arquivo, 'p_itens': itens}) as Map);
        return ResultadoImportacao(
          importacaoId: r['importacao_id'] as String?,
          importados: _inteiro(r['importados']),
          repetidos: _inteiro(r['repetidos']),
        );
      });

  /// Apaga os lançamentos de uma importação feita há menos de 24 horas. Devolve quantos.
  Future<int> desfazerImportacao(String id) =>
      _chamar(() async => _inteiro(await _db.rpc('desfazer_importacao', params: {'p_id': id})));

  /// Fica vazia se a tabela ainda não existe no banco.
  Future<List<CategoriaLembrada>> categoriasLembradas(String familiaId) => _chamar(() async {
        final r = await _db.from('categoria_lembrada').select().eq('familia_id', familiaId).order('chave');
        return r.map(CategoriaLembrada.fromJson).toList();
      });

  Future<void> lembrarCategorias(String familiaId, Map<String, String> chaveParaCategoria) => _chamar(() async {
        if (chaveParaCategoria.isEmpty) return;
        await _db.from('categoria_lembrada').upsert([
          for (final e in chaveParaCategoria.entries)
            {'familia_id': familiaId, 'chave': e.key, 'categoria_id': e.value},
        ], onConflict: 'familia_id,chave');
      });

  Future<void> esquecerCategoria(String id) => _chamar(() => _db.from('categoria_lembrada').delete().eq('id', id));

  /// Ids dos lançamentos que têm comprovante (para mostrar o clipe no extrato).
  Future<Set<String>> lancamentosComComprovante(String familiaId) => _chamar(() async {
        final r = await _db.from('comprovante').select('transacao_id').eq('familia_id', familiaId);
        return {for (final l in r) l['transacao_id'] as String};
      });

  Future<List<Comprovante>> comprovantes(String transacaoId) => _chamar(() async {
        final r = await _db.from('comprovante').select().eq('transacao_id', transacaoId).order('criado_em');
        return r.map(Comprovante.fromJson).toList();
      });

  /// Envia a foto para o armazenamento e registra no lançamento.
  Future<void> anexarComprovante(String familiaId, String transacaoId, Uint8List bytes, String extensao) =>
      _chamar(() async {
        final caminho = '$familiaId/$transacaoId/${DateTime.now().microsecondsSinceEpoch}.$extensao';
        final tipo = extensao == 'png' ? 'image/png' : (extensao == 'webp' ? 'image/webp' : 'image/jpeg');
        await _db.storage.from('comprovantes').uploadBinary(caminho, bytes, fileOptions: FileOptions(contentType: tipo));
        try {
          await _db.from('comprovante').insert({'transacao_id': transacaoId, 'familia_id': familiaId, 'caminho': caminho});
        } catch (_) {
          // Não deixa foto solta no armazenamento
          await _db.storage.from('comprovantes').remove([caminho]).catchError((_) => <FileObject>[]);
          rethrow;
        }
      });

  /// Endereço temporário (1 hora) para ver a foto.
  Future<String> enderecoDoComprovante(Comprovante c) =>
      _chamar(() => _db.storage.from('comprovantes').createSignedUrl(c.caminho, 3600));

  Future<void> apagarComprovante(Comprovante c) => _chamar(() async {
        // Primeiro o arquivo (enquanto a linha ainda libera o acesso), depois a linha
        await _db.storage.from('comprovantes').remove([c.caminho]).catchError((_) => <FileObject>[]);
        await _db.from('comprovante').delete().eq('id', c.id);
      });

  // ---- Metas ----------------------------------------------------------------

  /// As metas que a pessoa vê, com quanto cada uma já tem guardado.
  Future<List<Meta>> metas(String familiaId) => _chamar(() async {
        final r = await Future.wait([
          _db.from('meta').select().eq('familia_id', familiaId).order('criado_em', ascending: true),
          _db.from('meta_guardado').select(),
        ]);
        final guardado = {
          for (final g in r[1]) g['meta_id'] as String: _inteiro(g['guardado_centavos']),
        };
        return [for (final m in r[0]) Meta.fromJson(m, guardado: guardado[m['id']] ?? 0)];
      });

  Future<List<MovimentoMeta>> movimentosDaMeta(String metaId) => _chamar(() async {
        final r = await _db
            .from('meta_movimento')
            .select()
            .eq('meta_id', metaId)
            .order('data', ascending: false)
            .order('criado_em', ascending: false);
        return r.map(MovimentoMeta.fromJson).toList();
      });

  Future<void> salvarMeta({
    String? id,
    required String familiaId,
    required String nome,
    required int alvo,
    required DateTime? prazo,
    required String icone,
    required bool daFamilia,
  }) =>
      _chamar(() async {
        final dados = {
          'nome': nome.trim(),
          'valor_alvo_centavos': alvo,
          'prazo': prazo == null ? null : dataIso(prazo),
          'icone': icone,
        };
        if (id == null) {
          await _db.from('meta').insert({...dados, 'familia_id': familiaId, 'da_familia': daFamilia});
        } else {
          await _db.from('meta').update(dados).eq('id', id);
        }
      });

  Future<void> apagarMeta(String id) => _chamar(() => _db.from('meta').delete().eq('id', id));

  /// [valor] positivo guarda, negativo retira.
  Future<void> moverNaMeta(String metaId, int valor, {String? contaId}) => _chamar(() => _db.from('meta_movimento').insert({
        'meta_id': metaId,
        'valor_centavos': valor,
        'conta_id': contaId,
        'data': dataIso(DateTime.now()),
      }));

  // ---- Categorias (administradores) ---------------------------------------

  Future<void> salvarCategoria({
    String? id,
    required String familiaId,
    required String nome,
    required bool receita,
    required String icone,
    required String cor,
    required int ordem,
  }) =>
      _chamar(() async {
        final dados = {'nome': nome.trim(), 'icone': icone, 'cor': cor};
        if (id == null) {
          await _db.from('categoria').insert({
            ...dados,
            'familia_id': familiaId,
            'tipo': receita ? 'receita' : 'despesa',
            'ordem': ordem,
          });
        } else {
          await _db.from('categoria').update(dados).eq('id', id);
        }
      });

  Future<void> arquivarCategoria(String id) =>
      _chamar(() => _db.from('categoria').update({'arquivada': true}).eq('id', id));

  // ---- Orçamento ----------------------------------------------------------

  Future<List<LinhaOrcamento>> resumoOrcamento(String familiaId, Mes mes) => _chamar(() async {
        final r = await _db.rpc('resumo_orcamento', params: {'p_familia': familiaId, 'p_mes': mes.isoInicio});
        return (r as List)
            .map((l) => LinhaOrcamento(
                  categoriaId: l['categoria_id'],
                  limite: l['limite_centavos'] == null ? null : (l['limite_centavos'] as num).toInt(),
                  gasto: (l['gasto_centavos'] as num).toInt(),
                ))
            .toList();
      });

  // ---- Relatórios ---------------------------------------------------------

  /// Gastos e entradas somados por mês, de [de] até [ate] (inclusive).
  /// [dia] marca o que é até aquele dia do mês; [pelaFatura] conta o cartão no mês da fatura.
  /// Sem [porCategoria] volta menos linhas (os 12 meses não precisam da categoria).
  Future<List<LinhaRelatorio>> relatorio(String familiaId, Mes de, Mes ate,
          {int? dia, bool pelaFatura = false, bool porCategoria = true}) =>
      _chamar(() async {
        final r = await _db.rpc('relatorio_lancamentos', params: {
          'p_familia': familiaId,
          'p_de': de.isoInicio,
          'p_ate': ate.seguinte.isoInicio,
          'p_dia': dia,
          'p_pela_fatura': pelaFatura,
          'p_por_categoria': porCategoria,
        });
        return (r as List).map((l) => LinhaRelatorio.fromJson(Map<String, dynamic>.from(l))).toList();
      });

  /// Gastos de uma categoria no mês (pela data, ou pelo mês da fatura no cartão).
  Future<List<Transacao>> gastosDaCategoria(String familiaId, String? categoriaId, Mes mes, {bool pelaFatura = false}) =>
      _chamar(() async {
        final ini = dataIso(mes.inicio), fim = dataIso(mes.fimExclusivo);
        var q = _db.from('transacao').select().eq('familia_id', familiaId).eq('tipo', 'despesa');
        q = categoriaId == null ? q.isFilter('categoria_id', null) : q.eq('categoria_id', categoriaId);
        q = pelaFatura
            ? q.or('fatura.eq.$ini,and(fatura.is.null,data.gte.$ini,data.lt.$fim)')
            : q.gte('data', ini).lt('data', fim);
        final r = await q.order('data', ascending: false).order('criado_em', ascending: false);
        return r.map((j) => Transacao.fromJson(j)).toList();
      });

  /// Define ou remove (limite null) o limite da categoria no mês.
  Future<void> definirLimite(String familiaId, String categoriaId, Mes mes, int? limite) => _chamar(() async {
        await _db
            .from('orcamento')
            .delete()
            .eq('categoria_id', categoriaId)
            .eq('mes', mes.isoInicio)
            .isFilter('membro_id', null);
        if (limite != null && limite > 0) {
          await _db.from('orcamento').insert({
            'familia_id': familiaId,
            'categoria_id': categoriaId,
            'mes': mes.isoInicio,
            'limite_centavos': limite,
          });
        }
      });

  /// Copia os limites do mês anterior para um mês sem limites.
  Future<int> copiarLimites(String familiaId, Mes de, Mes para) => _chamar(() async {
        final r = await _db
            .from('orcamento')
            .select('categoria_id, limite_centavos')
            .eq('familia_id', familiaId)
            .eq('mes', de.isoInicio)
            .isFilter('membro_id', null);
        if (r.isEmpty) return 0;
        await _db.from('orcamento').insert([
          for (final l in r)
            {
              'familia_id': familiaId,
              'categoria_id': l['categoria_id'],
              'mes': para.isoInicio,
              'limite_centavos': l['limite_centavos'],
            }
        ]);
        return r.length;
      });
}

int _inteiro(dynamic v) => v is int ? v : int.parse(v.toString());
