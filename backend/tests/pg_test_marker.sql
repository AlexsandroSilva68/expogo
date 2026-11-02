-- Marcador do PostgreSQL DESCARTÁVEL dos testes (tests/db_guard.py).
-- Executado só na criação do container de docker-compose.test.yml.
-- O banco do painel nunca tem esta tabela.
CREATE TABLE expogo_disposable_test_marker (database_name text PRIMARY KEY);
INSERT INTO expogo_disposable_test_marker VALUES (current_database());
