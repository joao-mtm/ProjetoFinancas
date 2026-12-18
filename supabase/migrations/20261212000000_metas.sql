-- Etapa 3: metas (caixinhas). A meta só reserva dinheiro: o saldo das contas não muda.

create table public.meta (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familia (id) on delete cascade,
  nome text not null check (length(trim(nome)) between 1 and 60),
  valor_alvo_centavos bigint not null check (valor_alvo_centavos > 0),
  prazo date,
  icone text not null default 'savings',
  da_familia boolean not null default true,
  -- dono de uma meta pessoal (fica vazio nas metas da família)
  dono_id uuid references public.membro (id) on delete cascade,
  criado_por uuid references public.membro (id) on delete set null,
  arquivada boolean not null default false,
  criado_em timestamptz not null default now(),
  check ((da_familia and dono_id is null) or (not da_familia and dono_id is not null))
);
create index meta_familia_idx on public.meta (familia_id);

create table public.meta_movimento (
  id uuid primary key default gen_random_uuid(),
  meta_id uuid not null references public.meta (id) on delete cascade,
  familia_id uuid not null references public.familia (id) on delete cascade,
  membro_id uuid references public.membro (id) on delete set null,
  -- positivo guarda, negativo retira
  valor_centavos bigint not null check (valor_centavos <> 0),
  conta_id uuid references public.conta (id) on delete set null,
  data date not null default current_date,
  criado_em timestamptz not null default now()
);
create index meta_movimento_meta_idx on public.meta_movimento (meta_id);

-- ---------------------------------------------------------------------------
-- Quem vê: meta da família, qualquer membro; meta pessoal, só o dono
-- ---------------------------------------------------------------------------
create function public.pode_ver_meta(p_meta uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.meta m
    where m.id = p_meta and public.eh_membro(m.familia_id)
      and (m.da_familia or m.dono_id = public.meu_membro_id(m.familia_id)))
$$;

-- Quem muda ou apaga: quem criou, o dono e os administradores
create function public.pode_mexer_meta(p_meta uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.meta m
    where m.id = p_meta and public.pode_ver_meta(m.id)
      and (m.criado_por = public.meu_membro_id(m.familia_id)
           or m.dono_id = public.meu_membro_id(m.familia_id)
           or public.meu_papel(m.familia_id) = 'admin'))
$$;

create function public.preparar_meta() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_eu uuid;
begin
  v_eu := public.meu_membro_id(new.familia_id);
  if v_eu is null then
    raise exception 'Você não faz parte desta família' using errcode = '42501';
  end if;
  if tg_op = 'INSERT' then
    new.criado_por := v_eu;
  else
    new.familia_id := old.familia_id;
    new.criado_por := old.criado_por;
    new.da_familia := old.da_familia;
    new.dono_id := old.dono_id;
  end if;
  if not new.da_familia then
    new.dono_id := coalesce(new.dono_id, v_eu);
    if new.dono_id <> v_eu and tg_op = 'INSERT' then
      raise exception 'Meta pessoal só pode ser criada para você' using errcode = '42501';
    end if;
  else
    new.dono_id := null;
  end if;
  new.nome := trim(new.nome);
  return new;
end $$;

create trigger antes_de_gravar_meta before insert or update on public.meta
  for each row execute function public.preparar_meta();

create function public.preparar_meta_movimento() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_familia uuid;
  v_guardado bigint;
begin
  -- Trava a meta para duas retiradas ao mesmo tempo não passarem do que há
  select m.familia_id into v_familia from public.meta m where m.id = new.meta_id for update;
  if v_familia is null or not public.pode_ver_meta(new.meta_id) then
    raise exception 'Meta não encontrada' using errcode = 'P0002';
  end if;
  new.familia_id := v_familia;
  new.membro_id := public.meu_membro_id(v_familia);
  if new.conta_id is not null and not exists (
       select 1 from public.conta c where c.id = new.conta_id and c.familia_id = v_familia) then
    raise exception 'Conta de outra família' using errcode = '23503';
  end if;
  if new.valor_centavos < 0 then
    -- Dependente não esvazia meta dos outros; só mexe nas próprias
    if public.meu_papel(v_familia) = 'dependente' and not public.pode_mexer_meta(new.meta_id) then
      raise exception 'Dependentes só retiram das próprias metas' using errcode = '42501';
    end if;
    select coalesce(sum(x.valor_centavos), 0) into v_guardado from public.meta_movimento x where x.meta_id = new.meta_id;
    if v_guardado + new.valor_centavos < 0 then
      raise exception 'A meta só tem % centavos guardados', v_guardado using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;

create trigger antes_de_gravar_meta_movimento before insert on public.meta_movimento
  for each row execute function public.preparar_meta_movimento();

alter table public.meta enable row level security;
alter table public.meta_movimento enable row level security;

create policy meta_ver on public.meta for select to authenticated
  using (public.eh_membro(familia_id) and (da_familia or dono_id = public.meu_membro_id(familia_id)));
create policy meta_criar on public.meta for insert to authenticated
  with check (public.eh_membro(familia_id));
create policy meta_editar on public.meta for update to authenticated
  using (public.pode_mexer_meta(id)) with check (public.eh_membro(familia_id));
create policy meta_apagar on public.meta for delete to authenticated
  using (public.pode_mexer_meta(id));

create policy meta_movimento_ver on public.meta_movimento for select to authenticated
  using (public.pode_ver_meta(meta_id));
create policy meta_movimento_criar on public.meta_movimento for insert to authenticated
  with check (public.pode_ver_meta(meta_id));

-- Quanto cada meta tem guardado (só das metas que a pessoa vê)
create view public.meta_guardado with (security_invoker = true) as
select m.id as meta_id, coalesce(sum(x.valor_centavos), 0)::bigint as guardado_centavos
from public.meta m
left join public.meta_movimento x on x.meta_id = m.id
group by m.id;

grant select, insert, update, delete on public.meta to authenticated;
grant select, insert on public.meta_movimento to authenticated;
grant select on public.meta_guardado to authenticated;
revoke execute on function public.preparar_meta(), public.preparar_meta_movimento() from public, anon;
revoke execute on function public.pode_ver_meta(uuid), public.pode_mexer_meta(uuid) from public, anon;
grant execute on function public.pode_ver_meta(uuid), public.pode_mexer_meta(uuid) to authenticated;
