# WhatsApp AI Agent — Template n8n

> Template de agente de IA para WhatsApp em n8n, extraído de um agente em produção. Debounce de mensagens em Redis, conhecimento em PostgreSQL, comandos de administração pelo próprio WhatsApp e transferência para atendente humano.

[English version](README.en.md)

---

## O problema

Montar um agente de IA no WhatsApp parece simples até o primeiro cliente real conversar com ele. Aí aparecem os problemas que nenhum tutorial menciona:

- **As pessoas escrevem picotado.** "oi" / "boa tarde" / "queria saber" / "sobre o serviço" — quatro mensagens em seis segundos. Um agente ingênuo responde quatro vezes, e cada resposta ignora o que veio depois.
- **O conhecimento fica preso no prompt.** Mudou um preço? Editar o workflow, testar, publicar.
- **Não há como desligar.** O cliente quer falar com um humano e o bot continua respondendo por cima.
- **O atendente não sabe o que aconteceu.** A conversa é transferida sem contexto.

Este template resolve esses quatro pontos. Ele não é um exemplo didático: é a estrutura de um agente que atende clientes reais, com as marcas e as regras de negócio removidas.

---

## Arquitetura

```mermaid
flowchart TB
    W[WhatsApp] --> EV[Evolution API]
    EV -->|webhook| F

    subgraph N8N[n8n]
        F[Filtrar e extrair dados] --> NT{Nao-texto?}
        NT -->|sim| RESP1[Resposta padronizada]
        NT -->|nao| CMD{Comando de admin?}
        CMD -->|sim| ADM[Pausar / religar / cadastrar]
        CMD -->|nao| BV{Contato novo?}
        BV -->|sim| WELC[Sequencia de boas-vindas]
        BV -->|nao| DEB[Debounce]
        DEB --> AI[AI Agent]
        AI --> ENC{Tag ENCERRAR?}
        ENC -->|sim| HAND[Resumo ao atendente]
        ENC -->|nao| OUT[Enviar resposta]
    end

    DEB <--> RD[(Redis)]
    AI <--> PG[(PostgreSQL)]
    OUT --> EV
```

---

## O padrão de debounce

É a peça central, e a que mais dá trabalho para acertar do zero. A analogia é a de um **guarda-volumes com senha**:

```mermaid
sequenceDiagram
    participant C as Cliente
    participant R as Redis
    participant W as Workflow

    C->>W: "oi"
    W->>R: acumula no guarda-volumes
    W->>R: registra senha A
    Note over W: espera 10s
    C->>W: "queria saber sobre o servico"
    W->>R: acumula no guarda-volumes
    W->>R: registra senha B (sobrescreve A)
    Note over W: espera 10s
    W->>R: a senha ainda e A?
    Note over W: nao — descarta esta execucao
    W->>R: a senha ainda e B?
    Note over W: sim — segue
    W->>R: pega o texto completo
    W->>C: uma unica resposta, ao pedido inteiro
```

Cada mensagem que chega é acrescentada a uma lista no Redis e registra uma senha nova. Depois da espera, a execução confere se **ainda é a dona da senha**. Se outra mensagem chegou nesse meio-tempo, ela se descarta sozinha — sem resposta duplicada, sem condição de corrida, sem fila externa.

O resultado é que o cliente escreve como escreveria para uma pessoa, e recebe uma resposta só, considerando tudo o que disse.

---

## O que está incluído

| Recurso | Como funciona |
|---|---|
| **Debounce de mensagens** | Acumulação em Redis com descarte de execução obsoleta (10 s, ajustável) |
| **Conhecimento em banco** | Três tabelas injetadas no prompt em tempo de execução — mudar um preço é um `UPDATE`, não um deploy |
| **Memória de conversa** | Histórico por contato em Redis, com a resposta do agente gravada de volta |
| **Boas-vindas controladas** | Sequência fixa enviada pelo workflow, não pelo modelo, com marcação em banco para não repetir |
| **Comandos de admin** | Pausar e religar o agente, cadastrar contato — pelo próprio WhatsApp, sem abrir o n8n |
| **Transferência para humano** | O modelo emite `[ENCERRAR]`; o workflow remove a tag da resposta e notifica o atendente com um resumo |
| **TTL de encerramento** | Atendimento encerrado fica 12 h em silêncio, para o humano assumir sem o bot atropelar |
| **Mensagens não-texto** | Áudio, imagem, vídeo, sticker, localização, contato e documento tratados com resposta adequada |
| **Interruptor global** | Uma linha no banco liga e desliga o agente inteiro |

