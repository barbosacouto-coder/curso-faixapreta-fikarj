# Recuperação de Primeiros Socorros no Karatê — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Prova de recuperação (25 questões) dentro do portal, só para aluno com nota original abaixo de 7,0, corrigida no servidor e registrada sem alterar a nota original.

**Architecture:** Três tabelas novas `curso_recuperacao*`, quatro funções SQL `security definer` que concentram a regra de acesso (a checagem roda ao abrir e de novo ao enviar, com bloqueio por aluno), e blocos novos em `aluno/index.html` e `admin/index.html` usando o cliente Supabase `sb` já existente.

**Tech Stack:** Supabase (projeto `fikarj-carteirinhas`, id `jhvbpssigakvhjfjqazc`, Postgres), HTML/JS puro. Sem framework de testes: verificação por SQL em transação desfeita (rollback) e conferência no navegador.

**Spec:** `docs/superpowers/specs/2026-12-04-recuperacao-primeiros-socorros-design.md`

## Global Constraints

- Camadas gratuitas apenas. Não alterar `atletas`, `associacoes`, `admins`, `login_tentativas` nem as tabelas `curso_*` existentes.
- **O repositório é público: questões, alternativas e gabarito NUNCA entram em arquivo versionado.** A carga vem de `/home/claude/work/recuperacao-questoes.json` (fora do repositório) e vai direto ao banco.
- Avaliação original: id `c715c7a7-cebb-48a5-ad1b-6ecd31a9e2d6` ("Avaliação de Primeiros Socorros no Karatê — Professores e Instrutores FIKARJ"), `nota_maxima = 10`, `pontos_totais = 25`.
- Limite de elegibilidade: nota vigente em `curso_notas` **menor que 7,0** (7,00 não é elegível; 6,99 é). Duas tentativas; nota da recuperação = maior das tentativas; `round(acertos * 10 / 25, 2)`.
- Gabarito: fora do repositório (público), apenas no banco e em `/home/claude/work/recuperacao-questoes.json`.
- A recuperação nasce com `ativa = false` e só é ativada no último task.
- Não mexer em certificado, média do diploma nem em `curso_notas`.
- Textos da interface em português do Brasil; usar `escapeHtml` ao montar HTML. Cores: azul #00AFEF, verde #009C37, vermelho #BC002D.
- Commits terminam com as linhas de atribuição definidas na sessão. Push para `main` só depois da aprovação do Roosevelt (publica no GitHub Pages).

## Review Focus

- Aluno elegível que, durante a prova, vê a nota original subir para 7,0 ou mais: o envio é recusado e nada é gravado.
- Envio duplo/duas abas ao mesmo tempo: no máximo 2 tentativas gravadas, sem números repetidos.
- Respostas com tamanho errado, valor fora de 0–3 ou `null`: recusadas sem gastar tentativa.
- Aluno chamando as tabelas direto (`select` em `curso_recuperacao_questoes`, `insert` em `curso_recuperacao_tentativas`): sem linhas e sem permissão; gabarito nunca sai.
- Nota 6,99 elegível e 7,00 não; administrador sem nota original também sem acesso.

---

### Task 1: Tabelas e carga das 25 questões

**Files:**
- Create: `db/recuperacao-primeiros-socorros.sql` (somente estrutura e RLS; sem questões)
- Read (fora do repositório): `/home/claude/work/recuperacao-questoes.json`

**Interfaces:**
- Produces: tabelas `curso_recuperacoes(id, avaliacao_id unique, titulo, pontos_totais, max_tentativas default 2, limite_elegibilidade default 7, ativa default false)`, `curso_recuperacao_questoes(id, recuperacao_id, ordem, enunciado, opcoes jsonb, correta int, unique(recuperacao_id, ordem))`, `curso_recuperacao_tentativas(id, recuperacao_id, aluno_id, numero, respostas jsonb, acertos int, pontos numeric, nota numeric, enviado_em, unique(recuperacao_id, aluno_id, numero))`.
- RLS: `curso_recuperacoes` e `curso_recuperacao_questoes` só administrador; `curso_recuperacao_tentativas` só `select` para o próprio aluno, administrador e `curso_is_professor_de(aluno_id)`; ninguém tem `insert/update/delete` direto (só as funções do Task 2).

