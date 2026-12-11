import { test, expect } from '@playwright/test';
import { abrir, verTexto, tocar, preencher, digitarValor, foto, textoDaTela } from './ajuda.js';

// Uma família de verdade, do cadastro ao orçamento, com duas pessoas e um lançamento sem internet.
const sufixo = Date.now().toString(36);
const ana = { nome: 'Ana', email: `ana.${sufixo}@finex.test`, senha: 'senha-e2e-123' };
const beto = { nome: 'Beto', email: `beto.${sufixo}@finex.test`, senha: 'senha-e2e-456' };

async function cadastrar(page, p) {
  await abrir(page);
  await verTexto(page, 'Finex');
  await foto(page, 'entrar');
  await tocar(page, 'Criar conta nova');
  await preencher(page, 'Seu nome', p.nome);
  await preencher(page, 'E-mail', p.email);
  await preencher(page, 'Senha', p.senha);
  await tocar(page, /^Criar conta$/);
}

test('família do cadastro ao orçamento', async ({ browser }) => {
  // ---- Ana cria a conta e a família -------------------------------------
  const ctxAna = await browser.newContext();
  const pa = await ctxAna.newPage();
  await cadastrar(pa, ana);

  await verTexto(pa, 'Criar a família');
  await preencher(pa, 'Nome da família', 'Família E2E');
  await foto(pa, 'criar-familia');
  await tocar(pa, /^Criar a família$/);

  await verTexto(pa, 'A família gastou em');
  await verTexto(pa, 'R$ 0,00');
  await foto(pa, 'inicio-vazio');

  // ---- Lança R$ 45,90 em Mercado em dois toques --------------------------
  await tocar(pa, 'Lançar gasto');
  await verTexto(pa, 'Mercado');
  await digitarValor(pa, '4590');
  await verTexto(pa, 'R$ 45,90');
  await foto(pa, 'novo-lancamento');
  await tocar(pa, /^Mercado$/);

  await verTexto(pa, 'R$ 45,90');
  await verTexto(pa, 'Conta da casa');
  await foto(pa, 'inicio-com-gasto');

  // ---- Define o limite de Mercado: R$ 100,00 ----------------------------
  await tocar(pa, /^Relatórios/);
  await verTexto(pa, 'Nenhum limite');
  await foto(pa, 'orcamento-vazio');
  await tocar(pa, /^Mercado/);
  await verTexto(pa, 'Limite de Mercado');
  await page_digitarCampo(pa, '10000');
  await tocar(pa, /^Salvar$/);
  await verTexto(pa, 'Restam R$ 54,10');
  await foto(pa, 'orcamento-com-limite');

  await tocar(pa, /^Início/);
  await verTexto(pa, 'Ainda dá para gastar');
  await verTexto(pa, 'R$ 54,10');
  await foto(pa, 'inicio-com-orcamento');

  // ---- Convida o Beto como adulto ---------------------------------------
  // "Família" também é o filtro Eu / Família do Início: toca na aba da barra de baixo
  const abaFamilia = pa.getByRole('tab', { name: /^Família/ });
  if ((await abaFamilia.count()) > 0) await abaFamilia.first().click();
  else await pa.getByRole('button', { name: /^Família/ }).last().click();
  await tocar(pa, 'Mudar o nome da família');
  await preencher(pa, 'Nome da família', 'Casa E2E');
  await tocar(pa, /^Salvar nome$/);
  await verTexto(pa, 'Nome da família salvo');
  await verTexto(pa, 'Casa E2E');
  await tocar(pa, 'Convidar alguém');
  await preencher(pa, 'Nome ou apelido', beto.nome);
  await foto(pa, 'convite');
  await tocar(pa, /^Gerar código$/);
  await verTexto(pa, 'Código para Beto');
  const texto = await textoDaTela(pa);
  const codigo = texto.match(/\b([A-Z0-9]{6})\b/g)?.find((c) => /\d/.test(c) || c !== c.toLowerCase());
  expect(codigo, 'código do convite na tela').toBeTruthy();
  await foto(pa, 'codigo-convite');
  await tocar(pa, /^Pronto$/);

  // ---- Beto entra com o código e vê o gasto da família -------------------
  const ctxBeto = await browser.newContext();
  const pb = await ctxBeto.newPage();
  await cadastrar(pb, beto);
  await verTexto(pb, 'Criar a família');
  await tocar(pb, 'Tenho um código de convite');
  await preencher(pb, 'Código do convite', codigo);
  await tocar(pb, /^Entrar na família$/);
  await verTexto(pb, 'Ainda dá para gastar');
  await verTexto(pb, 'R$ 54,10');
  await foto(pb, 'beto-inicio');

  // ---- Beto lança sem internet; sobe quando a conexão volta --------------
  await ctxBeto.setOffline(true);
  await tocar(pb, 'Lançar gasto');
  await digitarValor(pb, '1000');
  await tocar(pb, /^Mercado$/);
  await verTexto(pb, 'Salvo no celular');
  await verTexto(pb, 'esperando internet');
  await foto(pb, 'beto-offline');
  await ctxBeto.setOffline(false);
  await verTexto(pb, 'R$ 44,10', 60_000);

  // Ana vê o lançamento do Beto depois de atualizar
  await pa.reload();
  await abrir(pa);
  await verTexto(pa, 'R$ 44,10');
  await tocar(pa, /^Extrato/);
  await verTexto(pa, 'Conta da casa · Casa');
  await foto(pa, 'extrato');

  await ctxAna.close();
  await ctxBeto.close();
});

/** Digita no campo de valor que está com o foco (diálogos de limite e saldo). */
async function page_digitarCampo(page, digitos) {
  await page.getByRole('textbox').last().click();
  await page.keyboard.type(digitos, { delay: 30 });
}