---

## Requisitos

- n8n (self-hosted ou cloud) com acesso a nós de código
- [Evolution API](https://github.com/EvolutionAPI/evolution-api) conectada a um número de WhatsApp
- PostgreSQL 14+
- Redis
- Uma chave de API de um modelo de linguagem (o template usa Anthropic; trocar o nó de modelo basta para usar outro)

---

## Instalação

**1. Banco de dados**

```bash
createdb meu_agente
psql -U postgres -d meu_agente -f sql/schema.sql
```

O schema já vem com dados de exemplo, para o agente responder algo desde o primeiro teste.

**2. Credenciais no n8n**

Crie antes de importar o workflow:

- **PostgreSQL** — apontando para o banco criado acima
- **Redis**
- **Anthropic** (ou o provedor do modelo que preferir)

**3. Importar o workflow**

n8n → **Import from File** → `workflow/whatsapp-agent-template.json`

**4. Substituir os marcadores**

Procure no workflow por `SUBSTITUA_` e preencha:

| Marcador | O que é |
|---|---|
| `SUBSTITUA_EVOLUTION` | Host da sua Evolution API |
| `SUBSTITUA_INSTANCIA` | Nome da instância do WhatsApp |
| `SUBSTITUA_APIKEY` | Chave da Evolution — veja a nota de segurança abaixo |

Os números de administrador estão como `5500000000001`, `5500000000002` e `5500000000003` nos nós de código e nos comandos. Troque pelos reais (só dígitos, com DDI).

**5. Webhook**

No nó de webhook, copie a URL de produção e configure-a na sua instância da Evolution, no evento `messages.upsert`.

**6. Personalizar**

Preencha as três tabelas de conhecimento e edite o prompt de sistema no nó **AI Agent**. Os marcadores `SUBSTITUA` no prompt indicam o que precisa ser definido: identidade, tom e região de atuação.

---

## Nota de segurança

A chave da Evolution aparece nos nós HTTP como header. **A prática recomendada é criar uma credencial do tipo Header Auth no n8n** (nome `apikey`, valor a sua chave) e apontar os nós para ela, em vez de deixar o valor dentro do workflow.

O motivo é direto: chave embutida no workflow vai junto em todo export, e um export compartilhado sem revisão vaza a chave. Credencial fica no cofre criptografado do n8n e não sai no JSON.

Vale também usar o **token da instância** em vez da chave global da Evolution: a chave global dá acesso a todas as instâncias do servidor; o token da instância, apenas a uma.

---

## Estrutura do repositório

```
workflow/
  whatsapp-agent-template.json   # 89 nos, pronto para importar
sql/
  schema.sql                     # 7 tabelas comentadas, com dados de exemplo
.env.exemplo                     # variaveis necessarias
```

---

## Status e limitações

- **Transcrição de áudio não incluída.** Hoje o agente responde a áudios pedindo texto. Integrar transcrição é a próxima evolução prevista.
- **A chave da Evolution vem como header nos nós HTTP**, refletindo a implementação original. Migrar para credencial é o primeiro ajuste recomendado (ver acima).
- **A Evolution API não é oficial.** Ela se conecta ao WhatsApp como um dispositivo pareado. É gratuita e não cobra por mensagem, mas existe risco de bloqueio do número se o comportamento parecer spam, e o protocolo pode mudar sem aviso. Para uso reativo — responder quem escreveu primeiro — o risco é baixo. Para disparo em massa, considere a API oficial da Meta.
- **Testado com n8n self-hosted.** Versões diferentes podem exigir ajuste de algum parâmetro de nó.
- O prompt de sistema é um **esqueleto neutro**: mantém a estrutura em tags que funciona bem com os modelos atuais, mas o conteúdo precisa ser escrito para o seu negócio.

---

## Origem

Este template foi extraído de um agente em produção que atende clientes reais. Marcas, nomes, telefones, credenciais e todo o conteúdo de negócio foram removidos — o que permanece é a arquitetura, que é o que se reaproveita.

O mesmo padrão sustenta agentes em quatro domínios diferentes: serviços veterinários, coleta de recicláveis, consultoria em engenharia elétrica e agendamento interno.

---

## Licença

MIT — use, modifique e distribua à vontade.

## Autor

**César Alves** — Engenheiro Ambiental e Sanitarista, atuando com automação e agentes de IA.
[LinkedIn](https://linkedin.com/in/cesar-ai) · [GitHub](https://github.com/cesarslacklife)
