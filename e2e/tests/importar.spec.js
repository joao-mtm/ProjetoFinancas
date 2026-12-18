import { test } from '@playwright/test';
import { abrir, verTexto, tocar, preencher, foto } from './ajuda.js';

// Etapa 4: importar um extrato OFX, revisar, não repetir e lembrar a categoria.
const sufixo = Date.now().toString(36);
const luiza = { nome: 'Luiza', email: `luiza.${sufixo}@finex.test`, senha: 'senha-e2e-654' };

const ofx = `OFXHEADER:100
DATA:OFXSGML
<OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><BANKTRANLIST>
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>20261203120000
<TRNAMT>-45.90
<FITID>e2e-${sufixo}-1
<MEMO>PADARIA DOCE VIDA
</STMTTRN>
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>20261204120000
<TRNAMT>-100.00
<FITID>e2e-${sufixo}-2
<MEMO>FEIRA DO BAIRRO
</STMTTRN>
</BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>`;

async function escolherArquivo(page) {
  const [seletor] = await Promise.all([
    page.waitForEvent('filechooser'),
    tocar(page, /^Escolher arquivo/),
  ]);
  await seletor.setFiles({ name: 'extrato.ofx', mimeType: 'application/x-ofx', buffer: Buffer.from(ofx) });
}

test('importar extrato OFX: revisar, importar, não repetir e lembrar a categoria', async ({ page }) => {
  await abrir(page);
  await tocar(page, 'Criar conta nova');
  await preencher(page, 'Seu nome', luiza.nome);
  await preencher(page, 'E-mail', luiza.email);
  await preencher(page, 'Senha', luiza.senha);
  await tocar(page, /^Criar conta$/);
  await verTexto(page, 'Criar a família');
  await preencher(page, 'Nome da família', 'Casa Importar');
  await tocar(page, /^Criar a família$/);
  await verTexto(page, 'A família gastou em');

  await tocar(page, /^Ajustes/);
  await verTexto(page, 'Importar extrato');
  await tocar(page, /^Importar extrato/);
  await verTexto(page, 'Escolher arquivo');
  await escolherArquivo(page);

  // ---- Revisar: nada tem categoria ainda -----------------------------------
  await verTexto(page, 'PADARIA DOCE VIDA');
  await verTexto(page, '2 sem categoria');
  await foto(page, 'importar-revisar');
  await tocar(page, /PADARIA DOCE VIDA/);
  await verTexto(page, 'Lembrar para');
  await tocar(page, /^Mercado$/);
  await tocar(page, /^Usar Mercado$/);
  await verTexto(page, '1 para importar');
  await tocar(page, /^Importar 1 lançamentos$/);
  await verTexto(page, '1 lançamentos importados');
  await foto(page, 'importar-resultado');
  await tocar(page, /^Ver no extrato/);

  // ---- O mesmo arquivo de novo: o que já entrou fica de fora e a categoria vem lembrada
  await tocar(page, /^Ajustes/);
  await tocar(page, /^Importar extrato/);
  await escolherArquivo(page);
  await verTexto(page, 'já importado antes');
  await verTexto(page, '1 repetidos');

  // ---- A categoria ficou guardada --------------------------------------------
  await tocar(page, /^Voltar\b/);
  await verTexto(page, 'Escolher arquivo');
  await tocar(page, /^Voltar\b/);
  await tocar(page, /^Categorias lembradas/);
  await verTexto(page, 'PADARIA DOCE VIDA');
  await foto(page, 'categorias-lembradas');
});
