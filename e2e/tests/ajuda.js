import { expect } from '@playwright/test';

// O Flutter desenha num canvas; com a acessibilidade ligada (E2E=true)
// ele cria uma árvore de elementos que o Playwright consegue usar.

/** Abre o app e espera o Flutter montar a árvore de acessibilidade. */
export async function abrir(page) {
  await page.goto('/');
  await page.locator('flt-semantics-host').waitFor({ state: 'attached', timeout: 60_000 });
}

/** Tudo que está escrito na tela (textos e rótulos), numa string só. */
export async function textoDaTela(page) {
  return page.evaluate(() => {
    const host = document.querySelector('flt-semantics-host');
    if (!host) return '';
    const partes = [];
    for (const el of host.querySelectorAll('*')) {
      const l = el.getAttribute('aria-label');
      if (l) partes.push(l);
      for (const n of el.childNodes) if (n.nodeType === 3 && n.textContent.trim()) partes.push(n.textContent.trim());
      if (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA') partes.push(el.value);
    }
    return partes.join('\n').replace(/ /g, ' ');
  });
}

/** Espera um texto (string ou regex) aparecer na tela. Se não aparecer, mostra o que estava na tela. */
export async function verTexto(page, alvo, timeout = 20_000) {
  const achou = (t) => (typeof alvo === 'string' ? t.includes(alvo) : alvo.test(t));
  const fim = Date.now() + timeout;
  let t = '';
  while (Date.now() < fim) {
    t = await textoDaTela(page);
    if (achou(t)) return;
    await page.waitForTimeout(250);
  }
  t = await textoDaTela(page);
  expect(achou(t), `esperava ver ${alvo}
--- na tela:
${t}`).toBe(true);
}

/** Toca num botão, aba ou item pelo nome visível. */
export async function tocar(page, nome, timeout = 20_000) {
  const re = nome instanceof RegExp ? nome : new RegExp(`^\\s*${nome.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\b`);
  const fim = Date.now() + timeout;
  // A tela pode ainda estar montando: tenta de novo até achar
  while (Date.now() < fim) {
    for (const role of ['button', 'tab', 'link', 'menuitem', 'radio', 'checkbox', 'switch']) {
      const alvo = page.getByRole(role, { name: re });
      if ((await alvo.count()) > 0) {
        await alvo.first().click();
        return;
      }
    }
    const texto = page.getByText(re);
    if ((await texto.count()) > 0) {
      await texto.first().click();
      return;
    }
    // Ícones com dica (tooltip) aparecem pelo rótulo
    const rotulo = page.getByLabel(re);
    if ((await rotulo.count()) > 0) {
      await rotulo.first().click();
      return;
    }
    await page.waitForTimeout(300);
  }
  // Mostra o que dava para tocar, para entender a falha
  const tocaveis = await page.evaluate(() => {
    const host = document.querySelector('flt-semantics-host');
    if (!host) return [];
    return [...host.querySelectorAll('[role], [aria-label]')].map(
      (el) => `${el.getAttribute('role') ?? '-'}: ${(el.getAttribute('aria-label') ?? el.textContent ?? '').replace(/\s+/g, ' ').slice(0, 90)}`,
    );
  });
  throw new Error(`não achei nada para tocar com o nome ${re}\n--- na tela:\n${tocaveis.join('\n')}`);
}

/** Preenche um campo de texto pelo rótulo.
 * No web o Flutter cria o campo de digitação um instante depois do toque e as primeiras
 * teclas podem se perder: espera o foco, confere o que ficou escrito e tenta de novo. */
export async function preencher(page, rotulo, valor) {
  const campo = page.getByRole('textbox', { name: new RegExp(rotulo) }).first();
  const soDigitos = /^\d+$/.test(valor);
  const bate = (v) =>
    v === valor || (soDigitos && v.replace(/\D/g, '').replace(/^0+/, '') === valor.replace(/^0+/, ''));
  let escrito = '';
  for (let tentativa = 0; tentativa < 4; tentativa++) {
    await campo.click();
    await expect
      .poll(() => page.evaluate(() => ['INPUT', 'TEXTAREA'].includes(document.activeElement?.tagName)), { timeout: 5_000 })
      .toBe(true);
    await page.waitForTimeout(150);
    await page.keyboard.press('Control+A');
    await page.keyboard.press('Backspace');
    await page.keyboard.type(valor, { delay: 30 });
    await page.waitForTimeout(150);
    escrito = await page.evaluate(() => document.activeElement?.value ?? '');
    if (bate(escrito)) return;
  }
  throw new Error(`não consegui escrever "${valor}" em ${rotulo} (ficou "${escrito}")`);
}

/** Digita um valor no teclado do lançamento: "4590" vira R$ 45,90. */
export async function digitarValor(page, digitos) {
  for (const d of digitos) await page.getByRole('button', { name: d, exact: true }).first().click();
}

let n = 0;
/** Guarda uma captura da tela para revisar o visual no celular. */
export async function foto(page, nome) {
  n += 1;
  await page.waitForTimeout(400);
  await page.screenshot({ path: `capturas/${String(n).padStart(2, '0')}-${nome}.png` });
}
