-- ============================================================
-- Pilates Bot — Schema inicial do PostgreSQL
-- Executado automaticamente pelo Docker na primeira inicialização
-- ============================================================

-- Extensão para UUIDs e criptografia de dados sensíveis (LGPD)
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ------------------------------------------------------------
-- clientes
-- Cadastro completo coletado pelo bot durante o fluxo de fechamento
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS clientes (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    whatsapp_id     TEXT NOT NULL UNIQUE,           -- remoteJid (ex: 5551999999999@s.whatsapp.net)
    nome_completo   TEXT NOT NULL,
    cpf             TEXT,                            -- armazenado criptografado via pgcrypto em produção
    data_nascimento DATE,
    telefone        TEXT,
    plano_escolhido TEXT,
    anamnese        JSONB,                           -- { possui_condicao, descricao, gestante, lesao_recente }
    comprovante_url TEXT,                            -- URL do MinIO
    ativo           BOOLEAN DEFAULT TRUE,
    criado_em       TIMESTAMPTZ DEFAULT NOW(),
    atualizado_em   TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_clientes_whatsapp ON clientes(whatsapp_id);

-- ------------------------------------------------------------
-- sessoes
-- Estado persistente de cada conversa (complementa o Redis)
-- Redis: estado quente (TTL 24h). Postgres: histórico permanente.
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS sessoes (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    whatsapp_id     TEXT NOT NULL,
    sessao_id       TEXT NOT NULL UNIQUE,           -- sess_{remoteJid}_{timestamp}
    iniciada_em     TIMESTAMPTZ DEFAULT NOW(),
    encerrada_em    TIMESTAMPTZ,
    ultimo_intent   TEXT,
    fallback_count  INTEGER DEFAULT 0,
    human_takeover  BOOLEAN DEFAULT FALSE,
    dados_coleta    JSONB DEFAULT '{}',             -- dados parcialmente coletados durante a sessão
    FOREIGN KEY (whatsapp_id) REFERENCES clientes(whatsapp_id) ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX IF NOT EXISTS idx_sessoes_whatsapp ON sessoes(whatsapp_id);
CREATE INDEX IF NOT EXISTS idx_sessoes_iniciada ON sessoes(iniciada_em DESC);

-- ------------------------------------------------------------
-- interesses_agendamento
-- Intenções de agendar coletadas pelo bot — dona confirma manualmente
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS interesses_agendamento (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    whatsapp_id     TEXT NOT NULL,
    nome_contato    TEXT,
    modalidade      TEXT,                           -- pilates_solo | pilates_aparelho | funcional | fisioterapia
    disponibilidade TEXT,                           -- texto livre com dias/horários preferidos
    status          TEXT DEFAULT 'pendente',        -- pendente | confirmado | cancelado | expirado
    criado_em       TIMESTAMPTZ DEFAULT NOW(),
    tratado_em      TIMESTAMPTZ,
    notas           TEXT
);

CREATE INDEX IF NOT EXISTS idx_interesses_whatsapp ON interesses_agendamento(whatsapp_id);
CREATE INDEX IF NOT EXISTS idx_interesses_status   ON interesses_agendamento(status);

-- ------------------------------------------------------------
-- cancelamentos
-- Registro de solicitações de cancelamento processadas pelo bot
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS cancelamentos (
    id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    whatsapp_id     TEXT NOT NULL,
    data_aula       TIMESTAMPTZ,                    -- horário da aula a cancelar (ISO 8601)
    solicitado_em   TIMESTAMPTZ DEFAULT NOW(),
    permitido       BOOLEAN,                        -- resultado da regra das 4h
    motivo_bloqueio TEXT,                           -- antecedencia_insuficiente | aula_no_passado | evento_nao_encontrado
    horas_restantes NUMERIC(5,1),
    status          TEXT DEFAULT 'solicitado'       -- solicitado | aprovado | negado
);

CREATE INDEX IF NOT EXISTS idx_cancelamentos_whatsapp ON cancelamentos(whatsapp_id);

-- ------------------------------------------------------------
-- logs_conversa
-- Log completo de todas as mensagens trocadas (entrada + saída)
-- Útil para auditoria, ajuste do prompt e debugging
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS logs_conversa (
    id              BIGSERIAL PRIMARY KEY,
    whatsapp_id     TEXT NOT NULL,
    sessao_id       TEXT,
    direcao         TEXT NOT NULL CHECK (direcao IN ('entrada', 'saida')),
    tipo_midia      TEXT DEFAULT 'texto',           -- texto | imagem | pdf | audio
    conteudo        TEXT,                           -- texto da mensagem ou descrição da mídia
    intent_detectado TEXT,
    payload_ia      JSONB,                          -- bloco JSON_PAYLOAD retornado pelo Gemini
    criado_em       TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_logs_whatsapp  ON logs_conversa(whatsapp_id);
CREATE INDEX IF NOT EXISTS idx_logs_sessao    ON logs_conversa(sessao_id);
CREATE INDEX IF NOT EXISTS idx_logs_criado    ON logs_conversa(criado_em DESC);

-- Particionamento mensal recomendado para escala — omitido aqui por simplicidade

-- ------------------------------------------------------------
-- Trigger: atualiza `atualizado_em` em clientes automaticamente
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION set_atualizado_em()
RETURNS TRIGGER AS $$
BEGIN
    NEW.atualizado_em = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_clientes_atualizado
    BEFORE UPDATE ON clientes
    FOR EACH ROW EXECUTE FUNCTION set_atualizado_em();
