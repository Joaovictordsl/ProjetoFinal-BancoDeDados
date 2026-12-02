-- =====================================================================
-- Trabalho Prático BD I / LBD I - Sistema de Biblioteca
-- 01_schema.sql : criação das tabelas e regras de negócio via DDL
-- =====================================================================

DROP TABLE IF EXISTS emprestimo CASCADE;
DROP TABLE IF EXISTS exemplar   CASCADE;
DROP TABLE IF EXISTS escreve    CASCADE;
DROP TABLE IF EXISTS livro      CASCADE;
DROP TABLE IF EXISTS autor      CASCADE;
DROP TABLE IF EXISTS categoria  CASCADE;
DROP TABLE IF EXISTS editora    CASCADE;
DROP TABLE IF EXISTS usuario    CASCADE;

-- ---------------------------------------------------------------------
-- EDITORA (entidade forte)
-- ---------------------------------------------------------------------
CREATE TABLE editora (
    cod_editora  SERIAL       PRIMARY KEY,
    nome         VARCHAR(100) NOT NULL,
    cidade       VARCHAR(80)  NOT NULL,
    CONSTRAINT uq_editora_nome UNIQUE (nome),
    CONSTRAINT ck_editora_nome CHECK (length(trim(nome)) > 0)
);

-- ---------------------------------------------------------------------
-- CATEGORIA (entidade forte)
-- ---------------------------------------------------------------------
CREATE TABLE categoria (
    cod_categoria SERIAL      PRIMARY KEY,
    nome          VARCHAR(60) NOT NULL,
    CONSTRAINT uq_categoria_nome UNIQUE (nome),
    CONSTRAINT ck_categoria_nome CHECK (length(trim(nome)) > 0)
);

-- ---------------------------------------------------------------------
-- AUTOR (entidade forte)
-- ---------------------------------------------------------------------
CREATE TABLE autor (
    cod_autor     SERIAL       PRIMARY KEY,
    nome          VARCHAR(100) NOT NULL,
    nacionalidade VARCHAR(50),
    CONSTRAINT ck_autor_nome CHECK (length(trim(nome)) > 0)
);

-- ---------------------------------------------------------------------
-- LIVRO (entidade forte)
--   publica   : EDITORA 1:N LIVRO   -> FK cod_editora
--   classifica: CATEGORIA 1:N LIVRO -> FK cod_categoria
-- ---------------------------------------------------------------------
CREATE TABLE livro (
    cod_livro     SERIAL       PRIMARY KEY,
    isbn          VARCHAR(13)  NOT NULL,
    titulo        VARCHAR(200) NOT NULL,
    ano_public    INTEGER      NOT NULL,
    cod_editora   INTEGER      NOT NULL,
    cod_categoria INTEGER      NOT NULL,
    CONSTRAINT uq_livro_isbn UNIQUE (isbn),
    -- ISBN-10 ou ISBN-13, somente dígitos (ISBN-10 pode terminar em X)
    CONSTRAINT ck_livro_isbn CHECK (isbn ~ '^([0-9]{9}[0-9X]|[0-9]{13})$'),
    CONSTRAINT ck_livro_ano  CHECK (ano_public BETWEEN 1450 AND 2100),
    CONSTRAINT fk_livro_editora   FOREIGN KEY (cod_editora)
        REFERENCES editora (cod_editora) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_livro_categoria FOREIGN KEY (cod_categoria)
        REFERENCES categoria (cod_categoria) ON UPDATE CASCADE ON DELETE RESTRICT
);

-- ---------------------------------------------------------------------
-- ESCREVE (relacionamento N:N LIVRO x AUTOR, com atributo Ordem)
-- ---------------------------------------------------------------------
CREATE TABLE escreve (
    cod_livro INTEGER  NOT NULL,
    cod_autor INTEGER  NOT NULL,
    ordem     SMALLINT NOT NULL DEFAULT 1,
    CONSTRAINT pk_escreve PRIMARY KEY (cod_livro, cod_autor),
    -- dois autores não podem ocupar a mesma posição no mesmo livro
    CONSTRAINT uq_escreve_ordem UNIQUE (cod_livro, ordem),
    CONSTRAINT ck_escreve_ordem CHECK (ordem >= 1),
    CONSTRAINT fk_escreve_livro FOREIGN KEY (cod_livro)
        REFERENCES livro (cod_livro) ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_escreve_autor FOREIGN KEY (cod_autor)
        REFERENCES autor (cod_autor) ON UPDATE CASCADE ON DELETE RESTRICT
);

