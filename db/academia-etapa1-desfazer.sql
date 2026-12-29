-- ANTES de rodar: republique as quatro funções da versão 461c690 (as atuais dependem destas tabelas).
-- Desfaz db/academia-etapa1-cursos.sql.
-- ATENÇÃO: apaga matrículas, cursos e certificados de cursos que não sejam Faixas Pretas.

do $m$
declare r record; d text;
begin
  for r in select * from (values
    ('curso_marcar_aula', ' and public.curso_matriculado(public.curso_do_modulo(a.modulo_id))'),
    ('curso_marcar_tarefa', ' and public.curso_matriculado(t.curso_id)'),
    ('curso_questoes_da_avaliacao', ' and public.curso_matriculado(public.curso_do_modulo(a.modulo_id))'),
    ('curso_enviar_avaliacao', ' and public.curso_matriculado(public.curso_do_modulo(a.modulo_id))'),
    ('curso_registrar_batimento', ' and public.curso_matriculado(public.curso_do_modulo(a.modulo_id))'),
    ('curso_recuperacao_checar', ' and exists (select 1 from public.curso_matriculas m join public.curso_avaliacoes v on v.id = r.avaliacao_id where m.aluno_id = p.id and m.curso_id = public.curso_do_modulo(v.modulo_id))')
  ) as t(fn, tirar) loop
    select pg_get_functiondef(oid) into strict d from pg_proc
     where proname = r.fn and pronamespace = 'public'::regnamespace;
    execute replace(d, r.tirar, '');
  end loop;
end $m$;

alter policy curso_modulos_select on public.curso_modulos using (public.curso_is_admin() or (publicado = true and exists (select 1 from public.curso_perfis p where p.id = auth.uid() and p.ativo = true)));
alter policy curso_aulas_select on public.curso_aulas using (public.curso_is_admin() or (publicado = true and exists (select 1 from public.curso_perfis p where p.id = auth.uid() and p.ativo = true)));
alter policy curso_tarefas_select on public.curso_tarefas using (public.curso_is_admin() or (publicado = true and exists (select 1 from public.curso_perfis p where p.id = auth.uid() and p.ativo = true)));
alter policy curso_avaliacoes_select on public.curso_avaliacoes using (public.curso_is_admin() or (publicado = true and exists (select 1 from public.curso_perfis p where p.id = auth.uid() and p.ativo = true)));
alter policy curso_submissoes_insert on public.curso_submissoes with check (aluno_id = auth.uid() and status = 'pendente' and nota is null and exists (select 1 from public.curso_perfis p where p.id = auth.uid() and p.ativo = true));
alter policy curso_submissoes_update_own_pending on public.curso_submissoes using (aluno_id = auth.uid() and status = any (array['pendente','revisar']) and exists (select 1 from public.curso_perfis p where p.id = auth.uid() and p.ativo = true));
alter policy curso_materiais_select on storage.objects using (bucket_id = 'curso-materiais' and (public.curso_is_admin() or exists (select 1 from public.curso_perfis p where p.id = auth.uid() and p.ativo = true)));

drop function public.curso_calcular_certificado(uuid, uuid);
create function public.curso_calcular_certificado(p_aluno_id uuid)
returns table(status text, codigo_verificacao text, emitido_em timestamptz, aulas_pendentes integer, tarefas_pendentes integer, avaliacoes_pendentes integer)
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_aulas_pendentes int; v_tarefas_pendentes int; v_avaliacoes_pendentes int;
  v_concluido boolean; v_atual public.curso_certificados%rowtype;
begin
  if auth.uid() <> p_aluno_id and not public.curso_is_admin() then raise exception 'sem permissão'; end if;
  select count(*) into v_aulas_pendentes from public.curso_aulas a
  where a.publicado = true and not exists (
    select 1 from public.curso_progresso pr where pr.aula_id = a.id and pr.aluno_id = p_aluno_id and pr.assistida = true);
  select count(*) into v_tarefas_pendentes from public.curso_tarefas t
  where t.publicado = true
    and (not t.so_exame or exists (select 1 from public.curso_perfis pe where pe.id = p_aluno_id and pe.em_exame))
    and (
    not exists (select 1 from public.curso_tarefa_marcas m where m.tarefa_id = t.id and m.aluno_id = p_aluno_id and m.feita = true)
    or not exists (select 1 from public.curso_submissoes s where s.tarefa_id = t.id and s.aluno_id = p_aluno_id and s.status = 'aprovado'));
  select count(*) into v_avaliacoes_pendentes from public.curso_avaliacoes av
  where not exists (select 1 from public.curso_notas n where n.avaliacao_id = av.id and n.aluno_id = p_aluno_id and n.nota >= av.nota_minima_aprovacao);
  v_concluido := (v_aulas_pendentes = 0 and v_tarefas_pendentes = 0 and v_avaliacoes_pendentes = 0);
  select * into v_atual from public.curso_certificados cc where cc.aluno_id = p_aluno_id;
  if v_atual.id is null then
    insert into public.curso_certificados (aluno_id, status, codigo_verificacao, emitido_em)
    values (p_aluno_id, case when v_concluido then 'concluido' else 'pendente' end,
      case when v_concluido then upper(substr(md5(random()::text || clock_timestamp()::text), 1, 10)) else null end,
      case when v_concluido then now() else null end);
  elsif v_atual.status = 'pendente' and v_concluido then
    update public.curso_certificados as cu set status = 'concluido',
      codigo_verificacao = coalesce(cu.codigo_verificacao, upper(substr(md5(random()::text || clock_timestamp()::text), 1, 10))),
      emitido_em = now() where cu.aluno_id = p_aluno_id;
  end if;
  return query select c.status, c.codigo_verificacao, c.emitido_em, v_aulas_pendentes, v_tarefas_pendentes, v_avaliacoes_pendentes
    from public.curso_certificados c where c.aluno_id = p_aluno_id;
end $function$;
revoke all on function public.curso_calcular_certificado(uuid) from public, anon;
grant execute on function public.curso_calcular_certificado(uuid) to authenticated, service_role;

drop trigger if exists curso_perfis_matricular on public.curso_perfis;
drop trigger curso_tarefas_herdar_curso on public.curso_tarefas;
drop function if exists public.curso_matricular_faixas();
drop function public.curso_tarefa_herdar_curso();
delete from public.curso_certificados where curso_id <> '00000000-0000-4000-8000-000000000001';
alter table public.curso_certificados drop constraint curso_certificados_aluno_curso_key;
alter table public.curso_certificados add constraint curso_certificados_aluno_id_key unique (aluno_id);
alter table public.curso_certificados drop column curso_id;
alter table public.curso_tarefas drop column curso_id;
alter table public.curso_modulos drop column curso_id;
drop function public.curso_matriculado(uuid), public.curso_do_modulo(uuid);
drop table public.curso_matriculas, public.curso_cursos;
notify pgrst, 'reload schema';
