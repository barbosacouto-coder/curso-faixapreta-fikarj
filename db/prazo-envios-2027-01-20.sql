-- Corte inclusivo até 20/01/2027 no horário de Brasília.
create function public.curso_envios_abertos(p_instante timestamptz default clock_timestamp())
returns boolean
language sql
stable
security invoker
set search_path = ''
as $$
  select p_instante < (timestamp '2027-01-21 00:00:00' at time zone 'America/Sao_Paulo');
$$;

revoke all on function public.curso_envios_abertos(timestamptz) from public, anon;
grant execute on function public.curso_envios_abertos(timestamptz) to authenticated, service_role;

create function public.curso_verificar_prazo_envio()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if not public.curso_envios_abertos() then
    raise exception using errcode = 'P0001',
      message = 'Prazo encerrado: os envios terminaram em 20/01/2027, às 23h59 (horário de Brasília).';
  end if;
  return new;
end;
$$;

revoke all on function public.curso_verificar_prazo_envio() from public, anon;
grant execute on function public.curso_verificar_prazo_envio() to authenticated, service_role;

create trigger curso_submissoes_prazo_primeiro_envio
before insert on public.curso_submissoes
for each row execute function public.curso_verificar_prazo_envio();

-- Avaliar, aprovar, registrar feedback e anexar parecer não alteram o envio.
create trigger curso_submissoes_prazo_reenvio
before update on public.curso_submissoes
for each row
when ((old.tarefa_id, old.aluno_id, old.tipo_envio, old.arquivo_path,
       old.link_url, old.enviado_em, old.reenvios_extras)
   is distinct from
      (new.tarefa_id, new.aluno_id, new.tipo_envio, new.arquivo_path,
       new.link_url, new.enviado_em, new.reenvios_extras))
execute function public.curso_verificar_prazo_envio();

create trigger curso_tcc_segundos_envios_prazo
before insert or update on public.curso_tcc_segundos_envios
for each row execute function public.curso_verificar_prazo_envio();

-- Restringe apenas gravações no bucket do curso. O caminho reservado para o
-- parecer institucional continua disponível ao administrador.
create policy curso_trabalhos_prazo_insert on storage.objects
as restrictive for insert to authenticated
with check (
  bucket_id <> 'curso-trabalhos'
  or (select public.curso_envios_abertos())
  or (name ~ '^[0-9a-f-]{36}/parecer-[0-9a-f-]{36}-[0-9]+[.]pdf$'
      and (select public.curso_is_admin()))
);

create policy curso_trabalhos_prazo_update on storage.objects
as restrictive for update to authenticated
using (
  bucket_id <> 'curso-trabalhos'
  or (select public.curso_envios_abertos())
  or (name ~ '^[0-9a-f-]{36}/parecer-[0-9a-f-]{36}-[0-9]+[.]pdf$'
      and (select public.curso_is_admin()))
)
with check (
  bucket_id <> 'curso-trabalhos'
  or (select public.curso_envios_abertos())
  or (name ~ '^[0-9a-f-]{36}/parecer-[0-9a-f-]{36}-[0-9]+[.]pdf$'
      and (select public.curso_is_admin()))
);
