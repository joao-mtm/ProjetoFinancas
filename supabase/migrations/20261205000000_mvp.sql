-- MVP do app de finanças da família.
-- Tabelas, regras de acesso (RLS) e funções usadas pelo app.
-- Valores em centavos (bigint). Datas de lançamento como date (sem fuso).

-- ---------------------------------------------------------------------------
-- Tipos
-- ---------------------------------------------------------------------------
create type public.papel_membro as enum ('admin', 'adulto', 'dependente');
create type public.tipo_conta as enum ('corrente', 'poupanca', 'dinheiro', 'cartao', 'investimento', 'mesada');
create type public.visibilidade as enum ('privada', 'admins', 'familia');
create type public.tipo_transacao as enum ('despesa', 'receita', 'transferencia', 'ajuste');
create type public.tipo_categoria as enum ('despesa', 'receita');
create type public.plano_familia as enum ('gratis', 'familia', 'fundador');

-- ---------------------------------------------------------------------------
-- Tabelas
-- ---------------------------------------------------------------------------
create table public.usuario (
  id uuid primary key references auth.users (id) on delete cascade,
  nome text not null,
  email text,
  aceita_ofertas boolean not null default false,
  criado_em timestamptz not null default now()
);

create table public.familia (
  id uuid primary key default gen_random_uuid(),
  nome text not null check (length(trim(nome)) between 1 and 60),
  criador_id uuid not null references public.usuario (id),
  moeda char(3) not null default 'BRL',
  dia_inicio_mes smallint not null default 1 check (dia_inicio_mes between 1 and 28),
  plano public.plano_familia not null default 'fundador',
  criado_em timestamptz not null default now()
);

create table public.membro (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familia (id) on delete cascade,
  usuario_id uuid not null references public.usuario (id) on delete cascade,
  papel public.papel_membro not null,
  apelido text not null check (length(trim(apelido)) between 1 and 40),
  criado_em timestamptz not null default now(),
  unique (familia_id, usuario_id)
);
create index membro_usuario_idx on public.membro (usuario_id);

create table public.convite (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familia (id) on delete cascade,
  codigo text not null unique,
  papel public.papel_membro not null,
  apelido text,
  criado_por uuid references public.membro (id) on delete set null,
  expira_em timestamptz not null default now() + interval '7 days',
  aceito_em timestamptz,
  aceito_por uuid references public.membro (id) on delete set null
);
create index convite_familia_idx on public.convite (familia_id);

create table public.conta (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familia (id) on delete cascade,
  -- vazio = conta da família (compartilhada)
  dono_id uuid references public.membro (id) on delete cascade,
  tipo public.tipo_conta not null,
  nome text not null check (length(trim(nome)) between 1 and 40),
  saldo_inicial_centavos bigint not null default 0,
  -- vale só para contas com dono
  visivel_para public.visibilidade not null default 'familia',
  dia_fechamento smallint check (dia_fechamento between 1 and 31),
  dia_vencimento smallint check (dia_vencimento between 1 and 31),
  arquivada boolean not null default false,
  criado_em timestamptz not null default now()
);
create index conta_familia_idx on public.conta (familia_id);

create table public.categoria (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familia (id) on delete cascade,
  pai_id uuid references public.categoria (id) on delete set null,
  nome text not null check (length(trim(nome)) between 1 and 30),
  tipo public.tipo_categoria not null,
  icone text not null default 'outros',
  cor text not null default '#6B7A75',
  dedutivel_ir boolean not null default false,
  ordem smallint not null default 0,
  arquivada boolean not null default false
);
create index categoria_familia_idx on public.categoria (familia_id);

create table public.transacao (
  -- o id pode ser gerado no celular, para a fila offline não duplicar
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familia (id) on delete cascade,
  conta_id uuid not null references public.conta (id) on delete cascade,
  categoria_id uuid references public.categoria (id) on delete set null,
  autor_id uuid references public.membro (id) on delete set null,
  -- vazio = Casa
  para_quem_id uuid references public.membro (id) on delete set null,
  tipo public.tipo_transacao not null,
  valor_centavos bigint not null,
  data date not null,
  descricao text check (descricao is null or length(descricao) <= 120),
  origem text not null default 'manual',
  da_familia boolean not null default false,
  versao integer not null default 1,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  constraint valor_positivo check (tipo = 'ajuste' or valor_centavos > 0),
  constraint ajuste_nao_zero check (tipo <> 'ajuste' or valor_centavos <> 0)
);
create index transacao_familia_data_idx on public.transacao (familia_id, data desc);
create index transacao_conta_idx on public.transacao (conta_id);