- [ ] **Step 1: Escrever o SQL estrutural em `db/recuperacao-primeiros-socorros.sql`** com as três tabelas acima, RLS ligado e as políticas descritas, mesmo estilo de `db/avaliacao-no-site.sql`.
- [ ] **Step 2: Aplicar** com `apply_migration` (nome `curso_recuperacao_primeiros_socorros`) no projeto `jhvbpssigakvhjfjqazc`.
- [ ] **Step 3: Verificar a estrutura.** `select tablename, rowsecurity from pg_tables where tablename like 'curso_recuperacao%'` deve listar as 3 tabelas com `rowsecurity = true`; `select policyname, cmd from pg_policies where tablename like 'curso_recuperacao%'` não pode listar `INSERT/UPDATE/DELETE` para o papel de aluno.
- [ ] **Step 4: Carregar a recuperação e as questões.** Gerar com Node um SQL temporário (em `/home/claude/work`, nunca no repositório) a partir do JSON: um `insert` em `curso_recuperacoes` (`avaliacao_id` = id da original, `titulo` = "Primeiros Socorros no Karatê — Recuperação", `pontos_totais` = 25, `ativa` = false) e 25 `insert` em `curso_recuperacao_questoes` com texto escapado por dollar-quoting. Aplicar com `execute_sql`.
- [ ] **Step 5: Verificar a carga contra a fonte.** Calcular em Node o `sha256` de `ordem|enunciado|opcao1|opcao2|opcao3|opcao4|correta` por questão, unidas por `\n`, e comparar com `encode(sha256(convert_to(string_agg(q.ordem||'|'||q.enunciado||'|'||(select string_agg(o,'|' order by n) from jsonb_array_elements_text(q.opcoes) with ordinality t(o,n))||'|'||q.correta, E'\n' order by q.ordem),'UTF8')),'hex')` consultado no banco. Esperado: hashes iguais, 25 linhas, `string_agg(chr(65+correta), '' order by ordem)` igual ao gabarito montado a partir de `/home/claude/work/recuperacao-questoes.json` (fora do repositório; nunca copiar o gabarito para arquivo versionado).
- [ ] **Step 6: Commit** só do `.sql` estrutural.

```bash
git add db/recuperacao-primeiros-socorros.sql docs/superpowers
git commit -m "feat(db): tabelas da recuperação de Primeiros Socorros"
```

### Task 2: Funções de acesso e correção (com teste em rollback)

**Files:**
- Create: `db/recuperacao-primeiros-socorros.teste.sql` (bloco `DO` que cria 5 perfis de teste, exercita tudo e termina com `raise exception` para desfazer; não contém gabarito, usa as próprias questões do banco)
- Modify: `db/recuperacao-primeiros-socorros.sql` (acrescentar as funções)

**Interfaces:**
- Consumes: tabelas do Task 1; `curso_notas(avaliacao_id, aluno_id, nota)`; `curso_perfis(id, role, ativo)`.
- Produces (todas `security definer`, `set search_path = public`, execução só para `authenticated`):
  - `curso_recuperacao_checar(p_recuperacao uuid, p_aluno uuid) returns text`: `null` se pode; senão `'indisponivel' | 'sem_acesso' | 'sem_nota' | 'nota_suficiente' | 'tentativas_esgotadas'` (nessa ordem de verificação). Sem permissão para `authenticated`.
  - `curso_recuperacoes_disponiveis() returns table(recuperacao_id uuid, titulo text, nota_original numeric, tentativa_atual int, max_tentativas int)`: só linhas em que a checagem do `auth.uid()` retorna `null`.
  - `curso_recuperacao_questoes(p_recuperacao uuid) returns table(ordem int, enunciado text, opcoes jsonb)`: levanta exceção com o motivo se a checagem falhar; nunca devolve `correta`.
  - `curso_enviar_recuperacao(p_recuperacao uuid, p_respostas int[]) returns table(acertos int, total int, numero int, nota numeric, melhor_nota numeric, tentativas_restantes int)`: `pg_advisory_xact_lock(hashtextextended(aluno||recuperacao, 0))`, rechecagem dentro do bloqueio, valida tamanho = total de questões e cada valor de 0 a 3 não nulo, grava a tentativa.

