-- Academia FIKARJ, etapa 1: separar por curso (2026-12-29)
-- Para desfazer: db/academia-etapa1-desfazer.sql
-- Curso "Faixas Pretas" tem id fixo 00000000-0000-4000-8000-000000000001.

create table public.curso_cursos (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  nome text not null,
  aberto boolean not null default false,
  publicado boolean not null default false,
  ordem int not null default 0,
  criado_em timestamptz not null default now()
);
insert into public.curso_cursos (id, slug, nome, publicado, ordem)
values ('00000000-0000-4000-8000-000000000001', 'faixas-pretas', 'Curso de Formação de Faixas Pretas', true, 1);

create table public.curso_matriculas (
  aluno_id uuid not null references public.curso_perfis(id) on delete cascade,
  curso_id uuid not null references public.curso_cursos(id) on delete cascade,
  criado_em timestamptz not null default now(),
  primary key (aluno_id, curso_id)
);
insert into public.curso_matriculas (aluno_id, curso_id)
select id, '00000000-0000-4000-8000-000000000001' from public.curso_perfis;

alter table public.curso_modulos add column curso_id uuid not null
  default '00000000-0000-4000-8000-000000000001' references public.curso_cursos(id);
-- o TCC não tem módulo, por isso a tarefa precisa do próprio curso_id
alter table public.curso_tarefas add column curso_id uuid not null
  default '00000000-0000-4000-8000-000000000001' references public.curso_cursos(id);
alter table public.curso_certificados add column curso_id uuid not null
  default '00000000-0000-4000-8000-000000000001' references public.curso_cursos(id);
alter table public.curso_certificados drop constraint curso_certificados_aluno_id_key;
alter table public.curso_certificados add constraint curso_certificados_aluno_curso_key unique (aluno_id, curso_id);

alter table public.curso_cursos enable row level security;
alter table public.curso_matriculas enable row level security;
revoke all on public.curso_cursos, public.curso_matriculas from anon;
create policy curso_cursos_select on public.curso_cursos for select to authenticated
  using (publicado or public.curso_is_admin());
create policy curso_cursos_admin on public.curso_cursos for all to authenticated
  using (public.curso_is_admin()) with check (public.curso_is_admin());
create policy curso_matriculas_select on public.curso_matriculas for select to authenticated
  using (aluno_id = auth.uid() or public.curso_is_admin() or public.curso_is_professor_de(aluno_id));
create policy curso_matriculas_admin on public.curso_matriculas for all to authenticated
  using (public.curso_is_admin()) with check (public.curso_is_admin());

create function public.curso_matriculado(p_curso uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.curso_matriculas m join public.curso_perfis p on p.id = m.aluno_id
    where m.aluno_id = auth.uid() and m.curso_id = p_curso and p.ativo)
