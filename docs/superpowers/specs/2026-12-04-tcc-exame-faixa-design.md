# TCC obrigatório só para quem presta exame de faixa — desenho curto

Data: 2026-12-04. Tamanho: mudança pequena. Status: aguardando aprovação do Roosevelt.

## Intenção e porquê
Só os alunos que prestam exame de faixa devem entregar o TCC. Hoje o sistema
trata toda tarefa publicada como obrigatória para todos, então o TCC trava o
certificado dos 95 alunos ativos e aparece para todos em "Minhas Tarefas".
O administrador precisa de um jeito simples de marcar quem está em exame.

## Metas
- Marca "Em exame de faixa" por aluno, feita só pelo administrador.
- Tarefa pode ser "obrigatória só para quem está em exame" (o TCC será a primeira).
- Certificado e telas respeitam as duas marcas.
- Entram marcados de início: os 30 alunos marrons (28 "MARROM 1º KYU" + 2 "MARROM 1º KYU 2 PONTAS PRETA") e todo aluno que já entregou o TCC (informação do Roosevelt: quem já entregou vai prestar exame). Hoje isso soma 35 (30 marrons + 5 faixas pretas).

## Não metas
- Sem histórico por turma/data de exame.
- A marca não se desfaz sozinha; só muda quando o administrador mudar.
- Aluno e professor não marcam nada. Sem mudança em aulas e avaliações.

## Anti-metas (seria falha mesmo funcionando)
- Aluno que já entregou/foi aprovado no TCC perder o trabalho de vista.
- Certificado já emitido ser retirado.
- Aluno conseguir se marcar ou desmarcar sozinho.

## Restrições
- Camadas gratuitas (Supabase free, GitHub Pages). Estrutura atual mantida
  (admin/index.html, aluno/index.html, db/*.sql, funções no Supabase).
- Prazo do TCC é 05/12/2026: a parte do banco deve entrar primeiro e não
  quebrar a tela atual.

## Abordagens consideradas
- **A (escolhida): marca no aluno + marca na tarefa.** A regra fica nos dados;
  vale para outras tarefas só de exame no futuro. Custo: uma caixinha na criação da tarefa.
- B: marca só no aluno, TCC fixo no código. Mais simples, mas quebra se o TCC for renomeado/recriado.
- C: cadastro de turma de exame com data e inscritos. Maior que o necessário agora.
Escolha do Roosevelt: A (2026-12-04).

## O desenho
**Banco (novo arquivo `db/exame-faixa-tcc.sql`, mesmo padrão dos anteriores):**
1. `curso_perfis.em_exame boolean not null default false`.
2. `curso_tarefas.so_exame boolean not null default false`.
3. Carga inicial: `so_exame = true` na tarefa "TCC"; `em_exame = true` para `role='aluno'` com faixa começando em `MARROM 1º KYU` e para todo aluno com envio (`curso_submissoes`) de tarefa `so_exame` (esperado: 35 marcados).
4. Gatilho `curso_perfis_protect_role`: não-admin não altera `em_exame`.
5. `curso_calcular_certificado`: tarefa com `so_exame` só conta como pendente se o aluno tem `em_exame = true`. As demais regras ficam iguais. A função continua sem rebaixar certificado já concluído.

**Painel admin:**
- Aba Alunos: coluna "Exame de faixa" (Sim/Não) com botão marcar/desmarcar; botão "Marcar todos os 1º Kyu".
- Aba Tarefas: caixinha "Obrigatória só para quem está em exame" ao criar, e visível na lista.

**Tela do aluno:**
- "Minhas Tarefas" e o resumo de pendências escondem tarefa `so_exame` quando o aluno não está em exame e não tem envio dela. Se já enviou, continua vendo.

## Decisões minhas (a conferir)
- Faixas "2 pontas preta" tratadas como 1º Kyu.
- Certificado já emitido não é retirado se o aluno for marcado depois. Para valer o TCC, marcar antes de ele concluir o resto do curso.
- Áreas de professor e de conselho (somente leitura): quem constrói confere se leem a pendência pela mesma função do certificado; se não, ajustar para usar a mesma regra.

## Fica para quem constrói
Textos exatos dos botões, estilo visual, e a verificação de contagens (30 marcados; os 5 faixas pretas com TCC aprovado continuam vendo o trabalho).
