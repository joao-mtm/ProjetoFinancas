// Etapa 1: cartão de crédito (fatura, limite, pagamento) e arquivar conta.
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
async function falha(promessa, trecho) {
  await assert.rejects(promessa, (e) => {
    if (trecho) assert.match(e.message, trecho);
    return true;
  });
}
// Datas do banco voltam como Date à meia-noite UTC
const dia = (d) => (d == null ? null : new Date(d).toISOString().slice(0, 10));

let fam, membros, casa, nubank;

async function novaConta(usuario, campos) {
  const cols = Object.keys(campos);
  // Sem "returning": a regra de leitura da conta ainda não enxerga a linha nova
  await como(usuario,
    `insert into public.conta (${cols.join(', ')}) values (${cols.map((_, i) => `$${i + 1}`).join(', ')})`,
    Object.values(campos));
  return (await db.query(`select id from public.conta where nome = $1`, [campos.nome])).rows[0].id;
}

async function lancar(usuario, campos) {
  const cols = Object.keys(campos);
  return um(usuario,
    `insert into public.transacao (${cols.join(', ')}) values (${cols.map((_, i) => `$${i + 1}`).join(', ')})
     returning id, fatura`,
    Object.values(campos));
}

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

  // Nubank da casa: fecha dia 28, vence dia 5, limite de R$ 5.000
  nubank = await novaConta(ids.ana, {
    familia_id: fam, tipo: 'cartao', nome: 'Nubank', dia_fechamento: 28, dia_vencimento: 5, limite_centavos: 500000,
  });
});

test('fatura da compra: nome do mês em que vence', async () => {
  const casos = [
    ['2026-12-10', 28, 5, '2027-01-01'], // antes do fechamento, vence no mês seguinte
    ['2026-12-28', 28, 5, '2027-01-01'], // no dia do fechamento ainda entra
    ['2026-12-29', 28, 5, '2027-02-01'], // depois do fechamento, fatura seguinte
    ['2026-12-03', 6, 13, '2026-12-01'], // vence no mesmo mês do fechamento
    ['2026-12-07', 6, 13, '2027-01-01'],
    ['2027-02-28', 30, 7, '2027-03-01'], // fevereiro fecha no último dia
    ['2027-01-31', 30, 7, '2027-03-01'], // 31 > 30: já é o ciclo de fevereiro
  ];
  for (const [data, fecha, vence, esperado] of casos) {
    const r = await um(ids.ana, `select public.fatura_da_compra($1::date, $2::smallint, $3::smallint) as f`,
      [data, fecha, vence]);
    assert.equal(dia(r.f), esperado, `${data} fecha ${fecha} vence ${vence}`);
  }
});

test('compra no cartão entra na fatura; parcelas caem em faturas seguidas', async () => {
  const compra = await lancar(ids.beto, {
    conta_id: nubank, tipo: 'despesa', valor_centavos: 31240, data: '2026-12-10',
  });
  assert.equal(dia(compra.fatura), '2027-01-01');

  const grupo = '00000000-0000-4000-8000-0000000000aa';
  const p1 = await lancar(ids.beto, {
    conta_id: nubank, tipo: 'despesa', valor_centavos: 12000, data: '2026-12-10',
    parcela_grupo: grupo, parcela_num: 1, parcela_total: 2,
  });
  const p2 = await lancar(ids.beto, {
    conta_id: nubank, tipo: 'despesa', valor_centavos: 12000, data: '2027-01-10',
    parcela_grupo: grupo, parcela_num: 2, parcela_total: 2,
  });
  assert.equal(dia(p1.fatura), '2027-01-01');
  assert.equal(dia(p2.fatura), '2027-02-01');
});