$$;
create function public.curso_do_modulo(p_modulo uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select coalesce((select curso_id from public.curso_modulos where id = p_modulo),
    '00000000-0000-4000-8000-000000000001'::uuid)
$$;
revoke all on function public.curso_matriculado(uuid), public.curso_do_modulo(uuid) from public, anon;
grant execute on function public.curso_matriculado(uuid), public.curso_do_modulo(uuid) to authenticated, service_role;

-- quem for cadastrado pelo admin continua entrando em Faixas Pretas (revisto na etapa 2)
create function public.curso_matricular_faixas() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.curso_matriculas (aluno_id, curso_id)
  values (new.id, '00000000-0000-4000-8000-000000000001') on conflict do nothing;
  return new;
end $$;
create trigger curso_perfis_matricular after insert on public.curso_perfis
  for each row execute function public.curso_matricular_faixas();

create function public.curso_tarefa_herdar_curso() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.modulo_id is not null then new.curso_id := public.curso_do_modulo(new.modulo_id); end if;
  return new;
end $$;
create trigger curso_tarefas_herdar_curso before insert or update on public.curso_tarefas
  for each row execute function public.curso_tarefa_herdar_curso();

alter policy curso_modulos_select on public.curso_modulos
  using (public.curso_is_admin() or (publicado and public.curso_matriculado(curso_id)));
alter policy curso_aulas_select on public.curso_aulas
  using (public.curso_is_admin() or (publicado and public.curso_matriculado(public.curso_do_modulo(modulo_id))));
alter policy curso_tarefas_select on public.curso_tarefas
  using (public.curso_is_admin() or (publicado and public.curso_matriculado(curso_id)));
alter policy curso_avaliacoes_select on public.curso_avaliacoes
  using (public.curso_is_admin() or (publicado and public.curso_matriculado(public.curso_do_modulo(modulo_id))));
alter policy curso_submissoes_insert on public.curso_submissoes
  with check (aluno_id = auth.uid() and status = 'pendente' and nota is null
    and exists (select 1 from public.curso_tarefas t where t.id = tarefa_id and public.curso_matriculado(t.curso_id)));
alter policy curso_submissoes_update_own_pending on public.curso_submissoes
  using (aluno_id = auth.uid() and status = any (array['pendente','revisar'])
    and exists (select 1 from public.curso_tarefas t where t.id = tarefa_id and public.curso_matriculado(t.curso_id)));
alter policy curso_materiais_select on storage.objects
  using (bucket_id = 'curso-materiais' and (public.curso_is_admin()
    or public.curso_matriculado('00000000-0000-4000-8000-000000000001')));

-- exige matrícula nas funções do aluno, trocando só o trecho necessário
do $m$
declare r record; d text;
begin
  for r in select * from (values
    ('curso_marcar_aula', 'a.id = p_aula and a.publicado;',
     'a.id = p_aula and a.publicado and public.curso_matriculado(public.curso_do_modulo(a.modulo_id));'),
    ('curso_marcar_tarefa', 't.id = p_tarefa and t.publicado',
     't.id = p_tarefa and t.publicado and public.curso_matriculado(t.curso_id)'),
    ('curso_questoes_da_avaliacao', 'a.id = p_avaliacao and a.publicado and a.no_site',
     'a.id = p_avaliacao and a.publicado and a.no_site and public.curso_matriculado(public.curso_do_modulo(a.modulo_id))'),
    ('curso_enviar_avaliacao', 'a.id = p_avaliacao and a.publicado and a.no_site',
     'a.id = p_avaliacao and a.publicado and a.no_site and public.curso_matriculado(public.curso_do_modulo(a.modulo_id))'),
    ('curso_registrar_batimento', 'a.publicado and coalesce(a.youtube_id,'''') <> ''''',
     'a.publicado and coalesce(a.youtube_id,'''') <> '''' and public.curso_matriculado(public.curso_do_modulo(a.modulo_id))'),
    ('curso_recuperacao_checar', 'p.id = p_aluno and p.ativo',
     'p.id = p_aluno and p.ativo and exists (select 1 from public.curso_matriculas m join public.curso_avaliacoes v on v.id = r.avaliacao_id where m.aluno_id = p.id and m.curso_id = public.curso_do_modulo(v.modulo_id))')
  ) as t(fn, de, para) loop
    select pg_get_functiondef(oid) into strict d from pg_proc
     where proname = r.fn and pronamespace = 'public'::regnamespace;
    if position(r.de in d) = 0 then raise exception 'trecho não encontrado em %', r.fn; end if;
    execute replace(d, r.de, r.para);
  end loop;
end $m$;

drop function public.curso_calcular_certificado(uuid);
create function public.curso_calcular_certificado(p_aluno_id uuid, p_curso_id uuid default '00000000-0000-4000-8000-000000000001')
returns table(status text, codigo_verificacao text, emitido_em timestamptz, aulas_pendentes integer, tarefas_pendentes integer, avaliacoes_pendentes integer)
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_aulas_pendentes int; v_tarefas_pendentes int; v_avaliacoes_pendentes int;
  v_concluido boolean; v_atual public.curso_certificados%rowtype;
begin
  if auth.uid() <> p_aluno_id and not public.curso_is_admin() then raise exception 'sem permissão'; end if;
  if not exists (select 1 from public.curso_matriculas m where m.aluno_id = p_aluno_id and m.curso_id = p_curso_id) then return; end if;

  select count(*) into v_aulas_pendentes from public.curso_aulas a
  where a.publicado = true and public.curso_do_modulo(a.modulo_id) = p_curso_id and not exists (
    select 1 from public.curso_progresso pr where pr.aula_id = a.id and pr.aluno_id = p_aluno_id and pr.assistida = true);

  select count(*) into v_tarefas_pendentes from public.curso_tarefas t
  where t.publicado = true and t.curso_id = p_curso_id
    and (not t.so_exame or exists (select 1 from public.curso_perfis pe where pe.id = p_aluno_id and pe.em_exame))
    and (
    not exists (select 1 from public.curso_tarefa_marcas m where m.tarefa_id = t.id and m.aluno_id = p_aluno_id and m.feita = true)
    or not exists (select 1 from public.curso_submissoes s where s.tarefa_id = t.id and s.aluno_id = p_aluno_id and s.status = 'aprovado'));

  select count(*) into v_avaliacoes_pendentes from public.curso_avaliacoes av
  where public.curso_do_modulo(av.modulo_id) = p_curso_id
    and not exists (select 1 from public.curso_notas n where n.avaliacao_id = av.id and n.aluno_id = p_aluno_id and n.nota >= av.nota_minima_aprovacao);

  -- curso sem nenhum conteúdo publicado nunca conta como concluído
  v_concluido := (v_aulas_pendentes = 0 and v_tarefas_pendentes = 0 and v_avaliacoes_pendentes = 0)
    and (exists (select 1 from public.curso_aulas a where a.publicado and public.curso_do_modulo(a.modulo_id) = p_curso_id)
      or exists (select 1 from public.curso_avaliacoes av where public.curso_do_modulo(av.modulo_id) = p_curso_id));
  select * into v_atual from public.curso_certificados cc where cc.aluno_id = p_aluno_id and cc.curso_id = p_curso_id;

  if v_atual.id is null then
    insert into public.curso_certificados (aluno_id, curso_id, status, codigo_verificacao, emitido_em)
    values (p_aluno_id, p_curso_id, case when v_concluido then 'concluido' else 'pendente' end,
      case when v_concluido then upper(substr(md5(random()::text || clock_timestamp()::text), 1, 10)) else null end,
      case when v_concluido then now() else null end);
  elsif v_atual.status = 'pendente' and v_concluido then
    update public.curso_certificados as cu set status = 'concluido',
      codigo_verificacao = coalesce(cu.codigo_verificacao, upper(substr(md5(random()::text || clock_timestamp()::text), 1, 10))),
      emitido_em = now() where cu.id = v_atual.id;
  end if;

  return query select c.status, c.codigo_verificacao, c.emitido_em, v_aulas_pendentes, v_tarefas_pendentes, v_avaliacoes_pendentes
    from public.curso_certificados c where c.aluno_id = p_aluno_id and c.curso_id = p_curso_id;
end $function$;
revoke all on function public.curso_calcular_certificado(uuid, uuid) from public, anon;
grant execute on function public.curso_calcular_certificado(uuid, uuid) to authenticated, service_role;

notify pgrst, 'reload schema';
