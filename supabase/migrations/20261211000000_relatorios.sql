-- Etapa 2: relatórios.
-- Uma função que devolve os gastos e entradas já somados por mês, conta, categoria e pessoa.
-- O app junta essas linhas do jeito de cada tela e aplica o filtro Eu / Família.
--
-- security invoker: a regra de leitura de transacao vale aqui também, então cada pessoa
-- só soma o que já pode ver no extrato.

create function public.relatorio_lancamentos(
  p_familia uuid,
  p_de date,              -- primeiro mês (qualquer dia dele)
  p_ate date,             -- mês seguinte ao último (exclusivo, qualquer dia dele)
  p_dia integer default null,           -- marca as linhas até este dia do mês (para comparar meses pela metade)
  p_pela_fatura boolean default false,  -- compra no cartão conta no mês da fatura, não no da compra
  p_por_categoria boolean default true  -- false: não separa por categoria (menos linhas, para os 12 meses)
)
returns table (
  mes date,
  tipo text,
  conta_id uuid,
  categoria_id uuid,
  para_quem_id uuid,
  da_familia boolean,
  ate_o_dia boolean,
  total_centavos bigint,
  quantos integer
)
language sql stable security invoker set search_path = '' as $$
  with limites as (
    -- ::timestamp: o mês não depende do fuso da sessão
    select date_trunc('month', p_de::timestamp)::date as de,
           date_trunc('month', p_ate::timestamp)::date as ate
  ),
  base as (
    select t.tipo, t.conta_id, t.categoria_id, t.para_quem_id, t.da_familia, t.valor_centavos, t.data,
           case when p_pela_fatura and t.fatura is not null then t.fatura
                else date_trunc('month', t.data::timestamp)::date end as mes_conta
    from public.transacao t, limites l
    where t.familia_id = p_familia
      and t.tipo in ('despesa', 'receita')
      -- Pela data usa o índice de data; pela fatura olha o mês calculado logo abaixo
      and (p_pela_fatura or (t.data >= l.de and t.data < l.ate))
  )
  select b.mes_conta,
         b.tipo::text,
         b.conta_id,
         case when p_por_categoria then b.categoria_id end,
         b.para_quem_id,
         b.da_familia,
         (p_dia is null or extract(day from b.data) <= p_dia),
         sum(b.valor_centavos)::bigint,
         count(*)::integer
  from base b, limites l
  where b.mes_conta >= l.de and b.mes_conta < l.ate
  group by 1, 2, 3, 4, 5, 6, 7
  order by 1, 2, 3, 4, 5, 6, 7
$$;

revoke execute on function public.relatorio_lancamentos(uuid, date, date, integer, boolean, boolean) from public, anon;
grant execute on function public.relatorio_lancamentos(uuid, date, date, integer, boolean, boolean) to authenticated;
