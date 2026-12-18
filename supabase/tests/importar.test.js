// Etapa 4: importar extrato, categorias lembradas e comprovantes.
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

let fam, casa, anaPessoal, categoria;

const importar = (usuario, conta, itens, arquivo = 'extrato.ofx') =>
  um(usuario, `select public.importar_lancamentos($1, $2, $3::jsonb) as r`, [conta, arquivo, JSON.stringify(itens)])
    .then((x) => x.r);
const contar = async (sql, params) => Number((await db.query(sql, params)).rows[0].n);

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
  const codLeo = (await um(ids.ana, `select public.criar_convite($1, 'dependente', 'Leo') as c`, [fam])).c;
  await um(ids.leo, `select public.aceitar_convite($1, '') as f`, [codLeo]);
  casa = (await db.query(`select id from public.conta where familia_id = $1 and dono_id is null`, [fam])).rows[0].id;
  categoria = (await db.query(`select id from public.categoria where familia_id = $1 limit 1`, [fam])).rows[0].id;
  await como(ids.ana,
    `insert into public.conta (familia_id, nome, tipo, dono_id, visivel_para)
     values ($1, 'Pessoal da Ana', 'corrente', (select id from public.membro where familia_id = $1 and usuario_id = $2), 'privada')`,
    [fam, ids.ana]);
  anaPessoal = (await db.query(`select id from public.conta where nome = 'Pessoal da Ana'`)).rows[0].id;
});

test('importa: vira despesa ou receita, com categoria e sem passar de 120 letras', async () => {
  const r = await importar(ids.ana, casa, [
    { data: '2026-12-03', valor_centavos: -31240, descricao: 'SUPERMERCADO BOM PRECO', categoria_id: categoria, codigo: 'f1' },
    { data: '2026-12-10', valor_centavos: 20000, descricao: 'x'.repeat(300), categoria_id: null, codigo: 'f2' },
    { data: '2026-12-11', valor_centavos: 0, descricao: 'zero', codigo: 'f3' },
  ]);
  assert.equal(r.importados, 2);
  assert.equal(r.repetidos, 1, 'o de valor zero não entra');
  const linhas = (await db.query(
    `select tipo, valor_centavos, categoria_id, length(descricao) as t, origem, autor_id is not null as autor
     from public.transacao where importacao_id = $1 order by data`, [r.importacao_id])).rows;
  assert.equal(linhas[0].tipo, 'despesa');
  assert.equal(Number(linhas[0].valor_centavos), 31240);
  assert.equal(linhas[0].categoria_id, categoria);
  assert.equal(linhas[1].tipo, 'receita');
  assert.equal(linhas[1].t, 120);
  assert.equal(linhas[0].origem, 'importacao');
  assert.ok(linhas[0].autor);
});

test('o mesmo arquivo de novo não repete nada (código do banco)', async () => {
  const itens = [{ data: '2026-12-03', valor_centavos: -31240, descricao: 'SUPERMERCADO', codigo: 'f1' }];
  const r = await importar(ids.ana, casa, itens);
  assert.equal(r.importados, 0);
  assert.equal(r.repetidos, 1);
  assert.equal(r.importacao_id, null);
  assert.equal(await contar(`select count(*) as n from public.importacao where conta_id = $1`, [casa]), 1);
});

test('o mesmo código em outra conta é outro lançamento', async () => {
  const r = await importar(ids.ana, anaPessoal, [{ data: '2026-12-03', valor_centavos: -500, descricao: 'Café', codigo: 'f1' }]);
  assert.equal(r.importados, 1);
});

test('sem código, cada linha entra (a revisão no app é que evita repetir)', async () => {
  const itens = [{ data: '2026-12-05', valor_centavos: -1000, descricao: 'Padaria' }];
  assert.equal((await importar(ids.ana, casa, itens)).importados, 1);
  assert.equal((await importar(ids.ana, casa, itens)).importados, 1);
});

test('quem não pode lançar na conta não importa', async () => {
  const item = [{ data: '2026-12-03', valor_centavos: -100, descricao: 'x', codigo: 'z1' }];
  await rejeita(ids.carla, `select public.importar_lancamentos($1, 'a', $2::jsonb)`, [casa, JSON.stringify(item)], /lançar/);
  await rejeita(ids.leo, `select public.importar_lancamentos($1, 'a', $2::jsonb)`, [casa, JSON.stringify(item)], /lançar/);
  await rejeita(ids.beto, `select public.importar_lancamentos($1, 'a', $2::jsonb)`, [anaPessoal, JSON.stringify(item)], /lançar/);
});

