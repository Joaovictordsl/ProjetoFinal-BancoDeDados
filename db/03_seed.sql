-- =====================================================================
-- 03_seed.sql : carga inicial (no mínimo 5 registros por tabela)
-- As datas dos empréstimos são relativas a CURRENT_DATE para que os
-- atrasos/multas façam sentido em qualquer dia em que o script rodar.
-- =====================================================================

INSERT INTO editora (nome, cidade) VALUES
    ('Companhia das Letras', 'São Paulo'),
    ('Rocco',                'Rio de Janeiro'),
    ('Pearson',              'São Paulo'),
    ('Elsevier',             'Rio de Janeiro'),
    ('Aleph',                'São Paulo'),
    ('Autêntica',            'Belo Horizonte');   -- sem livros (aparece na junção externa)

INSERT INTO categoria (nome) VALUES
    ('Romance'),
    ('Fantasia'),
    ('Ficção Científica'),
    ('Banco de Dados'),
    ('Computação'),
    ('Poesia');

INSERT INTO autor (nome, nacionalidade) VALUES
    ('Machado de Assis',    'Brasileira'),   -- 1
    ('J. K. Rowling',       'Britânica'),    -- 2
    ('George Orwell',       'Britânica'),    -- 3
    ('Ramez Elmasri',       'Egípcia'),      -- 4
    ('Shamkant Navathe',    'Indiana'),      -- 5
    ('Abraham Silberschatz','Israelense'),   -- 6
    ('Henry F. Korth',      'Americana'),    -- 7
    ('S. Sudarshan',        'Indiana'),      -- 8
    ('Clarice Lispector',   'Brasileira'),   -- 9
    ('Isaac Asimov',        'Americana');    -- 10

INSERT INTO livro (isbn, titulo, ano_public, cod_editora, cod_categoria) VALUES
    ('9788535911664', 'Dom Casmurro',                         1899, 1, 1),  -- 1
    ('9788535910087', 'Memórias Póstumas de Brás Cubas',      1881, 1, 1),  -- 2
    ('9788532511010', 'Harry Potter e a Pedra Filosofal',     1997, 2, 2),  -- 3
    ('9788535914849', '1984',                                 1949, 1, 3),  -- 4
    ('9788579360855', 'Sistemas de Banco de Dados',           2011, 3, 4),  -- 5
    ('9788595157552', 'Sistema de Banco de Dados',            2020, 4, 4),  -- 6
    ('9788532508126', 'A Hora da Estrela',                    1977, 2, 1),  -- 7 (sem exemplares)
    ('9788576570264', 'Eu, Robô',                             1950, 5, 3),  -- 8
    ('9788576570660', 'Fundação',                             1951, 5, 3);  -- 9 (nunca emprestado)

INSERT INTO escreve (cod_livro, cod_autor, ordem) VALUES
    (1, 1, 1),
    (2, 1, 1),
    (3, 2, 1),
    (4, 3, 1),
    (5, 4, 1), (5, 5, 2),
    (6, 6, 1), (6, 7, 2), (6, 8, 3),
    (7, 9, 1),
    (8, 10, 1),
    (9, 10, 1);

-- num_exemplar é omitido: o trigger T1 gera 1, 2, 3... para cada livro
INSERT INTO exemplar (cod_livro, data_aquisicao) VALUES
    (1, '2019-03-10'), (1, '2021-08-02'),
    (2, '2018-05-20'),
    (3, '2017-02-14'), (3, '2020-09-01'), (3, '2023-01-30'),
    (4, '2019-11-11'), (4, '2022-06-15'),
    (5, '2016-07-07'), (5, '2018-03-03'), (5, '2024-02-20'),
    (6, '2021-04-12'), (6, '2025-03-05'),
    (8, '2020-10-10'),
    (9, '2022-12-01');

-- exemplar em manutenção (não pode ser emprestado)
UPDATE exemplar SET situacao = 'Manutencao' WHERE cod_livro = 4 AND num_exemplar = 2;

INSERT INTO usuario (matricula, nome, email, telefone, tipo, situacao) VALUES
    ('20231001', 'Ana Souza',        'ana.souza@aluno.cefetmg.br',     '(31) 99811-1001', 'Aluno',     'Ativo'),
    ('20231002', 'Bruno Lima',       'bruno.lima@aluno.cefetmg.br',    '(31) 99822-1002', 'Aluno',     'Ativo'),
    ('20222003', 'Carla Mendes',     'carla.mendes@aluno.cefetmg.br',  '(31) 99833-2003', 'Aluno',     'Ativo'),
    ('1001',     'Daniel Rocha',     'daniel.rocha@cefetmg.br',        '(31) 3319-1001',  'Professor', 'Ativo'),
    ('5005',     'Eduarda Pires',    'eduarda.pires@cefetmg.br',       '(31) 3319-5005',  'Servidor',  'Ativo'),
    ('20211006', 'Felipe Alves',     'felipe.alves@aluno.cefetmg.br',  NULL,              'Aluno',     'Bloqueado'),
    ('7007',     'Gabriela Torres',  'gabriela.torres@cefetmg.br',     '(31) 3319-7007',  'Professor', 'Ativo'),
    ('20241008', 'Helena Castro',    'helena.castro@aluno.cefetmg.br', '(31) 99888-4008', 'Aluno',     'Ativo');

-- Empréstimos já devolvidos (histórico). data_prevista e multa são
-- calculadas pelos triggers T2 e T6.
INSERT INTO emprestimo (cod_livro, num_exemplar, matricula, data_emprestimo, hora, data_devolucao) VALUES
    (2, 1, '20211006', CURRENT_DATE - 100, '09:05', CURRENT_DATE - 60),
    (1, 1, '20231001', CURRENT_DATE - 90,  '10:15', CURRENT_DATE - 80),
    (3, 1, '20231001', CURRENT_DATE - 70,  '14:00', CURRENT_DATE - 50),
    (5, 1, '1001',     CURRENT_DATE - 60,  '09:30', CURRENT_DATE - 35),
    (5, 2, '20222003', CURRENT_DATE - 60,  '11:00', CURRENT_DATE - 40),
    (3, 2, '20231002', CURRENT_DATE - 45,  '16:20', CURRENT_DATE - 25),
    (1, 2, '5005',     CURRENT_DATE - 40,  '08:45', CURRENT_DATE - 30),
    (4, 1, '20231002', CURRENT_DATE - 38,  '13:10', CURRENT_DATE - 20),
    (6, 1, '7007',     CURRENT_DATE - 35,  '10:00', CURRENT_DATE - 10),
    (3, 1, '20222003', CURRENT_DATE - 30,  '15:00', CURRENT_DATE - 12),
    (8, 1, '20231001', CURRENT_DATE - 28,  '17:40', CURRENT_DATE - 20),
    (5, 1, '20231002', CURRENT_DATE - 26,  '12:30', CURRENT_DATE - 5);

-- Empréstimos em aberto (o trigger T7 marca os exemplares como 'Emprestado')
INSERT INTO emprestimo (cod_livro, num_exemplar, matricula, data_emprestimo, hora) VALUES
    (4, 1, '20222003', CURRENT_DATE - 20, '14:45'),   -- já vencido: Carla está em atraso
    (3, 3, '20231001', CURRENT_DATE - 5,  '10:30'),
    (5, 3, '1001',     CURRENT_DATE - 3,  '09:00'),
    (1, 1, '5005',     CURRENT_DATE - 2,  '11:20'),
    (6, 2, '7007',     CURRENT_DATE - 1,  '16:00'),
    (3, 1, '20231002', CURRENT_DATE - 4,  '08:10');
