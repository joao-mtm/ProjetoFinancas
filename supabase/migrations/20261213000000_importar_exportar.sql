-- Etapa 4: importar extrato, lembrar a categoria de cada estabelecimento e anexar comprovantes.

-- ---------------------------------------------------------------------------
-- Importações: cada arquivo importado vira um registro, para poder desfazer
-- ---------------------------------------------------------------------------
create table public.importacao (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familia (id) on delete cascade,
  conta_id uuid not null references public.conta (id) on delete cascade,
  membro_id uuid references public.membro (id) on delete set null,
  arquivo text check (arquivo is null or length(arquivo) <= 200),
  total integer not null default 0,
  criado_em timestamptz not null default now()
);
create index importacao_conta_idx on public.importacao (conta_id);

alter table public.transacao
  add column importacao_id uuid references public.importacao (id) on delete set null,
  -- código único do lançamento no banco (FITID do OFX): importar o mesmo arquivo de novo não repete
  add column codigo_externo text check (codigo_externo is null or length(codigo_externo) <= 120);

create unique index transacao_codigo_externo_idx on public.transacao (conta_id, codigo_externo)
  where codigo_externo is not null;
create index transacao_importacao_idx on public.transacao (importacao_id) where importacao_id is not null;

alter table public.importacao enable row level security;
-- Só leitura direta: gravar e desfazer passam pelas funções abaixo
create policy importacao_ver on public.importacao for select to authenticated
  using (public.pode_ver_conta(conta_id));

-- itens: [{data, valor_centavos (negativo é saída), descricao, categoria_id, codigo}]
create function public.importar_lancamentos(p_conta uuid, p_arquivo text, p_itens jsonb)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_familia uuid;
  v_id uuid := gen_random_uuid();
  v_total integer;
  v_novos integer;
begin
  if p_itens is null or jsonb_typeof(p_itens) <> 'array' then
    raise exception 'Nada para importar' using errcode = 'P0001';
  end if;
  v_total := jsonb_array_length(p_itens);
  if v_total = 0 then
    raise exception 'Nada para importar' using errcode = 'P0001';
  end if;
  if v_total > 1000 then
    raise exception 'Importe até 1000 lançamentos por vez' using errcode = 'P0001';
  end if;
  if not public.pode_lancar_conta(p_conta) then
    raise exception 'Você não pode lançar nesta conta' using errcode = '42501';
  end if;
  select c.familia_id into v_familia from public.conta c where c.id = p_conta;

  insert into public.importacao (id, familia_id, conta_id, membro_id, arquivo, total)
  values (v_id, v_familia, p_conta, public.meu_membro_id(v_familia), left(p_arquivo, 200), v_total);

  with ins as (
    insert into public.transacao
      (conta_id, categoria_id, tipo, valor_centavos, data, descricao, origem, importacao_id, codigo_externo)
    select p_conta,
           x.categoria_id,
           case when x.valor_centavos < 0 then 'despesa'::public.tipo_transacao else 'receita'::public.tipo_transacao end,
           abs(x.valor_centavos),
           x.data,
           left(nullif(trim(x.descricao), ''), 120),
           'importacao',
           v_id,
           left(nullif(trim(x.codigo), ''), 120)
    from jsonb_to_recordset(p_itens)
      as x (data date, valor_centavos bigint, descricao text, categoria_id uuid, codigo text)
    where x.valor_centavos <> 0
    on conflict (conta_id, codigo_externo) where codigo_externo is not null do nothing
    returning 1)
  select count(*) into v_novos from ins;

  if v_novos = 0 then
    delete from public.importacao where id = v_id;
    return jsonb_build_object('importacao_id', null, 'importados', 0, 'repetidos', v_total);
  end if;
  update public.importacao set total = v_novos where id = v_id;
  return jsonb_build_object('importacao_id', v_id, 'importados', v_novos, 'repetidos', v_total - v_novos);
end $$;

-- Quem importou (ou um administrador) apaga os lançamentos da importação por 24 horas
create function public.desfazer_importacao(p_id uuid) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  i public.importacao;
  v_apagados integer;
begin
  select * into i from public.importacao where id = p_id for update;
  if i.id is null or not public.pode_ver_conta(i.conta_id) then
    raise exception 'Importação não encontrada' using errcode = 'P0002';
  end if;
  if not (coalesce(i.membro_id = public.meu_membro_id(i.familia_id), false) or public.meu_papel(i.familia_id) = 'admin') then
    raise exception 'Só quem importou ou um administrador desfaz' using errcode = '42501';
  end if;
  if i.criado_em < now() - interval '24 hours' then
    raise exception 'Só dá para desfazer em até 24 horas' using errcode = 'P0001';
  end if;
  with apagados as (
    delete from public.transacao where importacao_id = p_id returning 1)
  select count(*) into v_apagados from apagados;
  delete from public.importacao where id = p_id;
  return v_apagados;
end $$;

-- ---------------------------------------------------------------------------
-- Categoria lembrada: "estabelecimento" -> categoria, para a família toda
-- ---------------------------------------------------------------------------
create table public.categoria_lembrada (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familia (id) on delete cascade,
  chave text not null check (length(chave) between 2 and 80),
  categoria_id uuid not null references public.categoria (id) on delete cascade,
  atualizado_em timestamptz not null default now(),
  unique (familia_id, chave)
);

create function public.preparar_categoria_lembrada() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.categoria k
                 where k.id = new.categoria_id and k.familia_id = new.familia_id) then
    raise exception 'Categoria de outra família' using errcode = '23503';
  end if;
  new.chave := upper(trim(new.chave));
  new.atualizado_em := now();
  return new;
end $$;

create trigger antes_de_gravar_categoria_lembrada before insert or update on public.categoria_lembrada
  for each row execute function public.preparar_categoria_lembrada();

