-- Parecer da FIKARJ em PDF + nota do trabalho com 2 casas decimais
-- Aplicado em 02/12/2026 no projeto fikarj-carteirinhas.

-- 1) Coluna que guarda o caminho do PDF do parecer (arquivo fica no bucket curso-trabalhos,
--    dentro da pasta do aluno: <aluno_id>/parecer-<tarefa_id>-<data>.pdf)
alter table public.curso_submissoes
  add column if not exists parecer_pdf_path text;

-- 2) Trigger: arredonda a nota para 2 casas e impede que quem não é admin
--    escreva/altere o caminho do parecer (o aluno consegue atualizar a própria
--    submissão enquanto está pendente/revisar, então sem isso poderia forjar um parecer).
create or replace function public.curso_submissoes_protege_parecer()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.nota is not null then
    new.nota := round(new.nota, 2);
  end if;

  if not public.curso_is_admin() then
    if tg_op = 'INSERT' then
      new.parecer_pdf_path := null;
    else
      new.parecer_pdf_path := old.parecer_pdf_path;
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists curso_submissoes_protege_parecer on public.curso_submissoes;
create trigger curso_submissoes_protege_parecer
  before insert or update on public.curso_submissoes
  for each row execute function public.curso_submissoes_protege_parecer();

-- 3) Professor (e presidente com visão de professor) pode abrir o PDF do parecer
--    dos alunos que já consegue ver. O aluno já lê a própria pasta e o admin lê tudo
--    pelas policies existentes. A subconsulta respeita a RLS de curso_submissoes,
--    então só aparece o parecer das submissões que a pessoa já enxerga.
drop policy if exists curso_trabalhos_parecer_leitura on storage.objects;
create policy curso_trabalhos_parecer_leitura on storage.objects
  for select
  using (
    bucket_id = 'curso-trabalhos'
    and exists (
      select 1 from public.curso_submissoes s
      where s.parecer_pdf_path = storage.objects.name
    )
  );
