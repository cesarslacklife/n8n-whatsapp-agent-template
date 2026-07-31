-- ============================================================================
-- WhatsApp AI Agent - Template
-- Schema PostgreSQL
-- ----------------------------------------------------------------------------
-- Sete tabelas. Tres alimentam o prompt do agente (conhecimento, modelos de
-- conversa e exemplos), duas controlam o fluxo de boas-vindas, uma guarda as
-- mensagens fixas enviadas pelo workflow e uma e o interruptor global do bot.
--
-- Uso:
--   createdb meu_agente
--   psql -U postgres -d meu_agente -f schema.sql
-- ============================================================================

-- Atualiza automaticamente a coluna atualizado_em em cada UPDATE.
CREATE OR REPLACE FUNCTION atualizar_timestamp() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    NEW.atualizado_em = NOW();
    RETURN NEW;
END;
$$;


-- ----------------------------------------------------------------------------
-- 1. CONHECIMENTO DO AGENTE
--    Injetado no prompt em tempo de execucao. Editar aqui muda o
--    comportamento do agente sem tocar no workflow.
-- ----------------------------------------------------------------------------

-- Fatos sobre os servicos: o que e, como funciona, precos, prazos, regras.
-- O agente so afirma o que estiver aqui.
CREATE TABLE base_conhecimento (
    id            serial PRIMARY KEY,
    servico       varchar(50)  NOT NULL,   -- chave do servico (ex.: 'consultoria')
    categoria     varchar(100) NOT NULL,   -- agrupador (ex.: 'precos', 'prazos')
    titulo        varchar(200),
    conteudo      text NOT NULL,
    ativo         boolean DEFAULT true,
    criado_em     timestamp DEFAULT now(),
    atualizado_em timestamp DEFAULT now()
);
CREATE INDEX idx_base_servico ON base_conhecimento (servico);
CREATE TRIGGER trg_base_update BEFORE UPDATE ON base_conhecimento
    FOR EACH ROW EXECUTE FUNCTION atualizar_timestamp();


-- Como a conversa de cada servico deve caminhar: objetivo, pontos a levantar
-- e o roteiro esperado. E o "mapa" que o agente segue.
CREATE TABLE modelos_conversa_servico (
    servico       text PRIMARY KEY,
    nome_exibicao text NOT NULL,
    descricao     text,
    objetivo      text,
    pontos_chave  text,
    fluxo_modelo  text NOT NULL,
    ordem         integer DEFAULT 0 NOT NULL,
    ativo         boolean DEFAULT true NOT NULL,
    atualizado_em timestamptz DEFAULT now() NOT NULL
);


-- Dialogos de referencia. Servem de molde de ESTILO, nao de conteudo:
-- ensinam o tom, o tamanho das mensagens e o ritmo da conversa.
CREATE TABLE exemplos_conversa_servico (
    id                serial PRIMARY KEY,
    servico           text NOT NULL
                      REFERENCES modelos_conversa_servico(servico) ON DELETE CASCADE,
    cenario_titulo    text NOT NULL,
    cenario_descricao text,
    dialogo           text NOT NULL,
    ordem             integer DEFAULT 0 NOT NULL,
    ativo             boolean DEFAULT true NOT NULL,
    atualizado_em     timestamptz DEFAULT now() NOT NULL
);
CREATE INDEX idx_exemplos_servico_ordem ON exemplos_conversa_servico (servico, ordem);


-- ----------------------------------------------------------------------------
-- 2. MENSAGENS FIXAS
--    Enviadas pelo proprio workflow, sem passar pelo modelo. Garantem que a
--    apresentacao inicial seja sempre identica e previsivel.
-- ----------------------------------------------------------------------------

