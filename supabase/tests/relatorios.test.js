// Etapa 2: relatórios (totais por mês, categoria e pessoa).
// Simula o Supabase: esquema auth, auth.uid() e o papel "authenticated".
import { test, before } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();

const ids = {
  ana: '00000000-0000-4000-8000-000000000001', // cria a família (admin)
  beto: '00000000-0000-4000-8000-000000000002', // adulto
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
const dia = (d) => (d == null ? null : new Date(d).toISOString().slice(0, 10));

let fam, membros, casa, nubank, privadaBeto, mercado, lazer, salario;

async function novaConta(usuario, campos) {
  const cols = Object.keys(campos);
  await como(usuario,
    `insert into public.conta (${cols.join(', ')}) values (${cols.map((_, i) => `$${i + 1}`).join(', ')})`,
    Object.values(campos));
  return (await db.query(`select id from public.conta where nome = $1`, [campos.nome])).rows[0].id;
}

async function lancar(usuario, campos) {
  const cols = Object.keys(campos);
  await como(usuario,
    `insert into public.transacao (${cols.join(', ')}) values (${cols.map((_, i) => `$${i + 1}`).join(', ')})`,
    Object.values(campos));
}

/** Chama a função e devolve as linhas com datas em texto e números como Number. */
async function relatorio(usuario, de, ate, dia_ = null, pelaFatura = false) {
  const r = await como(usuario,
    `select * from public.relatorio_lancamentos($1, $2::date, $3::date, $4, $5)`,
    [fam, de, ate, dia_, pelaFatura]);
  return r.rows.map((l) => ({ ...l, mes: dia(l.mes), total_centavos: Number(l.total_centavos) }));
}
const soma = (linhas, filtro = () => true) => linhas.filter(filtro).reduce((s, l) => s + l.total_centavos, 0);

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
  membros = Object.fromEntries((await db.query(
    `select u.nome, m.id from public.membro m join public.usuario u on u.id = m.usuario_id`)).rows
    .map((r) => [r.nome, r.id]));
  casa = (await db.query(`select id from public.conta where familia_id = $1 and dono_id is null`, [fam])).rows[0].id;
  nubank = await novaConta(ids.ana, {
    familia_id: fam, tipo: 'cartao', nome: 'Nubank', dia_fechamento: 28, dia_vencimento: 5,
  });
  privadaBeto = await novaConta(ids.beto, {
    familia_id: fam, dono_id: membros.beto, tipo: 'corrente', nome: 'Conta do Beto', visivel_para: 'privada',
  });
  const cat = async (nome) =>
    (await db.query(`select id from public.categoria where familia_id = $1 and nome = $2`, [fam, nome])).rows[0].id;
  [mercado, lazer, salario] = [await cat('Mercado'), await cat('Lazer'), await cat('Salário')];

  // Novembro e dezembro de 2026
  await lancar(ids.ana, { conta_id: casa, tipo: 'despesa', valor_centavos: 10000, data: '2026-11-05', categoria_id: mercado });
  await lancar(ids.ana, { conta_id: casa, tipo: 'despesa', valor_centavos: 4000, data: '2026-11-20', categoria_id: mercado });
  await lancar(ids.ana, { conta_id: casa, tipo: 'despesa', valor_centavos: 15000, data: '2026-12-03', categoria_id: mercado });
  await lancar(ids.beto, {
    conta_id: casa, tipo: 'despesa', valor_centavos: 6000, data: '2026-12-10', categoria_id: lazer, para_quem_id: membros.beto,
  });
  await lancar(ids.ana, { conta_id: casa, tipo: 'receita', valor_centavos: 900000, data: '2026-12-05', categoria_id: salario });
  // Fora dos relatórios: ajuste e transferência
  await lancar(ids.ana, { conta_id: casa, tipo: 'ajuste', valor_centavos: 50000, data: '2026-12-06' });
  await lancar(ids.ana, {
    conta_id: casa, conta_destino_id: nubank, tipo: 'transferencia', valor_centavos: 20000, data: '2026-12-07',
  });
  // Cartão: a de 29/12 é da fatura de fevereiro
  await lancar(ids.ana, { conta_id: nubank, tipo: 'despesa', valor_centavos: 3000, data: '2026-12-10', categoria_id: lazer });
  await lancar(ids.ana, { conta_id: nubank, tipo: 'despesa', valor_centavos: 2500, data: '2026-12-29', categoria_id: lazer });
  // Conta privada do Beto: só ele vê
  await lancar(ids.beto, {
    conta_id: privadaBeto, tipo: 'despesa', valor_centavos: 7000, data: '2026-12-02', categoria_id: lazer, para_quem_id: membros.beto,
  });
});