test('parcela em mês curto: cada parcela numa fatura, sem repetir nem pular', async () => {
  // Fecha dia 28: a compra de 30/01 já é do ciclo de fevereiro (fatura de março).
  // A parcela 2 tem a data encurtada para 28/02, mas vai para abril, não para março de novo.
  const grupo = '00000000-0000-4000-8000-0000000000bb';
  const datas = ['2027-01-30', '2027-02-28', '2027-03-30'];
  const faturas = [];
  for (let i = 0; i < 3; i++) {
    const r = await lancar(ids.beto, {
      conta_id: nubank, tipo: 'despesa', valor_centavos: 10000, data: datas[i],
      parcela_grupo: grupo, parcela_num: i + 1, parcela_total: 3,
    });
    faturas.push(dia(r.fatura));
  }
  assert.deepEqual(faturas, ['2027-03-01', '2027-04-01', '2027-05-01']);
});

test('ajuste de saldo no cartão não entra em fatura', async () => {
  const r = await lancar(ids.ana, { conta_id: nubank, tipo: 'ajuste', valor_centavos: -5000, data: '2026-12-10' });
  assert.equal(r.fatura, null);
});

test('o app não escolhe a fatura de uma compra', async () => {
  const r = await lancar(ids.beto, {
    conta_id: nubank, tipo: 'despesa', valor_centavos: 1000, data: '2026-12-10', fatura: '2030-05-01',
  });
  assert.equal(dia(r.fatura), '2027-01-01');
});

test('compra fora do cartão não tem fatura', async () => {
  const r = await lancar(ids.ana, {
    conta_id: casa, tipo: 'despesa', valor_centavos: 1000, data: '2026-12-10', fatura: '2027-01-01',
  });
  assert.equal(r.fatura, null);
});

test('mudar a data da compra muda a fatura', async () => {
  const compra = await lancar(ids.beto, {
    conta_id: nubank, tipo: 'despesa', valor_centavos: 5000, data: '2026-12-10',
  });
  const r = await um(ids.beto, `select public.editar_transacao($1, 1, 5000, null, '2026-12-30', '', null, false) as r`,
    [compra.id]);
  assert.equal(r.r.ok, true);
  assert.equal(r.r.atual.fatura, '2027-02-01');
});

test('pagar fatura: transferência para o cartão guarda a fatura paga', async () => {
  const pag = await lancar(ids.ana, {
    conta_id: casa, conta_destino_id: nubank, tipo: 'transferencia', valor_centavos: 31240,
    data: '2027-01-03', fatura: '2027-01-01', descricao: 'Fatura de janeiro',
  });
  assert.equal(dia(pag.fatura), '2027-01-01');
});

test('não dá para pagar um cartão com outro cartão', async () => {
  const itau = await novaConta(ids.ana, {
    familia_id: fam, tipo: 'cartao', nome: 'Itaú', dia_fechamento: 6, dia_vencimento: 13,
  });
  await falha(lancar(ids.ana, {
    conta_id: itau, conta_destino_id: nubank, tipo: 'transferencia', valor_centavos: 100,
    data: '2026-12-10', fatura: '2027-01-01',
  }), /outro cartão/);
});

test('fechamento e vencimento andam juntos; limite é positivo', async () => {
  await falha(novaConta(ids.ana, { familia_id: fam, tipo: 'cartao', nome: 'Só fecha', dia_fechamento: 10 }));
  await falha(novaConta(ids.ana, {
    familia_id: fam, tipo: 'cartao', nome: 'Limite zero', dia_fechamento: 10, dia_vencimento: 20, limite_centavos: 0,
  }));
});

test('mudar os dias do cartão não mexe nas compras já lançadas', async () => {
  const antes = await lancar(ids.beto, { conta_id: nubank, tipo: 'despesa', valor_centavos: 700, data: '2026-12-20' });
  await como(ids.ana, `update public.conta set dia_fechamento = 15, dia_vencimento = 22 where id = $1`, [nubank]);
  const depois = await lancar(ids.beto, { conta_id: nubank, tipo: 'despesa', valor_centavos: 700, data: '2026-12-20' });
  const guardada = await um(ids.ana, `select fatura from public.transacao where id = $1`, [antes.id]);
  assert.equal(dia(guardada.fatura), '2027-01-01');
  assert.equal(dia(depois.fatura), '2027-01-01'); // fecha 15/jan, vence 22/jan
  const nova = await lancar(ids.beto, { conta_id: nubank, tipo: 'despesa', valor_centavos: 700, data: '2026-12-10' });
  assert.equal(dia(nova.fatura), '2026-12-01'); // fecha 15/dez, vence 22/dez
  await como(ids.ana, `update public.conta set dia_fechamento = 28, dia_vencimento = 5 where id = $1`, [nubank]);
});

