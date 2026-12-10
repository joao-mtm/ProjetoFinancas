-- Etapa 1: cartão de crédito com fatura, limite e pagamento; arquivar conta.
--
-- A fatura tem o nome do mês em que vence (como nos bancos) e é guardada na
-- compra como o dia 1 desse mês. Ela é calculada quando a compra é gravada,
-- com os dias de fechamento e vencimento do cartão naquele momento: mudar os
-- dias depois não mexe nas compras que já estão lançadas.
--
-- Pagamento de fatura é uma transferência de uma conta para o cartão. O app
-- abate os pagamentos das faturas da mais antiga para a mais nova, como o banco.

-- ---------------------------------------------------------------------------
-- Conta: limite do cartão; dias e limite só no cartão
-- ---------------------------------------------------------------------------

-- Arruma dados antigos antes das regras novas
update public.conta set dia_fechamento = null, dia_vencimento = null
where tipo <> 'cartao' or dia_fechamento is null or dia_vencimento is null;

alter table public.conta
  add column limite_centavos bigint check (limite_centavos is null or limite_centavos > 0),
  -- fechamento e vencimento andam juntos
  add constraint dias_do_cartao check ((dia_fechamento is null) = (dia_vencimento is null)),
  add constraint so_cartao_tem_fatura check (
    tipo = 'cartao' or (limite_centavos is null and dia_fechamento is null and dia_vencimento is null));

-- ---------------------------------------------------------------------------
-- Lançamento: em qual fatura a compra entra
-- ---------------------------------------------------------------------------
alter table public.transacao
  add column fatura date check (fatura is null or extract(day from fatura) = 1);

create index transacao_fatura_idx on public.transacao (familia_id, fatura) where fatura is not null;

-- Fatura de uma compra feita em p_data.
-- Fecha no dia p_fechamento (ou no último dia dos meses curtos); comprou depois
-- do fechamento, vai para o ciclo seguinte. Vence no mesmo mês do fechamento se
-- o dia de vencimento vier depois dele, senão no mês seguinte.
-- Só aritmética de date e timestamp sem fuso: o resultado não depende do TimeZone.
create function public.fatura_da_compra(p_data date, p_fechamento smallint, p_vencimento smallint) returns date
language sql immutable set search_path = '' as $$
  with ciclo as (
    select date_trunc('month', p_data::timestamp)::date as mes,
           least(p_fechamento::int,
                 extract(day from (date_trunc('month', p_data::timestamp) + interval '1 month - 1 day'))::int) as fecha
  ), fechamento as (
    select case when extract(day from p_data)::int <= fecha then mes
                else (mes + interval '1 month')::date end as mes
    from ciclo
  )
  select case when p_vencimento > p_fechamento then mes
              else (mes + interval '1 month')::date end
  from fechamento
$$;

-- Fatura de um lançamento no cartão. A parcela N vai para a fatura da parcela 1
-- mais N-1 meses: assim cada parcela cai numa fatura, mesmo quando a data da
-- parcela foi encurtada para o fim de um mês curto.
create function public.fatura_do_lancamento(
  p_conta uuid, p_data date, p_grupo uuid, p_num smallint
) returns date
language plpgsql stable security definer set search_path = '' as $$
declare
  v_fecha smallint;
  v_vence smallint;
  v_primeira date;
begin
  select dia_fechamento, dia_vencimento into v_fecha, v_vence
  from public.conta where id = p_conta and tipo = 'cartao';
  if v_fecha is null then
    return null;
  end if;
  if p_grupo is not null and p_num > 1 then
    select t.fatura into v_primeira from public.transacao t
    where t.parcela_grupo = p_grupo and t.parcela_num = 1 and t.conta_id = p_conta;
    if v_primeira is not null then
      return (v_primeira + make_interval(months => p_num - 1))::date;
    end if;
  end if;
  return public.fatura_da_compra(p_data, v_fecha, v_vence);
end $$;

create function public.calcular_fatura() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_origem public.conta;
  v_destino public.conta;
