-- =====================================================================
-- 05_testes_triggers.sql : demonstração de cada trigger e de algumas
-- restrições DDL. Tudo roda dentro de uma transação desfeita no final
-- (ROLLBACK), então o banco não é alterado. Rode com:
--   psql -d biblioteca -e -f db/05_testes_triggers.sql
-- Os erros esperados aparecem como "ERROR:" e não interrompem o script
-- porque cada teste usa SAVEPOINT.
-- =====================================================================
\set ON_ERROR_STOP off
BEGIN;

-- T1: Num_Exemplar sequencial (Dom Casmurro já tem 2 exemplares -> 3)
INSERT INTO exemplar (cod_livro) VALUES (1) RETURNING cod_livro, num_exemplar, situacao;

-- T2: data prevista calculada (Professor = 30 dias)
INSERT INTO emprestimo (cod_livro, num_exemplar, matricula)
VALUES (1, 3, '7007')
RETURNING matricula, data_emprestimo, data_prevista, data_prevista - data_emprestimo AS dias;

-- T7: o exemplar 1/3 passou para 'Emprestado'
SELECT cod_livro, num_exemplar, situacao FROM exemplar WHERE cod_livro = 1 AND num_exemplar = 3;

-- T3: exemplar já emprestado (deve falhar)
SAVEPOINT t3;
INSERT INTO emprestimo (cod_livro, num_exemplar, matricula) VALUES (1, 3, '20241008');
ROLLBACK TO SAVEPOINT t3;

-- T3: exemplar em manutenção (deve falhar)
SAVEPOINT t3b;
INSERT INTO emprestimo (cod_livro, num_exemplar, matricula) VALUES (4, 2, '20241008');
ROLLBACK TO SAVEPOINT t3b;

-- T4: usuário bloqueado (deve falhar)
SAVEPOINT t4;
INSERT INTO emprestimo (cod_livro, num_exemplar, matricula) VALUES (2, 1, '20211006');
ROLLBACK TO SAVEPOINT t4;

-- T4: usuário com empréstimo em atraso (Carla, deve falhar)
SAVEPOINT t4b;
INSERT INTO emprestimo (cod_livro, num_exemplar, matricula) VALUES (2, 1, '20222003');
ROLLBACK TO SAVEPOINT t4b;

-- T5: limite de empréstimos (Ana, aluna, já tem 1 aberto; o 3º novo estoura o limite 3)
INSERT INTO emprestimo (cod_livro, num_exemplar, matricula) VALUES (2, 1, '20231001');
INSERT INTO emprestimo (cod_livro, num_exemplar, matricula) VALUES (3, 2, '20231001');
SAVEPOINT t5;
INSERT INTO emprestimo (cod_livro, num_exemplar, matricula) VALUES (5, 1, '20231001');
ROLLBACK TO SAVEPOINT t5;

-- T6 + T7: devolução com 9 dias de atraso -> multa de R$ 13,50 e exemplar volta a 'Disponivel'
UPDATE emprestimo
   SET data_devolucao = data_prevista + 9
 WHERE matricula = '7007' AND cod_livro = 1 AND num_exemplar = 3
RETURNING matricula, data_prevista, data_devolucao, multa;
SELECT cod_livro, num_exemplar, situacao FROM exemplar WHERE cod_livro = 1 AND num_exemplar = 3;

-- T8: não dá para marcar 'Emprestado' manualmente (deve falhar)
SAVEPOINT t8;
UPDATE exemplar SET situacao = 'Emprestado' WHERE cod_livro = 9 AND num_exemplar = 1;
ROLLBACK TO SAVEPOINT t8;

-- T8: não dá para tirar de 'Emprestado' com empréstimo aberto (deve falhar)
SAVEPOINT t8b;
UPDATE exemplar SET situacao = 'Disponivel' WHERE cod_livro = 3 AND num_exemplar = 3;
ROLLBACK TO SAVEPOINT t8b;

-- DDL: CHECK de ISBN, UNIQUE de e-mail, FK de editora, CHECK de domínio
SAVEPOINT c1;
INSERT INTO livro (isbn, titulo, ano_public, cod_editora, cod_categoria) VALUES ('12-34', 'X', 2000, 1, 1);
ROLLBACK TO SAVEPOINT c1;
SAVEPOINT c2;
INSERT INTO usuario (matricula, nome, email) VALUES ('99999', 'Teste', 'ana.souza@aluno.cefetmg.br');
ROLLBACK TO SAVEPOINT c2;
SAVEPOINT c3;
DELETE FROM editora WHERE cod_editora = 1;
ROLLBACK TO SAVEPOINT c3;
SAVEPOINT c4;
UPDATE usuario SET tipo = 'Visitante' WHERE matricula = '1001';
ROLLBACK TO SAVEPOINT c4;

ROLLBACK;
