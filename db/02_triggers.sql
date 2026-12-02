-- =====================================================================
-- 02_triggers.sql : regras de negócio implementadas com triggers
-- (no PostgreSQL, triggers BEFORE da mesma tabela disparam em ordem
--  alfabética do nome; por isso os prefixos numéricos)
-- =====================================================================

-- ---------------------------------------------------------------------
-- T1. Gera Num_Exemplar sequencial por livro (1, 2, 3, ...)
--     A chave parcial da entidade fraca EXEMPLAR é calculada pelo banco.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_exemplar_numero() RETURNS trigger AS $$
BEGIN
    -- trava a linha do livro para evitar dois inserts com o mesmo número
    PERFORM 1 FROM livro WHERE cod_livro = NEW.cod_livro FOR UPDATE;
    SELECT COALESCE(MAX(num_exemplar), 0) + 1
      INTO NEW.num_exemplar
      FROM exemplar
     WHERE cod_livro = NEW.cod_livro;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_exemplar_numero
BEFORE INSERT ON exemplar
FOR EACH ROW EXECUTE FUNCTION fn_exemplar_numero();

-- ---------------------------------------------------------------------
-- T2. Calcula a data prevista de devolução conforme o tipo de usuário
--     Aluno: 14 dias | Servidor: 21 dias | Professor: 30 dias
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_emprestimo_data_prevista() RETURNS trigger AS $$
DECLARE
    v_tipo usuario.tipo%TYPE;
BEGIN
    IF NEW.data_prevista IS NULL THEN
        SELECT tipo INTO v_tipo FROM usuario WHERE matricula = NEW.matricula;
        NEW.data_prevista := NEW.data_emprestimo + CASE v_tipo
                                 WHEN 'Professor' THEN 30
                                 WHEN 'Servidor'  THEN 21
                                 ELSE 14
                             END;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_emp_1_data_prevista
BEFORE INSERT ON emprestimo
FOR EACH ROW EXECUTE FUNCTION fn_emprestimo_data_prevista();

-- ---------------------------------------------------------------------
-- T3. Impede emprestar um exemplar que não está disponível
--     (já emprestado, em manutenção ou extraviado)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_emprestimo_exemplar_disponivel() RETURNS trigger AS $$
DECLARE
    v_situacao exemplar.situacao%TYPE;
BEGIN
    IF NEW.data_devolucao IS NULL THEN
        SELECT situacao INTO v_situacao
          FROM exemplar
         WHERE cod_livro = NEW.cod_livro AND num_exemplar = NEW.num_exemplar
           FOR UPDATE;
        IF v_situacao IS DISTINCT FROM 'Disponivel' THEN
            RAISE EXCEPTION 'Exemplar %/% não está disponível (situação: %).',
                NEW.cod_livro, NEW.num_exemplar, COALESCE(v_situacao, 'inexistente');
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_emp_2_exemplar_disponivel
BEFORE INSERT ON emprestimo
FOR EACH ROW EXECUTE FUNCTION fn_emprestimo_exemplar_disponivel();

-- ---------------------------------------------------------------------
-- T4. Bloqueia empréstimo para usuário que não está Ativo ou que possui
--     empréstimo em atraso (em aberto e com data prevista vencida)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_emprestimo_usuario_apto() RETURNS trigger AS $$
DECLARE
    v_situacao usuario.situacao%TYPE;
    v_atrasos  INTEGER;
BEGIN
    IF NEW.data_devolucao IS NULL THEN
        SELECT situacao INTO v_situacao FROM usuario WHERE matricula = NEW.matricula;
        IF v_situacao <> 'Ativo' THEN
            RAISE EXCEPTION 'Usuário % está % e não pode pegar livros.',
                NEW.matricula, v_situacao;
        END IF;

        SELECT COUNT(*) INTO v_atrasos
          FROM emprestimo
         WHERE matricula = NEW.matricula
           AND data_devolucao IS NULL
           AND data_prevista < CURRENT_DATE;
        IF v_atrasos > 0 THEN
            RAISE EXCEPTION 'Usuário % possui % empréstimo(s) em atraso. Devolva antes de pegar outro.',
                NEW.matricula, v_atrasos;
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_emp_3_usuario_apto
BEFORE INSERT ON emprestimo
FOR EACH ROW EXECUTE FUNCTION fn_emprestimo_usuario_apto();

