create or replace function public.curso_identificacao_diploma(p_aluno_id uuid)
returns table(nome text, faixa text, fikarj text, cnkb text)
language sql stable security definer set search_path = ''
as $$
  select a.nome::text, a.graduacao::text,
         lpad(a.registro::text, greatest(5,length(a.registro::text)), '0'),
         case when a.graduacao ~* '^(FAIXA +)?(PRETA|CORAL|VERMELHA E BRANCA|BRANCA E VERMELHA|VERMELHA +([89]|10)[º° ]*DAN)( |$)'
              and a.cnkb ~* '^[ ]*(N[º°.]?[ ]*)?[0-9]+[ ]*$'
              and a.cnkb ~ '[1-9]'
              then regexp_replace(a.cnkb,'[^0-9]','','g') end
    from public.curso_perfis c join public.atletas a
      on a.registro::text=ltrim(btrim(c.registro_fikarj::text),'0')
     and length(regexp_replace(c.cpf,'[^0-9]','','g'))=11
     and regexp_replace(c.cpf,'[^0-9]','','g')=regexp_replace(a.cpf,'[^0-9]','','g')
   where c.id=p_aluno_id and auth.uid() is not null
     and (c.id=auth.uid() or public.curso_is_admin())
$$;
revoke all on function public.curso_identificacao_diploma(uuid) from public,anon;
grant execute on function public.curso_identificacao_diploma(uuid) to authenticated;
