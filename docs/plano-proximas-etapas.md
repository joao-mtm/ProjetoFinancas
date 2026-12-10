# Finex: o que falta e plano passo a passo

> Rascunho para você editar. Risque, reordene ou mude o que quiser.
> Nada aqui começa sem a sua confirmação.

## Decisões já tomadas

- **Quem usa:** só a nossa família. Coisas de app público (LGPD, e-mail de confirmação, Play Store) ficam para depois.
- **Como pagamos:** principalmente cartão de crédito. Por isso o cartão vem primeiro.
- **Etapas mantidas:** cartão, relatórios, metas e previsão, importar/exportar.
- **Ritmo:** uma etapa por vez. Termino, o CI fica verde, te mostro, e só sigo com o seu ok.

## O que o app já faz bem

- Lançamento rápido (dois toques), com fila offline e aviso de edição em conflito.
- Família com papéis, convite por código e contas com visibilidade.
- Orçamento por categoria com cópia do mês anterior.
- Parcelas, transferências, gastos fixos, busca no extrato, categorias editáveis.
- Lembrete diário e digital (Android).

## Etapa 1: Cartão de crédito de verdade

O banco já tem `dia_fechamento` e `dia_vencimento` na conta, mas o app não usa.

1. Ao criar ou editar um cartão, pedir dia de fechamento, dia de vencimento e limite.
2. A compra entra na fatura certa: comprou depois do fechamento, vai para a fatura seguinte. Parcelas caem uma em cada fatura.
3. Tela da fatura: total, itens, vencimento e quanto do limite está livre. Dá para navegar entre faturas (anterior, atual, próximas).
4. Botão **Pagar fatura**: vira uma transferência da conta corrente para o cartão (total ou valor parcial).
5. Aviso no Início: "Fatura do Nubank vence em 3 dias: R$ 1.240". No Android, notificação na véspera.
6. De brinde, o que faltava nas contas: **editar nome e arquivar conta** (o campo `arquivada` já existe).

## Etapa 2: Relatórios e gráficos

1. Nova aba ou tela **Relatórios**.
2. Gastos do mês por categoria (gráfico de rosca com lista ao lado).
3. Evolução dos últimos 12 meses: quanto entrou, quanto saiu, quanto sobrou.
4. Comparação com o mês anterior por categoria ("Mercado: +18%").
5. Gastos por pessoa da família.
6. Visão por fatura do cartão, além da visão por mês.
7. Tudo respeitando o filtro Eu / Família.

## Etapa 3: Metas e previsão do mês

1. **Contas a pagar:** gastos fixos ganham aviso no dia (notificação no Android) e "marcar como pago" com um toque.
2. **Previsão de saldo no fim do mês:** saldo de hoje − fixos que faltam − faturas que vencem + receitas previstas.
3. **Metas (caixinhas):** nome, valor e prazo ("Viagem: R$ 6.000 até julho"), guardar dinheiro nela, barra de progresso.
4. Sugestão de quanto guardar por mês para chegar no prazo.
5. Meta da família (todos contribuem) ou pessoal.

## Etapa 4: Importar e exportar

1. **Exportar** lançamentos do mês ou do ano em CSV (abre no Excel e no Google Planilhas).
2. **Importar extrato** do banco ou da fatura do cartão (OFX ou CSV), com tela para revisar e categorizar antes de gravar, sem duplicar o que já foi lançado à mão.
3. O app lembra a categoria usada para cada estabelecimento e sugere na próxima importação.
4. Foto do comprovante anexada ao lançamento (Supabase Storage).

## Depois (fora do plano por enquanto)

- Esqueci minha senha, confirmação de e-mail, excluir conta (LGPD), Play Store.
- Primeira abertura guiada, ocultar valores, tema escuro.
- Relatório de despesas dedutíveis no IR (o campo `dedutivel_ir` já existe).

## Como cada etapa será feita

1. **Protótipo de cada tela nova ou alterada**, no visual do Finex e no tamanho de celular, com dados de exemplo. Você aprova ou pede mudanças antes de eu escrever código.
2. Migração nova em `supabase/migrations/` com as regras de acesso (RLS).
3. Testes do banco em `supabase/tests/` (PGlite).
4. Regras do app em `lib/core/` com testes em `test/`.
5. Telas em `lib/ui/paginas/`, seguindo o protótipo aprovado.
6. Passo novo no teste e2e (`e2e/tests/`), com capturas das telas.
7. Atualizar o README.
8. Commit na branch `mvp`, CI verde no GitHub Actions, te mostro e espero o ok para a próxima etapa.

**Atenção:** cada migração nova precisa ser rodada no seu Supabase (SQL Editor ou `supabase db push`) antes de usar a versão nova do app. Eu aviso em cada etapa.