create table public.orcamento (
  id uuid primary key default gen_random_uuid(),
  familia_id uuid not null references public.familia (id) on delete cascade,
  categoria_id uuid not null references public.categoria (id) on delete cascade,
  membro_id uuid references public.membro (id) on delete cascade,
  mes date not null check (extract(day from mes) = 1),
  limite_centavos bigint not null check (limite_centavos > 0),
  unique nulls not distinct (categoria_id, mes, membro_id)
);
create index orcamento_familia_mes_idx on public.orcamento (familia_id, mes);

-- ---------------------------------------------------------------------------
-- Funções auxiliares das regras de acesso (rodam sem RLS, devolvem só sim/não)
-- ---------------------------------------------------------------------------
create function public.meu_membro_id(p_familia uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select m.id from public.membro m
  where m.familia_id = p_familia and m.usuario_id = auth.uid()
$$;

create function public.meu_papel(p_familia uuid) returns public.papel_membro
language sql stable security definer set search_path = '' as $$
  select m.papel from public.membro m
  where m.familia_id = p_familia and m.usuario_id = auth.uid()
$$;

create function public.eh_membro(p_familia uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.membro m
                 where m.familia_id = p_familia and m.usuario_id = auth.uid())
$$;

create function public.compartilha_familia(p_usuario uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.membro a
    join public.membro b on b.familia_id = a.familia_id
    where a.usuario_id = auth.uid() and b.usuario_id = p_usuario)
$$;

-- Quem vê uma conta:
--   conta da família: administradores e adultos
--   conta própria: o dono
--   administradores: contas visíveis a admins ou à família, e as dos dependentes
--   adultos: contas de adultos marcadas como visíveis à família
create function public.pode_ver_conta(p_conta uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.conta c
    join public.membro eu on eu.familia_id = c.familia_id and eu.usuario_id = auth.uid()
    left join public.membro dono on dono.id = c.dono_id
    where c.id = p_conta and (
      (c.dono_id is null and eu.papel <> 'dependente')
      or c.dono_id = eu.id
      or (eu.papel = 'admin' and (c.visivel_para in ('admins', 'familia') or dono.papel = 'dependente'))
      or (eu.papel = 'adulto' and c.visivel_para = 'familia' and dono.papel <> 'dependente')
    ))
$$;

-- Quem lança numa conta: o dono, ou administradores e adultos na conta da família
create function public.pode_lancar_conta(p_conta uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.conta c
    join public.membro eu on eu.familia_id = c.familia_id and eu.usuario_id = auth.uid()
    where c.id = p_conta and not c.arquivada and (
      c.dono_id = eu.id
      or (c.dono_id is null and eu.papel in ('admin', 'adulto'))
    ))
$$;

-- ---------------------------------------------------------------------------
-- Gatilhos
-- ---------------------------------------------------------------------------

-- Cria o perfil quando alguém se cadastra no Supabase Auth
create function public.criar_usuario() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.usuario (id, nome, email)
  values (new.id,
          coalesce(nullif(trim(new.raw_user_meta_data ->> 'nome'), ''), split_part(new.email, '@', 1)),
          new.email);
  return new;
end $$;

create trigger ao_criar_usuario after insert on auth.users
  for each row execute function public.criar_usuario();

-- Completa e valida o lançamento antes de gravar
create function public.preparar_transacao() returns trigger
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
    new.autor_id := (select m.id from public.membro m
                     where m.familia_id = v_familia and m.usuario_id = auth.uid());
    new.versao := 1;
  end if;

  if new.categoria_id is not null and not exists (
       select 1 from public.categoria k where k.id = new.categoria_id and k.familia_id = v_familia) then
    raise exception 'Categoria de outra família' using errcode = '23503';
  end if;
  if new.para_quem_id is not null and not exists (
       select 1 from public.membro m where m.id = new.para_quem_id and m.familia_id = v_familia) then
    raise exception 'Pessoa de outra família' using errcode = '23503';
  end if;

  new.atualizado_em := now();
  return new;
end $$;

create trigger antes_de_gravar_transacao before insert or update on public.transacao
  for each row execute function public.preparar_transacao();

-- ---------------------------------------------------------------------------
-- Regras de acesso (RLS)
-- ---------------------------------------------------------------------------
alter table public.usuario enable row level security;
alter table public.familia enable row level security;
alter table public.membro enable row level security;
alter table public.convite enable row level security;
alter table public.conta enable row level security;
alter table public.categoria enable row level security;
alter table public.transacao enable row level security;
alter table public.orcamento enable row level security;

create policy usuario_ver on public.usuario for select to authenticated
  using (id = auth.uid() or public.compartilha_familia(id));
create policy usuario_editar on public.usuario for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

create policy familia_ver on public.familia for select to authenticated
  using (public.eh_membro(id));
create policy familia_editar on public.familia for update to authenticated
  using (public.meu_papel(id) = 'admin') with check (public.meu_papel(id) = 'admin');

-- Entrar, sair e mudar papel só pelas funções (criar_familia, aceitar_convite, mudar_papel, remover_membro)
create policy membro_ver on public.membro for select to authenticated
  using (public.eh_membro(familia_id));

create policy convite_ver on public.convite for select to authenticated
  using (public.meu_papel(familia_id) = 'admin');
create policy convite_apagar on public.convite for delete to authenticated
  using (public.meu_papel(familia_id) = 'admin');

create policy conta_ver on public.conta for select to authenticated
  using (public.pode_ver_conta(id));
create policy conta_criar on public.conta for insert to authenticated
  with check (
    (dono_id is null and public.meu_papel(familia_id) = 'admin')
    or (dono_id = public.meu_membro_id(familia_id) and public.meu_papel(familia_id) <> 'dependente')
  );
create policy conta_editar on public.conta for update to authenticated
  using ((dono_id is null and public.meu_papel(familia_id) = 'admin')
         or dono_id = public.meu_membro_id(familia_id))
  with check ((dono_id is null and public.meu_papel(familia_id) = 'admin')
              or dono_id = public.meu_membro_id(familia_id));

create policy categoria_ver on public.categoria for select to authenticated
  using (public.eh_membro(familia_id));
create policy categoria_criar on public.categoria for insert to authenticated
  with check (public.meu_papel(familia_id) = 'admin');
create policy categoria_editar on public.categoria for update to authenticated
  using (public.meu_papel(familia_id) = 'admin') with check (public.meu_papel(familia_id) = 'admin');

-- Lançamento "da família" de uma conta privada aparece para administradores e adultos, sem expor a conta
create policy transacao_ver on public.transacao for select to authenticated
  using (public.pode_ver_conta(conta_id)
         or (da_familia and public.meu_papel(familia_id) in ('admin', 'adulto')));
create policy transacao_criar on public.transacao for insert to authenticated
  with check (public.pode_lancar_conta(conta_id) and autor_id is not null);
-- Editar é pela função editar_transacao, que confere a versão
create policy transacao_apagar on public.transacao for delete to authenticated
  using (public.pode_ver_conta(conta_id)
         and (autor_id = public.meu_membro_id(familia_id) or public.meu_papel(familia_id) = 'admin'));

create policy orcamento_ver on public.orcamento for select to authenticated
  using (public.eh_membro(familia_id));
create policy orcamento_criar on public.orcamento for insert to authenticated
  with check (public.meu_papel(familia_id) = 'admin');
create policy orcamento_editar on public.orcamento for update to authenticated
  using (public.meu_papel(familia_id) = 'admin') with check (public.meu_papel(familia_id) = 'admin');
create policy orcamento_apagar on public.orcamento for delete to authenticated
  using (public.meu_papel(familia_id) = 'admin');

-- ---------------------------------------------------------------------------
-- Saldo por conta (respeita as regras de quem vê)
-- ---------------------------------------------------------------------------
create view public.saldo_conta with (security_invoker = true) as
select c.id as conta_id,
       c.saldo_inicial_centavos + coalesce(sum(
         case t.tipo
           when 'receita' then t.valor_centavos
           when 'despesa' then -t.valor_centavos
           when 'ajuste' then t.valor_centavos
           else 0
         end), 0) as saldo_centavos
from public.conta c
left join public.transacao t on t.conta_id = c.id
group by c.id;

-- ---------------------------------------------------------------------------
-- Funções chamadas pelo app
-- ---------------------------------------------------------------------------

-- Cria a família com quem chamou como administrador, as duas primeiras contas e as categorias padrão
create function public.criar_familia(p_nome text, p_apelido text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_familia uuid;
  v_membro uuid;
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta primeiro' using errcode = '42501';
  end if;

  insert into public.familia (nome, criador_id) values (trim(p_nome), auth.uid())
  returning id into v_familia;

  insert into public.membro (familia_id, usuario_id, papel, apelido)
  values (v_familia, auth.uid(), 'admin', trim(p_apelido))
  returning id into v_membro;

  insert into public.conta (familia_id, dono_id, tipo, nome)
  values (v_familia, null, 'corrente', 'Conta da casa'),
         (v_familia, v_membro, 'dinheiro', 'Carteira');

  insert into public.categoria (familia_id, nome, tipo, icone, cor, dedutivel_ir, ordem)
  select v_familia, c.nome, c.tipo::public.tipo_categoria, c.icone, c.cor, c.ir, c.ordem
  from (values
    ('Mercado',          'despesa', 'mercado',     '#2E7D4F', false, 1),
    ('Moradia',          'despesa', 'moradia',     '#8A5A2B', false, 2),
    ('Contas da casa',   'despesa', 'contas',      '#4A6FA5', false, 3),
    ('Alimentação fora', 'despesa', 'restaurante', '#C2563A', false, 4),
    ('Transporte',       'despesa', 'transporte',  '#3B7F8C', false, 5),
    ('Saúde',            'despesa', 'saude',       '#B83A5E', true,  6),
    ('Educação',         'despesa', 'educacao',    '#6A4FB0', true,  7),
    ('Lazer',            'despesa', 'lazer',       '#D08A1E', false, 8),
    ('Vestuário',        'despesa', 'vestuario',   '#9C4FA0', false, 9),
    ('Assinaturas',      'despesa', 'assinaturas', '#50607A', false, 10),
    ('Pets',             'despesa', 'pets',        '#7A6A2E', false, 11),
    ('Presentes',        'despesa', 'presentes',   '#C24E7E', false, 12),
    ('Tarifas e juros',  'despesa', 'tarifas',     '#7A3B3B', false, 13),
    ('Outros',           'despesa', 'outros',      '#6B7A75', false, 14),
    ('Salário',          'receita', 'salario',     '#1F7A4D', false, 1),
    ('Renda extra',      'receita', 'extra',       '#2F8F6B', false, 2),
    ('Outras receitas',  'receita', 'outros',      '#6B7A75', false, 3)
  ) as c(nome, tipo, icone, cor, ir, ordem);

  return v_familia;
end $$;

-- Gera um código de 6 caracteres, sem letras que se confundem (0/O, 1/I/L)
create function public.criar_convite(p_familia uuid, p_papel public.papel_membro, p_apelido text default null)
returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_alfabeto constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_bytes bytea;
  v_codigo text;
  i int;
begin
  if public.meu_papel(p_familia) is distinct from 'admin' then
    raise exception 'Só administradores convidam' using errcode = '42501';
  end if;

  loop
    v_bytes := uuid_send(gen_random_uuid());
    v_codigo := '';
    for i in 0..5 loop
      v_codigo := v_codigo || substr(v_alfabeto, 1 + (get_byte(v_bytes, i) % length(v_alfabeto)), 1);
    end loop;
    exit when not exists (select 1 from public.convite c where c.codigo = v_codigo);
  end loop;

  insert into public.convite (familia_id, codigo, papel, apelido, criado_por)
  values (p_familia, v_codigo, p_papel, nullif(trim(p_apelido), ''), public.meu_membro_id(p_familia));

  return v_codigo;
end $$;

-- Entra na família pelo código. Dependente ganha uma carteira de mesada.
create function public.aceitar_convite(p_codigo text, p_apelido text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_convite public.convite;
  v_membro uuid;
  v_apelido text;
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta primeiro' using errcode = '42501';
  end if;

  select * into v_convite from public.convite
  where codigo = upper(trim(p_codigo)) for update;

  if v_convite.id is null then
    raise exception 'Código não encontrado. Confira as letras e tente de novo.' using errcode = 'P0002';
  end if;
  if v_convite.aceito_em is not null then
    raise exception 'Este código já foi usado. Peça um novo a quem convidou.' using errcode = 'P0001';
  end if;
  if v_convite.expira_em < now() then
    raise exception 'Este código venceu. Peça um novo a quem convidou.' using errcode = 'P0001';
  end if;
  if public.eh_membro(v_convite.familia_id) then
    raise exception 'Você já faz parte desta família.' using errcode = 'P0001';
  end if;

  v_apelido := coalesce(nullif(trim(p_apelido), ''), v_convite.apelido, 'Novo membro');

  insert into public.membro (familia_id, usuario_id, papel, apelido)
  values (v_convite.familia_id, auth.uid(), v_convite.papel, v_apelido)
  returning id into v_membro;

  if v_convite.papel = 'dependente' then
    insert into public.conta (familia_id, dono_id, tipo, nome, visivel_para)
    values (v_convite.familia_id, v_membro, 'mesada', 'Mesada', 'admins');
  else
    insert into public.conta (familia_id, dono_id, tipo, nome)
    values (v_convite.familia_id, v_membro, 'dinheiro', 'Carteira');
  end if;

  update public.convite set aceito_em = now(), aceito_por = v_membro where id = v_convite.id;
  return v_convite.familia_id;
end $$;

-- Muda o papel de alguém. Quem criou a família não pode ser rebaixado por outros,
-- e a família nunca fica sem administrador.
create function public.mudar_papel(p_membro uuid, p_papel public.papel_membro) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_alvo public.membro;
  v_criador uuid;
begin
  select * into v_alvo from public.membro where id = p_membro for update;
  if v_alvo.id is null or public.meu_papel(v_alvo.familia_id) is distinct from 'admin' then
    raise exception 'Só administradores mudam papéis' using errcode = '42501';
  end if;

  select criador_id into v_criador from public.familia where id = v_alvo.familia_id;
  if v_alvo.usuario_id = v_criador and auth.uid() <> v_criador then
    raise exception 'Só quem criou a família pode mudar o próprio papel' using errcode = '42501';
  end if;

  if v_alvo.papel = 'admin' and p_papel <> 'admin' and (
       select count(*) from public.membro
       where familia_id = v_alvo.familia_id and papel = 'admin') <= 1 then
    raise exception 'Promova outro adulto a administrador antes' using errcode = 'P0001';
  end if;

  update public.membro set papel = p_papel where id = p_membro;

  -- Dependente que vira adulto: a mesada passa a ser uma conta comum
  if v_alvo.papel = 'dependente' and p_papel <> 'dependente' then
    update public.conta set tipo = 'dinheiro', nome = 'Carteira', visivel_para = 'familia'
    where dono_id = p_membro and tipo = 'mesada';
  end if;
end $$;

-- Remove alguém (administrador) ou sai da família (a própria pessoa).
-- As contas próprias vão junto; o que a pessoa lançou nas contas da família fica.
create function public.remover_membro(p_membro uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_alvo public.membro;
  v_criador uuid;
begin
  select * into v_alvo from public.membro where id = p_membro for update;
  if v_alvo.id is null then
    raise exception 'Pessoa não encontrada' using errcode = 'P0002';
  end if;
  if v_alvo.usuario_id <> auth.uid() and public.meu_papel(v_alvo.familia_id) is distinct from 'admin' then
    raise exception 'Só administradores removem pessoas' using errcode = '42501';
  end if;

  select criador_id into v_criador from public.familia where id = v_alvo.familia_id;
  if v_alvo.usuario_id = v_criador then
    raise exception 'Quem criou a família não pode sair nem ser removido' using errcode = '42501';
  end if;
  if v_alvo.papel = 'admin' and (
       select count(*) from public.membro
       where familia_id = v_alvo.familia_id and papel = 'admin') <= 1 then
    raise exception 'Promova outro adulto a administrador antes' using errcode = 'P0001';
  end if;

  delete from public.membro where id = p_membro;
end $$;

-- Edita um lançamento conferindo a versão. Se outra pessoa salvou antes,
-- não altera nada e devolve a versão atual para a tela de conflito.
create function public.editar_transacao(
  p_id uuid,
  p_versao integer,
  p_valor_centavos bigint,
  p_categoria_id uuid,
  p_data date,
  p_descricao text,
  p_para_quem_id uuid,
  p_da_familia boolean
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_atual public.transacao;
begin
  select * into v_atual from public.transacao where id = p_id for update;
  if v_atual.id is null or not public.pode_ver_conta(v_atual.conta_id) then
    raise exception 'Lançamento não encontrado' using errcode = 'P0002';
  end if;
  if v_atual.autor_id is distinct from public.meu_membro_id(v_atual.familia_id)
     and public.meu_papel(v_atual.familia_id) is distinct from 'admin' then
    raise exception 'Só quem lançou ou um administrador pode editar' using errcode = '42501';
  end if;

  if v_atual.versao <> p_versao then
    return jsonb_build_object('ok', false, 'atual', to_jsonb(v_atual));
  end if;

  update public.transacao set
    valor_centavos = p_valor_centavos,
    categoria_id = p_categoria_id,
    data = p_data,
    descricao = nullif(trim(p_descricao), ''),
    para_quem_id = p_para_quem_id,
    da_familia = p_da_familia,
    versao = versao + 1
  where id = p_id
  returning * into v_atual;

  return jsonb_build_object('ok', true, 'atual', to_jsonb(v_atual));
end $$;

-- Ajusta o saldo para o valor real informado, criando um lançamento com a diferença
create function public.ajustar_saldo(p_conta uuid, p_saldo_real_centavos bigint) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  v_saldo bigint;
  v_diferenca bigint;
begin
  if not public.pode_lancar_conta(p_conta) then
    raise exception 'Você não pode ajustar esta conta' using errcode = '42501';
  end if;

  select s.saldo_centavos into v_saldo from public.saldo_conta s where s.conta_id = p_conta;
  v_diferenca := p_saldo_real_centavos - v_saldo;

  if v_diferenca <> 0 then
    insert into public.transacao (conta_id, tipo, valor_centavos, data, descricao, origem)
    values (p_conta, 'ajuste', v_diferenca, current_date, 'Ajuste de saldo', 'ajuste');
  end if;
  return v_diferenca;
end $$;

-- Totais do orçamento do mês por categoria. Conta só o que é da família:
-- contas compartilhadas, contas visíveis à família e lançamentos marcados como da família.
-- Dependentes também chamam: veem os totais, nunca os lançamentos.
create function public.resumo_orcamento(p_familia uuid, p_mes date)
returns table (categoria_id uuid, limite_centavos bigint, gasto_centavos bigint)
language sql stable security definer set search_path = '' as $$
  with gastos as (
    select t.categoria_id, sum(t.valor_centavos)::bigint as total
    from public.transacao t
    join public.conta c on c.id = t.conta_id
    left join public.membro dono on dono.id = c.dono_id
    where t.familia_id = p_familia
      and t.tipo = 'despesa'
      and t.data >= date_trunc('month', p_mes)::date
      and t.data < (date_trunc('month', p_mes) + interval '1 month')::date
      and (c.dono_id is null
           or (c.visivel_para = 'familia' and dono.papel <> 'dependente')
           or t.da_familia)
    group by t.categoria_id
  )
  select k.id, o.limite_centavos, coalesce(g.total, 0)
  from public.categoria k
  left join public.orcamento o
    on o.categoria_id = k.id and o.membro_id is null and o.mes = date_trunc('month', p_mes)::date
  left join gastos g on g.categoria_id = k.id
  where k.familia_id = p_familia and k.tipo = 'despesa' and not k.arquivada
    and public.eh_membro(p_familia)
$$;

-- ---------------------------------------------------------------------------
-- Permissões
-- ---------------------------------------------------------------------------
grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant select on public.saldo_conta to authenticated;

revoke execute on all functions in schema public from public, anon;
grant execute on function
  public.criar_familia(text, text),
  public.criar_convite(uuid, public.papel_membro, text),
  public.aceitar_convite(text, text),
  public.mudar_papel(uuid, public.papel_membro),
  public.remover_membro(uuid),
  public.editar_transacao(uuid, integer, bigint, uuid, date, text, uuid, boolean),
  public.ajustar_saldo(uuid, bigint),
  public.resumo_orcamento(uuid, date),
  public.meu_membro_id(uuid),
  public.meu_papel(uuid),
  public.eh_membro(uuid),
  public.compartilha_familia(uuid),
  public.pode_ver_conta(uuid),
  public.pode_lancar_conta(uuid)
to authenticated;
