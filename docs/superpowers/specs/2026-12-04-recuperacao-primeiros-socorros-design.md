# Recuperação de Primeiros Socorros no Karatê — desenho curto

Data: 2026-12-04. Tamanho: mudança pequena/média. Status: aprovado pelo Roosevelt em 2026-12-04.

## Intenção e porquê
Quem tirou menos de 7,0 na avaliação de Primeiros Socorros precisa de uma
segunda chance feita dentro do portal, com as mesmas 25 questões, correção
automática e sem apagar a nota original.

## Metas
- Prova de recuperação com as 25 questões da avaliação original: mesmos enunciados, mesma ordem das alternativas, 1 ponto cada, total 25.
- Só o aluno logado com nota registrada **abaixo de 7,0** em Primeiros Socorros pode fazer. Nota 7,0 ou mais, ou sem nota: sem acesso.
- A condição é conferida no servidor ao abrir e ao enviar.
- Botão "Fazer Recuperação" só para elegíveis.
- Correção pelo gabarito oficial; resultado guardado no histórico do aluno, ao lado da nota original.

## Não metas
- Não muda a nota original (`curso_notas`), o certificado nem a média do diploma.
- Não define regra de composição da nota final (fica pendente).
- Sem tela de edição de questões; ativar/desativar é por SQL.

## Anti-metas (seria falha mesmo funcionando)
- Aluno ver o gabarito, ou conseguir a prova sem ser elegível (inclusive chamando o banco direto).
- Recuperação entrar como avaliação obrigatória, mudando certificado ou média.
- Questões e gabarito publicados no repositório (o repositório é público).

## Restrições
- Camadas gratuitas. Mesma estrutura: `db/*.sql`, `aluno/index.html`, `admin/index.html`.
- Banco de produção: a migração não altera tabelas existentes.

## Abordagens consideradas
- **A (escolhida): tabelas próprias de recuperação** (`curso_recuperacoes`, `curso_recuperacao_questoes`, `curso_recuperacao_tentativas`). Isola da nota original, do certificado e da média.
- B: nova linha em `curso_avaliacoes` ligada à original. Reaproveita mais código, mas a recuperação passaria a contar como avaliação obrigatória no certificado e na média.
- C: Google Forms de recuperação. Foge do pedido (responder e enviar dentro do portal).

## O desenho
- **Elegibilidade (única função de regra, `curso_recuperacao_checar`)**: recuperação ativa; aluno com perfil ativo; nota vigente da avaliação original existe e é menor que o limite (7,0); tentativas feitas menor que 2. Devolve o motivo da recusa ou nulo.
- **Quatro funções no banco**: `curso_recuperacoes_disponiveis()`, `curso_recuperacao_questoes(uuid)`, `curso_enviar_recuperacao(uuid, int[])` e a de checagem. Abrir e enviar chamam a checagem; o envio faz isso de novo dentro de um bloqueio por aluno.
- **Nota**: `round(acertos * 10 / 25, 2)`, mesma conversão das outras avaliações. Duas tentativas; a melhor é a nota da recuperação.
- **Aluno**: bloco "Recuperações disponíveis" em Minhas Tarefas > Avaliações; a recuperação aparece na tabela "Minhas avaliações" junto da original.
- **Admin**: tabela "Recuperações" na aba Notas automáticas.
- **Dados**: questões e gabarito entram direto no banco (fora do repositório). A recuperação nasce desativada e só é ativada depois dos testes.

## Decisões minhas (a conferir)
- Duas tentativas foi decisão do Roosevelt; "vale a maior" é minha, no padrão das outras avaliações.
- A segunda tentativa continua disponível mesmo que a primeira já tenha passado de 7,0.
- Se a nota original subir para 7,0 ou mais (pelas tentativas extras da regra "abaixo de 6"), o aluno perde o acesso, inclusive no meio da prova.
- Aluno que já fez as 2 tentativas continua vendo o resultado, mas não o botão.
- O gabarito vem da chave do formulário de recuperação (a da original não está acessível); os enunciados são idênticos.

## Fica para quem constrói
Texto exato dos avisos, estilo visual dos blocos e formato das mensagens de recusa.

## Atualização 05/12/2026 — nota final

Decisão do presidente: a nota final da avaliação passa a ser a **maior** entre a nota
original e a da recuperação, **sem teto**, aplicada **automaticamente** no envio. A nota
nunca diminui. A nota original fica guardada em `curso_recuperacao_tentativas.nota_original`
e na observação da nota. Com a nota final ≥ 7,0 o aluno deixa de ser elegível para nova tentativa.