test('soma gastos e entradas por mês e categoria; ajuste e transferência ficam de fora', async () => {
  const l = await relatorio(ids.ana, '2026-11-01', '2027-01-01');
  assert.ok(l.every((x) => x.tipo === 'despesa' || x.tipo === 'receita'));
  assert.equal(soma(l, (x) => x.mes === '2026-11-01' && x.tipo === 'despesa'), 14000);
  assert.equal(soma(l, (x) => x.mes === '2026-12-01' && x.tipo === 'despesa'), 15000 + 6000 + 3000 + 2500);
  assert.equal(soma(l, (x) => x.mes === '2026-12-01' && x.tipo === 'receita'), 900000);
  const mercadoNov = l.find((x) => x.mes === '2026-11-01' && x.categoria_id === mercado);
  assert.equal(mercadoNov.quantos, 2);
  const lazerBeto = l.find((x) => x.mes === '2026-12-01' && x.categoria_id === lazer && x.para_quem_id === membros.beto);
  assert.equal(lazerBeto.total_centavos, 6000);
});

test('marca o que é até o dia pedido, para comparar com o mês anterior pela metade', async () => {
  const l = await relatorio(ids.ana, '2026-11-01', '2027-01-01', 11);
  assert.equal(soma(l, (x) => x.mes === '2026-11-01' && x.ate_o_dia), 10000); // 05/11 sim, 20/11 não
  assert.equal(soma(l, (x) => x.mes === '2026-11-01' && !x.ate_o_dia), 4000);
  const semDia = await relatorio(ids.ana, '2026-11-01', '2027-01-01');
  assert.ok(semDia.every((x) => x.ate_o_dia));
});

test('pelo mês em que é pago: compra no cartão conta no mês da fatura', async () => {
  const pelaData = await relatorio(ids.ana, '2026-12-01', '2027-03-01');
  assert.equal(soma(pelaData, (x) => x.conta_id === nubank && x.mes === '2026-12-01'), 5500);

  const pelaFatura = await relatorio(ids.ana, '2026-12-01', '2027-03-01', null, true);
  assert.equal(soma(pelaFatura, (x) => x.conta_id === nubank && x.mes === '2026-12-01'), 0);
  assert.equal(soma(pelaFatura, (x) => x.conta_id === nubank && x.mes === '2027-01-01'), 3000);
  assert.equal(soma(pelaFatura, (x) => x.conta_id === nubank && x.mes === '2027-02-01'), 2500);
  // O que não é cartão continua no mês da compra
  assert.equal(soma(pelaFatura, (x) => x.conta_id === casa && x.mes === '2026-12-01' && x.tipo === 'despesa'), 21000);

  // Pedindo só janeiro, a compra de dezembro que vence em janeiro aparece
  const soJaneiro = await relatorio(ids.ana, '2027-01-01', '2027-02-01', null, true);
  assert.equal(soma(soJaneiro, (x) => x.conta_id === nubank), 3000);
});

test('sem separar por categoria: menos linhas e o mesmo total', async () => {
  const r = await como(ids.ana,
    `select * from public.relatorio_lancamentos($1, '2026-11-01', '2027-01-01', null, false, false)`, [fam]);
  const linhas = r.rows.map((l) => ({ ...l, mes: dia(l.mes), total_centavos: Number(l.total_centavos) }));
  assert.ok(linhas.every((l) => l.categoria_id === null));
  const comCategoria = await relatorio(ids.ana, '2026-11-01', '2027-01-01');
  assert.ok(linhas.length <= comCategoria.length);
  assert.equal(soma(linhas), soma(comCategoria));
});

test('cada um só soma o que pode ver: conta privada fica de fora para os outros', async () => {
  const daAna = await relatorio(ids.ana, '2026-12-01', '2027-01-01');
  assert.equal(soma(daAna, (x) => x.conta_id === privadaBeto), 0);
  const doBeto = await relatorio(ids.beto, '2026-12-01', '2027-01-01');
  assert.equal(soma(doBeto, (x) => x.conta_id === privadaBeto), 7000);
});

test('quem não é da família não vê nada, e anônimo não pode chamar', async () => {
  const estranho = '00000000-0000-4000-8000-000000000009';
  await db.query(`insert into auth.users (id, email) values ($1, 'x@exemplo.com')`, [estranho]);
  const l = await relatorio(estranho, '2026-01-01', '2027-12-01');
  assert.equal(l.length, 0);
  await db.exec('set role anon;');
  try {
    await assert.rejects(db.query(`select * from public.relatorio_lancamentos($1, '2026-01-01', '2027-01-01')`, [fam]));
  } finally {
    await db.exec('reset role;');
  }
});
