// Testes das regras de acesso do banco, num Postgres embutido (PGlite).
// Simula o Supabase: esquema auth, auth.uid() e o papel "authenticated".
import { test, before } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();

const ids = {
  ana: '00000000-0000-4000-8000-000000000001', // cria a família (admin)
  beto: '00000000-0000-4000-8000-000000000002', // adulto
  lia: '00000000-0000-4000-8000-000000000003', // dependente
  caio: '00000000-0000-4000-8000-000000000004', // de outra família
};

// Roda SQL como uma pessoa logada
async function como(usuario, sql, params = []) {
  await db.exec(`reset role; set role authenticated; select set_config('request.jwt.claim.sub', '${usuario}', false);`);
  try {
    return await db.query(sql, params);
  } finally {
    await db.exec('reset role;');
  }
}
const um = async (usuario, sql, params) => (await como(usuario, sql, params)).rows[0];
const linhas = async (usuario, sql, params) => (await como(usuario, sql, params)).rows;
async function falha(promessa, trecho) {
  await assert.rejects(promessa, (e) => {
    if (trecho) assert.match(e.message, trecho);
    return true;
  });
}

let fam, membros, contas;

before(async () => {
  await db.exec(`
    create role anon nologin;
    create role authenticated nologin;
    create schema auth;
    create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}'::jsonb);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    grant usage on schema auth to authenticated;
    grant execute on function auth.uid() to authenticated;
  `);
  const pasta = new URL('../migrations/', import.meta.url);
  for (const arquivo of readdirSync(pasta).sort()) {
    await db.exec(readFileSync(new URL(arquivo, pasta), 'utf8'));
  }
  for (const [nome, id] of Object.entries(ids)) {
    await db.query(`insert into auth.users (id, email, raw_user_meta_data) values ($1, $2, $3)`,
      [id, `${nome}@exemplo.com`, JSON.stringify({ nome })]);
  }

  fam = (await um(ids.ana, `select public.criar_familia('Casa Silva', 'Ana') as id`)).id;
  const codAdulto = (await um(ids.ana, `select public.criar_convite($1, 'adulto', 'Beto') as c`, [fam])).c;
  const codDep = (await um(ids.ana, `select public.criar_convite($1, 'dependente', 'Lia') as c`, [fam])).c;
  await um(ids.beto, `select public.aceitar_convite($1, '') as f`, [codAdulto.toLowerCase()]);
  await um(ids.lia, `select public.aceitar_convite($1, 'Lia') as f`, [codDep]);
  await um(ids.caio, `select public.criar_familia('Casa Souza', 'Caio') as id`);

  membros = Object.fromEntries((await db.query(
    `select u.nome, m.id from public.membro m join public.usuario u on u.id = m.usuario_id`)).rows
    .map((r) => [r.nome, r.id]));
  const todas = (await db.query(`select id, nome, dono_id from public.conta where familia_id = $1`, [fam])).rows;
  contas = {
    casa: todas.find((c) => c.dono_id === null).id,
    carteiraAna: todas.find((c) => c.dono_id === membros.ana).id,
    carteiraBeto: todas.find((c) => c.dono_id === membros.beto).id,
    mesadaLia: todas.find((c) => c.dono_id === membros.lia).id,
  };
});

test('criar família gera admin, duas contas e as categorias padrão', async () => {
  const eu = await um(ids.ana, `select papel, apelido from public.membro where usuario_id = $1`, [ids.ana]);
  assert.deepEqual(eu, { papel: 'admin', apelido: 'Ana' });
  const cats = await linhas(ids.ana, `select nome, dedutivel_ir from public.categoria where familia_id = $1`, [fam]);
  assert.equal(cats.length, 17);
  assert.deepEqual(cats.filter((c) => c.dedutivel_ir).map((c) => c.nome).sort(), ['Educação', 'Saúde']);
});

test('convite vale uma vez e define o papel', async () => {
  const beto = await um(ids.beto, `select papel, apelido from public.membro where usuario_id = $1`, [ids.beto]);
  assert.deepEqual(beto, { papel: 'adulto', apelido: 'Beto' });
  const usado = (await db.query(`select codigo from public.convite where aceito_por = $1`, [membros.beto])).rows[0].codigo;
  await falha(um(ids.caio, `select public.aceitar_convite($1, 'Caio')`, [usado]), /já foi usado/);
});

test('convite vencido é recusado', async () => {
  const cod = (await um(ids.ana, `select public.criar_convite($1, 'adulto') as c`, [fam])).c;
  await db.query(`update public.convite set expira_em = now() - interval '1 day' where codigo = $1`, [cod]);
  await falha(um(ids.caio, `select public.aceitar_convite($1, 'Caio')`, [cod]), /venceu/);
});

