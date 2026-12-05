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
drop policy if exists curso_recuperacoes_admin on public.curso_recuperacoes;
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
drop policy if exists curso_recuperacao_questoes_admin on public.curso_recuperacao_questoes;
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
-- nota que o aluno tinha antes da recuperação (guardada para o histórico)
alter table public.curso_recuperacao_tentativas add column if not exists nota_original numeric;
alter table public.curso_recuperacao_tentativas enable row level security;
-- somente leitura: o próprio aluno e o admin (professor não lê as respostas brutas)
drop policy if exists curso_recuperacao_tentativas_select on public.curso_recuperacao_tentativas;
create policy curso_recuperacao_tentativas_select on public.curso_recuperacao_tentativas for select
  using (aluno_id = auth.uid() or public.curso_is_admin());

-- Escrita direta nas três tabelas bloqueada para anon/authenticated (só as funções
-- security definer escrevem, rodando como dono). Leitura continua regida pela RLS.
revoke all on public.curso_recuperacoes, public.curso_recuperacao_questoes,
  public.curso_recuperacao_tentativas from anon;
revoke insert, update, delete, truncate on public.curso_recuperacoes, public.curso_recuperacao_questoes,
  public.curso_recuperacao_tentativas from authenticated;

-- ============================================================================
-- Funções de acesso e correção (migração "curso_recuperacao_funcoes")
-- Recusas: mensagem em português para o aluno; o código do motivo vai em DETAIL
-- ('indisponivel' | 'sem_acesso' | 'sem_nota' | 'nota_suficiente' |
--  'tentativas_esgotadas' | 'respostas_invalidas').
-- Nenhuma função devolve o gabarito (coluna correta) nem escreve em curso_notas.
-- ============================================================================

-- Regra única de elegibilidade. Devolve null se o aluno pode fazer; senão o motivo.
-- Ordem: indisponivel, sem_acesso, sem_nota, nota_suficiente, tentativas_esgotadas.
-- Não é liberada para authenticated (só usada pelas outras funções).
create or replace function public.curso_recuperacao_checar(p_recuperacao uuid, p_aluno uuid)
 returns text
 language plpgsql security definer set search_path = public
as $function$
declare
  r public.curso_recuperacoes%rowtype;
  v_nota numeric;
  v_feitas int;
begin
  select * into r from public.curso_recuperacoes where id = p_recuperacao;
  if r.id is null or not r.ativa then return 'indisponivel'; end if;
  if p_aluno is null or not exists (select 1 from public.curso_perfis p where p.id = p_aluno and p.ativo) then
    return 'sem_acesso';
  end if;
  select n.nota into v_nota from public.curso_notas n where n.avaliacao_id = r.avaliacao_id and n.aluno_id = p_aluno;
  if v_nota is null then return 'sem_nota'; end if;
  if v_nota >= r.limite_elegibilidade then return 'nota_suficiente'; end if;
  select count(*) into v_feitas from public.curso_recuperacao_tentativas t
   where t.recuperacao_id = r.id and t.aluno_id = p_aluno;
  if v_feitas >= r.max_tentativas then return 'tentativas_esgotadas'; end if;
  return null;
end $function$;
revoke all on function public.curso_recuperacao_checar(uuid, uuid) from public, anon, authenticated;

-- Texto em português para cada motivo de recusa (uso interno, não liberada para authenticated).
create or replace function public.curso_recuperacao_motivo_texto(p_motivo text)
 returns text
 language sql immutable set search_path = public
as $function$
  select case p_motivo
    when 'indisponivel' then 'Esta recuperação não está disponível no momento.'
    when 'sem_acesso' then 'Acesso negado. Entre novamente no portal.'
    when 'sem_nota' then 'Você ainda não tem nota na avaliação original, por isso não pode fazer a recuperação.'
    when 'nota_suficiente' then 'Sua nota na avaliação original já atingiu o mínimo; a recuperação não se aplica a você.'
    when 'tentativas_esgotadas' then 'Você já usou todas as tentativas desta recuperação.'
    else 'Recuperação não disponível.'
  end