test('cartão antigo que ganha os dias: compras já lançadas entram nas faturas', async () => {
  const velho = await novaConta(ids.ana, { familia_id: fam, tipo: 'cartao', nome: 'Velho' });
  const compra = await lancar(ids.ana, { conta_id: velho, tipo: 'despesa', valor_centavos: 900, data: '2026-12-10' });
  assert.equal(compra.fatura, null);
  await como(ids.ana, `update public.conta set dia_fechamento = 28, dia_vencimento = 5 where id = $1`, [velho]);
  const r = await um(ids.ana, `select fatura from public.transacao where id = $1`, [compra.id]);
  assert.equal(dia(r.fatura), '2027-01-01');

  // Apagar os dias e preencher outros não mexe nas compras que já têm fatura
  await como(ids.ana, `update public.conta set dia_fechamento = null, dia_vencimento = null where id = $1`, [velho]);
  await como(ids.ana, `update public.conta set dia_fechamento = 5, dia_vencimento = 15 where id = $1`, [velho]);
  const depois = await um(ids.ana, `select fatura from public.transacao where id = $1`, [compra.id]);
  assert.equal(dia(depois.fatura), '2027-01-01');
});

test('só cartão tem dias e limite', async () => {
  await falha(novaConta(ids.ana, {
    familia_id: fam, tipo: 'corrente', nome: 'Corrente com limite', limite_centavos: 1000,
  }), /so_cartao_tem_fatura/);
});

test('arquivar: cartão com dívida não; depois de pagar, sim', async () => {
  const cartao = await novaConta(ids.ana, {
    familia_id: fam, tipo: 'cartao', nome: 'Para arquivar', dia_fechamento: 28, dia_vencimento: 5,
  });
  await lancar(ids.ana, { conta_id: cartao, tipo: 'despesa', valor_centavos: 2000, data: '2026-12-10' });
  await falha(como(ids.ana, `update public.conta set arquivada = true where id = $1`, [cartao]), /Pague a fatura/);

  await lancar(ids.ana, {
    conta_id: casa, conta_destino_id: cartao, tipo: 'transferencia', valor_centavos: 2000,
    data: '2026-12-10', fatura: '2027-01-01',
  });
  await como(ids.ana, `update public.conta set arquivada = true where id = $1`, [cartao]);
  const r = await um(ids.ana, `select arquivada from public.conta where id = $1`, [cartao]);
  assert.equal(r.arquivada, true);

  // Arquivada não recebe lançamento
  await falha(lancar(ids.ana, { conta_id: cartao, tipo: 'despesa', valor_centavos: 100, data: '2026-12-11' }));

  // E dá para desarquivar
  await como(ids.ana, `update public.conta set arquivada = false where id = $1`, [cartao]);
});

test('não dá para mudar o tipo nem o dono da conta', async () => {
  await falha(como(ids.ana, `update public.conta set tipo = 'corrente' where id = $1`, [nubank]), /tipo de um cartão/);
  await falha(como(ids.ana, `update public.conta set dono_id = $2 where id = $1`, [nubank, membros.ana]));
});

test('adulto não edita o cartão da casa', async () => {
  await como(ids.beto, `update public.conta set nome = 'Hackeado' where id = $1`, [nubank]);
  const r = await um(ids.ana, `select nome from public.conta where id = $1`, [nubank]);
  assert.equal(r.nome, 'Nubank');
});