alter table public.categoria_lembrada enable row level security;
create policy categoria_lembrada_ver on public.categoria_lembrada for select to authenticated
  using (public.eh_membro(familia_id));
create policy categoria_lembrada_criar on public.categoria_lembrada for insert to authenticated
  with check (public.eh_membro(familia_id) and public.meu_papel(familia_id) <> 'dependente');
create policy categoria_lembrada_editar on public.categoria_lembrada for update to authenticated
  using (public.eh_membro(familia_id) and public.meu_papel(familia_id) <> 'dependente')
  with check (public.eh_membro(familia_id));
create policy categoria_lembrada_apagar on public.categoria_lembrada for delete to authenticated
  using (public.eh_membro(familia_id) and public.meu_papel(familia_id) <> 'dependente');

-- ---------------------------------------------------------------------------
-- Comprovantes: até 3 fotos por lançamento (o arquivo fica no Storage)
-- ---------------------------------------------------------------------------
-- Quem lançou (ou um administrador) mexe nos comprovantes
create function public.pode_mexer_comprovante(p_transacao uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.transacao t
    where t.id = p_transacao and public.pode_ver_conta(t.conta_id)
      and (t.autor_id = public.meu_membro_id(t.familia_id) or public.meu_papel(t.familia_id) = 'admin'))
$$;

create table public.comprovante (
  id uuid primary key default gen_random_uuid(),
  transacao_id uuid not null references public.transacao (id) on delete cascade,
  familia_id uuid not null references public.familia (id) on delete cascade,
  -- <familia>/<lançamento>/<arquivo>
  caminho text not null unique check (length(caminho) <= 200),
  criado_em timestamptz not null default now()
);
create index comprovante_transacao_idx on public.comprovante (transacao_id);

create function public.preparar_comprovante() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_familia uuid;
begin
  if not public.pode_mexer_comprovante(new.transacao_id) then
    raise exception 'Você não pode anexar a este lançamento' using errcode = '42501';
  end if;
  select t.familia_id into v_familia from public.transacao t where t.id = new.transacao_id for update;
  if v_familia is null then
    raise exception 'Lançamento não encontrado' using errcode = 'P0002';
  end if;
  new.familia_id := v_familia;
  if new.caminho not like v_familia::text || '/' || new.transacao_id::text || '/%' then
    raise exception 'Caminho do comprovante inválido' using errcode = '22023';
  end if;
  if (select count(*) from public.comprovante c where c.transacao_id = new.transacao_id) >= 3 then
    raise exception 'No máximo 3 comprovantes por lançamento' using errcode = 'P0001';
  end if;
  return new;
end $$;

create trigger antes_de_gravar_comprovante before insert on public.comprovante
  for each row execute function public.preparar_comprovante();

alter table public.comprovante enable row level security;
create policy comprovante_ver on public.comprovante for select to authenticated
  using (exists (select 1 from public.transacao t where t.id = transacao_id));
create policy comprovante_criar on public.comprovante for insert to authenticated
  with check (public.pode_mexer_comprovante(transacao_id));
create policy comprovante_apagar on public.comprovante for delete to authenticated
  using (public.pode_mexer_comprovante(transacao_id));

-- ---------------------------------------------------------------------------
-- Permissões
-- ---------------------------------------------------------------------------
grant select on public.importacao to authenticated;
grant select, insert, update, delete on public.categoria_lembrada to authenticated;
grant select, insert, delete on public.comprovante to authenticated;
revoke execute on function
  public.importar_lancamentos(uuid, text, jsonb),
  public.desfazer_importacao(uuid),
  public.preparar_categoria_lembrada(),
  public.preparar_comprovante(),
  public.pode_mexer_comprovante(uuid)
  from public, anon;
grant execute on function
  public.importar_lancamentos(uuid, text, jsonb),
  public.desfazer_importacao(uuid),
  public.pode_mexer_comprovante(uuid)
  to authenticated;

-- ---------------------------------------------------------------------------
-- Storage (só onde ele existe: no teste local ele não está instalado)
-- ---------------------------------------------------------------------------
do $storage$
begin
  if to_regclass('storage.objects') is null or to_regclass('storage.buckets') is null then
    return;
  end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('comprovantes', 'comprovantes', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
  on conflict (id) do nothing;

  -- Caminho: <familia>/<lançamento>/<arquivo>. Envia e apaga quem lançou ou administra.
  -- Quem pode mexer também enxerga o arquivo: o remove() do Storage precisa ler antes de apagar.
  execute $p$create policy comprovantes_ver on storage.objects for select to authenticated
    using (bucket_id = 'comprovantes' and (
      exists (select 1 from public.comprovante c where c.caminho = name)
      or (case when (storage.foldername(name))[2] ~ '^[0-9a-f-]{36}$'
               then public.pode_mexer_comprovante(((storage.foldername(name))[2])::uuid) else false end)))$p$;
  execute $p$create policy comprovantes_enviar on storage.objects for insert to authenticated
    with check (bucket_id = 'comprovantes'
      and case when (storage.foldername(name))[2] ~ '^[0-9a-f-]{36}$'
               then public.pode_mexer_comprovante(((storage.foldername(name))[2])::uuid)
                    and (storage.foldername(name))[1] = (select t.familia_id::text from public.transacao t
                                                         where t.id = ((storage.foldername(name))[2])::uuid)
               else false end)$p$;
  execute $p$create policy comprovantes_apagar on storage.objects for delete to authenticated
    using (bucket_id = 'comprovantes'
      and case when (storage.foldername(name))[2] ~ '^[0-9a-f-]{36}$'
               then public.pode_mexer_comprovante(((storage.foldername(name))[2])::uuid) else false end)$p$;
end
$storage$;