test('só administradores convidam', async () => {
  await falha(um(ids.beto, `select public.criar_convite($1, 'adulto')`, [fam]), /administradores/);
  assert.equal((await linhas(ids.beto, `select * from public.convite`)).length, 0);
});

test('dependente ganha mesada, visível só para ele e para administradores', async () => {
  const visAna = await linhas(ids.ana, `select id from public.conta where id = $1`, [contas.mesadaLia]);
  const visBeto = await linhas(ids.beto, `select id from public.conta where id = $1`, [contas.mesadaLia]);
  const visLia = await linhas(ids.lia, `select id from public.conta`);
  assert.equal(visAna.length, 1);
  assert.equal(visBeto.length, 0);
  assert.deepEqual(visLia.map((c) => c.id), [contas.mesadaLia]);
});

test('visibilidade escolhida pelo dono', async () => {
  const ver = async (quem) => (await linhas(quem, `select id from public.conta where id = $1`, [contas.carteiraBeto])).length;
  await como(ids.beto, `update public.conta set visivel_para = 'privada' where id = $1`, [contas.carteiraBeto]);
  assert.deepEqual([await ver(ids.ana), await ver(ids.beto), await ver(ids.lia)], [0, 1, 0]);
  await como(ids.beto, `update public.conta set visivel_para = 'admins' where id = $1`, [contas.carteiraBeto]);
  assert.deepEqual([await ver(ids.ana), await ver(ids.beto), await ver(ids.lia)], [1, 1, 0]);
  await como(ids.beto, `update public.conta set visivel_para = 'familia' where id = $1`, [contas.carteiraBeto]);
  assert.deepEqual([await ver(ids.ana), await ver(ids.beto), await ver(ids.lia)], [1, 1, 0]);
});

test('outra família não vê nada', async () => {
  assert.equal((await linhas(ids.caio, `select * from public.conta where familia_id = $1`, [fam])).length, 0);
  assert.equal((await linhas(ids.caio, `select * from public.membro where familia_id = $1`, [fam])).length, 0);
  assert.equal((await linhas(ids.caio, `select * from public.resumo_orcamento($1, current_date)`, [fam])).length, 0);
});

test('dependente lança na mesada, mas não na conta da casa', async () => {
  const cat = (await db.query(`select id from public.categoria where familia_id = $1 and nome = 'Lazer'`, [fam])).rows[0].id;
  await como(ids.lia, `insert into public.transacao (conta_id, categoria_id, tipo, valor_centavos, data, para_quem_id)
    values ($1, $2, 'despesa', 1500, current_date, $3)`, [contas.mesadaLia, cat, membros.lia]);
  await falha(como(ids.lia, `insert into public.transacao (conta_id, tipo, valor_centavos, data)
    values ($1, 'despesa', 1500, current_date)`, [contas.casa]), /row-level security/);
});

test('lançamento da família numa conta privada aparece sem expor a conta', async () => {
  await como(ids.beto, `update public.conta set visivel_para = 'privada' where id = $1`, [contas.carteiraBeto]);
  const mercado = (await db.query(`select id from public.categoria where familia_id = $1 and nome = 'Mercado'`, [fam])).rows[0].id;
  await como(ids.beto, `insert into public.transacao (conta_id, categoria_id, tipo, valor_centavos, data, da_familia)
    values ($1, $2, 'despesa', 41290, current_date, true), ($1, $2, 'despesa', 999, current_date, false)`,
  [contas.carteiraBeto, mercado]);
  const anaVe = await linhas(ids.ana, `select valor_centavos from public.transacao where conta_id = $1`, [contas.carteiraBeto]);
  assert.deepEqual(anaVe.map((t) => Number(t.valor_centavos)), [41290]);
  assert.equal((await linhas(ids.ana, `select id from public.conta where id = $1`, [contas.carteiraBeto])).length, 0);
  assert.equal((await linhas(ids.lia, `select id from public.transacao where conta_id = $1`, [contas.carteiraBeto])).length, 0);
});

test('mesmo id não entra duas vezes (fila offline)', async () => {
  const id = '11111111-1111-4111-8111-111111111111';
  const sql = `insert into public.transacao (id, conta_id, tipo, valor_centavos, data)
    values ($1, $2, 'despesa', 500, current_date) on conflict (id) do nothing`;
  await como(ids.ana, sql, [id, contas.casa]);
  await como(ids.ana, sql, [id, contas.casa]);
  assert.equal((await db.query(`select count(*)::int as n from public.transacao where id = $1`, [id])).rows[0].n, 1);
});

test('autor e familia são definidos pelo banco, não pelo app', async () => {
  const t = await um(ids.beto, `insert into public.transacao (conta_id, tipo, valor_centavos, data, autor_id)
    values ($1, 'despesa', 700, current_date, $2) returning autor_id, familia_id`, [contas.casa, membros.ana]);
  assert.equal(t.autor_id, membros.beto);
  assert.equal(t.familia_id, fam);
});

