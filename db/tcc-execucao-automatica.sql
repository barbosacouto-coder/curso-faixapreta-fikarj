-- Espelha o critério de identificação do TCC da área do aluno.
create schema if not exists curso_interno;
revoke all on schema curso_interno from public, anon, authenticated;
create function curso_interno.executar_tcc_aprovado() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.curso_tarefas t where t.id=new.tarefa_id
    and t.so_exame and t.tipo_entrega='documento' and t.titulo ~* '^TCC') then
    insert into public.curso_tarefa_marcas as m (aluno_id,tarefa_id,feita,feita_em)
    values (new.aluno_id,new.tarefa_id,true,now())
    on conflict (aluno_id,tarefa_id) do update set feita=true,feita_em=now()
    where m.feita is not true;
  end if;
  return new;
end $$;
revoke all on function curso_interno.executar_tcc_aprovado() from public, anon, authenticated;
create trigger curso_tcc_aprovado_executar after insert or update of status,aluno_id,tarefa_id
on public.curso_submissoes for each row when (new.status='aprovado')
execute function curso_interno.executar_tcc_aprovado();

-- Impede que uma aba antiga desfaça a marca após a aprovação.
create function curso_interno.preservar_execucao_tcc() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.curso_submissoes s join public.curso_tarefas t on t.id=s.tarefa_id
    where s.tarefa_id=new.tarefa_id and s.aluno_id=new.aluno_id and s.status='aprovado'
    and t.so_exame and t.tipo_entrega='documento' and t.titulo ~* '^TCC') then
    if tg_op='UPDATE' then return old; end if;
    new.feita:=true;
    new.feita_em:=now();
  end if;
  return new;
end $$;
revoke all on function curso_interno.preservar_execucao_tcc() from public, anon, authenticated;
create trigger curso_tcc_preservar_execucao before insert or update of feita
on public.curso_tarefa_marcas for each row when (new.feita is not true)
execute function curso_interno.preservar_execucao_tcc();

-- Teste transitório sem editar submissões ou disparar notificações.
do $test$
declare aluno uuid; tarefa uuid;
begin
  select s.aluno_id,s.tarefa_id into aluno,tarefa from public.curso_submissoes s
  join public.curso_tarefas t on t.id=s.tarefa_id
  where s.status='aprovado' and t.so_exame and t.tipo_entrega='documento' and t.titulo ~* '^TCC'
  and not exists (select from public.curso_tarefa_marcas m where m.aluno_id=s.aluno_id and m.tarefa_id=s.tarefa_id)
  limit 1;
  if aluno is not null then
    create temporary table teste_aprovacao_tcc(aluno_id uuid,tarefa_id uuid,status text) on commit drop;
    create trigger teste_exec after insert or update of status on teste_aprovacao_tcc
    for each row when (new.status='aprovado') execute function curso_interno.executar_tcc_aprovado();
    insert into teste_aprovacao_tcc values(aluno,tarefa,'pendente');
    if exists(select from public.curso_tarefa_marcas where aluno_id=aluno and tarefa_id=tarefa) then raise exception 'marcação antecipada'; end if;
    update teste_aprovacao_tcc set status='aprovado';
    update teste_aprovacao_tcc set status='aprovado';
    update public.curso_tarefa_marcas set feita=false where aluno_id=aluno and tarefa_id=tarefa;
    if (select count(*) from public.curso_tarefa_marcas where aluno_id=aluno and tarefa_id=tarefa and feita)<>1 then raise exception 'falha no teste de aprovação'; end if;
  end if;
end $test$;

insert into public.curso_tarefa_marcas as m (aluno_id,tarefa_id,feita,feita_em)
select s.aluno_id,s.tarefa_id,true,now() from public.curso_submissoes s
join public.curso_tarefas t on t.id=s.tarefa_id
where s.status='aprovado' and t.so_exame and t.tipo_entrega='documento' and t.titulo ~* '^TCC'
on conflict (aluno_id,tarefa_id) do update set feita=true,feita_em=now()
where m.feita is not true;

