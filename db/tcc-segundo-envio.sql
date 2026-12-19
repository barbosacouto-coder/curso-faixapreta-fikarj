begin;

-- Uma versão complementar por entrega. O primeiro arquivo e a nota ficam intactos.
create table public.curso_tcc_segundos_envios (
  submissao_id uuid primary key references public.curso_submissoes(id) on delete restrict,
  arquivo_path text not null unique,
  enviado_em timestamptz not null default statement_timestamp()
);
alter table public.curso_tcc_segundos_envios enable row level security;
revoke all on public.curso_tcc_segundos_envios from public, anon, authenticated;
grant select on public.curso_tcc_segundos_envios to authenticated;
grant insert (submissao_id, arquivo_path) on public.curso_tcc_segundos_envios to authenticated;

-- Herda a visibilidade da entrega original: aluno e equipe já autorizada.
create policy curso_tcc_segundo_ler on public.curso_tcc_segundos_envios
  for select to authenticated using (
    exists (select 1 from public.curso_submissoes s where s.id = submissao_id)
  );

create policy curso_tcc_segundo_enviar on public.curso_tcc_segundos_envios
  for insert to authenticated with check (
    exists (
      select 1 from public.curso_submissoes s
      join public.curso_tarefas t on t.id = s.tarefa_id
      join public.curso_perfis p on p.id = s.aluno_id
      where s.id = submissao_id and s.aluno_id = (select auth.uid())
        and p.ativo and t.publicado and t.so_exame and t.tipo_entrega = 'documento'
        and t.titulo ilike 'TCC%' and s.tipo_envio = 'arquivo' and s.arquivo_path is not null
        and curso_tcc_segundos_envios.arquivo_path ~ (
          s.aluno_id::text || '/tcc-segundo-' || s.id::text ||
          '-[0-9a-f-]{36}[.](pdf|doc|docx|jpg|jpeg|png)$')
        and split_part(curso_tcc_segundos_envios.arquivo_path, '/', 1) = s.aluno_id::text
    )
    and exists (
      select 1 from storage.objects o
      where o.bucket_id = 'curso-trabalhos' and o.name = arquivo_path
        and o.owner_id = (select auth.uid())::text
    )
  );
notify pgrst, 'reload schema';
commit;
