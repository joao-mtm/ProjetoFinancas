import { test } from '@playwright/test';
import { abrir, verTexto, tocar, preencher, digitarValor, foto } from './ajuda.js';

// Cartão de crédito: criar com dias e limite, comprar, ver a fatura e pagar.
const sufixo = Date.now().toString(36);
const cris = { nome: 'Cris', email: `cris.${sufixo}@finex.test`, senha: 'senha-e2e-789' };

test('cartão: compra entra na fatura e o pagamento libera o limite', async ({ page }) => {
  await abrir(page);
  await tocar(page, 'Criar conta nova');
  await preencher(page, 'Seu nome', cris.nome);
  await preencher(page, 'E-mail', cris.email);
  await preencher(page, 'Senha', cris.senha);
  await tocar(page, /^Criar conta$/);
  await verTexto(page, 'Criar a família');
  await preencher(page, 'Nome da família', 'Casa Cartão');
  await tocar(page, /^Criar a família$/);
  await verTexto(page, 'A família gastou em');

  // ---- Nova conta: cartão com limite de R$ 5.000, fecha 28, vence 5 -------
  await tocar(page, /^Ajustes/);
  await tocar(page, /^Nova conta$/);
  await tocar(page, /^Cartão$/);
  await preencher(page, 'Nome', 'Nubank');
  await preencher(page, 'Limite', '500000');
  await preencher(page, 'Fecha no dia', '28');
  await preencher(page, 'Vence no dia', '5');
  await verTexto(page, 'Fecha no dia 28');
  await foto(page, 'cartao-nova-conta');
  await tocar(page, /^Criar conta$/);
  // O aviso "Conta criada" some sozinho; a conta na lista fica
  await verTexto(page, /Cartão de crédito · de /, 30_000);

  // ---- Compra de R$ 120,00 no cartão -----------------------------------
  await tocar(page, /^Início/);
  await tocar(page, 'Lançar gasto');
  await digitarValor(page, '12000');
  await tocar(page, /^Conta da casa ·/); // abre "Mais opções"
  await verTexto(page, 'Mais opções');
  // A lista de contas: o nome acessível junta o rótulo "Conta" e o valor; o resumo "Conta da casa · …" fica de fora
  await tocar(page, /Conta da casa(?!\s*·)/);
  await tocar(page, /^\s*Nubank\s*$/);
  await tocar(page, /^Usar estas opções$/);
  await verTexto(page, 'Entra na fatura de');
  await foto(page, 'cartao-lancar');
  await tocar(page, /^Mercado$/);

  // ---- Início mostra o cartão com a fatura e o limite -------------------
  await verTexto(page, 'Cartões');
  await verTexto(page, 'limite livre R$ 4.880,00 de R$ 5.000,00');
  await foto(page, 'cartao-inicio');

  // ---- Fatura: compra, limite e pagamento -------------------------------
  await tocar(page, /^Fatura do Nubank/);
  await verTexto(page, '1 compra');
  await verTexto(page, 'livre R$ 4.880,00');
  await foto(page, 'cartao-fatura');
  await tocar(page, /^Pagar fatura$/);
  await verTexto(page, 'Pagar com');
  await foto(page, 'cartao-pagar');
  await tocar(page, /^Pagar R\$\s120,00$/); // o valor usa espaço não separável
  await verTexto(page, 'pago com Conta da casa');
  await verTexto(page, 'livre R$ 5.000,00');
  await verTexto(page, 'Pagamentos');
  await foto(page, 'cartao-fatura-paga');

  // ---- Editar o cartão: muda o nome -------------------------------------
  await tocar(page, 'Editar cartão');
  await verTexto(page, 'Editar conta');
  await preencher(page, 'Nome', 'Nubank Roxo');
  await tocar(page, /^Salvar$/);
  await verTexto(page, 'Nubank Roxo');
  await foto(page, 'cartao-editado');
});
