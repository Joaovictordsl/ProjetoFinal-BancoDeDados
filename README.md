# Sistema de Biblioteca — Trabalho Prático BD I / LBD I (CEFET-MG)

Sistema Web em **Go** (`net/http` + `html/template` + Pico.css) com **PostgreSQL**, acessado pelo driver `pgx`.
Não há ORM nem gerador de consultas: todo SQL está escrito à mão (arquivos em `db/` e as consultas de listagem em `tables.go`), e cada operação feita pela tela mostra o comando SQL executado.

## Como rodar

### Opção A: PostgreSQL local (foi assim que testei)

```bash
./scripts/reset-db.sh        # cria o banco "biblioteca" e carrega schema, triggers e dados
go run .                     # sobe o sistema em http://localhost:8080
```

O sistema conecta por padrão em `postgres:///biblioteca?host=/tmp` (socket local do Postgres do Homebrew).
Para outro servidor, defina `DATABASE_URL`, por exemplo `DATABASE_URL=postgres://user:senha@localhost:5432/biblioteca`.

### Opção B: Docker Compose

```bash
docker compose up --build    # Postgres 16 + app em http://localhost:8080
docker compose down -v       # apaga o banco (na próxima subida os scripts rodam de novo)
```

### Gerar as saídas para o PDF

```bash
./scripts/gerar-saidas.sh
```

Recria o banco e grava em `saidas/` a estrutura das tabelas (`\d+`), os dados iniciais, os 5 relatórios (comando e resultado) e a demonstração de cada trigger (comando e saída/erro).

## Capas dos livros

A página inicial (Acervo) mostra os livros em cards com capa. A rota `/capa/<isbn>` procura a capa uma única vez na Open Library (primeiro pelo ISBN, depois por título e autor) e grava o arquivo em `static/capas/`. Depois disso a imagem sai do disco, então o sistema funciona offline. Quando não há capa, o sistema desenha uma capa padrão com o título. Livros novos cadastrados pela tela ganham capa automaticamente na primeira visita. As capas não ficam no banco: são derivadas do ISBN, então o modelo relacional não mudou.

## Arquivos

| Arquivo | Conteúdo |
|---|---|
| `db/01_schema.sql` | `CREATE TABLE` com PK, FK, UNIQUE, CHECK, NOT NULL, DEFAULT |
| `db/02_triggers.sql` | 8 triggers (funções PL/pgSQL) |
| `db/03_seed.sql` | carga inicial (5 ou mais registros por tabela) |
| `db/04_relatorios.sql` | os 5 relatórios; a página **Relatórios** lê este mesmo arquivo |
| `db/05_testes_triggers.sql` | demonstra cada trigger e restrição, dentro de `BEGIN … ROLLBACK` |
| `main.go`, `crud.go`, `tables.go` | servidor Web, inclusão/alteração/remoção e descrição das tabelas |
| `capas.go`, `static/capas/` | busca e cache das capas |
| `templates/` | páginas HTML |

## Modelo relacional

Notação: **PK** sublinhada como `PK`, chaves estrangeiras como `FK → tabela`.

```
EDITORA    (cod_editora PK, nome UNIQUE, cidade)
CATEGORIA  (cod_categoria PK, nome UNIQUE)
AUTOR      (cod_autor PK, nome, nacionalidade)
LIVRO      (cod_livro PK, isbn UNIQUE, titulo, ano_public,
            cod_editora FK → EDITORA, cod_categoria FK → CATEGORIA)
ESCREVE    (cod_livro FK → LIVRO, cod_autor FK → AUTOR, ordem)
            PK (cod_livro, cod_autor); UNIQUE (cod_livro, ordem)
EXEMPLAR   (cod_livro FK → LIVRO, num_exemplar, data_aquisicao, situacao)
            PK (cod_livro, num_exemplar)
USUARIO    (matricula PK, nome, email UNIQUE, telefone, tipo, situacao)
EMPRESTIMO (cod_livro, num_exemplar, matricula FK → USUARIO,
            data_emprestimo, hora, data_prevista, data_devolucao, multa)
            PK (cod_livro, num_exemplar, matricula, data_emprestimo, hora)
            FK (cod_livro, num_exemplar) → EXEMPLAR
```

Como cada parte do DER virou tabela:

- **publica** (Editora 1:N Livro) e **classifica** (Categoria 1:N Livro): a chave do lado 1 vai como FK para `livro`. As duas são `NOT NULL` porque todo livro tem editora e categoria (participação total).
- **escreve** (Livro N:N Autor, com atributo Ordem): virou a tabela associativa `escreve`, com PK composta pelas duas FKs e o atributo `ordem`. `UNIQUE (cod_livro, ordem)` impede dois autores na mesma posição.
- **Exemplar** é entidade fraca de Livro (relacionamento identificador **possui**). A PK é a PK do livro mais a chave parcial `num_exemplar`, que é sequencial dentro de cada livro (1, 2, 3…) e é gerada pelo trigger T1.
- **Empréstimo** é entidade fraca de Exemplar (**é emprestado em**) e de Usuário (**realiza**). Não existe `cod_emprestimo`: a PK é a PK do exemplar mais a matrícula do usuário mais a chave parcial `(data_emprestimo, hora)`.

### Regras de negócio na DDL

