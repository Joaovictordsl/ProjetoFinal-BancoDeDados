-- =====================================================================
-- 04_relatorios.sql : os 5 relatórios pedidos no enunciado.
-- Este arquivo também é lido pelo sistema Web (página "Relatórios"),
-- então o SQL mostrado na tela é exatamente o que está aqui.
-- Cada relatório começa com as marcações de título e descrição (@titulo, @descricao).
-- =====================================================================

-- @titulo: 1. Junção interna: histórico de empréstimos
-- @descricao: INNER JOIN entre 5 tabelas (emprestimo, usuario, exemplar, livro, editora). Lista cada empréstimo com o nome do usuário, o título do livro e a editora.
SELECT u.nome            AS usuario,
       u.tipo,
       l.titulo,
       ex.num_exemplar   AS exemplar,
       ed.nome           AS editora,
       emp.data_emprestimo,
       emp.data_prevista,
       emp.data_devolucao,
       emp.multa
  FROM emprestimo emp
  JOIN usuario  u  ON u.matricula     = emp.matricula
  JOIN exemplar ex ON ex.cod_livro    = emp.cod_livro
                  AND ex.num_exemplar = emp.num_exemplar
  JOIN livro    l  ON l.cod_livro     = ex.cod_livro
  JOIN editora  ed ON ed.cod_editora  = l.cod_editora
 ORDER BY emp.data_emprestimo DESC, emp.hora DESC;

-- @titulo: 2. Junção externa: situação de todos os livros e exemplares
-- @descricao: LEFT JOIN a partir de livro: aparecem também livros sem exemplares (ex.: "A Hora da Estrela") e exemplares sem empréstimo em aberto (colunas do empréstimo ficam NULL).
SELECT l.titulo,
       c.nome            AS categoria,
       ex.num_exemplar   AS exemplar,
       ex.situacao,
       u.nome            AS com_usuario,
       emp.data_prevista AS devolver_ate
  FROM livro l
  JOIN categoria c        ON c.cod_categoria  = l.cod_categoria
  LEFT JOIN exemplar ex   ON ex.cod_livro     = l.cod_livro
  LEFT JOIN emprestimo emp ON emp.cod_livro   = ex.cod_livro
                          AND emp.num_exemplar = ex.num_exemplar
                          AND emp.data_devolucao IS NULL
  LEFT JOIN usuario u     ON u.matricula      = emp.matricula
 ORDER BY l.titulo, ex.num_exemplar;

-- @titulo: 3. GROUP BY: movimento por categoria
-- @descricao: Agrupa as junções categoria → livro → exemplar → emprestimo (externas, para manter categorias sem movimento) e calcula, por categoria, quantos livros, exemplares e empréstimos existem e o total de multas.
SELECT c.nome                                          AS categoria,
       COUNT(DISTINCT l.cod_livro)                     AS livros,
       COUNT(DISTINCT ex.cod_livro || '/' || ex.num_exemplar)  AS exemplares,
       COUNT(emp.matricula)                            AS emprestimos,
       COALESCE(SUM(emp.multa), 0)                     AS total_multas
  FROM categoria c
  LEFT JOIN livro l        ON l.cod_categoria   = c.cod_categoria
  LEFT JOIN exemplar ex    ON ex.cod_livro      = l.cod_livro
  LEFT JOIN emprestimo emp ON emp.cod_livro     = ex.cod_livro
                          AND emp.num_exemplar  = ex.num_exemplar
 GROUP BY c.cod_categoria, c.nome
 ORDER BY emprestimos DESC, c.nome;

-- @titulo: 4. HAVING: categorias mais procuradas
-- @descricao: Mesma consulta agrupada do relatório 3, filtrando com HAVING apenas as categorias com pelo menos 4 empréstimos.
SELECT c.nome                                          AS categoria,
       COUNT(DISTINCT l.cod_livro)                     AS livros,
       COUNT(DISTINCT ex.cod_livro || '/' || ex.num_exemplar)  AS exemplares,
       COUNT(emp.matricula)                            AS emprestimos,
       COALESCE(SUM(emp.multa), 0)                     AS total_multas
  FROM categoria c
  LEFT JOIN livro l        ON l.cod_categoria   = c.cod_categoria
  LEFT JOIN exemplar ex    ON ex.cod_livro      = l.cod_livro
  LEFT JOIN emprestimo emp ON emp.cod_livro     = ex.cod_livro
                          AND emp.num_exemplar  = ex.num_exemplar
 GROUP BY c.cod_categoria, c.nome
HAVING COUNT(emp.matricula) >= 4
 ORDER BY emprestimos DESC, c.nome;

-- @titulo: 5. Subconsulta: livros emprestados acima da média
-- @descricao: Subconsulta correlacionada conta os empréstimos de cada livro; outra subconsulta (na cláusula WHERE) calcula a média de empréstimos por livro. Mostra só os livros acima da média.
SELECT l.titulo,
       a.nome AS autor_principal,
       (SELECT COUNT(*) FROM emprestimo emp
         WHERE emp.cod_livro = l.cod_livro) AS emprestimos,
       (SELECT ROUND(AVG(t.qtd), 2)
          FROM (SELECT COUNT(e2.matricula) AS qtd
                  FROM livro l2
                  LEFT JOIN emprestimo e2 ON e2.cod_livro = l2.cod_livro
                 GROUP BY l2.cod_livro) t) AS media_geral
  FROM livro l
  JOIN escreve es ON es.cod_livro = l.cod_livro AND es.ordem = 1
  JOIN autor   a  ON a.cod_autor  = es.cod_autor
 WHERE (SELECT COUNT(*) FROM emprestimo emp
         WHERE emp.cod_livro = l.cod_livro)
     > (SELECT AVG(t.qtd)
          FROM (SELECT COUNT(e2.matricula) AS qtd
                  FROM livro l2
                  LEFT JOIN emprestimo e2 ON e2.cod_livro = l2.cod_livro
                 GROUP BY l2.cod_livro) t)
 ORDER BY emprestimos DESC;
