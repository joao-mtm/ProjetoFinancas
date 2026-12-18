# Finex

App para a família controlar os gastos do mês: cada um lança o que gastou em dois toques (valor e categoria), e o Início mostra quanto ainda dá para gastar no orçamento.

- **Android:** APK instalado direto no celular.
- **iPhone e computador:** a versão web, aberta pelo navegador.
- **Dados:** Supabase (plano gratuito), com as regras de quem vê o quê dentro do próprio banco.

Feito em Flutter (Dart). O banco fica em `supabase/`.

## O que tem no MVP

- Login com e-mail e senha.
- Família com papéis: administrador, adulto e dependente. A entrada é por código de convite (6 letras, vale 7 dias, uso único).
- Contas da casa e contas pessoais. O dono escolhe quem vê: só ele, ele e os administradores, ou todos os adultos.
- Mesada para dependentes.
- Lançamento rápido. Se estiver sem internet, o lançamento fica guardado no celular e sobe sozinho quando a conexão voltar.
- Aviso quando duas pessoas editam o mesmo lançamento, perguntando qual versão manter.
- Orçamento mensal por categoria. Dá para copiar os limites do mês anterior.
- Filtro Eu / Família.
- Ajuste de saldo quando o app não bate com o banco.
- Só no Android: lembrete diário às 21h e desbloqueio com a digital.

## Cartão de crédito

- Ao criar um cartão, informe o dia em que a fatura fecha, o dia em que vence e, se quiser, o limite.
- A fatura leva o nome do mês em que vence, como nos bancos. Com fechamento no dia 28 e vencimento no dia 5, compras de 29/nov a 28/dez são a "fatura de janeiro". Parcelas caem uma em cada fatura.
- O orçamento do mês continua contando pela data da compra.
- Na tela de lançar, uma faixa amarela mostra em qual fatura a compra vai entrar.
- O Início mostra a fatura de cada cartão. A que já fechou e vence em até 5 dias fica em vermelho e sobe para o topo.
- **Pagar fatura** (total ou parte) vira uma transferência da conta corrente para o cartão, então não conta de novo como gasto.
- O limite livre desconta tudo o que ainda falta pagar, inclusive as parcelas futuras.
- Mudar os dias do cartão vale para as compras seguintes. As que já foram lançadas continuam na fatura onde estavam.
- Toque numa conta em **Ajustes** para mudar o nome, os dias e o limite, ajustar o saldo ou arquivar. Cartão com dívida não pode ser arquivado.
- Só no Android: aviso às 9h da véspera do vencimento, ligado em **Ajustes**.

## Relatórios

A aba **Relatórios** (antes Orçamento) tem três partes no topo:

- **Orçamento**: os limites por categoria, como antes.
- **Gastos**: para onde foi o dinheiro no mês, numa rosca e por categoria, e quanto cada pessoa gastou. Cada linha compara com o mês anterior. No mês que ainda não acabou, a comparação é até o mesmo dia (11/dez contra 11/nov). Tocar numa categoria mostra os últimos 6 meses dela, com a média, e os lançamentos.
- **12 meses**: quanto entrou, saiu e sobrou em cada mês. O mês atual fica de fora da conta do que sobrou.

Regras:

- Transferências entre contas, pagamento de fatura e ajuste de saldo não entram em nenhum relatório.
- Cada parcela conta no mês dela.
- "Por pessoa" conta para quem foi o gasto; "Casa" são os gastos de todos.
- O filtro Eu / Família vale em tudo, e cada um só soma o que pode ver no extrato.
- O botão de opções no topo muda a contagem para **o mês em que é pago**: compras no cartão contam no mês em que a fatura vence. Também dá para olhar só alguns cartões ou contas.
- Os relatórios precisam de internet.

## Importar e exportar

Em **Ajustes › Dados**:

- **Exportar lançamentos**: planilha CSV do mês, do ano ou de tudo, só com as contas que a pessoa vê (Eu ou Família). Separador `;`, vírgula nos decimais e UTF-8 com marca no começo, para abrir direto no Excel brasileiro. Precisa de internet.
- **Importar extrato** (OFX ou CSV, até 5 MB, conta corrente ou fatura de cartão): o arquivo é lido no aparelho e nada é gravado antes da revisão. Em CSV o app tenta adivinhar as colunas e a pessoa confere. Na revisão, o que parece já lançado (mesma conta, valor e direção, data até 2 dias de diferença) e o que já foi importado antes (código `FITID` do OFX) vem desmarcado; pagamento de fatura também. Só entra o que tiver categoria. Logo depois de importar, a tela de resultado tem **Desfazer importação**, que apaga só aqueles lançamentos (vale por 24 horas, mas só enquanto essa tela está aberta).
- **Categorias lembradas**: ao escolher uma categoria na revisão, o app guarda "estabelecimento → categoria" para a família e já sugere na próxima importação.
- **Comprovantes**: até 3 fotos por lançamento (tela de editar), no armazenamento privado `comprovantes` do Supabase. Apagar o lançamento não apaga o arquivo da foto.

## Contas a pagar, previsão e metas

No **Início**, no mês atual:

- **Previsão do fim do mês**: saldo de hoje, menos os gastos fixos e as faturas que ainda faltam pagar, mais as receitas fixas que faltam entrar, menos o que está guardado em metas. Tocando, aparece a conta completa e uma segunda estimativa que desconta o gasto médio por dia dos últimos 3 meses (fora os gastos fixos). Essa média precisa de internet.
- **A pagar**: os próximos gastos fixos e faturas. **Paguei** lança o gasto fixo do mês com um toque (toque na linha para pagar com outro valor). **Ver todas** abre as **Contas do mês**: atrasadas, hoje, próximas e já pagas. Faturas abrem a tela da fatura.
- **Avisos no Android**: o sino das Contas do mês liga um aviso às 9h no dia do vencimento de cada gasto fixo ainda não pago. No site não há notificação.
- **Metas**: caixinhas com nome, valor, prazo e ícone, da família (todos veem e guardam) ou só de quem criou. **Guardar** e **Retirar** reservam o dinheiro: o saldo das contas não muda, mas o valor sai do "livre" na previsão. Com prazo, o app sugere quanto guardar por mês (o que falta ÷ meses até o prazo, arredondado para cima em R$ 10). Metas precisam de internet.

## Como colocar para funcionar

### 1. Criar o banco no Supabase

1. Crie uma conta em [supabase.com](https://supabase.com) e um projeto novo (plano Free).
2. Abra **SQL Editor** e rode, um de cada vez e nesta ordem, os arquivos de `supabase/migrations/`:
   `20261205000000_mvp.sql`, `20261206000000_bloco2.sql`, `20261210000000_cartao.sql`, `20261211000000_relatorios.sql`, `20261212000000_metas.sql` e `20261213000000_importar_exportar.sql`.
   Quem usa a Supabase CLI pode rodar `supabase link` e depois `supabase db push`.
   Ao atualizar o app, rode só os arquivos novos, antes de instalar a versão nova.
3. Em **Authentication → Sign In / Providers → Email**, desligue **Confirm email**. Assim a família entra sem precisar confirmar o e-mail.
   Antes de abrir o app para outras pessoas, ligue de novo e configure o envio de e-mails.
4. Em **Project Settings → API**, copie a **Project URL** e a chave **publishable** (nos projetos antigos ela se chama **anon public**). Essa chave pode ficar no app: quem protege os dados são as regras do banco.

### 2. Ligar o app ao banco

Copie `env.example.json` para `env.json` e preencha a URL e a chave. O `env.json` não vai para o Git.

```powershell
Copy-Item env.example.json env.json
```

### 3. Rodar

```powershell
flutter pub get
```

```powershell
flutter run -d chrome --dart-define-from-file=env.json
```

```powershell
flutter build apk --release --dart-define-from-file=env.json
```

> **Windows com Controle Inteligente de Aplicativos (Smart App Control):** o Windows bloqueia o `dartaotruntime.exe` do Flutter. Por isso `flutter test`, `run` e `build` não rodam nesse computador; só `flutter analyze` funciona. Os testes e os builds rodam no GitHub Actions, como explicado abaixo.

## GitHub Actions: testes, site e APK

A cada push nas branches `main` e `mvp`, o workflow `.github/workflows/ci.yml`:

1. testa as regras de acesso do banco com PGlite (`supabase/tests`);
2. roda `flutter analyze` e `flutter test`;
3. roda o teste e2e: sobe um Supabase local descartável, compila o site e usa o Playwright num celular simulado (cadastro, família, lançamento em dois toques, orçamento, convite, lançamento sem internet, cartão com fatura e pagamento, relatórios, previsão, metas e importação de extrato);
4. gera a versão web e publica no GitHub Pages;
5. gera o APK do Android e deixa para baixar na página da execução, em **Artifacts**.

Para o site e o APK falarem com o seu banco, configure no repositório:

- **Settings → Secrets and variables → Actions → Variables:** crie `SUPABASE_URL` e `SUPABASE_ANON_KEY`. Use variáveis e não segredos, porque a chave publishable vai dentro do app de qualquer forma.
- **Settings → Pages → Source:** escolha **GitHub Actions**.
- **Settings → Environments → github-pages:** em *Deployment branches*, inclua a branch `mvp` enquanto ela não for juntada à `main`.

O site fica em `https://<seu-usuário>.github.io/ProjetoFinancas/`. No iPhone, abra no Safari e use **Compartilhar → Adicionar à Tela de Início**.

## Testes

Regras do banco, rodando direto no computador com Node 22:

```powershell
cd supabase; npm ci; npm test
```

O teste e2e fica em `e2e/`. As capturas de cada tela ficam no artefato **e2e-capturas-e-relatorio** da execução.

Testes do app (`test/`), que rodam no GitHub Actions:

```powershell
flutter test
```

## Organização do código

| Pasta | O que tem |
|---|---|
| `lib/core` | Regras sem tela: dinheiro em centavos, mês, orçamento, fatura do cartão, relatórios, previsão, metas, leitura de extratos (OFX/CSV), importação e exportação, filtro Eu/Família, fila offline |
| `lib/data` | Modelos e o repositório que conversa com o Supabase |
| `lib/estado.dart` | Estado do app: login, família escolhida e dados do mês |
| `lib/servicos` | Lembrete diário, avisos de fatura e de contas, e biometria (Android) |
| `lib/ui` | Tema "caderneta da casa", componentes e telas |
| `supabase/migrations` | Tabelas, regras de acesso (RLS) e funções |
| `supabase/tests` | Testes das regras de acesso |
