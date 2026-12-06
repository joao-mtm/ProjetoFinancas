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

## Como colocar para funcionar

### 1. Criar o banco no Supabase

1. Crie uma conta em [supabase.com](https://supabase.com) e um projeto novo (plano Free).
2. Abra **SQL Editor**, cole todo o conteúdo de `supabase/migrations/20261205000000_mvp.sql` e rode.
   Quem usa a Supabase CLI pode rodar `supabase link` e depois `supabase db push`.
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
3. roda o teste e2e: sobe um Supabase local descartável, compila o site e usa o Playwright num celular simulado (cadastro, família, lançamento em dois toques, orçamento, convite e lançamento sem internet);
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
| `lib/core` | Regras sem tela: dinheiro em centavos, mês, orçamento, filtro Eu/Família, fila offline |
| `lib/data` | Modelos e o repositório que conversa com o Supabase |
| `lib/estado.dart` | Estado do app: login, família escolhida e dados do mês |
| `lib/servicos` | Lembrete diário e biometria (Android) |
| `lib/ui` | Tema "caderneta da casa", componentes e telas |
| `supabase/migrations` | Tabelas, regras de acesso (RLS) e funções |
| `supabase/tests` | Testes das regras de acesso |
