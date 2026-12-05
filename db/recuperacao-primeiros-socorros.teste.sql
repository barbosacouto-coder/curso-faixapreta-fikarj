-- Teste das funções da recuperação (inclui a nota final: maior entre original e recuperação) de Primeiros Socorros — TUDO É DESFEITO NO FINAL.
-- Rodar como um único comando (execute_sql / SQL Editor). O bloco termina SEMPRE com
-- raise exception 'RESULTADO: ...', o que desfaz a transação inteira: perfis de teste,
-- usuários de teste, notas de teste, tentativas e a ativação da recuperação.
-- Não contém gabarito: as respostas certas são lidas do próprio banco.
-- Perfis de teste: A nota 5,20 | B nota 7,00 | C sem nota | D nota 6,99 | E admin sem nota |
-- P professor da mesma associação (de teste) de A.
do $teste$
declare
  v_rec uuid; v_av uuid;
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  d uuid := gen_random_uuid(); e uuid := gen_random_uuid(); x uuid := gen_random_uuid();
  pr uuid := gen_random_uuid();
  v_gab int[]; v_errado int[]; v_parcial int[]; v_24 int[]; v_com4 int[]; v_comnull int[];
  v_n int := 0; v_f text := '';
  v_det text; v_cnt int; v_num numeric; v_txt text;
  res record;