test('edição confere a versão e só autor ou admin editam', async () => {
  const t = await um(ids.beto, `insert into public.transacao (conta_id, tipo, valor_centavos, data)
    values ($1, 'despesa', 1000, current_date) returning id`, [contas.casa]);
  const editar = (quem, versao, valor) => um(quem,
    `select public.editar_transacao($1, $2, $3, null, current_date, 'x', null, false) as r`, [t.id, versao, valor]);

  const r1 = (await editar(ids.beto, 1, 1200)).r;
  assert.equal(r1.ok, true);
  assert.equal(r1.atual.versao, 2);

  const conflito = (await editar(ids.ana, 1, 1300)).r;
  assert.equal(conflito.ok, false);
  assert.equal(Number(conflito.atual.valor_centavos), 1200);

  assert.equal((await editar(ids.ana, 2, 1300)).r.ok, true);

  const outro = await um(ids.ana, `insert into public.transacao (conta_id, tipo, valor_centavos, data)
    values ($1, 'despesa', 1000, current_date) returning id`, [contas.casa]);
  await falha(um(ids.beto, `select public.editar_transacao($1, 1, 5, null, current_date, null, null, false)`, [outro.id]),
    /Só quem lançou/);
});

test('ajuste de saldo cria a diferença', async () => {
  const antes = Number((await um(ids.ana, `select saldo_centavos from public.saldo_conta where conta_id = $1`, [contas.carteiraAna])).saldo_centavos);
  const dif = Number((await um(ids.ana, `select public.ajustar_saldo($1, 25000) as d`, [contas.carteiraAna])).d);
  assert.equal(dif, 25000 - antes);
  const depois = Number((await um(ids.ana, `select saldo_centavos from public.saldo_conta where conta_id = $1`, [contas.carteiraAna])).saldo_centavos);
  assert.equal(depois, 25000);
  assert.equal(Number((await um(ids.ana, `select public.ajustar_saldo($1, 25000) as d`, [contas.carteiraAna])).d), 0);
  await falha(um(ids.beto, `select public.ajustar_saldo($1, 1)`, [contas.carteiraAna]), /não pode ajustar/);
});

test('resumo do orçamento: dependente vê totais da família, sem a mesada', async () => {
  const mercado = (await db.query(`select id from public.categoria where familia_id = $1 and nome = 'Mercado'`, [fam])).rows[0].id;
  await como(ids.ana, `insert into public.orcamento (familia_id, categoria_id, mes, limite_centavos)
    values ($1, $2, date_trunc('month', current_date)::date, 80000)`, [fam, mercado]);
  await falha(como(ids.beto, `insert into public.orcamento (familia_id, categoria_id, mes, limite_centavos)
    values ($1, $2, date_trunc('month', current_date)::date + interval '1 month', 1)`, [fam, mercado]), /row-level security/);

  const r = await linhas(ids.lia, `select * from public.resumo_orcamento($1, current_date)`, [fam]);
  const linha = r.find((x) => x.categoria_id === mercado);
  assert.equal(Number(linha.limite_centavos), 80000);
  assert.equal(Number(linha.gasto_centavos), 41290); // só o marcado como da família
  const lazer = (await db.query(`select id from public.categoria where familia_id = $1 and nome = 'Lazer'`, [fam])).rows[0].id;
  assert.equal(Number(r.find((x) => x.categoria_id === lazer).gasto_centavos), 0); // gasto da mesada não entra
  assert.equal((await linhas(ids.lia, `select * from public.transacao where conta_id = $1`, [contas.casa])).length, 0);
});

test('papéis: família nunca fica sem admin e criador é protegido', async () => {
  await falha(um(ids.beto, `select public.mudar_papel($1, 'admin')`, [membros.beto]), /Só administradores/);
  await falha(um(ids.ana, `select public.mudar_papel($1, 'adulto')`, [membros.ana]), /Promova outro/);
  await um(ids.ana, `select public.mudar_papel($1, 'admin')`, [membros.beto]);
  await falha(um(ids.beto, `select public.mudar_papel($1, 'adulto')`, [membros.ana]), /quem criou/);
  await falha(um(ids.beto, `select public.remover_membro($1)`, [membros.ana]), /quem criou/i);
});

test('dependente que vira adulto: mesada vira carteira comum', async () => {
  await um(ids.ana, `select public.mudar_papel($1, 'adulto')`, [membros.lia]);
  const c = await um(ids.lia, `select tipo, nome, visivel_para from public.conta where id = $1`, [contas.mesadaLia]);
  assert.deepEqual(c, { tipo: 'dinheiro', nome: 'Carteira', visivel_para: 'familia' });
  assert.equal((await linhas(ids.lia, `select id from public.conta where id = $1`, [contas.casa])).length, 1);
});