-- ---------------------------------------------------------------------
-- EXEMPLAR (entidade fraca de LIVRO, relacionamento identificador "possui")
--   chave parcial: num_exemplar (1, 2, 3... sequencial por livro, gerado
--   por trigger). PK = (cod_livro, num_exemplar)
-- ---------------------------------------------------------------------
CREATE TABLE exemplar (
    cod_livro       INTEGER     NOT NULL,
    num_exemplar    INTEGER     NOT NULL,
    data_aquisicao  DATE        NOT NULL DEFAULT CURRENT_DATE,
    situacao        VARCHAR(12) NOT NULL DEFAULT 'Disponivel',
    CONSTRAINT pk_exemplar PRIMARY KEY (cod_livro, num_exemplar),
    CONSTRAINT ck_exemplar_num CHECK (num_exemplar >= 1),
    CONSTRAINT ck_exemplar_situacao
        CHECK (situacao IN ('Disponivel', 'Emprestado', 'Manutencao', 'Extraviado')),
    CONSTRAINT ck_exemplar_aquisicao CHECK (data_aquisicao <= CURRENT_DATE),
    CONSTRAINT fk_exemplar_livro FOREIGN KEY (cod_livro)
        REFERENCES livro (cod_livro) ON UPDATE CASCADE ON DELETE CASCADE
);

-- ---------------------------------------------------------------------
-- USUARIO (entidade forte)
-- ---------------------------------------------------------------------
CREATE TABLE usuario (
    matricula VARCHAR(12)  PRIMARY KEY,
    nome      VARCHAR(100) NOT NULL,
    email     VARCHAR(120) NOT NULL,
    telefone  VARCHAR(20),
    tipo      VARCHAR(10)  NOT NULL DEFAULT 'Aluno',
    situacao  VARCHAR(10)  NOT NULL DEFAULT 'Ativo',
    CONSTRAINT uq_usuario_email UNIQUE (email),
    CONSTRAINT ck_usuario_email CHECK (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    CONSTRAINT ck_usuario_matricula CHECK (matricula ~ '^[0-9]{4,12}$'),
    CONSTRAINT ck_usuario_tipo CHECK (tipo IN ('Aluno', 'Professor', 'Servidor')),
    CONSTRAINT ck_usuario_situacao CHECK (situacao IN ('Ativo', 'Bloqueado', 'Inativo'))
);

-- ---------------------------------------------------------------------
-- EMPRESTIMO (entidade fraca de EXEMPLAR e USUARIO)
--   relacionamentos identificadores: "é emprestado em" e "realiza"
--   chave parcial: (data_emprestimo, hora)
--   PK = (cod_livro, num_exemplar, matricula, data_emprestimo, hora)
-- ---------------------------------------------------------------------
CREATE TABLE emprestimo (
    cod_livro        INTEGER      NOT NULL,
    num_exemplar     INTEGER      NOT NULL,
    matricula        VARCHAR(12)  NOT NULL,
    data_emprestimo  DATE         NOT NULL DEFAULT CURRENT_DATE,
    hora             TIME(0)      NOT NULL DEFAULT LOCALTIME(0),
    data_prevista    DATE         NOT NULL,           -- preenchida por trigger se omitida
    data_devolucao   DATE,                            -- NULL = empréstimo em aberto
    multa            NUMERIC(8,2) NOT NULL DEFAULT 0, -- calculada por trigger
    CONSTRAINT pk_emprestimo
        PRIMARY KEY (cod_livro, num_exemplar, matricula, data_emprestimo, hora),
    CONSTRAINT ck_emprestimo_prevista  CHECK (data_prevista > data_emprestimo),
    CONSTRAINT ck_emprestimo_devolucao
        CHECK (data_devolucao IS NULL OR data_devolucao >= data_emprestimo),
    CONSTRAINT ck_emprestimo_multa CHECK (multa >= 0),
    CONSTRAINT fk_emprestimo_exemplar FOREIGN KEY (cod_livro, num_exemplar)
        REFERENCES exemplar (cod_livro, num_exemplar) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_emprestimo_usuario FOREIGN KEY (matricula)
        REFERENCES usuario (matricula) ON UPDATE CASCADE ON DELETE RESTRICT
);

-- índices de apoio às consultas e triggers
CREATE INDEX ix_livro_editora      ON livro (cod_editora);
CREATE INDEX ix_livro_categoria    ON livro (cod_categoria);
CREATE INDEX ix_escreve_autor      ON escreve (cod_autor);
CREATE INDEX ix_emprestimo_usuario ON emprestimo (matricula);
-- no máximo UM empréstimo em aberto por exemplar
CREATE UNIQUE INDEX uq_emprestimo_aberto
    ON emprestimo (cod_livro, num_exemplar) WHERE data_devolucao IS NULL;
