// Etapa 3: metas (caixinhas) e quem pode ver, guardar e retirar.
import { test, before } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const ids = {
  ana: '00000000-0000-4000-8000-000000000001', // administradora
  beto: '00000000-0000-4000-8000-000000000002', // adulto
  carla: '00000000-0000-4000-8000-000000000003', // de fora
  leo: '00000000-0000-4000-8000-000000000004', // dependente
};

async function como(usuario, sql, params = []) {
  await db.exec(`reset role; set role authenticated; select set_config('request.jwt.claim.sub', '${usuario}', false);`);
  try {
    return await db.query(sql, params);
  } finally {
    await db.exec('reset role;');
  }
}
const um = async (usuario, sql, params) => (await como(usuario, sql, params)).rows[0];
const rejeita = (usuario, sql, params, padrao) => assert.rejects(() => como(usuario, sql, params), padrao);

let fam, casa, viagem, soDaAna;

const novaMeta = async (usuario, campos) => {
  const cols = Object.keys(campos);
  return (await um(usuario,
    `insert into public.meta (${cols.join(', ')}) values (${cols.map((_, i) => `$${i + 1}`).join(', ')}) returning id`,
    Object.values(campos))).id;
};
const mover = (usuario, meta, valor, conta = null) =>
  como(usuario, `insert into public.meta_movimento (meta_id, valor_centavos, conta_id) values ($1, $2, $3)`,
    [meta, valor, conta]);
const guardado = async (usuario, meta) =>
  Number((await um(usuario, `select guardado_centavos from public.meta_guardado where meta_id = $1`, [meta]))?.guardado_centavos ?? NaN);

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
  const cod = (await um(ids.ana, `select public.criar_convite($1, 'adulto', 'Beto') as c`, [fam])).c;
  await um(ids.beto, `select public.aceitar_convite($1, '') as f`, [cod]);
  casa = (await db.query(`select id from public.conta where familia_id = $1 and dono_id is null`, [fam])).rows[0].id;
  viagem = await novaMeta(ids.ana, { familia_id: fam, nome: 'Viagem', valor_alvo_centavos: 600000, prazo: '2027-07-31', icone: 'flight' });
  soDaAna = await novaMeta(ids.ana, { familia_id: fam, nome: 'Presente do Beto', valor_alvo_centavos: 30000, da_familia: false });
});

test('meta da família: todos veem e guardam; o total soma os movimentos', async () => {
  await mover(ids.ana, viagem, 20000, casa);
  await mover(ids.beto, viagem, 15000);
  assert.equal(await guardado(ids.ana, viagem), 35000);
  assert.equal(await guardado(ids.beto, viagem), 35000);
  const quem = await como(ids.ana, `select membro_id from public.meta_movimento where meta_id = $1`, [viagem]);
  assert.equal(new Set(quem.rows.map((r) => r.membro_id)).size, 2, 'cada movimento guarda quem fez');
});

test('retirar nunca passa do que está guardado', async () => {
  await mover(ids.beto, viagem, -5000);
  assert.equal(await guardado(ids.ana, viagem), 30000);
  await rejeita(ids.beto, `insert into public.meta_movimento (meta_id, valor_centavos) values ($1, -30001)`, [viagem], /só tem/);
  assert.equal(await guardado(ids.ana, viagem), 30000);
});

test('movimento zero e meta com valor zero são recusados', async () => {
  await rejeita(ids.ana, `insert into public.meta_movimento (meta_id, valor_centavos) values ($1, 0)`, [viagem], /check/i);
  await rejeita(ids.ana, `insert into public.meta (familia_id, nome, valor_alvo_centavos) values ($1, 'x', 0)`, [fam], /check/i);
});

test('meta pessoal: só o dono vê e guarda', async () => {
  assert.equal((await como(ids.ana, `select id from public.meta where id = $1`, [soDaAna])).rows.length, 1);
  assert.equal((await como(ids.beto, `select id from public.meta where id = $1`, [soDaAna])).rows.length, 0);
  assert.equal((await como(ids.beto, `select * from public.meta_guardado where meta_id = $1`, [soDaAna])).rows.length, 0);
  await rejeita(ids.beto, `insert into public.meta_movimento (meta_id, valor_centavos) values ($1, 100)`, [soDaAna], /não encontrada/);
  await mover(ids.ana, soDaAna, 1000);
  assert.equal(await guardado(ids.ana, soDaAna), 1000);
  assert.equal((await como(ids.beto, `select 1 from public.meta_movimento where meta_id = $1`, [soDaAna])).rows.length, 0);
});

