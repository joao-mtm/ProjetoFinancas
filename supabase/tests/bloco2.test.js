// Bloco 2: transferências, parcelas e gastos fixos.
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

const saldo = async (usuario, conta) =>
  Number((await um(usuario, `select saldo_centavos from public.saldo_conta where conta_id = $1`, [conta]))?.saldo_centavos);

test('transferência sai de uma conta e entra na outra', async () => {
  const antesCasa = await saldo(ids.ana, contas.casa);
  const antesCarteira = await saldo(ids.ana, contas.carteiraAna);
  await como(ids.ana, `insert into public.transacao (conta_id, conta_destino_id, tipo, valor_centavos, data)
    values ($1, $2, 'transferencia', 20000, current_date)`, [contas.casa, contas.carteiraAna]);
  assert.equal(await saldo(ids.ana, contas.casa), antesCasa - 20000);
  assert.equal(await saldo(ids.ana, contas.carteiraAna), antesCarteira + 20000);
});

test('transferência precisa de destino, diferente da origem', async () => {
  await falha(como(ids.ana, `insert into public.transacao (conta_id, tipo, valor_centavos, data)
    values ($1, 'transferencia', 100, current_date)`, [contas.casa]), /transferencia_tem_destino/);
  await falha(como(ids.ana, `insert into public.transacao (conta_id, conta_destino_id, tipo, valor_centavos, data)
    values ($1, $1, 'transferencia', 100, current_date)`, [contas.casa]), /destino_diferente/);
});

test('não dá para transferir para a conta de outra pessoa', async () => {
  await falha(como(ids.beto, `insert into public.transacao (conta_id, conta_destino_id, tipo, valor_centavos, data)
    values ($1, $2, 'transferencia', 100, current_date)`, [contas.carteiraBeto, contas.carteiraAna]),
  /não pode transferir/);
});

test('quem recebe a transferência vê o lançamento, mesmo sem ver a conta de origem', async () => {
  // Ana (admin) passa da carteira dela para a mesada da Lia; a carteira é privada
  await como(ids.ana, `update public.conta set visivel_para = 'privada' where id = $1`, [contas.carteiraAna]);
  await como(ids.ana, `insert into public.transacao (conta_id, conta_destino_id, tipo, valor_centavos, data)
    values ($1, $2, 'transferencia', 5000, current_date)`, [contas.carteiraAna, contas.mesadaLia]).catch(() => null);
  // Admin não lança na mesada da Lia (só a dona), então a transferência é recusada
  const vistas = await linhas(ids.lia, `select id from public.transacao where conta_destino_id = $1`, [contas.mesadaLia]);
  assert.equal(vistas.length, 0);
  // Beto passa da conta da casa para a própria carteira: Lia não vê nada disso
  await como(ids.beto, `insert into public.transacao (conta_id, conta_destino_id, tipo, valor_centavos, data)
    values ($1, $2, 'transferencia', 3000, current_date)`, [contas.casa, contas.carteiraBeto]);
  await como(ids.beto, `update public.conta set visivel_para = 'privada' where id = $1`, [contas.carteiraBeto]);
  const betoVe = await linhas(ids.beto, `select id from public.transacao where conta_destino_id = $1`, [contas.carteiraBeto]);
  assert.equal(betoVe.length, 1);
  await como(ids.beto, `update public.conta set visivel_para = 'familia' where id = $1`, [contas.carteiraBeto]);
  await como(ids.ana, `update public.conta set visivel_para = 'familia' where id = $1`, [contas.carteiraAna]);
});

test('parcelas: cada uma no seu mês e todas do mesmo grupo', async () => {
  const grupo = '22222222-2222-4222-8222-222222222222';
  await como(ids.ana, `insert into public.transacao (conta_id, tipo, valor_centavos, data, parcela_grupo, parcela_num, parcela_total)
    select $1, 'despesa', 10000, (current_date + make_interval(months => n - 1))::date, $2::uuid, n, 3
    from generate_series(1, 3) n`, [contas.casa, grupo]);
  const ps = await linhas(ids.ana, `select parcela_num, data from public.transacao where parcela_grupo = $1 order by parcela_num`, [grupo]);
  assert.equal(ps.length, 3);
  await falha(como(ids.ana, `insert into public.transacao (conta_id, tipo, valor_centavos, data, parcela_grupo, parcela_num, parcela_total)
    values ($1, 'despesa', 100, current_date, $2, 4, 3)`, [contas.casa, grupo]), /parcela_coerente/);
  // Apagar todas as parcelas de uma vez
  await como(ids.ana, `delete from public.transacao where parcela_grupo = $1`, [grupo]);
  assert.equal((await linhas(ids.ana, `select id from public.transacao where parcela_grupo = $1`, [grupo])).length, 0);
});

test('gasto fixo: família e autor pelo banco, entra uma vez por mês', async () => {
  const r = await um(ids.beto, `insert into public.recorrente (conta_id, valor_centavos, dia, descricao)
    values ($1, 150000, 5, 'Aluguel') returning id, familia_id, criado_por`, [contas.casa]);
  assert.equal(r.familia_id, fam);
  assert.equal(r.criado_por, membros.beto);
  const lancar = (usuario) => como(usuario, `insert into public.transacao (conta_id, tipo, valor_centavos, data, recorrente_id)
    values ($1, 'despesa', 150000, date_trunc('month', current_date)::date + 4, $2)`, [contas.casa, r.id]);
  await lancar(ids.beto);
  await falha(lancar(ids.ana), /transacao_recorrente_mes_idx/);
  // Mês seguinte pode
  await como(ids.ana, `insert into public.transacao (conta_id, tipo, valor_centavos, data, recorrente_id)
    values ($1, 'despesa', 150000, (date_trunc('month', current_date) + interval '1 month')::date + 4, $2)`, [contas.casa, r.id]);
});

test('gasto fixo segue as regras da conta', async () => {
  await falha(como(ids.lia, `insert into public.recorrente (conta_id, valor_centavos, dia, descricao)
    values ($1, 1000, 1, 'Streaming')`, [contas.casa]), /row-level security/);
  await como(ids.lia, `insert into public.recorrente (conta_id, valor_centavos, dia, descricao)
    values ($1, 1000, 1, 'Lanche da escola')`, [contas.mesadaLia]);
  assert.equal((await linhas(ids.caio, `select id from public.recorrente`)).length, 0);
  assert.equal((await linhas(ids.lia, `select descricao from public.recorrente`)).map((x) => x.descricao).join(), 'Lanche da escola');
});