$function$;
revoke all on function public.curso_recuperacao_motivo_texto(text) from public, anon, authenticated;

-- Recuperações que o aluno logado pode fazer agora.
create or replace function public.curso_recuperacoes_disponiveis()
 returns table(recuperacao_id uuid, titulo text, nota_original numeric, tentativa_atual int, max_tentativas int)
 language plpgsql security definer set search_path = public
as $function$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then return; end if;
  return query
    select r.id, r.titulo, n.nota,
           (select count(*)::int + 1 from public.curso_recuperacao_tentativas t
             where t.recuperacao_id = r.id and t.aluno_id = v_uid),
           r.max_tentativas
      from public.curso_recuperacoes r
      join public.curso_notas n on n.avaliacao_id = r.avaliacao_id and n.aluno_id = v_uid
     where public.curso_recuperacao_checar(r.id, v_uid) is null
     order by r.titulo;
end $function$;
revoke all on function public.curso_recuperacoes_disponiveis() from public, anon;
grant execute on function public.curso_recuperacoes_disponiveis() to authenticated;

-- Questões para o aluno responder (sem o gabarito).
create or replace function public.curso_recuperacao_questoes(p_recuperacao uuid)
 returns table(ordem int, enunciado text, opcoes jsonb)
 language plpgsql security definer set search_path = public
as $function$
declare v_motivo text;
begin
  v_motivo := public.curso_recuperacao_checar(p_recuperacao, auth.uid());
  if v_motivo is not null then
    raise exception '%', public.curso_recuperacao_motivo_texto(v_motivo) using detail = v_motivo;
  end if;
  return query
    select q.ordem, q.enunciado, q.opcoes
      from public.curso_recuperacao_questoes q
     where q.recuperacao_id = p_recuperacao
     order by q.ordem;
end $function$;
revoke all on function public.curso_recuperacao_questoes(uuid) from public, anon;
grant execute on function public.curso_recuperacao_questoes(uuid) to authenticated;

-- Envio de uma tentativa: corrige no servidor e grava. p_respostas[i] = índice (0 a 3) da opção
-- escolhida na questão de ordem i. Nunca escreve em curso_notas.
create or replace function public.curso_enviar_recuperacao(p_recuperacao uuid, p_respostas int[])
 returns table(acertos int, total int, numero int, nota numeric, melhor_nota numeric, tentativas_restantes int)
 language plpgsql security definer set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_motivo text;
  r public.curso_recuperacoes%rowtype;
  v_nota_max numeric;
  v_gab int[];
  v_total int;
  v_acertos int;
  v_num int;
  v_nota numeric;
  v_melhor numeric;
  v_original numeric;
