import { test } from '@playwright/test';
import { abrir, verTexto, tocar, preencher, foto } from './ajuda.js';

// Etapa 3: previsão do mês e metas (caixinhas).
const sufixo = Date.now().toString(36);
const marta = { nome: 'Marta', email: `marta.${sufixo}@finex.test`, senha: 'senha-e2e-321' };

test('previsão do mês e metas: criar, guardar e ver o reservado na previsão', async ({ page }) => {
  await abrir(page);
  await tocar(page, 'Criar conta nova');
  await preencher(page, 'Seu nome', marta.nome);
  await preencher(page, 'E-mail', marta.email);
  await preencher(page, 'Senha', marta.senha);
  await tocar(page, /^Criar conta$/);
  await verTexto(page, 'Criar a família');
  await preencher(page, 'Nome da família', 'Casa Metas');
  await tocar(page, /^Criar a família$/);
  await verTexto(page, 'A família gastou em');

  // ---- Previsão sem nada combinado: o saldo é o que sobra ---------------
  await verTexto(page, /Previsão do fim de/);
  await tocar(page, /^Previsão do fim de/);
  await verTexto(page, 'No fim do mês');
  await verTexto(page, 'E o dia a dia?');
  await foto(page, 'previsao');
  await tocar(page, /^Voltar\b/);

  // ---- Criar uma meta -----------------------------------------------------
  await verTexto(page, 'Guarde para uma viagem');
  await tocar(page, /^Criar meta$/);
  await verTexto(page, 'Nova meta');
  await preencher(page, 'Nome', 'Viagem de julho');
  await preencher(page, 'Quanto você quer juntar', '600000');
  await foto(page, 'nova-meta');
  await tocar(page, /^Criar meta$/);
  await verTexto(page, 'Viagem de julho');

  // ---- Guardar dinheiro nela ------------------------------------------------
  await tocar(page, /^Viagem de julho, 0%/);
  await verTexto(page, 'Ninguém guardou nada ainda');
  await tocar(page, /^Guardar$/);
  await verTexto(page, 'Guardar na meta');
  await preencher(page, 'Valor', '25000');
  await tocar(page, /^Confirmar$/);
  await verTexto(page, 'Guardei');
  await verTexto(page, 'R$ 250,00');
  await foto(page, 'meta');
  await tocar(page, /^Voltar\b/);

  // ---- O guardado sai do livre na previsão ------------------------------
  await tocar(page, /^Previsão do fim de/);
  await verTexto(page, 'Guardado em metas');
  await foto(page, 'previsao-com-meta');
});