- [ ] **Step 1: Escrever o teste `db/recuperacao-primeiros-socorros.teste.sql`.** Perfis de teste em `auth.users` + `curso_perfis` (`role='aluno'`, `ativo=true`): A nota 5.20, B nota 7.00, C sem nota, D nota 6.99, E `role='admin'` sem nota; simular login com `set_config('request.jwt.claim.sub', <id>, true)`; ativar a recuperação só dentro da transação. Asserções (cada falha acumula texto; ao final `raise exception 'RESULTADO: ...'`):
  - A: `curso_recuperacoes_disponiveis()` devolve 1 linha com `nota_original = 5.20`; `curso_recuperacao_questoes` devolve 25 linhas e nenhuma coluna `correta`; envio com todas certas (lidas de `curso_recuperacao_questoes.correta` como superusuário) devolve `acertos = 25, nota = 10.00, tentativas_restantes = 1`; segundo envio com 0 acertos devolve `nota = 0.00, melhor_nota = 10.00`; terceiro envio levanta `tentativas_esgotadas`; `curso_notas` de A continua 5.20.
  - B: 0 linhas em disponíveis; `curso_recuperacao_questoes` e envio levantam `nota_suficiente`.
  - C: igual, motivo `sem_nota`. E (admin sem nota): `sem_nota`.
  - D (6.99): elegível.
  - Recuperação com `ativa = false`: motivo `indisponivel` para A.
  - Nota de A elevada para 7.00 entre abrir e enviar: envio levanta `nota_suficiente` e nenhuma tentativa nova é gravada.
  - Envio de A com 24 respostas, com valor 4 e com `null`: levanta erro e `count(*)` de tentativas de A não muda.
  - Como papel `authenticated` (com `set local role authenticated`): `select * from curso_recuperacao_questoes` retorna 0 linhas e `insert into curso_recuperacao_tentativas` falha por permissão.
- [ ] **Step 2: Rodar o teste e ver falhar.** `execute_sql` com o arquivo. Esperado: erro `function public.curso_recuperacoes_disponiveis() does not exist` (as funções ainda não existem).
- [ ] **Step 3: Implementar as quatro funções** em `db/recuperacao-primeiros-socorros.sql` com as assinaturas acima, e `revoke all ... from public, anon` + `grant execute ... to authenticated` (menos `curso_recuperacao_checar`, que não é concedida). Nota calculada por `round(acertos * a.nota_maxima / r.pontos_totais, 2)` usando a avaliação original; `melhor_nota` = maior `nota` entre as tentativas do aluno.
- [ ] **Step 4: Aplicar** a parte nova com `apply_migration` (nome `curso_recuperacao_funcoes`).
- [ ] **Step 5: Rodar o teste e ver passar.** Esperado: mensagem `RESULTADO: OK (n asserções)` sem nenhuma linha `FALHA`. Conferir depois que nada ficou: `select count(*) from curso_recuperacao_tentativas` = 0 e nenhum perfil de teste em `curso_perfis`.
- [ ] **Step 6: Commit.**

```bash
git add db/recuperacao-primeiros-socorros.sql db/recuperacao-primeiros-socorros.teste.sql
git commit -m "feat(db): funções de acesso e correção da recuperação"
```

### Task 3: Painel do aluno

**Files:**
- Modify: `aluno/index.html` (bloco novo no card "Avaliações disponíveis", perto de `#listaAvaliacoesDisponiveis`; nova função perto de `carregarAvaliacoesDisponiveis`; tabela de `carregarNotas`, linhas ~834–870)

**Interfaces:**
- Consumes: `sb.rpc("curso_recuperacoes_disponiveis")`, `sb.rpc("curso_recuperacao_questoes", { p_recuperacao })`, `sb.rpc("curso_enviar_recuperacao", { p_recuperacao, p_respostas })`, `sb.from("curso_recuperacao_tentativas")` (select próprio).
- Produces: `carregarRecuperacoes(): Promise<void>` e `abrirRecuperacao(recuperacaoId: string, botao: HTMLButtonElement): Promise<void>`.

