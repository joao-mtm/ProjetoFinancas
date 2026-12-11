import { test } from '@playwright/test';
import { abrir, verTexto, tocar, preencher, digitarValor, foto } from './ajuda.js';

// Relatórios: gastos do mês por categoria e pessoa, uma categoria, 12 meses e as opções.
const sufixo = Date.now().toString(36);
const duda = { nome: 'Duda', email: `duda.${sufixo}@finex.test`, senha: 'senha-e2e-456' };

test('relatórios: gastos do mês, categoria, 12 meses e contar pela fatura', async ({ page }) => {
  await abrir(page);
  await tocar(page, 'Criar conta nova');
  await preencher(page, 'Seu nome', duda.nome);
  await preencher(page, 'E-mail', duda.email);
  await preencher(page, 'Senha', duda.senha);
  await tocar(page, /^Criar conta$/);
  await verTexto(page, 'Criar a família');
  await preencher(page, 'Nome da família', 'Casa Relatório');
  await tocar(page, /^Criar a família$/);
  await verTexto(page, 'A família gastou em');

  // ---- Uma entrada e um gasto no mês -----------------------------------
  await tocar(page, 'Lançar gasto');
  await tocar(page, /^Entrada$/);
  await digitarValor(page, '500000');
  await tocar(page, /^Salário$/);
  await verTexto(page, 'A família gastou em');

  await tocar(page, 'Lançar gasto');
  await digitarValor(page, '4590');
  await tocar(page, /^Mercado$/);
  await verTexto(page, 'R$ 45,90');

  // ---- Relatórios › Gastos ---------------------------------------------
  await tocar(page, /^Relatórios/);
  await verTexto(page, 'Orçamento');
  await tocar(page, /^Gastos$/);
  await verTexto(page, 'Por categoria');
  await verTexto(page, 'Por pessoa');
  await verTexto(page, /até hoje, dia \d+|em [a-zç]+/);
  await verTexto(page, 'R$ 45,90');
  await foto(page, 'relatorios-gastos');

  // ---- Uma categoria ----------------------------------------------------
  // A linha tem um rótulo só: "Mercado, R$ 45,90, 100% do mês"
  await tocar(page, /^Mercado, R\$/);
  await verTexto(page, 'Últimos 6 meses');
  await verTexto(page, '1 lançamento');
  await foto(page, 'relatorios-categoria');
  await tocar(page, /^Voltar\b/); // o botão de voltar aparece como "Voltar Voltar"
  await verTexto(page, 'Por categoria');

  // ---- 12 meses -----------------------------------------------------------
  await tocar(page, /^12 meses$/);
  await verTexto(page, 'Mês a mês');
  await verTexto(page, 'ainda não acabou');
  await verTexto(page, /entrou R\$ 5\.000 · saiu R\$ 45/);
  await foto(page, 'relatorios-12-meses');

  // ---- Opções: contar pelo mês em que é pago -----------------------------
  await tocar(page, 'Como contar os gastos');
  await verTexto(page, 'Pelo mês em que é pago');
  await foto(page, 'relatorios-opcoes');
  await tocar(page, /^Pelo mês em que é pago/);
  await tocar(page, /^Usar$/);
  await verTexto(page, 'Contando o cartão no mês em que a fatura vence');
  await tocar(page, /^Gastos$/);
  await verTexto(page, 'R$ 45,90');
});
