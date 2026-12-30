-- Prazo próprio de um curso (nulo = sem prazo por curso; Faixas Pretas segue curso_envios_abertos).
alter table public.curso_cursos add column if not exists prazo_ate timestamptz;

create or replace function public.curso_prazo_por_curso() returns trigger
language plpgsql security definer set search_path = '' as $f$
declare v_prazo timestamptz;
begin
  if public.curso_is_admin() then return new; end if;
  if tg_table_name = 'curso_tentativas' then
    select c.prazo_ate into v_prazo from public.curso_avaliacoes a
      join public.curso_cursos c on c.id = public.curso_do_modulo(a.modulo_id) where a.id = new.avaliacao_id;
    if now() >= v_prazo then
      raise exception 'Prazo encerrado: o curso terminou em %, às 23h59 (horário de Brasília).',
        to_char((v_prazo - interval '1 second') at time zone 'America/Sao_Paulo', 'DD/MM/YYYY');
    end if;
    return new;
  end if;
  -- aulas continuam abertas para rever, mas não contam mais depois do prazo
  select c.prazo_ate into v_prazo from public.curso_aulas a
    join public.curso_cursos c on c.id = public.curso_do_modulo(a.modulo_id) where a.id = new.aula_id;
  if now() >= v_prazo and new.assistida then return null; end if;
  return new;
end $f$;
revoke execute on function public.curso_prazo_por_curso() from public, anon, authenticated;

drop trigger if exists curso_tentativas_prazo_curso on public.curso_tentativas;
create trigger curso_tentativas_prazo_curso before insert on public.curso_tentativas
  for each row execute function public.curso_prazo_por_curso();
drop trigger if exists curso_progresso_prazo_curso on public.curso_progresso;
create trigger curso_progresso_prazo_curso before insert on public.curso_progresso
  for each row execute function public.curso_prazo_por_curso();

update public.curso_cursos set prazo_ate = timestamp '2027-03-01 00:00' at time zone 'America/Sao_Paulo'
 where slug = 'arbitragem-2027';

-- Desfazer:
-- drop trigger curso_tentativas_prazo_curso on public.curso_tentativas;
-- drop trigger curso_progresso_prazo_curso on public.curso_progresso;
-- drop function public.curso_prazo_por_curso();
-- alter table public.curso_cursos drop column prazo_ate;