| Regra | Restrição |
|---|---|
| ISBN com 10 ou 13 dígitos, único | `ck_livro_isbn` (regex), `uq_livro_isbn` |
| Ano de publicação plausível | `ck_livro_ano` (1450 a 2100) |
| Nomes de editora e categoria não se repetem | `uq_editora_nome`, `uq_categoria_nome` |
| Ordem do autor ≥ 1 e única por livro | `ck_escreve_ordem`, `uq_escreve_ordem` |
| Situação do exemplar só em valores válidos | `ck_exemplar_situacao` (Disponivel, Emprestado, Manutencao, Extraviado) |
| Data de aquisição não pode ser futura | `ck_exemplar_aquisicao` |
| E-mail válido e único; matrícula só com dígitos | `ck_usuario_email`, `uq_usuario_email`, `ck_usuario_matricula` |
| Tipo e situação do usuário com domínio fixo | `ck_usuario_tipo`, `ck_usuario_situacao` |
| Data prevista depois do empréstimo; devolução não antes do empréstimo | `ck_emprestimo_prevista`, `ck_emprestimo_devolucao` |
| Multa não negativa | `ck_emprestimo_multa` |
| No máximo um empréstimo em aberto por exemplar | índice único parcial `uq_emprestimo_aberto` |
| Não apagar editora, categoria, autor, exemplar ou usuário em uso | FKs com `ON DELETE RESTRICT` |
| Apagar um livro apaga seus exemplares e autorias | FKs de `exemplar` e `escreve` com `ON DELETE CASCADE` |

### Triggers

| # | Trigger | Quando | O que faz |
|---|---|---|---|
| T1 | `trg_exemplar_numero` | BEFORE INSERT em exemplar | Gera `num_exemplar` = maior número do livro + 1 |
| T2 | `trg_emp_1_data_prevista` | BEFORE INSERT em emprestimo | Se a data prevista vier vazia, calcula: Aluno 14 dias, Servidor 21, Professor 30 |
| T3 | `trg_emp_2_exemplar_disponivel` | BEFORE INSERT em emprestimo | Recusa se o exemplar não estiver `Disponivel` |
| T4 | `trg_emp_3_usuario_apto` | BEFORE INSERT em emprestimo | Recusa se o usuário não estiver `Ativo` ou tiver empréstimo em atraso |
| T5 | `trg_emp_4_limite` | BEFORE INSERT em emprestimo | Limite de empréstimos em aberto: Aluno 3, Servidor 4, Professor 5 |
| T6 | `trg_emp_5_multa` | BEFORE INSERT/UPDATE em emprestimo | Multa de R$ 1,50 por dia de atraso na devolução |
| T7 | `trg_emp_6_situacao_exemplar` | AFTER INSERT/UPDATE/DELETE em emprestimo | Marca o exemplar como `Emprestado` ou `Disponivel` |
| T8 | `trg_exemplar_protege_situacao` | BEFORE INSERT/UPDATE em exemplar | Impede marcar `Emprestado` à mão ou liberar exemplar com empréstimo em aberto |

### Suposições (não estavam no diagrama)

- `Num_Tombo` do diagrama foi substituído por `Num_Exemplar` (chave parcial sequencial), como combinado.
- Domínios de `Situacao` e `Tipo`, prazos, limites e valor da multa foram escolhidos por mim (estão nas tabelas acima).
- `Matricula` é texto com 4 a 12 dígitos, para aceitar matrículas de alunos e de servidores.
- Devolução = preencher `data_devolucao` (empréstimo em aberto tem `data_devolucao` NULL).
- Os dados de carga usam datas relativas a `CURRENT_DATE`, para os atrasos fazerem sentido em qualquer dia em que o script rodar.

## Relatórios

Estão em `db/04_relatorios.sql` e na página **Relatórios** do sistema (SQL e resultado lado a lado):

1. **Junção interna**: histórico de empréstimos (emprestimo ⋈ usuario ⋈ exemplar ⋈ livro ⋈ editora).
2. **Junção externa**: todos os livros com seus exemplares e quem está com cada um (`LEFT JOIN`; aparecem livro sem exemplar e exemplares livres).
3. **GROUP BY**: por categoria, quantidade de livros, exemplares, empréstimos e total de multas.
4. **HAVING**: a mesma agregação, só com categorias com 4 ou mais empréstimos.
5. **Subconsulta**: livros com mais empréstimos que a média por livro.

## Roteiro sugerido para o vídeo (5 a 10 min)

1. Mostrar o DER e o modelo relacional (este README).
2. `./scripts/reset-db.sh` e `go run .`; abrir http://localhost:8080.
3. Incluir, alterar e excluir em uma tabela simples (Editoras), mostrando o SQL que aparece após cada operação.
4. Tentar excluir uma editora com livros: o banco recusa pela FK.
5. Incluir um exemplar sem informar o número: T1 gera o próximo.
6. Registrar empréstimo sem data prevista: T2 calcula; o exemplar vira `Emprestado` (T7).
7. Tentar emprestar para Carla Mendes (em atraso, T4), para Felipe Alves (bloqueado, T4) e um exemplar em manutenção (T3).
8. Editar um empréstimo e preencher a devolução depois da data prevista: aparece a multa (T6) e o exemplar volta a `Disponivel`.
9. Abrir **Relatórios** e comentar os 5.
