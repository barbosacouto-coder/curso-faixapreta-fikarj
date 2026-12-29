-- Academia FIKARJ, etapa 2 (2026-12-29): quem cadastra aluno passa a matricular explicitamente.
-- Publicar antes as funções curso-importar-alunos e curso-criar-aluno.
-- Desfazer: recriar curso_matricular_faixas() e o gatilho de db/academia-etapa1-cursos.sql.
drop trigger curso_perfis_matricular on public.curso_perfis;
drop function public.curso_matricular_faixas();
