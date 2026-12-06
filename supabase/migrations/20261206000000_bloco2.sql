-- Bloco 2: compras parceladas, transferência entre contas e gastos fixos.

-- ---------------------------------------------------------------------------
-- Gastos fixos (aluguel, internet, assinaturas): lançados todo mês com um toque
-- ---------------------------------------------------------------------------
create table public.recorrente (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familia (id) on delete cascade,
  conta_id uuid not null references public.conta (id) on delete cascade,
  categoria_id uuid references public.categoria (id) on delete set null,
  para_quem_id uuid references public.membro (id) on delete set null,
  tipo public.tipo_transacao not null default 'despesa' check (tipo in ('despesa', 'receita')),
  valor_centavos bigint not null check (valor_centavos > 0),
  dia smallint not null check (dia between 1 and 31),
  descricao text not null check (length(trim(descricao)) between 1 and 60),
  ativo boolean not null default true,
  criado_por uuid references public.membro (id) on delete set null,
  criado_em timestamptz not null default now()
);
create index recorrente_familia_idx on public.recorrente (familia_id);

-- ---------------------------------------------------------------------------
-- Novas colunas do lançamento
-- ---------------------------------------------------------------------------
alter table public.transacao
  -- transferência: sai de conta_id e entra em conta_destino_id
  add column conta_destino_id uuid references public.conta (id) on delete cascade,
  -- compra parcelada: cada parcela é um lançamento no seu mês
  add column parcela_grupo uuid,
  add column parcela_num smallint,
  add column parcela_total smallint,
  -- lançamento gerado por um gasto fixo
  add column recorrente_id uuid references public.recorrente (id) on delete set null,
  add constraint transferencia_tem_destino check ((tipo = 'transferencia') = (conta_destino_id is not null)),
  add constraint destino_diferente check (conta_destino_id is null or conta_destino_id <> conta_id),
  add constraint parcela_coerente check (
    (parcela_grupo is null and parcela_num is null and parcela_total is null)
    or (parcela_grupo is not null and parcela_total between 2 and 48 and parcela_num between 1 and parcela_total)
  );

create index transacao_destino_idx on public.transacao (conta_destino_id) where conta_destino_id is not null;
create index transacao_parcela_idx on public.transacao (parcela_grupo) where parcela_grupo is not null;
-- Um gasto fixo entra uma vez por mês, mesmo que duas pessoas toquem em "lançar"
create unique index transacao_recorrente_mes_idx
  on public.transacao (recorrente_id, (date_trunc('month', data::timestamp)))
  where recorrente_id is not null;

-- ---------------------------------------------------------------------------
-- Regras ao gravar
-- ---------------------------------------------------------------------------
create function public.validar_lancamento_extra() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.conta_destino_id is not null then
    if not exists (select 1 from public.conta c
                   where c.id = new.conta_destino_id and c.familia_id = new.familia_id) then
      raise exception 'Conta de destino de outra família' using errcode = '23503';
    end if;
    if tg_op = 'INSERT' and not public.pode_lancar_conta(new.conta_destino_id) then
      raise exception 'Você não pode transferir para esta conta' using errcode = '42501';
    end if;
  end if;
  if new.recorrente_id is not null and not exists (
       select 1 from public.recorrente r where r.id = new.recorrente_id and r.familia_id = new.familia_id) then
    raise exception 'Gasto fixo de outra família' using errcode = '23503';
  end if;
  return new;
end $$;

-- Roda depois de preparar_transacao (ordem alfabética dos gatilhos)
create trigger depois_preparar_transacao before insert or update on public.transacao
  for each row execute function public.validar_lancamento_extra();

create function public.preparar_recorrente() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_familia uuid;
begin
  select c.familia_id into v_familia from public.conta c where c.id = new.conta_id;
  if v_familia is null then
    raise exception 'Conta não encontrada' using errcode = 'P0002';
  end if;
  new.familia_id := v_familia;
  if tg_op = 'INSERT' then
    new.criado_por := (select m.id from public.membro m
                       where m.familia_id = v_familia and m.usuario_id = auth.uid());
  end if;
  if new.categoria_id is not null and not exists (
       select 1 from public.categoria k where k.id = new.categoria_id and k.familia_id = v_familia) then
    raise exception 'Categoria de outra família' using errcode = '23503';
  end if;
  if new.para_quem_id is not null and not exists (
       select 1 from public.membro m where m.id = new.para_quem_id and m.familia_id = v_familia) then
    raise exception 'Pessoa de outra família' using errcode = '23503';
  end if;
  return new;
end $$;

create trigger antes_de_gravar_recorrente before insert or update on public.recorrente
  for each row execute function public.preparar_recorrente();

-- ---------------------------------------------------------------------------
-- Quem vê o quê
-- ---------------------------------------------------------------------------
alter table public.recorrente enable row level security;

create policy recorrente_ver on public.recorrente for select to authenticated
  using (public.pode_ver_conta(conta_id));
create policy recorrente_criar on public.recorrente for insert to authenticated
  with check (public.pode_lancar_conta(conta_id));
create policy recorrente_editar on public.recorrente for update to authenticated
  using (public.pode_lancar_conta(conta_id)) with check (public.pode_lancar_conta(conta_id));
create policy recorrente_apagar on public.recorrente for delete to authenticated
  using (public.pode_lancar_conta(conta_id));

-- Quem recebe uma transferência também enxerga o lançamento
drop policy transacao_ver on public.transacao;
create policy transacao_ver on public.transacao for select to authenticated
  using (public.pode_ver_conta(conta_id)
         or (conta_destino_id is not null and public.pode_ver_conta(conta_destino_id))
         or (da_familia and public.meu_papel(familia_id) in ('admin', 'adulto')));

-- ---------------------------------------------------------------------------
-- Saldo: a transferência sai de uma conta e entra na outra
-- ---------------------------------------------------------------------------
create or replace view public.saldo_conta with (security_invoker = true) as
select c.id as conta_id,
       c.saldo_inicial_centavos
       + coalesce((select sum(case t.tipo
                                when 'receita' then t.valor_centavos
                                when 'despesa' then -t.valor_centavos
                                when 'ajuste' then t.valor_centavos
                                when 'transferencia' then -t.valor_centavos
                              end)
                   from public.transacao t where t.conta_id = c.id), 0)
       + coalesce((select sum(t.valor_centavos)
                   from public.transacao t
                   where t.conta_destino_id = c.id and t.tipo = 'transferencia'), 0)
       as saldo_centavos
from public.conta c;

grant select, insert, update, delete on public.recorrente to authenticated;
grant select on public.saldo_conta to authenticated;
revoke execute on function public.validar_lancamento_extra(), public.preparar_recorrente() from public, anon;