- [ ] **Step 1: Escrever o roteiro de verificação** (no corpo do commit/PR): aluno elegível vê o botão "Fazer Recuperação (tentativa N de 2)"; não elegível não vê nada nem o título do bloco; após enviar, aparece "Você acertou X de 25 — nota Y" e o botão some se acabaram as tentativas.
- [ ] **Step 2: Rodar a checagem de sintaxe e ver falhar** onde aplicável: `node --check` em um arquivo extraído do `<script>` do `aluno/index.html` (extrair com `sed`/node para `/tmp`); antes das mudanças passa, então o que "falha" aqui é a ausência do id `listaRecuperacoes`: `grep -c listaRecuperacoes aluno/index.html` deve ser 0.
- [ ] **Step 3: Implementar** `carregarRecuperacoes()`: chama `curso_recuperacoes_disponiveis`; se vazio, esconde o bloco `#blocoRecuperacoes` (hidden); senão desenha o botão por recuperação. `abrirRecuperacao` segue o padrão de `abrirAvaliacaoNoSite` (fieldsets com rádios A–D, confirmação antes de enviar, mensagens de erro do servidor). Chamar `carregarRecuperacoes()` junto de cada chamada existente de `carregarAvaliacoesDisponiveis()` e no fim do envio.
- [ ] **Step 4: Histórico do aluno.** Em `carregarNotas`, buscar `curso_recuperacao_tentativas` do aluno (com `curso_recuperacoes(avaliacao_id)`) e acrescentar na coluna Observações da avaliação original o texto "Recuperação: melhor nota X (N tentativa(s))", mantendo a nota e a situação originais.
- [ ] **Step 5: Verificar.** `grep -c listaRecuperacoes aluno/index.html` ≥ 2; `node --check` no script extraído passa; `grep -n "curso_notas" aluno/index.html` mostra que nenhuma linha nova escreve em `curso_notas`.
- [ ] **Step 6: Commit.**

```bash
git add aluno/index.html
git commit -m "feat(aluno): fazer recuperação de Primeiros Socorros"
```

### Task 4: Painel do administrador

**Files:**
- Modify: `admin/index.html` (aba `tab-notasauto`, após a tabela de tentativas, linhas ~365–380; função `carregarNotasAuto`, ~736–785)

**Interfaces:**
- Consumes: `sb.from("curso_recuperacao_tentativas").select("*, curso_perfis(nome_completo), curso_recuperacoes(titulo)")` (políticas do Task 1 já liberam o admin).
- Produces: tabela `#listaRecuperacoes` com colunas Quando, Aluno, Recuperação, Tentativa, Acertos, Nota, preenchida dentro de `carregarNotasAuto()`.

- [ ] **Step 1: Falhar primeiro:** `grep -c listaRecuperacoes admin/index.html` deve ser 0.
- [ ] **Step 2: Implementar** a seção "Recuperações" na aba Notas automáticas (título, nota explicativa "A nota original não muda; a composição da nota final está pendente de definição.") e o preenchimento no fim de `carregarNotasAuto()`, com `escapeHtml` e linha vazia "Nenhuma recuperação feita ainda.".
- [ ] **Step 3: Verificar:** `grep -c listaRecuperacoes admin/index.html` ≥ 2 e `node --check` no script extraído do admin passa.
- [ ] **Step 4: Commit.**

```bash
git add admin/index.html
git commit -m "feat(admin): histórico das recuperações em Notas automáticas"
```

### Task 5: Ativar, teste final e publicar

**Files:**
- Nenhum arquivo novo (ativação e teste final são SQL contra o banco).

**Interfaces:**
- Consumes: tudo dos tasks anteriores.

- [ ] **Step 1: Reconferir** hash e gabarito da carga (Task 1, Step 5) e rodar de novo o teste em rollback do Task 2; esperado `RESULTADO: OK`.
- [ ] **Step 2: Teste final com os três perfis pedidos** (abaixo de 7, exatamente 7,0, sem nota), contra os dados reais, em rollback: com `ativa = true` só dentro da transação, abrir e enviar para cada um; esperado: só o abaixo de 7 tem acesso; 7,0 e sem nota recebem recusa ao abrir e ao enviar.
- [ ] **Step 3: Conferir os dados reais.** Quantos alunos reais são elegíveis hoje (esperado 1: nota 5,20) e confirmar que os alunos sem nota (86 hoje; o 87º sem nota é o administrador) e os 9 com 7,0 ou mais não são.
- [ ] **Step 4: Pedir aprovação ao Roosevelt para publicar** e, com o "sim", `git push origin main` (GitHub Pages) e `update curso_recuperacoes set ativa = true` por `execute_sql`.
- [ ] **Step 5: Verificar no ar.** Abrir `https://barbosacouto-coder.github.io/curso-faixapreta-fikarj/admin/` e confirmar que a aba Notas automáticas mostra a seção "Recuperações" sem erros no console (`chrome_read_console_messages`).