test('lista vazia, grande demais e categoria de outra família são recusadas', async () => {
  await rejeita(ids.ana, `select public.importar_lancamentos($1, 'a', '[]'::jsonb)`, [casa], /Nada para importar/);
  const muitos = Array.from({ length: 1001 }, (_, i) => ({ data: '2026-12-01', valor_centavos: -1, descricao: 'a', codigo: `m${i}` }));
  await rejeita(ids.ana, `select public.importar_lancamentos($1, 'a', $2::jsonb)`, [casa, JSON.stringify(muitos)], /1000/);
  const outraFam = (await um(ids.carla, `select public.criar_familia('Outra', 'Carla') as id`)).id;
  const catDeFora = (await db.query(`select id from public.categoria where familia_id = $1 limit 1`, [outraFam])).rows[0].id;
  await rejeita(ids.ana, `select public.importar_lancamentos($1, 'a', $2::jsonb)`,
    [casa, JSON.stringify([{ data: '2026-12-01', valor_centavos: -100, descricao: 'a', categoria_id: catDeFora, codigo: 'cf' }])],
    /outra família/);
  assert.equal(await contar(`select count(*) as n from public.transacao where codigo_externo = 'cf'`), 0, 'nada fica pela metade');
});

test('importação aparece só para quem vê a conta', async () => {
  const r = await importar(ids.ana, anaPessoal, [{ data: '2026-12-06', valor_centavos: -700, descricao: 'Lanche', codigo: 'p9' }]);
  assert.equal((await como(ids.ana, `select 1 from public.importacao where id = $1`, [r.importacao_id])).rows.length, 1);
  assert.equal((await como(ids.beto, `select 1 from public.importacao where id = $1`, [r.importacao_id])).rows.length, 0);
});

test('desfazer: apaga só os lançamentos daquela importação, e libera os códigos', async () => {
  const r = await importar(ids.beto, casa, [
    { data: '2026-12-07', valor_centavos: -100, descricao: 'a', codigo: 'd1' },
    { data: '2026-12-07', valor_centavos: -200, descricao: 'b', codigo: 'd2' },
  ]);
  const antes = await contar(`select count(*) as n from public.transacao where conta_id = $1`, [casa]);
  await rejeita(ids.carla, `select public.desfazer_importacao($1)`, [r.importacao_id], /não encontrada/);
  assert.equal((await um(ids.beto, `select public.desfazer_importacao($1) as n`, [r.importacao_id])).n, 2);
  assert.equal(await contar(`select count(*) as n from public.transacao where conta_id = $1`, [casa]), antes - 2);
  assert.equal(await contar(`select count(*) as n from public.importacao where id = $1`, [r.importacao_id]), 0);
  const de_novo = await importar(ids.beto, casa, [{ data: '2026-12-07', valor_centavos: -100, descricao: 'a', codigo: 'd1' }]);
  assert.equal(de_novo.importados, 1, 'depois de desfazer, o mesmo arquivo pode entrar de novo');
});

test('desfazer: outro adulto não pode, o administrador pode, e só por 24 horas', async () => {
  const r = await importar(ids.beto, casa, [{ data: '2026-12-08', valor_centavos: -100, descricao: 'a', codigo: 'e1' }]);
  const r2 = await importar(ids.ana, casa, [{ data: '2026-12-08', valor_centavos: -100, descricao: 'a', codigo: 'e2' }]);
  await rejeita(ids.beto, `select public.desfazer_importacao($1)`, [r2.importacao_id], /Só quem importou/);
  assert.equal((await um(ids.ana, `select public.desfazer_importacao($1) as n`, [r.importacao_id])).n, 1);
  await db.query(`update public.importacao set criado_em = now() - interval '25 hours' where id = $1`, [r2.importacao_id]);
  await rejeita(ids.ana, `select public.desfazer_importacao($1)`, [r2.importacao_id], /24 horas/);
});

test('desfazer: se quem importou saiu da família, outro adulto não desfaz', async () => {
  const r = await importar(ids.beto, casa, [{ data: '2026-12-08', valor_centavos: -100, descricao: 'a', codigo: 'g1' }]);
  await db.query(`update public.importacao set membro_id = null where id = $1`, [r.importacao_id]);
  await rejeita(ids.beto, `select public.desfazer_importacao($1)`, [r.importacao_id], /Só quem importou/);
  assert.equal((await um(ids.ana, `select public.desfazer_importacao($1) as n`, [r.importacao_id])).n, 1);
});

test('código do banco muito longo é cortado em vez de derrubar a importação', async () => {
  const r = await importar(ids.ana, casa, [{ data: '2026-12-08', valor_centavos: -100, descricao: 'a', codigo: 'L'.repeat(200) }]);
  assert.equal(r.importados, 1);
});

