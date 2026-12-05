-- Recuperação da avaliação de Primeiros Socorros (estrutura e RLS; as questões ficam só no banco)
-- Aplicado no projeto Supabase jhvbpssigakvhjfjqazc (migração "curso_recuperacao_primeiros_socorros").
-- Nenhuma tabela existente é alterada. Escrita nas tentativas só pelas funções security definer.

create table if not exists public.curso_recuperacoes (
  id uuid primary key default gen_random_uuid(),
  avaliacao_id uuid not null unique references public.curso_avaliacoes(id) on delete cascade,
  titulo text not null,
  pontos_totais int not null,
  max_tentativas int not null default 2,
  limite_elegibilidade numeric not null default 7,   -- só quem tem nota abaixo disto pode recuperar
  ativa boolean not null default false
);
alter table public.curso_recuperacoes enable row level security;
create policy curso_recuperacoes_admin on public.curso_recuperacoes for all
  using (public.curso_is_admin()) with check (public.curso_is_admin());

create table if not exists public.curso_recuperacao_questoes (
  id uuid primary key default gen_random_uuid(),
  recuperacao_id uuid not null references public.curso_recuperacoes(id) on delete cascade,
  ordem int not null,
  enunciado text not null,
  opcoes jsonb not null,
  correta int not null,           -- índice (0 = primeira opção)
  unique (recuperacao_id, ordem)
);
alter table public.curso_recuperacao_questoes enable row level security;
create policy curso_recuperacao_questoes_admin on public.curso_recuperacao_questoes for all
  using (public.curso_is_admin()) with check (public.curso_is_admin());

create table if not exists public.curso_recuperacao_tentativas (
  id uuid primary key default gen_random_uuid(),
  recuperacao_id uuid not null references public.curso_recuperacoes(id) on delete cascade,
  aluno_id uuid not null references public.curso_perfis(id) on delete cascade,
  numero int not null,
  respostas jsonb not null,
  acertos int not null,
  pontos numeric not null,
  nota numeric not null,
  enviado_em timestamptz not null default now(),
  unique (recuperacao_id, aluno_id, numero)
);
alter table public.curso_recuperacao_tentativas enable row level security;
-- somente leitura: o próprio aluno, o admin e o professor do aluno
create policy curso_recuperacao_tentativas_select on public.curso_recuperacao_tentativas for select
  using (aluno_id = auth.uid() or public.curso_is_admin() or public.curso_is_professor_de(aluno_id));