begin
  -- ---------- preparação ----------
  select count(*) into v_cnt from public.curso_recuperacoes;
  if v_cnt <> 1 then raise exception 'RESULTADO: FALHA preparação — esperava 1 recuperação, há %', v_cnt; end if;
  select r.id, r.avaliacao_id into v_rec, v_av from public.curso_recuperacoes r;

  select array_agg(q.correta order by q.ordem) into v_gab
    from public.curso_recuperacao_questoes q where q.recuperacao_id = v_rec;
  select array_agg((g + 1) % 4) into v_errado from unnest(v_gab) g;               -- 0 acertos
  select array_agg(case when i <= 13 then g else (g + 1) % 4 end order by i)       -- 13 acertos
    into v_parcial from unnest(v_gab) with ordinality as t(g, i);
  v_24 := v_gab[1:24];
  v_com4 := v_gab; v_com4[5] := 4;
  v_comnull := v_gab; v_comnull[7] := null;

  insert into auth.users (id, email, aud, role)
  select u, 'recup-teste-' || u || '@teste.invalid', 'authenticated', 'authenticated'
    from unnest(array[a, b, c, d, e, pr]) u;
  -- A e P na mesma associação de teste (P é professor de A)
  insert into public.curso_perfis (id, nome_completo, role, ativo, associacao) values
    (a, 'TESTE RECUPERACAO A', 'aluno', true, 'TESTE-RECUP-' || a),
    (b, 'TESTE RECUPERACAO B', 'aluno', true, null),
    (c, 'TESTE RECUPERACAO C', 'aluno', true, null),
    (d, 'TESTE RECUPERACAO D', 'aluno', true, null),
    (e, 'TESTE RECUPERACAO E', 'admin', true, null),
    (pr, 'TESTE RECUPERACAO P', 'professor', true, 'TESTE-RECUP-' || a);
  insert into public.curso_notas (avaliacao_id, aluno_id, nota, observacoes) values
    (v_av, a, 5.20, 'teste'), (v_av, b, 7.00, 'teste'), (v_av, d, 6.99, 'teste');
  update public.curso_recuperacoes set ativa = true where id = v_rec;   -- só dentro desta transação

  -- ---------- A (5,20): disponível ----------
  perform set_config('request.jwt.claim.sub', a::text, true);
  select count(*) into v_cnt from public.curso_recuperacoes_disponiveis();
  v_n := v_n + 1; if v_cnt <> 1 then v_f := v_f || E'\nFALHA A disponiveis: ' || v_cnt || ' linhas'; end if;
  select * into res from public.curso_recuperacoes_disponiveis();
  v_n := v_n + 1; if res.recuperacao_id is distinct from v_rec or res.nota_original is distinct from 5.20
                     or res.tentativa_atual is distinct from 1 or res.max_tentativas is distinct from 2 then
    v_f := v_f || E'\nFALHA A linha disponiveis: ' || row_to_json(res)::text; end if;

  select count(*), count(*) filter (where q.enunciado is not null and jsonb_array_length(q.opcoes) = 4)
    into v_cnt, v_num from public.curso_recuperacao_questoes(v_rec) q;
  v_n := v_n + 1; if v_cnt <> 25 or v_num <> 25 then v_f := v_f || E'\nFALHA A questoes: ' || v_cnt || '/' || v_num; end if;
  -- nenhuma função devolve a coluna correta
  select count(*) into v_cnt from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname in ('curso_recuperacoes_disponiveis','curso_recuperacao_questoes','curso_enviar_recuperacao','curso_recuperacao_checar')
     and 'correta' = any (coalesce(p.proargnames, '{}'));
  v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA alguma função expõe "correta"'; end if;

  -- envios inválidos não consomem tentativa
  foreach v_txt in array array['24', 'com4', 'comnull', 'nulo'] loop
    v_det := null;
    begin
      perform * from public.curso_enviar_recuperacao(v_rec,
        case v_txt when '24' then v_24 when 'com4' then v_com4 when 'comnull' then v_comnull else null end);
    exception when others then get stacked diagnostics v_det = pg_exception_detail;
    end;
    v_n := v_n + 1; if v_det is distinct from 'respostas_invalidas' then
      v_f := v_f || E'\nFALHA A envio inválido ' || v_txt || ': ' || coalesce(v_det, 'sem erro'); end if;
  end loop;
  select count(*) into v_cnt from public.curso_recuperacao_tentativas t where t.aluno_id = a;
  v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA envios inválidos gravaram ' || v_cnt || ' tentativa(s)'; end if;

  -- recuperação desativada: indisponivel
  update public.curso_recuperacoes set ativa = false where id = v_rec;
  v_n := v_n + 1; if public.curso_recuperacao_checar(v_rec, a) is distinct from 'indisponivel' then
    v_f := v_f || E'\nFALHA checar desativada: ' || coalesce(public.curso_recuperacao_checar(v_rec, a), 'null'); end if;
  v_n := v_n + 1; if public.curso_recuperacao_checar(v_rec, x) is distinct from 'indisponivel' then
    v_f := v_f || E'\nFALHA ordem indisponivel antes de sem_acesso'; end if;
  select count(*) into v_cnt from public.curso_recuperacoes_disponiveis();
  v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA desativada aparece em disponiveis'; end if;
  v_det := null;
  begin perform * from public.curso_recuperacao_questoes(v_rec);
  exception when others then get stacked diagnostics v_det = pg_exception_detail; end;
  v_n := v_n + 1; if v_det is distinct from 'indisponivel' then v_f := v_f || E'\nFALHA questoes desativada: ' || coalesce(v_det, 'sem erro'); end if;
  v_det := null;
  begin perform * from public.curso_enviar_recuperacao(v_rec, v_gab);
  exception when others then get stacked diagnostics v_det = pg_exception_detail; end;
  v_n := v_n + 1; if v_det is distinct from 'indisponivel' then v_f := v_f || E'\nFALHA envio desativada: ' || coalesce(v_det, 'sem erro'); end if;
  update public.curso_recuperacoes set ativa = true where id = v_rec;

  -- 1º envio: tudo certo
  select * into res from public.curso_enviar_recuperacao(v_rec, v_gab);
  v_n := v_n + 1; if res.acertos is distinct from 25 or res.total is distinct from 25 or res.numero is distinct from 1
                     or res.nota is distinct from 10.00 or res.melhor_nota is distinct from 10.00
                     or res.tentativas_restantes is distinct from 1 then
    v_f := v_f || E'\nFALHA A 1º envio: ' || row_to_json(res)::text; end if;
  -- nota final: recuperação 10,00 > original 5,20 → curso_notas passa a 10,00, original guardada
  select n.nota, n.observacoes into v_num, v_txt from public.curso_notas n where n.avaliacao_id = v_av and n.aluno_id = a;
  v_n := v_n + 1; if v_num is distinct from 10.00 or v_txt is distinct from 'Nota da recuperação (tentativa 1); nota original 5.20' then
    v_f := v_f || E'\nFALHA A nota final após 1º envio: ' || coalesce(v_num::text, 'null') || ' / ' || coalesce(v_txt, 'null'); end if;
  select t.nota_original into v_num from public.curso_recuperacao_tentativas t where t.aluno_id = a and t.numero = 1;
  v_n := v_n + 1; if v_num is distinct from 5.20 then v_f := v_f || E'\nFALHA A nota_original 1ª: ' || coalesce(v_num::text, 'null'); end if;
  -- com nota final 10,00 o aluno deixa de ser elegível
  v_n := v_n + 1; if public.curso_recuperacao_checar(v_rec, a) is distinct from 'nota_suficiente' then
    v_f := v_f || E'\nFALHA A ainda elegível com nota final 10,00'; end if;
  -- para seguir testando a 2ª tentativa, volta a nota a 5,20 (como se a 1ª tivesse ficado abaixo de 7)
  update public.curso_notas set nota = 5.20 where avaliacao_id = v_av and aluno_id = a;
  select * into res from public.curso_recuperacoes_disponiveis();
  v_n := v_n + 1; if res.tentativa_atual is distinct from 2 then v_f := v_f || E'\nFALHA A tentativa_atual após 1º envio: ' || coalesce(res.tentativa_atual::text, 'null'); end if;

  -- nota original sobe para 7,00 entre abrir e enviar: recusa, sem gravar tentativa
  update public.curso_notas set nota = 7.00 where avaliacao_id = v_av and aluno_id = a;
  v_det := null;
  begin perform * from public.curso_enviar_recuperacao(v_rec, v_gab);
  exception when others then get stacked diagnostics v_det = pg_exception_detail; end;
  v_n := v_n + 1; if v_det is distinct from 'nota_suficiente' then v_f := v_f || E'\nFALHA A nota subiu: ' || coalesce(v_det, 'sem erro'); end if;
  select count(*) into v_cnt from public.curso_recuperacao_tentativas t where t.aluno_id = a;
  v_n := v_n + 1; if v_cnt <> 1 then v_f := v_f || E'\nFALHA A nota subiu gravou tentativa (' || v_cnt || ')'; end if;
  update public.curso_notas set nota = 5.20 where avaliacao_id = v_av and aluno_id = a;

  -- 2º envio: tudo errado; vale a maior
  select * into res from public.curso_enviar_recuperacao(v_rec, v_errado);
  v_n := v_n + 1; if res.acertos is distinct from 0 or res.numero is distinct from 2 or res.nota is distinct from 0.00
                     or res.melhor_nota is distinct from 10.00 or res.tentativas_restantes is distinct from 0 then
    v_f := v_f || E'\nFALHA A 2º envio: ' || row_to_json(res)::text; end if;

  -- 3º envio: esgotadas
  v_det := null;
  begin perform * from public.curso_enviar_recuperacao(v_rec, v_gab);
  exception when others then get stacked diagnostics v_det = pg_exception_detail; end;
  v_n := v_n + 1; if v_det is distinct from 'tentativas_esgotadas' then v_f := v_f || E'\nFALHA A 3º envio: ' || coalesce(v_det, 'sem erro'); end if;
  v_det := null;
  begin perform * from public.curso_recuperacao_questoes(v_rec);
  exception when others then get stacked diagnostics v_det = pg_exception_detail; end;
  v_n := v_n + 1; if v_det is distinct from 'tentativas_esgotadas' then v_f := v_f || E'\nFALHA A questoes esgotadas: ' || coalesce(v_det, 'sem erro'); end if;
  select count(*) into v_cnt from public.curso_recuperacoes_disponiveis();
  v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA A esgotada aparece em disponiveis'; end if;
  select count(*) into v_cnt from public.curso_recuperacao_tentativas t where t.aluno_id = a;
  v_n := v_n + 1; if v_cnt <> 2 then v_f := v_f || E'\nFALHA A total de tentativas: ' || v_cnt; end if;

  -- 2ª tentativa com 0,00 não diminui a nota final; nota_original copiada da 1ª
  select n.nota into v_num from public.curso_notas n where n.avaliacao_id = v_av and n.aluno_id = a;
  v_n := v_n + 1; if v_num is distinct from 5.20 then
    v_f := v_f || E'\nFALHA nota de A diminuiu: ' || coalesce(v_num::text, 'null'); end if;
  select t.nota_original into v_num from public.curso_recuperacao_tentativas t where t.aluno_id = a and t.numero = 2;
  v_n := v_n + 1; if v_num is distinct from 5.20 then v_f := v_f || E'\nFALHA A nota_original 2ª: ' || coalesce(v_num::text, 'null'); end if;

  -- ---------- B (7,00), C (sem nota), E (admin sem nota): recusados ----------
  foreach v_txt in array array['B:nota_suficiente', 'C:sem_nota', 'E:sem_nota'] loop
    perform set_config('request.jwt.claim.sub',
      (case split_part(v_txt, ':', 1) when 'B' then b when 'C' then c else e end)::text, true);
    select count(*) into v_cnt from public.curso_recuperacoes_disponiveis();
    v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA ' || v_txt || ' aparece em disponiveis'; end if;
    v_det := null;
    begin perform * from public.curso_recuperacao_questoes(v_rec);
    exception when others then get stacked diagnostics v_det = pg_exception_detail; end;
    v_n := v_n + 1; if v_det is distinct from split_part(v_txt, ':', 2) then
      v_f := v_f || E'\nFALHA ' || v_txt || ' questoes: ' || coalesce(v_det, 'sem erro'); end if;
    v_det := null;
    begin perform * from public.curso_enviar_recuperacao(v_rec, v_gab);
    exception when others then get stacked diagnostics v_det = pg_exception_detail; end;
    v_n := v_n + 1; if v_det is distinct from split_part(v_txt, ':', 2) then
      v_f := v_f || E'\nFALHA ' || v_txt || ' envio: ' || coalesce(v_det, 'sem erro'); end if;
  end loop;
  select count(*) into v_cnt from public.curso_recuperacao_tentativas t where t.aluno_id in (b, c, e);
  v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA B/C/E gravaram tentativa'; end if;
  select count(*) into v_cnt from public.curso_notas n where n.aluno_id in (c, e);
  v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA criou nota para C/E'; end if;

  -- ---------- sem perfil: sem_acesso ----------
  v_n := v_n + 1; if public.curso_recuperacao_checar(v_rec, x) is distinct from 'sem_acesso' then
    v_f := v_f || E'\nFALHA sem perfil: ' || coalesce(public.curso_recuperacao_checar(v_rec, x), 'null'); end if;
  perform set_config('request.jwt.claim.sub', x::text, true);
  v_det := null;
  begin perform * from public.curso_enviar_recuperacao(v_rec, v_gab);
  exception when others then get stacked diagnostics v_det = pg_exception_detail; end;
  v_n := v_n + 1; if v_det is distinct from 'sem_acesso' then v_f := v_f || E'\nFALHA sem perfil envio: ' || coalesce(v_det, 'sem erro'); end if;

  -- ---------- D (6,99): elegível; 13 acertos = 5,20 ----------
  perform set_config('request.jwt.claim.sub', d::text, true);
  select count(*) into v_cnt from public.curso_recuperacoes_disponiveis();
  v_n := v_n + 1; if v_cnt <> 1 then v_f := v_f || E'\nFALHA D (6,99) não está disponível'; end if;
  select * into res from public.curso_enviar_recuperacao(v_rec, v_parcial);
  v_n := v_n + 1; if res.acertos is distinct from 13 or res.nota is distinct from 5.20 or res.numero is distinct from 1
                     or res.melhor_nota is distinct from 5.20 or res.tentativas_restantes is distinct from 1 then
    v_f := v_f || E'\nFALHA D envio parcial: ' || row_to_json(res)::text; end if;
  -- recuperação 5,20 < original 6,99: nota final continua 6,99, observação intacta
  select n.nota, n.observacoes into v_num, v_txt from public.curso_notas n where n.avaliacao_id = v_av and n.aluno_id = d;
  v_n := v_n + 1; if v_num is distinct from 6.99 or v_txt is distinct from 'teste' then
    v_f := v_f || E'\nFALHA D nota final mudou: ' || coalesce(v_num::text, 'null') || ' / ' || coalesce(v_txt, 'null'); end if;

  -- ---------- histórico próprio: curso_minhas_recuperacoes() ----------
  -- A: exatamente as 2 tentativas dele, em ordem, ligadas à avaliação original
  perform set_config('request.jwt.claim.sub', a::text, true);
  select count(*) into v_cnt from public.curso_minhas_recuperacoes();
  v_n := v_n + 1; if v_cnt <> 2 then v_f := v_f || E'\nFALHA minhas A: ' || v_cnt || ' linhas (esperado 2)'; end if;
  select count(*) into v_cnt from public.curso_minhas_recuperacoes() m
   where m.recuperacao_id = v_rec and m.avaliacao_id = v_av and m.titulo is not null;
  v_n := v_n + 1; if v_cnt <> 2 then v_f := v_f || E'\nFALHA minhas A: recuperacao_id/avaliacao_id/titulo incorretos (' || v_cnt || ')'; end if;
  select string_agg(m.numero || ':' || m.acertos || ':' || m.nota, ' | ' order by m.enviado_em, m.numero)
    into v_txt from public.curso_minhas_recuperacoes() m;
  v_n := v_n + 1; if v_txt is distinct from '1:25:10.00 | 2:0:0.00' then
    v_f := v_f || E'\nFALHA minhas A conteúdo/ordem: ' || coalesce(v_txt, 'null'); end if;
  select m.numero into v_cnt from public.curso_minhas_recuperacoes() m limit 1;   -- 1ª linha devolvida = menor número
  v_n := v_n + 1; if v_cnt is distinct from 1 then v_f := v_f || E'\nFALHA minhas A ordenação: 1ª linha numero ' || coalesce(v_cnt::text, 'null'); end if;
  -- D: só a tentativa dele (5,20), nunca as de A
  perform set_config('request.jwt.claim.sub', d::text, true);
  select count(*), min(m.nota) into v_cnt, v_num from public.curso_minhas_recuperacoes() m;
  v_n := v_n + 1; if v_cnt <> 1 or v_num is distinct from 5.20 then
    v_f := v_f || E'\nFALHA minhas D: ' || v_cnt || ' linhas, nota ' || coalesce(v_num::text, 'null'); end if;
  -- B, C e usuário sem perfil: nenhuma linha
  foreach v_txt in array array['B', 'C', 'X'] loop
    perform set_config('request.jwt.claim.sub',
      (case v_txt when 'B' then b when 'C' then c else x end)::text, true);
    select count(*) into v_cnt from public.curso_minhas_recuperacoes();
    v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA minhas ' || v_txt || ': ' || v_cnt || ' linhas (esperado 0)'; end if;
  end loop;
  -- nenhuma coluna chamada correta
  select count(*) into v_cnt from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.proname = 'curso_minhas_recuperacoes'
     and 'correta' = any (coalesce(p.proargnames, '{}'));
  v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA curso_minhas_recuperacoes expõe "correta"'; end if;
  -- permissões e configuração
  v_n := v_n + 1; if has_function_privilege('anon', 'public.curso_minhas_recuperacoes()', 'execute') then
    v_f := v_f || E'\nFALHA anon pode executar curso_minhas_recuperacoes'; end if;
  v_n := v_n + 1; if not has_function_privilege('authenticated', 'public.curso_minhas_recuperacoes()', 'execute') then
    v_f := v_f || E'\nFALHA authenticated não pode executar curso_minhas_recuperacoes'; end if;
  select count(*) into v_cnt from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.proname = 'curso_minhas_recuperacoes'
     and p.prosecdef and p.proconfig @> array['search_path=public'];
  v_n := v_n + 1; if v_cnt <> 1 then v_f := v_f || E'\nFALHA curso_minhas_recuperacoes sem security definer/search_path'; end if;

  -- ---------- permissões ----------
  v_n := v_n + 1; if has_function_privilege('authenticated', 'public.curso_recuperacao_checar(uuid,uuid)', 'execute') then
    v_f := v_f || E'\nFALHA authenticated pode executar curso_recuperacao_checar'; end if;
  v_n := v_n + 1; if has_function_privilege('anon', 'public.curso_recuperacao_checar(uuid,uuid)', 'execute')
                     or has_function_privilege('anon', 'public.curso_recuperacoes_disponiveis()', 'execute')
                     or has_function_privilege('anon', 'public.curso_recuperacao_questoes(uuid)', 'execute')
                     or has_function_privilege('anon', 'public.curso_enviar_recuperacao(uuid,int[])', 'execute') then
    v_f := v_f || E'\nFALHA anon pode executar alguma função da recuperação'; end if;
  v_n := v_n + 1; if not (has_function_privilege('authenticated', 'public.curso_recuperacoes_disponiveis()', 'execute')
                     and has_function_privilege('authenticated', 'public.curso_recuperacao_questoes(uuid)', 'execute')
                     and has_function_privilege('authenticated', 'public.curso_enviar_recuperacao(uuid,int[])', 'execute')) then
    v_f := v_f || E'\nFALHA authenticated não pode executar as funções do aluno'; end if;
  select count(*) into v_cnt from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prosecdef
     and p.proname in ('curso_recuperacoes_disponiveis','curso_recuperacao_questoes','curso_enviar_recuperacao','curso_recuperacao_checar')
     and p.proconfig @> array['search_path=public'];
  v_n := v_n + 1; if v_cnt <> 4 then v_f := v_f || E'\nFALHA security definer/search_path em ' || v_cnt || ' de 4'; end if;

  -- como o papel authenticated (aluno A logado)
  perform set_config('request.jwt.claim.sub', a::text, true);
  v_cnt := -1;
  begin
    set local role authenticated;
    select count(*) into v_cnt from public.curso_recuperacao_questoes;   -- a TABELA (com gabarito)
    reset role;
  exception when others then v_cnt := -2; end;
  v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA aluno lê a tabela de questões: ' || v_cnt; end if;
  v_det := null;
  begin
    set local role authenticated;
    insert into public.curso_recuperacao_tentativas (recuperacao_id, aluno_id, numero, respostas, acertos, pontos, nota)
    values (v_rec, a, 9, '[]', 25, 25, 10);
    reset role;
  exception when insufficient_privilege then v_det := 'negado';
            when others then v_det := 'outro erro: ' || sqlerrm; end;
  v_n := v_n + 1; if v_det is distinct from 'negado' then v_f := v_f || E'\nFALHA aluno insere tentativa direto: ' || coalesce(v_det, 'inseriu'); end if;
  v_det := null;
  begin
    set local role authenticated;
    perform public.curso_recuperacao_checar(v_rec, a);
    reset role;
  exception when insufficient_privilege then v_det := 'negado';
            when others then v_det := 'outro erro: ' || sqlerrm; end;
  v_n := v_n + 1; if v_det is distinct from 'negado' then v_f := v_f || E'\nFALHA aluno executa checar: ' || coalesce(v_det, 'executou'); end if;
  v_cnt := -1;
  begin
    set local role authenticated;
    select count(*) into v_cnt from public.curso_recuperacao_tentativas;  -- só as próprias
    reset role;
  exception when others then v_cnt := -2; end;
  v_n := v_n + 1; if v_cnt <> 2 then v_f := v_f || E'\nFALHA aluno vê tentativas: ' || v_cnt || ' (esperado 2, só as dele)'; end if;
  v_cnt := -1;
  begin
    set local role authenticated;
    select count(*) into v_cnt from public.curso_recuperacoes_disponiveis();  -- A já esgotou
    reset role;
  exception when others then v_cnt := -2; end;
  v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA disponiveis como authenticated: ' || v_cnt; end if;

  -- professor da associação de A não lê as tentativas (respostas brutas) de A
  perform set_config('request.jwt.claim.sub', pr::text, true);
  v_n := v_n + 1; if not public.curso_is_professor_de(a) then
    v_f := v_f || E'\nFALHA preparação: P não é professor de A'; end if;
  v_cnt := -1;
  begin
    set local role authenticated;
    select count(*) into v_cnt from public.curso_recuperacao_tentativas;
    reset role;
  exception when others then v_cnt := -2; end;
  v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA professor lê tentativas: ' || v_cnt; end if;
  select count(*) into v_cnt from pg_policies
   where schemaname = 'public' and tablename = 'curso_recuperacao_tentativas' and qual ilike '%professor%';
  v_n := v_n + 1; if v_cnt <> 0 then v_f := v_f || E'\nFALHA política de tentativas ainda cita professor'; end if;

  -- privilégios de tabela: anon nada; authenticated só select (escrita só pelas funções)
  foreach v_txt in array array['public.curso_recuperacoes', 'public.curso_recuperacao_questoes', 'public.curso_recuperacao_tentativas'] loop
    v_n := v_n + 1; if has_table_privilege('anon', v_txt, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') then
      v_f := v_f || E'\nFALHA anon tem privilégio em ' || v_txt; end if;
    v_n := v_n + 1; if has_table_privilege('authenticated', v_txt, 'INSERT,UPDATE,DELETE,TRUNCATE') then
      v_f := v_f || E'\nFALHA authenticated pode escrever em ' || v_txt; end if;
    v_n := v_n + 1; if not has_table_privilege('authenticated', v_txt, 'SELECT') then
      v_f := v_f || E'\nFALHA authenticated perdeu select (RLS) em ' || v_txt; end if;
  end loop;

  -- aluno D, logado como authenticated, ainda usa as funções security definer
  perform set_config('request.jwt.claim.sub', d::text, true);
  v_txt := null; v_cnt := -1; v_num := null;
  begin
    set local role authenticated;
    select count(*) into v_cnt from public.curso_recuperacao_questoes(v_rec);
    select r.numero || ':' || to_char(r.melhor_nota, 'FM990.00') into v_txt from public.curso_enviar_recuperacao(v_rec, v_errado) r;
    select count(*) into v_num from public.curso_minhas_recuperacoes();
    reset role;
  exception when others then v_txt := 'erro: ' || sqlerrm; end;
  v_n := v_n + 1; if v_cnt <> 25 or v_txt is distinct from '2:5.20' or v_num is distinct from 2 then
    v_f := v_f || E'\nFALHA D como authenticated: questoes ' || v_cnt || ', envio ' || coalesce(v_txt, 'null')
               || ', minhas ' || coalesce(v_num::text, 'null'); end if;

  -- ---------- fim: desfaz tudo ----------
  if v_f = '' then
    raise exception 'RESULTADO: OK (% asserções)', v_n;
  else
    raise exception 'RESULTADO: % falha(s) em % asserções%', (length(v_f) - length(replace(v_f, 'FALHA', ''))) / 5, v_n, v_f;
  end if;
end
$teste$;