test('categoria lembrada: a família toda vê, a chave é gravada em maiúsculas, vale a última escolha', async () => {
  await como(ids.ana, `insert into public.categoria_lembrada (familia_id, chave, categoria_id) values ($1, 'ifood restaurante', $2)`, [fam, categoria]);
  const outra = (await db.query(`select id from public.categoria where familia_id = $1 and id <> $2 limit 1`, [fam, categoria])).rows[0].id;
  await como(ids.beto,
    `insert into public.categoria_lembrada (familia_id, chave, categoria_id) values ($1, 'IFOOD RESTAURANTE', $2)
     on conflict (familia_id, chave) do update set categoria_id = excluded.categoria_id`, [fam, outra]);
  const linhas = (await como(ids.ana, `select chave, categoria_id from public.categoria_lembrada where familia_id = $1`, [fam])).rows;
  assert.equal(linhas.length, 1);
  assert.equal(linhas[0].chave, 'IFOOD RESTAURANTE');
  assert.equal(linhas[0].categoria_id, outra);
  assert.equal((await como(ids.carla, `select 1 from public.categoria_lembrada`)).rows.length, 0, 'de fora não vê');
});

test('categoria lembrada: dependente só lê; categoria de outra família é recusada', async () => {
  assert.equal((await como(ids.leo, `select 1 from public.categoria_lembrada`)).rows.length, 1);
  await rejeita(ids.leo, `insert into public.categoria_lembrada (familia_id, chave, categoria_id) values ($1, 'LOJA', $2)`, [fam, categoria], /row-level security/);
  const outraFam = (await db.query(`select id from public.familia where nome = 'Outra'`)).rows[0].id;
  const catDeFora = (await db.query(`select id from public.categoria where familia_id = $1 limit 1`, [outraFam])).rows[0].id;
  await rejeita(ids.ana, `insert into public.categoria_lembrada (familia_id, chave, categoria_id) values ($1, 'LOJA', $2)`, [fam, catDeFora], /outra família/);
});

test('comprovante: quem lançou anexa até 3; os outros só veem o que podem ver', async () => {
  const t = (await um(ids.ana,
    `insert into public.transacao (conta_id, tipo, valor_centavos, data) values ($1, 'despesa', 5000, '2026-12-09') returning id`, [casa])).id;
  const caminho = (n) => `${fam}/${t}/foto${n}.jpg`;
  for (const n of [1, 2, 3]) {
    await como(ids.ana, `insert into public.comprovante (transacao_id, familia_id, caminho) values ($1, $2, $3)`, [t, fam, caminho(n)]);
  }
  await rejeita(ids.ana, `insert into public.comprovante (transacao_id, familia_id, caminho) values ($1, $2, $3)`, [t, fam, caminho(4)], /No máximo 3/);
  assert.equal((await como(ids.beto, `select 1 from public.comprovante where transacao_id = $1`, [t])).rows.length, 3, 'adulto vê o da conta da casa');
  assert.equal((await como(ids.carla, `select 1 from public.comprovante where transacao_id = $1`, [t])).rows.length, 0);
  await rejeita(ids.beto, `insert into public.comprovante (transacao_id, familia_id, caminho) values ($1, $2, $3)`, [t, fam, caminho(9)], /não pode anexar/);
  const t2 = (await um(ids.ana,
    `insert into public.transacao (conta_id, tipo, valor_centavos, data) values ($1, 'despesa', 700, '2026-12-09') returning id`, [casa])).id;
  await rejeita(ids.beto, `insert into public.comprovante (transacao_id, familia_id, caminho) values ($1, $2, $3)`, [t2, fam, `${fam}/${t2}/b.jpg`], /não pode anexar/);
  await como(ids.ana, `delete from public.comprovante where caminho = $1`, [caminho(1)]);
  assert.equal(await contar(`select count(*) as n from public.comprovante where transacao_id = $1`, [t]), 2);
});

test('comprovante: quem não pode mexer no lançamento é barrado antes de tudo', async () => {
  const t = (await um(ids.ana, `insert into public.transacao (conta_id, tipo, valor_centavos, data) values ($1, 'despesa', 300, '2026-12-09') returning id`, [casa])).id;
  await rejeita(ids.carla, `insert into public.comprovante (transacao_id, familia_id, caminho) values ($1, $2, $3)`, [t, fam, `${fam}/${t}/x.jpg`], /não pode anexar/);
});

test('comprovante: caminho de outro lançamento é recusado e apagar o lançamento leva os comprovantes', async () => {
  const t = (await um(ids.ana,
    `insert into public.transacao (conta_id, tipo, valor_centavos, data) values ($1, 'despesa', 100, '2026-12-09') returning id`, [casa])).id;
  await rejeita(ids.ana, `insert into public.comprovante (transacao_id, familia_id, caminho) values ($1, $2, $3)`,
    [t, fam, `${fam}/00000000-0000-4000-8000-0000000000ff/x.jpg`], /inválido/);
  await como(ids.ana, `insert into public.comprovante (transacao_id, familia_id, caminho) values ($1, $2, $3)`, [t, fam, `${fam}/${t}/a.jpg`]);
  await como(ids.ana, `delete from public.transacao where id = $1`, [t]);
  assert.equal(await contar(`select count(*) as n from public.comprovante where transacao_id = $1`, [t]), 0);
});
