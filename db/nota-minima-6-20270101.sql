-- Academia FIKARJ — padrão de aprovação 6,0 (01/01/2027).
-- A configuração atual foi aplicada e conferida no banco. Este arquivo preserva a mudança.
begin;
update public.curso_avaliacoes a
set nota_minima_aprovacao = 6
where a.publicado and a.nota_maxima = 10 and a.nota_minima_aprovacao = 7
  and exists (
    select 1 from public.curso_modulos m join public.curso_cursos c on c.id = m.curso_id
    where m.id = a.modulo_id and c.slug in ('faixas-pretas','arbitragem-2027')
  );
update public.curso_recuperacoes r
set limite_elegibilidade = 6
where r.limite_elegibilidade = 7 and exists (
    select 1 from public.curso_avaliacoes a
    join public.curso_modulos m on m.id = a.modulo_id
    join public.curso_cursos c on c.id = m.curso_id
    where a.id = r.avaliacao_id and c.slug in ('faixas-pretas','arbitragem-2027')
      and a.publicado and a.nota_maxima = 10 and a.nota_minima_aprovacao = 6
);
alter table public.curso_avaliacoes alter column nota_minima_aprovacao set default 6;
alter table public.curso_recuperacoes alter column limite_elegibilidade set default 6;
commit;
