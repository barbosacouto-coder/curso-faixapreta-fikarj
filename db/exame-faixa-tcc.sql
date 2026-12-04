-- TCC obrigatório só para quem presta exame de faixa (2026-12-04)
-- Desenho: docs/superpowers/specs/2026-12-04-tcc-exame-faixa-design.md
--
-- COMO DESFAZER (se necessário):
--   alter table public.curso_perfis  drop column em_exame;
--   alter table public.curso_tarefas drop column so_exame;
--   e recriar curso_perfis_protect_role / curso_calcular_certificado sem as linhas marcadas "-- EXAME".

alter table public.curso_perfis  add column if not exists em_exame boolean not null default false;
alter table public.curso_tarefas add column if not exists so_exame boolean not null default false;

-- Carga inicial
update public.curso_tarefas set so_exame = true where titulo ilike 'TCC%';

update public.curso_perfis set em_exame = true
 where role = 'aluno' and faixa ilike 'MARROM 1º KYU%';

update public.curso_perfis set em_exame = true
 where role = 'aluno' and id in (
   select s.aluno_id from public.curso_submissoes s
   join public.curso_tarefas t on t.id = s.tarefa_id
   where t.so_exame);

-- Só o administrador altera a marca
create or replace function public.curso_perfis_protect_role()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
begin
  if not public.curso_is_admin() then
    new.role := old.role;
    new.conselho := old.conselho;
    new.ativo := old.ativo;
    new.cpf := old.cpf;
    new.nascimento := old.nascimento;
    new.registro_fikarj := old.registro_fikarj;
    new.cnkb := old.cnkb;
    new.associacao := old.associacao;
    new.faixa := old.faixa;
    new.nome_completo := old.nome_completo;
    new.email := old.email;
    new.em_exame := old.em_exame; -- EXAME
  end if;
  return new;
end;
$function$;

-- Certificado: tarefa "só exame" só conta para quem está em exame
create or replace function public.curso_calcular_certificado(p_aluno_id uuid)
returns table(status text, codigo_verificacao text, emitido_em timestamp with time zone, aulas_pendentes integer, tarefas_pendentes integer, avaliacoes_pendentes integer)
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
    and (not t.so_exame or exists (select 1 from public.curso_perfis pe where pe.id = p_aluno_id and pe.em_exame)) -- EXAME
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
