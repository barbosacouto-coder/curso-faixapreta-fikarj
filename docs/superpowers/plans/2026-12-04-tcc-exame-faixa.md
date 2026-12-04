# TCC só para quem presta exame de faixa — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Marcar por aluno quem está "em exame de faixa" e cobrar o TCC (e o certificado) só deles.

**Architecture:** Duas colunas novas (`curso_perfis.em_exame`, `curso_tarefas.so_exame`), a função `curso_calcular_certificado` passa a respeitar as duas, e os painéis admin/aluno (HTML estático, GitHub Pages) leem e gravam as marcas pelo cliente Supabase `sb` já existente.

**Tech Stack:** Supabase (projeto `fikarj-carteirinhas`, id `jhvbpssigakvhjfjqazc`, Postgres 17), HTML/JS puro em `admin/index.html` e `aluno/index.html`. Não há framework de testes: a verificação é por consultas SQL e conferência no navegador.

**Spec:** `docs/superpowers/specs/2026-12-04-tcc-exame-faixa-design.md`

## Global Constraints

- Camadas gratuitas apenas (Supabase free tier, GitHub Pages).
- Nomes exatos: coluna `curso_perfis.em_exame boolean not null default false`; coluna `curso_tarefas.so_exame boolean not null default false`; arquivo `db/exame-faixa-tcc.sql`.
- Carga inicial: `so_exame = true` na tarefa cujo título começa com "TCC"; `em_exame = true` para `role='aluno'` com `faixa ilike 'MARROM 1º KYU%'` (30, cobrindo "MARROM 1º KYU" e "MARROM 1º KYU 2 PONTAS PRETA") e para todo aluno que já tem envio dessa tarefa (os 9 que entregaram; 4 já são marrons). Esperado: 35 marcados.
- Só administrador altera `em_exame` (gatilho `curso_perfis_protect_role`).
- Certificado já `concluido` nunca é rebaixado; aluno que já enviou a tarefa `so_exame` continua vendo-a.
- Textos da interface em português do Brasil; escapar texto com `escapeHtml` no admin.
- Prazo do TCC já foi alterado para 2026-12-13 (feito fora deste plano).
- O banco é de produção e o prazo do TCC é próximo: a migração é compatível com as telas atuais (colunas com padrão `false`).

## Review Focus

- Aluno com TCC já entregue: entra marcado e continua vendo o trabalho e a nota (inclusive os 5 faixas pretas).
- Aluno não marcado que só faltava o TCC: passa a poder concluir o certificado sem ele.
- Aluno marcado sem envio do TCC: continua com 1 tarefa pendente no certificado.
- Aluno tentando gravar `em_exame = true` no próprio perfil pelo console: o valor não muda.
- Tela de professor/conselho/"Meus Alunos" e a aba Progresso do admin: pendência do TCC coerente com a regra (não contar TCC de quem não está em exame).

---

### Task 1: Migração do banco

**Files:**
- Create: `db/exame-faixa-tcc.sql`

**Interfaces:**
- Produces: colunas `curso_perfis.em_exame`, `curso_tarefas.so_exame`; função `curso_calcular_certificado(p_aluno_id uuid)` com a mesma assinatura e as mesmas colunas de retorno de hoje (`status, codigo_verificacao, emitido_em, aulas_pendentes, tarefas_pendentes, avaliacoes_pendentes`).

- [ ] **Step 1: Registrar o estado antes (linha de base)**

Run (Supabase `execute_sql`): `select count(*) filter (where faixa ilike 'MARROM 1º KYU%' and role='aluno') marrons, (select count(*) from curso_certificados where status='concluido') concluidos from curso_perfis;`
Expected: `marrons = 30` e anotar `concluidos`. Também conferir `select count(distinct aluno_id) from curso_submissoes` = 9.

- [ ] **Step 2: Escrever `db/exame-faixa-tcc.sql`** com, nesta ordem: `alter table ... add column if not exists` das duas colunas; `update` da carga inicial (alunos marrons; tarefa TCC); `create or replace function public.curso_perfis_protect_role()` repetindo o corpo atual e acrescentando `new.em_exame := old.em_exame;` dentro do bloco `if not public.curso_is_admin()`; `create or replace function public.curso_calcular_certificado(p_aluno_id uuid)` repetindo o corpo atual, mudando só o cálculo de `v_tarefas_pendentes` para ignorar tarefas com `t.so_exame = true` quando o perfil do aluno tem `em_exame = false`. Incluir no topo um comentário com o desfazer (`drop column`) e as definições anteriores das duas funções.

- [ ] **Step 3: Aplicar** com Supabase `apply_migration` (nome `exame_faixa_tcc`) usando o conteúdo do arquivo.

- [ ] **Step 4: Verificar**

Run: `select (select count(*) from curso_perfis where em_exame) marcados, (select so_exame from curso_tarefas where titulo ilike 'TCC%') tcc_so_exame;`
Expected: `marcados = 35`, `tcc_so_exame = true`.

Run (teste de regra, dentro de uma transação revertida): para um aluno de teste não marcado, `curso_calcular_certificado` retorna `tarefas_pendentes = 0` quando só faltava o TCC; para um marcado sem envio, retorna `tarefas_pendentes = 1`. Executar com `begin; ... rollback;` e confirmar que `select count(*) from curso_certificados where status='concluido'` volta ao valor da linha de base.

- [ ] **Step 5: Verificar a proteção**

Run: simular não-admin (`set local role authenticated` com `request.jwt.claims` de um aluno comum) e `update curso_perfis set em_exame = true where id = <o próprio id>`; depois ler o valor.
Expected: continua `false`. Fazer em transação com `rollback`.

