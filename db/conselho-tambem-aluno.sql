-- Curso FIKARJ — Conselho de mestres também é aluno (aplicado em 29/11/2026)
-- Antes, "conselho" era um papel (role) e substituía o de aluno: o membro do
-- conselho não via as próprias aulas, não aparecia nas listas de alunos e as
-- notas automáticas não o reconheciam. Agora o conselho é uma credencial a mais
-- (coluna conselho) e o papel volta a ser "aluno", sem perder o canal de
-- sugestões de tema nem o acesso de presidente ("Meus Alunos").

alter table public.curso_perfis add column if not exists conselho boolean not null default false;

-- Só o admin altera papel e credenciais (inclui a nova coluna conselho).
create or replace function public.curso_perfis_protect_role()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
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
  end if;
  return new;
end;
$function$;

-- Migração dos membros existentes (a trigger acima bloquearia a troca de papel fora de uma sessão de admin).
alter table public.curso_perfis disable trigger trg_curso_perfis_protect_role;
update public.curso_perfis set role = 'aluno', conselho = true where role = 'conselho';
alter table public.curso_perfis enable trigger trg_curso_perfis_protect_role;

alter policy curso_sugestoes_tema_insert on public.curso_sugestoes_tema
  with check (
    autor_id = auth.uid()
    and exists (
      select 1 from public.curso_perfis p
       where p.id = auth.uid() and p.ativo = true and (p.conselho = true or p.role = 'conselho')
    )
  );
