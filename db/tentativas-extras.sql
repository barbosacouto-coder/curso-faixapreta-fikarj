-- Tentativas extras para quem tirou nota abaixo de 6 (decidido em 04/12/2026)
-- Avaliações: 2 tentativas normais + 2 extras (total 4) enquanto a nota vigente do aluno for < 6.
-- Tarefas: tarefa reprovada com nota < 6 pode ser reenviada até 2 vezes (curso_reenviar_tarefa).

alter table public.curso_submissoes
  add column if not exists reenvios_extras int not null default 0;

create or replace function public.curso_registrar_tentativa(p_avaliacao uuid, p_aluno uuid, p_pontos numeric, p_response_id text)
 returns table(numero integer, nota numeric, contada boolean, nota_vigente numeric, duplicada boolean)
 language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_av public.curso_avaliacoes%rowtype;
  v_num int; v_cont int; v_nota numeric; v_contada boolean; v_vigente numeric; v_existente public.curso_tentativas%rowtype;
begin
  select * into v_av from public.curso_avaliacoes where id = p_avaliacao;
  if v_av.id is null or coalesce(v_av.pontos_totais, 0) <= 0 then
    raise exception 'avaliação inválida ou sem pontos_totais';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_aluno::text || p_avaliacao::text, 0));

  if p_response_id is not null then
    select * into v_existente from public.curso_tentativas where form_response_id = p_response_id;
    if found then
      select n.nota into v_vigente from public.curso_notas n where n.avaliacao_id = p_avaliacao and n.aluno_id = p_aluno;
      return query select v_existente.numero, v_existente.nota, v_existente.contada, v_vigente, true;
      return;
    end if;
  end if;

  select count(*) + 1, count(*) filter (where t.contada)
    into v_num, v_cont
    from public.curso_tentativas t where t.avaliacao_id = p_avaliacao and t.aluno_id = p_aluno;
  select n.nota into v_vigente from public.curso_notas n where n.avaliacao_id = p_avaliacao and n.aluno_id = p_aluno;
  v_nota := round(p_pontos * v_av.nota_maxima / v_av.pontos_totais, 2);
  -- 2 tentativas normais; até 4 se a nota vigente estiver abaixo de 6
  v_contada := v_cont < 2 or (v_cont < 4 and coalesce(v_vigente, 0) < 6);

  insert into public.curso_tentativas (avaliacao_id, aluno_id, numero, pontos, nota, contada, form_response_id)
  values (p_avaliacao, p_aluno, v_num, p_pontos, v_nota, v_contada, p_response_id);

  if v_contada then
    insert into public.curso_notas (avaliacao_id, aluno_id, nota, observacoes)
    values (p_avaliacao, p_aluno, v_nota, 'Lançada automaticamente (tentativa ' || v_num || ')')
    on conflict (avaliacao_id, aluno_id) do update
      set nota = greatest(public.curso_notas.nota, excluded.nota),
          observacoes = case when excluded.nota > public.curso_notas.nota
                             then 'Lançada automaticamente (tentativa ' || v_num || ')'
                             else public.curso_notas.observacoes end,
          lancado_em = case when excluded.nota > public.curso_notas.nota then now() else public.curso_notas.lancado_em end;
  end if;

  select n.nota into v_vigente from public.curso_notas n where n.avaliacao_id = p_avaliacao and n.aluno_id = p_aluno;
  return query select v_num, v_nota, v_contada, v_vigente, false;
end $function$;

-- Reenvio extra de tarefa reprovada com nota < 6 (máx. 2). O aluno não consegue alterar nota/status direto (RLS).
create or replace function public.curso_reenviar_tarefa(p_tarefa uuid, p_tipo text, p_arquivo_path text, p_link_url text)
 returns int
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_uid uuid := auth.uid(); s public.curso_submissoes%rowtype;
begin
  if not exists (select 1 from public.curso_perfis p where p.id = v_uid and p.ativo) then raise exception 'acesso negado'; end if;
  if p_tipo not in ('arquivo','link') then raise exception 'tipo de envio inválido'; end if;
  select * into s from public.curso_submissoes where tarefa_id = p_tarefa and aluno_id = v_uid for update;
  if s.id is null or s.status <> 'reprovado' or s.nota is null or s.nota >= 6 or s.reenvios_extras >= 2 then
    raise exception 'reenvio não disponível para esta tarefa';
  end if;
  update public.curso_submissoes
     set status = 'pendente', nota = null, avaliado_em = null, enviado_em = now(),
         tipo_envio = p_tipo,
         arquivo_path = case when p_tipo = 'arquivo' then p_arquivo_path else null end,
         link_url = case when p_tipo = 'link' then p_link_url else null end,
         reenvios_extras = s.reenvios_extras + 1
   where id = s.id;
  return s.reenvios_extras + 1;
end $function$;
revoke all on function public.curso_reenviar_tarefa(uuid,text,text,text) from public, anon;
grant execute on function public.curso_reenviar_tarefa(uuid,text,text,text) to authenticated;