begin
  if v_uid is null then
    raise exception '%', public.curso_recuperacao_motivo_texto('sem_acesso') using detail = 'sem_acesso';
  end if;

  -- um envio por vez para o mesmo aluno e a mesma recuperação; checagem refeita dentro do bloqueio
  perform pg_advisory_xact_lock(hashtextextended(v_uid::text || p_recuperacao::text, 0));
  v_motivo := public.curso_recuperacao_checar(p_recuperacao, v_uid);
  if v_motivo is not null then
    raise exception '%', public.curso_recuperacao_motivo_texto(v_motivo) using detail = v_motivo;
  end if;

  select * into r from public.curso_recuperacoes where id = p_recuperacao;
  select a.nota_maxima into v_nota_max from public.curso_avaliacoes a where a.id = r.avaliacao_id;
  select array_agg(q.correta order by q.ordem) into v_gab
    from public.curso_recuperacao_questoes q where q.recuperacao_id = r.id;
  v_total := coalesce(array_length(v_gab, 1), 0);
  if v_total = 0 or coalesce(r.pontos_totais, 0) <= 0 or v_nota_max is null then
    raise exception 'Recuperação mal configurada. Avise a FIKARJ.' using detail = 'indisponivel';
  end if;

  -- validação antes de consumir tentativa
  if p_respostas is null or array_ndims(p_respostas) is distinct from 1
     or cardinality(p_respostas) <> v_total then
    raise exception 'Responda todas as % questões antes de enviar.', v_total using detail = 'respostas_invalidas';
  end if;
  if exists (select 1 from unnest(p_respostas) as x(v) where x.v is null or x.v < 0 or x.v > 3) then
    raise exception 'Há resposta em branco ou inválida. Responda todas as % questões antes de enviar.', v_total
      using detail = 'respostas_invalidas';
  end if;

  select count(*)::int into v_acertos
    from unnest(p_respostas) with ordinality as resp(v, i)
    join unnest(v_gab) with ordinality as gab(v, i) on gab.i = resp.i
   where resp.v = gab.v;

  select count(*)::int + 1 into v_num from public.curso_recuperacao_tentativas t
   where t.recuperacao_id = r.id and t.aluno_id = v_uid;
  v_nota := round(v_acertos * v_nota_max / r.pontos_totais, 2);

  -- nota original = a de antes da 1ª tentativa (nas seguintes, copiada da 1ª)
  select t.nota_original into v_original from public.curso_recuperacao_tentativas t
   where t.recuperacao_id = r.id and t.aluno_id = v_uid and t.numero = 1;
  if v_original is null then
    select n.nota into v_original from public.curso_notas n
     where n.avaliacao_id = r.avaliacao_id and n.aluno_id = v_uid;
  end if;

  insert into public.curso_recuperacao_tentativas (recuperacao_id, aluno_id, numero, respostas, acertos, pontos, nota, nota_original)
  values (r.id, v_uid, v_num, to_jsonb(p_respostas), v_acertos, v_acertos, v_nota, v_original);

  select max(t.nota) into v_melhor from public.curso_recuperacao_tentativas t
   where t.recuperacao_id = r.id and t.aluno_id = v_uid;

  -- nota final (decisão do presidente, 05/12/2026): a maior entre a original e a da
  -- recuperação, sem teto, aplicada na hora do envio. Nunca diminui a nota.
  update public.curso_notas n
     set nota = v_nota,
         observacoes = 'Nota da recuperação (tentativa ' || v_num || '); nota original '
                       || to_char(v_original, 'FM990.00'),
         lancado_em = now()
   where n.avaliacao_id = r.avaliacao_id and n.aluno_id = v_uid and v_nota > n.nota;

  return query select v_acertos, v_total, v_num, v_nota, v_melhor, greatest(r.max_tentativas - v_num, 0);
end $function$;
revoke all on function public.curso_enviar_recuperacao(uuid, int[]) from public, anon;
grant execute on function public.curso_enviar_recuperacao(uuid, int[]) to authenticated;

-- ============================================================================
-- Histórico do próprio aluno (migração "curso_minhas_recuperacoes")
-- O aluno não lê curso_recuperacoes (só admin) e as tentativas não têm avaliacao_id;
-- esta função devolve só as tentativas DELE, já ligadas à avaliação original, para o
-- painel mostrar o histórico ao lado da nota. Nunca devolve o gabarito.
-- ============================================================================
create or replace function public.curso_minhas_recuperacoes()
 returns table(recuperacao_id uuid, avaliacao_id uuid, titulo text, numero int,
               acertos int, nota numeric, enviado_em timestamptz)
 language plpgsql
 stable
 security definer
 set search_path = public
as $$
begin
  return query
    select r.id, r.avaliacao_id, r.titulo, t.numero, t.acertos, t.nota, t.enviado_em
      from public.curso_recuperacao_tentativas t
      join public.curso_recuperacoes r on r.id = t.recuperacao_id
     where t.aluno_id = auth.uid()
     order by t.enviado_em, t.numero;
end;
$$;
revoke all on function public.curso_minhas_recuperacoes() from public, anon;
grant execute on function public.curso_minhas_recuperacoes() to authenticated;
