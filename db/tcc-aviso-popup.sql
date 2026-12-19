begin;
create table curso_notificacoes_internas.tcc_popup_visto (
  aluno_id uuid primary key,
  visto_em timestamptz not null default statement_timestamp()
);
alter table curso_notificacoes_internas.tcc_popup_visto enable row level security;
revoke all on table curso_notificacoes_internas.tcc_popup_visto from public, anon, authenticated;

-- A identidade vem da sessão; nenhum identificador de atleta é aceito do cliente.
create function public.curso_exibir_aviso_tcc()
returns boolean language plpgsql security definer set search_path = '' as $$
declare v_aluno uuid := auth.uid();
begin
  if v_aluno is null or not exists (
    select 1 from public.curso_submissoes s
    join public.curso_tarefas t on t.id=s.tarefa_id
    join public.curso_perfis p on p.id=s.aluno_id
    where s.aluno_id=v_aluno and p.ativo and t.so_exame and t.publicado
      and t.titulo ilike 'TCC%' and s.nota is not null
      and exists (select 1 from storage.objects o
                   where o.bucket_id='curso-trabalhos' and o.name=s.parecer_pdf_path)
  ) then return false; end if;
  insert into curso_notificacoes_internas.tcc_popup_visto (aluno_id)
  values (v_aluno) on conflict do nothing;
  return found;
end;
$$;
revoke all on function public.curso_exibir_aviso_tcc() from public, anon, authenticated;
grant execute on function public.curso_exibir_aviso_tcc() to authenticated;
notify pgrst, 'reload schema';
commit;