-- Data de liberação por curso, com exceção por matrícula (libera_em / prazo_ate nulos = usa o do curso).
alter table public.curso_cursos add column libera_em timestamptz;
alter table public.curso_matriculas add column libera_em timestamptz, add column prazo_ate timestamptz;

create or replace function public.curso_matriculado(p_curso uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select exists (
    select 1 from public.curso_matriculas m
      join public.curso_perfis p on p.id = m.aluno_id
      join public.curso_cursos c on c.id = m.curso_id
     where m.aluno_id = auth.uid() and m.curso_id = p_curso and p.ativo
       and (coalesce(m.libera_em, c.libera_em) is null or coalesce(m.libera_em, c.libera_em) <= now()))
$$;

create or replace function public.curso_prazo_por_curso() returns trigger
language plpgsql security definer set search_path to '' as $$
declare v_prazo timestamptz;
begin
  if public.curso_is_admin() then return new; end if;
  if tg_table_name = 'curso_tentativas' then
    select coalesce(m.prazo_ate, c.prazo_ate) into v_prazo from public.curso_avaliacoes a
      join public.curso_cursos c on c.id = public.curso_do_modulo(a.modulo_id)
      left join public.curso_matriculas m on m.curso_id = c.id and m.aluno_id = new.aluno_id
     where a.id = new.avaliacao_id;
    if now() >= v_prazo then
      raise exception 'Prazo encerrado: o curso terminou em %, às 23h59 (horário de Brasília).',
        to_char((v_prazo - interval '1 second') at time zone 'America/Sao_Paulo', 'DD/MM/YYYY');
    end if;
    return new;
  end if;
  -- aulas continuam abertas para rever, mas não contam mais depois do prazo
  select coalesce(m.prazo_ate, c.prazo_ate) into v_prazo from public.curso_aulas a
    join public.curso_cursos c on c.id = public.curso_do_modulo(a.modulo_id)
    left join public.curso_matriculas m on m.curso_id = c.id and m.aluno_id = new.aluno_id
   where a.id = new.aula_id;
  if now() >= v_prazo and new.assistida then return null; end if;
  return new;
end $$;

-- Arbitragem: geral a partir de 30/01/2027; presidentes de associações já, até 10/02/2027.
update public.curso_cursos set libera_em = timestamp '2027-01-30 00:00' at time zone 'America/Sao_Paulo'
 where slug = 'arbitragem-2027';

do $$
declare n int;
begin
  update public.curso_matriculas m
     set libera_em = now(), prazo_ate = timestamp '2027-02-11 00:00' at time zone 'America/Sao_Paulo'
    from public.curso_perfis p, public.presidentes_associacao pa
    left join public.atletas t on t.registro = pa.registro
   where m.aluno_id = p.id and p.ativo
     and m.curso_id = (select id from public.curso_cursos where slug = 'arbitragem-2027')
     and (p.registro_fikarj = pa.registro or regexp_replace(p.cpf, '\D', '', 'g') = regexp_replace(t.cpf, '\D', '', 'g'));
  get diagnostics n = row_count;
  if n <> 17 then raise exception 'esperava 17 presidentes, seriam %', n; end if;
end $$;

-- Desfazer: restaurar curso_matriculado (academia-etapa1-cursos.sql) e curso_prazo_por_curso
-- (academia-prazo-por-curso.sql); depois remover as três colunas.