-- Sequencia de boas-vindas e outras mensagens fixas. Varias linhas com a
-- mesma 'chave' formam uma sequencia, enviada na ordem de 'ordem'.
-- Para tipos de midia, 'conteudo' recebe a URL ou o base64.
CREATE TABLE bot_mensagens (
    chave         text PRIMARY KEY,        -- ex.: 'boas_vindas'
    tipo          text NOT NULL,
    conteudo      text NOT NULL,
    caption       text,
    ordem         integer DEFAULT 0 NOT NULL,
    ativo         boolean DEFAULT true NOT NULL,
    descricao     text,
    atualizado_em timestamptz DEFAULT now() NOT NULL,
    CONSTRAINT bot_mensagens_tipo_check
        CHECK (tipo IN ('text', 'image', 'audio', 'video', 'document'))
);
CREATE INDEX idx_bot_mensagens_chave_ordem ON bot_mensagens (chave, ordem);


-- ----------------------------------------------------------------------------
-- 3. CONTROLE DE CONTATOS
-- ----------------------------------------------------------------------------

-- Quem ja recebeu as boas-vindas. Impede que um cliente recorrente seja
-- apresentado ao bot toda vez que voltar a falar.
CREATE TABLE contatos_boas_vindas (
    contact_number          text PRIMARY KEY,
    push_name               text,
    primeiro_contato_em     timestamptz DEFAULT now() NOT NULL,
    boas_vindas_enviadas_em timestamptz DEFAULT now() NOT NULL
);


-- Contatos ja conhecidos da empresa (base pre-existente). Entram direto no
-- atendimento, sem passar pela apresentacao inicial.
CREATE TABLE clientes_cadastrados (
    id        serial PRIMARY KEY,
    telefone  varchar(20) NOT NULL UNIQUE,
    nome      varchar(200),
    criado_em timestamp DEFAULT now()
);
CREATE INDEX idx_cadastrados_telefone ON clientes_cadastrados (telefone);


-- ----------------------------------------------------------------------------
-- 4. ESTADO GLOBAL
-- ----------------------------------------------------------------------------

-- Interruptor geral. Um admin pausa e religa o agente pelo WhatsApp, sem
-- precisar entrar no n8n. Linha unica (id = 1).
CREATE TABLE estado_bot (
    id            serial PRIMARY KEY,
    ativo         boolean DEFAULT true,
    atualizado_em timestamp DEFAULT now()
);

INSERT INTO estado_bot (id, ativo) VALUES (1, true)
    ON CONFLICT (id) DO NOTHING;


-- ============================================================================
-- DADOS DE EXEMPLO
-- Substitua pelo conteudo do seu negocio.
-- ============================================================================

INSERT INTO modelos_conversa_servico
    (servico, nome_exibicao, descricao, objetivo, pontos_chave, fluxo_modelo, ordem)
VALUES
    ('exemplo',
     'Servico de Exemplo',
     'Descreva aqui o que este servico e.',
     'Entender a necessidade do cliente e encaminhar ao atendente humano.',
     'Qual a necessidade; qual a urgencia; qual a regiao.',
     '1. Entender o pedido. 2. Levantar os pontos-chave. 3. Explicar como funciona. 4. Encaminhar ao atendente.',
     1);

INSERT INTO base_conhecimento (servico, categoria, titulo, conteudo) VALUES
    ('exemplo', 'geral',  'O que e',        'Descreva o servico em poucas linhas.'),
    ('exemplo', 'precos', 'Como cobramos',  'Explique o modelo de cobranca, ou diga que depende de avaliacao.');

INSERT INTO exemplos_conversa_servico (servico, cenario_titulo, dialogo, ordem) VALUES
    ('exemplo',
     'Primeiro contato pedindo informacao',
     E'Cliente: oi, queria saber sobre o servico\nAgente: Oi! Claro. Me conta rapidinho o que voce precisa que eu te explico como funciona.',
     1);

INSERT INTO bot_mensagens (chave, tipo, conteudo, ordem, descricao) VALUES
    ('boas_vindas', 'text', 'Oi! Aqui e a Ana, assistente virtual da Empresa Exemplo. Como posso te ajudar?', 1, 'Primeira mensagem enviada a contatos novos');