begin
  select * into v_origem from public.conta where id = new.conta_id;
  if new.conta_destino_id is not null then
    select * into v_destino from public.conta where id = new.conta_destino_id;
  end if;

  -- Pagamento de fatura: transferência que entra no cartão. Guarda a fatura que
  -- a pessoa quis pagar (o app abate da mais antiga para a mais nova de qualquer forma).
  if v_destino.tipo = 'cartao' then
    if v_origem.tipo = 'cartao' then
      raise exception 'Não dá para pagar um cartão com outro cartão' using errcode = 'P0001';
    end if;
    return new;
  end if;

  -- Fora do cartão, ou ajuste de saldo (corrige o saldo e o limite, não a fatura)
  if v_origem.tipo is distinct from 'cartao' or v_origem.dia_fechamento is null or new.tipo = 'ajuste' then
    new.fatura := null;
    return new;
  end if;

  -- Compra no cartão: calcula ao lançar e quando a data ou a conta mudam
  if tg_op = 'INSERT' or new.data is distinct from old.data or new.conta_id is distinct from old.conta_id then
    new.fatura := public.fatura_do_lancamento(new.conta_id, new.data, new.parcela_grupo, new.parcela_num);
  end if;
  return new;
end $$;

-- Roda depois de antes_de_gravar_transacao e depois_preparar_transacao (ordem alfabética)
create trigger fatura_ao_gravar before insert or update on public.transacao
  for each row execute function public.calcular_fatura();

-- Dá fatura às compras de um cartão que ainda não têm (primeiro as parcelas 1)
create function public.preencher_faturas(p_conta uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.transacao t
  set fatura = public.fatura_do_lancamento(t.conta_id, t.data, t.parcela_grupo, t.parcela_num)
  where t.conta_id = p_conta and t.fatura is null and t.tipo <> 'ajuste'
    and coalesce(t.parcela_num, 1) = 1
    and not exists (select 1 from public.conta d where d.id = t.conta_destino_id and d.tipo = 'cartao');
  update public.transacao t
  set fatura = public.fatura_do_lancamento(t.conta_id, t.data, t.parcela_grupo, t.parcela_num)
  where t.conta_id = p_conta and t.fatura is null and t.tipo <> 'ajuste'
    and t.parcela_num > 1;
end $$;

-- Compras que já estavam lançadas em cartões com os dias preenchidos
select public.preencher_faturas(c.id) from public.conta c where c.tipo = 'cartao' and c.dia_fechamento is not null;

-- ---------------------------------------------------------------------------
-- Editar conta: família, dono e "ser cartão" não mudam; cartão com dívida não arquiva
-- ---------------------------------------------------------------------------
create function public.validar_conta() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_saldo bigint;
begin
  -- Mesada que vira carteira (mudar_papel) continua valendo: só o cartão é travado
  if new.familia_id <> old.familia_id or new.dono_id is distinct from old.dono_id then
    raise exception 'Não dá para mudar a família ou o dono da conta' using errcode = 'P0001';
  end if;
  if (new.tipo = 'cartao') <> (old.tipo = 'cartao') then
    raise exception 'Não dá para mudar o tipo de um cartão' using errcode = 'P0001';
  end if;
  if new.arquivada and not old.arquivada and new.tipo = 'cartao' then
    select s.saldo_centavos into v_saldo from public.saldo_conta s where s.conta_id = new.id;
    if v_saldo < 0 then
      raise exception 'Pague a fatura antes de arquivar o cartão' using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;

create trigger antes_de_editar_conta before update on public.conta
  for each row execute function public.validar_conta();

-- Cartão antigo que ganha os dias agora: as compras sem fatura entram nas faturas.
-- Compras que já têm fatura ficam onde estão.
create function public.faturas_do_cartao_novo() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform public.preencher_faturas(new.id);
  return null;
end $$;

create trigger depois_de_dar_dias_ao_cartao after update of dia_fechamento on public.conta
  for each row when (new.tipo = 'cartao' and old.dia_fechamento is null and new.dia_fechamento is not null)
  execute function public.faturas_do_cartao_novo();

revoke execute on function
  public.calcular_fatura(),
  public.validar_conta(),
  public.faturas_do_cartao_novo(),
  public.preencher_faturas(uuid),
  public.fatura_do_lancamento(uuid, date, uuid, smallint)
  from public, anon, authenticated;
grant execute on function public.fatura_da_compra(date, smallint, smallint) to authenticated;