-- ---------------------------------------------------------------------
-- T5. Limita a quantidade de empréstimos em aberto por usuário
--     Aluno: 3 | Servidor: 4 | Professor: 5
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_emprestimo_limite() RETURNS trigger AS $$
DECLARE
    v_tipo   usuario.tipo%TYPE;
    v_limite INTEGER;
    v_ativos INTEGER;
BEGIN
    IF NEW.data_devolucao IS NULL THEN
        SELECT tipo INTO v_tipo FROM usuario WHERE matricula = NEW.matricula;
        v_limite := CASE v_tipo WHEN 'Professor' THEN 5 WHEN 'Servidor' THEN 4 ELSE 3 END;

        SELECT COUNT(*) INTO v_ativos
          FROM emprestimo
         WHERE matricula = NEW.matricula AND data_devolucao IS NULL;

        IF v_ativos >= v_limite THEN
            RAISE EXCEPTION 'Usuário % (%) já possui % empréstimos em aberto (limite: %).',
                NEW.matricula, v_tipo, v_ativos, v_limite;
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_emp_4_limite
BEFORE INSERT ON emprestimo
FOR EACH ROW EXECUTE FUNCTION fn_emprestimo_limite();

-- ---------------------------------------------------------------------
-- T6. Calcula a multa na devolução: R$ 1,50 por dia de atraso
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_emprestimo_multa() RETURNS trigger AS $$
BEGIN
    IF NEW.data_devolucao IS NULL THEN
        NEW.multa := 0;
    ELSE
        NEW.multa := GREATEST(NEW.data_devolucao - NEW.data_prevista, 0) * 1.50;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_emp_5_multa
BEFORE INSERT OR UPDATE ON emprestimo
FOR EACH ROW EXECUTE FUNCTION fn_emprestimo_multa();

-- ---------------------------------------------------------------------
-- T7. Mantém a situação do exemplar sincronizada com os empréstimos
--     empréstimo aberto  -> 'Emprestado'
--     devolução/remoção  -> 'Disponivel'
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_emprestimo_situacao_exemplar() RETURNS trigger AS $$
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') AND OLD.data_devolucao IS NULL THEN
        UPDATE exemplar SET situacao = 'Disponivel'
         WHERE cod_livro = OLD.cod_livro AND num_exemplar = OLD.num_exemplar
           AND situacao = 'Emprestado';
    END IF;
    IF TG_OP IN ('INSERT', 'UPDATE') AND NEW.data_devolucao IS NULL THEN
        UPDATE exemplar SET situacao = 'Emprestado'
         WHERE cod_livro = NEW.cod_livro AND num_exemplar = NEW.num_exemplar;
    END IF;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_emp_6_situacao_exemplar
AFTER INSERT OR UPDATE OR DELETE ON emprestimo
FOR EACH ROW EXECUTE FUNCTION fn_emprestimo_situacao_exemplar();

-- ---------------------------------------------------------------------
-- T8. Protege a situação do exemplar: não é possível cadastrá-lo ou
--     marcá-lo como 'Emprestado' manualmente, nem tirá-lo de 'Emprestado'
--     enquanto houver empréstimo em aberto (só o trigger T7 faz isso).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_exemplar_protege_situacao() RETURNS trigger AS $$
BEGIN
    IF pg_trigger_depth() > 1
       OR (TG_OP = 'UPDATE' AND NEW.situacao = OLD.situacao) THEN
        RETURN NEW;   -- alteração feita pelo T7 ou sem mudança de situação
    END IF;
    IF NEW.situacao = 'Emprestado' THEN
        RAISE EXCEPTION 'Situação "Emprestado" é definida automaticamente ao registrar um empréstimo.';
    END IF;
    IF TG_OP = 'UPDATE' AND EXISTS (SELECT 1 FROM emprestimo
                WHERE cod_livro = NEW.cod_livro AND num_exemplar = NEW.num_exemplar
                  AND data_devolucao IS NULL) THEN
        RAISE EXCEPTION 'Exemplar %/% tem empréstimo em aberto; registre a devolução primeiro.',
            NEW.cod_livro, NEW.num_exemplar;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_exemplar_protege_situacao
BEFORE INSERT OR UPDATE ON exemplar
FOR EACH ROW EXECUTE FUNCTION fn_exemplar_protege_situacao();