test('meta pessoal sempre fica no nome de quem criou', async () => {
  const id = await novaMeta(ids.beto, { familia_id: fam, nome: 'Tênis', valor_alvo_centavos: 50000, da_familia: false });
  const m = await um(ids.beto, `select dono_id, criado_por from public.meta where id = $1`, [id]);
  assert.equal(m.dono_id, m.criado_por);
  const ana = (await db.query(`select id from public.membro where familia_id = $1 and apelido = 'Ana'`, [fam])).rows[0].id;
  await rejeita(ids.beto,
    `insert into public.meta (familia_id, nome, valor_alvo_centavos, da_familia, dono_id) values ($1, 'y', 100, false, $2)`,
    [fam, ana], /só pode ser criada para você/);
});

test('editar: quem criou ou o administrador; outro adulto não', async () => {
  await como(ids.ana, `update public.meta set nome = 'Viagem de julho' where id = $1`, [viagem]);
  assert.equal((await um(ids.ana, `select nome from public.meta where id = $1`, [viagem])).nome, 'Viagem de julho');
  const doBeto = await novaMeta(ids.beto, { familia_id: fam, nome: 'Bicicleta', valor_alvo_centavos: 90000 });
  await como(ids.beto, `update public.meta set valor_alvo_centavos = 100000 where id = $1`, [doBeto]);
  assert.equal(Number((await um(ids.ana, `select valor_alvo_centavos from public.meta where id = $1`, [doBeto])).valor_alvo_centavos), 100000);
  // Beto não altera a meta que a Ana criou (a atualização não acha a linha)
  await como(ids.beto, `update public.meta set nome = 'Roubada' where id = $1`, [viagem]);
  assert.equal((await um(ids.ana, `select nome from public.meta where id = $1`, [viagem])).nome, 'Viagem de julho');
  // e a meta não muda de "da família" para "pessoal"
  await como(ids.beto, `update public.meta set da_familia = false where id = $1`, [doBeto]);
  assert.equal((await um(ids.ana, `select da_familia from public.meta where id = $1`, [doBeto])).da_familia, true);
});

test('apagar: o administrador pode, e os movimentos vão junto', async () => {
  const id = await novaMeta(ids.beto, { familia_id: fam, nome: 'Temporária', valor_alvo_centavos: 1000 });
  await mover(ids.beto, id, 500);
  await como(ids.ana, `delete from public.meta where id = $1`, [id]);
  assert.equal((await db.query(`select count(*)::int as n from public.meta where id = $1`, [id])).rows[0].n, 0);
  assert.equal((await db.query(`select count(*)::int as n from public.meta_movimento where meta_id = $1`, [id])).rows[0].n, 0);
});

test('dependente não retira de meta dos outros, mas retira das próprias', async () => {
  const cod = (await um(ids.ana, `select public.criar_convite($1, 'dependente', 'Léo') as c`, [fam])).c;
  await um(ids.leo, `select public.aceitar_convite($1, '') as f`, [cod]);
  await mover(ids.ana, viagem, 10000);
  await rejeita(ids.leo, `insert into public.meta_movimento (meta_id, valor_centavos) values ($1, -100)`, [viagem], /próprias metas/);
  // guardar na meta da família pode
  await mover(ids.leo, viagem, 500);
  const dele = await novaMeta(ids.leo, { familia_id: fam, nome: 'Bola', valor_alvo_centavos: 20000, da_familia: false });
  await mover(ids.leo, dele, 3000);
  await mover(ids.leo, dele, -1000);
  assert.equal(await guardado(ids.leo, dele), 2000);
});

test('quem é de fora não vê nem cria nada', async () => {
  assert.equal((await como(ids.carla, `select id from public.meta`)).rows.length, 0);
  assert.equal((await como(ids.carla, `select * from public.meta_guardado`)).rows.length, 0);
  await rejeita(ids.carla, `insert into public.meta (familia_id, nome, valor_alvo_centavos) values ($1, 'z', 100)`, [fam], /./);
  await rejeita(ids.carla, `insert into public.meta_movimento (meta_id, valor_centavos) values ($1, 100)`, [viagem], /não encontrada/);
});

test('a conta do movimento precisa ser da mesma família', async () => {
  await um(ids.carla, `select public.criar_familia('Outra', 'Carla') as id`);
  const dela = (await db.query(
    `select c.id from public.conta c join public.familia f on f.id = c.familia_id where f.nome = 'Outra' and c.dono_id is null`)).rows[0].id;
  await rejeita(ids.ana, `insert into public.meta_movimento (meta_id, valor_centavos, conta_id) values ($1, 100, $2)`, [viagem, dela], /outra família/);
});
