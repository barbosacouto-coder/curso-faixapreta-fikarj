-- Curso FIKARJ — Presidentes de associação com acesso duplo (29/11/2026)
-- O presidente continua ALUNO (ou conselho) no curso e ganha também a visão
-- somente leitura de professor sobre os alunos da própria associação.
-- A lista de presidentes vem de public.presidentes_associacao, a mesma da aba
-- "Presidentes" do Portal FIKARJ: trocou o presidente lá, o curso acompanha.
-- Só leitura de presidentes_associacao; nenhuma tabela do Portal é alterada.

-- 1) Sigla da associação que o usuário logado preside (null se não for presidente).
create or replace function public.curso_presidente_sigla()
returns text
language sql
stable security definer
set search_path to 'public'
as $$
  select pa.sigla
    from public.curso_perfis eu
    join public.presidentes_associacao pa on pa.registro = eu.registro_fikarj
   where eu.id = auth.uid()
     and eu.ativo = true
     and eu.registro_fikarj is not null
   limit 1;
$$;

-- 2) Professor de um aluno: papel "professor" (como antes) OU presidente da
--    associação do aluno, pela lista oficial de presidentes.
create or replace function public.curso_is_professor_de(p_aluno_id uuid)
returns boolean
language sql
stable security definer
set search_path to 'public'
as $$
  select exists (
    select 1
    from public.curso_perfis prof
    join public.curso_perfis aluno on aluno.id = p_aluno_id
    where prof.id = auth.uid()
      and prof.ativo = true
      and aluno.role = 'aluno'
      and aluno.associacao is not null
      and (
        (prof.role = 'professor' and aluno.associacao = prof.associacao)
        or exists (
          select 1 from public.presidentes_associacao pa
           where pa.registro = prof.registro_fikarj
             and pa.sigla = aluno.associacao
        )
      )
  );
$$;

revoke all on function public.curso_presidente_sigla() from public, anon;
grant execute on function public.curso_presidente_sigla() to authenticated;