- [ ] **Step 6: Commit**

```bash
git add db/exame-faixa-tcc.sql docs/superpowers
git commit -m "feat(db): marca em_exame e tarefas so_exame; certificado respeita as duas"
```

### Task 2: Admin — coluna "Exame de faixa" na aba Alunos

**Files:**
- Modify: `admin/index.html` (cabeçalho da tabela `#listaAlunos` por volta da linha 217; render em torno das linhas 850-950; botão em lote perto do bloco "Ativar ou desativar em lote")

**Interfaces:**
- Consumes: coluna `curso_perfis.em_exame` (Task 1). A lista já carrega `select("*")`, então `a.em_exame` chega sem mudar a consulta.
- Produces: nada que outras tarefas usem.

- [ ] **Step 1:** Acrescentar a coluna "Exame de faixa" ao cabeçalho e, na linha de cada aluno, uma etiqueta "Em exame" (classe `tag tag-aprovado`) ou "—", mais um botão "Marcar exame" / "Desmarcar exame" no mesmo padrão dos botões existentes `toggle-papel` (atualiza `curso_perfis` com `.update({ em_exame: novo }).eq("id", ...)` e recarrega a lista).

- [ ] **Step 2:** Acrescentar o botão "Marcar todos os 1º Kyu em exame" no bloco de lote, no padrão de "Ativar esta graduação" (linha ~975): `update({ em_exame: true }).eq("role","aluno").ilike("faixa","MARROM 1º KYU%")`, com mensagem de quantos foram marcados.

- [ ] **Step 3: Verificar no navegador** (painel admin): a coluna aparece, 35 alunos marcados mostram "Em exame"; desmarcar e marcar um aluno de teste persiste após recarregar a página. Conferir o console sem erros.

- [ ] **Step 4: Commit**

```bash
git add admin/index.html
git commit -m "feat(admin): coluna Exame de faixa e marcação em lote dos 1º Kyu"
```

### Task 3: Admin — "Obrigatória só para quem está em exame" nas tarefas

**Files:**
- Modify: `admin/index.html` (formulário e `insert` de tarefa na linha ~1236; lista de tarefas na linha ~1245)

**Interfaces:**
- Consumes: coluna `curso_tarefas.so_exame` (Task 1).

- [ ] **Step 1:** Acrescentar a caixinha "Obrigatória só para quem está em exame" ao formulário de criar tarefa e incluir `so_exame` no `insert`.

- [ ] **Step 2:** Na lista de tarefas, mostrar uma etiqueta "Só exame" quando `so_exame` for verdadeiro.

- [ ] **Step 3: Verificar no navegador:** o TCC aparece com "Só exame"; criar e apagar uma tarefa de teste confirma que a caixinha grava o valor. Conferir o console sem erros.

- [ ] **Step 4: Commit**

```bash
git add admin/index.html
git commit -m "feat(admin): tarefa pode ser obrigatória só para quem está em exame"
```

### Task 4: Tela do aluno — esconder tarefa de exame de quem não está em exame

**Files:**
- Modify: `aluno/index.html` (`carregarTarefas`, linha ~612; resumo/pendências, linhas ~333-390; texto de pendências do certificado, linha ~925)

**Interfaces:**
- Consumes: `curso_tarefas.so_exame` e o perfil do aluno com `em_exame` (Task 1). Se o perfil carregado na tela não trouxer `em_exame`, incluir a coluna na consulta do perfil.

- [ ] **Step 1:** Em `carregarTarefas` e na consulta do resumo (`sb.from("curso_tarefas")...`), descartar tarefa com `so_exame = true` quando `perfil.em_exame` é falso **e** não existe envio do aluno para ela (`porTarefa[t.id]` vazio). Quem já enviou continua vendo.

- [ ] **Step 2:** Conferir que a mensagem de pendências do certificado (`cert.tarefas_pendentes`) continua coerente, pois agora vem da função da Task 1.

- [ ] **Step 3: Verificar no navegador** com três alunos: marcado sem envio (vê o TCC), não marcado sem envio (não vê o TCC nem pendência), não marcado com envio aprovado (vê o trabalho e a nota). Conferir o console sem erros.

- [ ] **Step 4: Commit**

```bash
git add aluno/index.html
git commit -m "feat(aluno): TCC só aparece para quem está em exame ou já entregou"
```

### Task 5: Conferir visões de professor, conselho, Progresso e publicar

**Files:**
- Modify (se necessário): `admin/index.html` (aba Progresso, "Meus Alunos", linhas ~650-660 e ~1480-1490); `aluno/index.html` (visão do professor)

- [ ] **Step 1:** Localizar onde essas telas calculam pendência de tarefa (`grep -n "curso_tarefas\|tarefas_pendentes" admin/index.html aluno/index.html`). Onde usarem `curso_calcular_certificado`, nada a mudar. Onde contarem tarefas por conta própria, aplicar a mesma regra (ignorar `so_exame` quando o aluno não está em exame e não enviou).

- [ ] **Step 2: Verificar** na aba Progresso e em "Meus Alunos" que um aluno marrom (marcado) mostra o TCC pendente e um faixa preta não marcado não mostra.

- [ ] **Step 3: Publicar:** `git push` para o repositório (GitHub Pages) e abrir o painel publicado para confirmar a coluna nova. Só depois, confirmar com o Roosevelt.

- [ ] **Step 4: Commit** (se houve ajustes)

```bash
git add admin/index.html aluno/index.html
git commit -m "fix: telas de progresso e professor seguem a regra do TCC só para exame"
```
