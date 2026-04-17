# Pilates Bot — Agente WhatsApp para Estúdio de Pilates

Agente de atendimento automatizado via WhatsApp construído com Evolution API v2, n8n, Gemini 1.5 Flash, PostgreSQL, Redis e MinIO — 100% self-hosted, custo < R$30/mês (Hetzner) ou **gratuito** no Oracle Cloud Free Tier.

---

## Índice

1. [Estrutura do Projeto](#estrutura)
2. [Pré-requisitos Locais](#pre-requisitos)
3. [Como Rodar Localmente](#local)
4. [Criar Instância WhatsApp e Escanear QR Code](#whatsapp)
5. [Importar o Workflow no n8n](#n8n-workflow)
6. [Configurar Credenciais Google Calendar](#google-calendar)
7. [Placeholders para Substituir no System Prompt](#placeholders)
8. [Deploy em Produção](#deploy)
   - [Oracle Cloud Free Tier (GRATUITO — recomendado)](#oracle)
   - [Hetzner CX22 (~R$26/mês)](#hetzner)
   - [Railway / Render (gratuito com limitações)](#railway)
9. [Configurar Domínio e HTTPS com Caddy](#caddy)
10. [Checklist Final de Go-Live](#checklist)
11. [Custos e Limites](#custos)
12. [Perguntas Frequentes](#faq)

---

## Estrutura do Projeto <a name="estrutura"></a>

```
studio-whatsapp-agent/
├── docker-compose.yml        # Stack completa (Postgres, Redis, Evolution, n8n, MinIO, Caddy)
├── .env.example              # Variáveis de ambiente (copie para .env e preencha)
├── Caddyfile                 # Proxy reverso com HTTPS automático
├── system_prompt.txt         # System prompt da IA "Via" — copie no n8n
├── n8n_workflow.json         # Workflow n8n importável (23 nós)
├── sql/
│   └── init.sql              # Schema do banco (executado automaticamente pelo Docker)
└── scripts/
    ├── check_4h.js           # Lógica de verificação das 4h (referência — já está no workflow)
    └── rate_limit.js         # Anti-spam Redis (referência — já está no workflow)
```

---

## Pré-requisitos Locais <a name="pre-requisitos"></a>

- Docker Desktop 24+ e Docker Compose v2
- Git
- Conta Google Cloud (para Gemini API Key e Google Calendar Service Account)
- Número de WhatsApp dedicado para o estúdio (chip físico ou eSIM)

---

## Como Rodar Localmente <a name="local"></a>

```bash
# 1. Clone o repositório
git clone <url-do-repo> pilates-bot
cd pilates-bot

# 2. Configure as variáveis de ambiente
cp .env.example .env
# Edite o .env — campos obrigatórios para ambiente local:
#   POSTGRES_PASSWORD, REDIS_PASSWORD, REDIS_URL
#   EVOLUTION_API_KEY, GEMINI_API_KEY
#   N8N_ENCRYPTION_KEY (mínimo 32 chars)
#   MINIO_USER, MINIO_PASSWORD
#   OWNER_WHATSAPP
# Para rodar localmente, use:
#   EVOLUTION_URL=http://localhost:8080
#   N8N_HOST=localhost

# 3. Suba a stack
docker compose up -d

# 4. Acompanhe os logs
docker compose logs -f

# Serviços disponíveis após subir:
#   n8n:            http://localhost:5678
#   Evolution API:  http://localhost:8080
#   MinIO Console:  http://localhost:9001
```

### Criar bucket no MinIO

Após subir a stack, acesse http://localhost:9001, faça login com `MINIO_USER` / `MINIO_PASSWORD` e crie o bucket `pilates`.

Defina a política de acesso do bucket como **Public** (somente leitura) para que as URLs de comprovante funcionem.

---

## Criar Instância WhatsApp e Escanear QR Code <a name="whatsapp"></a>

```bash
# Substitua SEU_EVO_API_KEY pelo valor de EVOLUTION_API_KEY no .env
EVO_URL=http://localhost:8080
EVO_KEY=SEU_EVO_API_KEY

# 1. Criar instância
curl -s -X POST "$EVO_URL/instance/create" \
  -H "apikey: $EVO_KEY" \
  -H "Content-Type: application/json" \
  -d '{"instanceName": "pilates", "integration": "WHATSAPP-BAILEYS"}'

# 2. Conectar e gerar QR Code
curl -s "$EVO_URL/instance/connect/pilates" \
  -H "apikey: $EVO_KEY"

# 3. Abra no browser o endpoint abaixo e escaneie com o WhatsApp da dona:
# http://localhost:8080/instance/qrcode/pilates?image=true
```

> **Atenção:** use um número de WhatsApp dedicado ao estúdio. Não use o número pessoal da dona.

---

## Importar o Workflow no n8n <a name="n8n-workflow"></a>

1. Acesse **http://localhost:5678** e crie o usuário admin
2. Menu lateral → **Workflows** → botão `⋮` → **Import from File**
3. Selecione o arquivo `n8n_workflow.json`
4. O workflow será criado com 23 nós prontos

### Configurar credenciais do Postgres no n8n

1. Menu lateral → **Credentials** → **New** → tipo **Postgres**
2. Host: `postgres` | Port: `5432` | Database: `pilates_bot`
3. User/Password: valores do `.env`
4. Salve como **"Postgres Pilates Bot"** (nome exato usado pelo workflow)

> As variáveis `REDIS_URL`, `EVOLUTION_URL`, `GEMINI_API_KEY` etc. são injetadas pelo `docker-compose.yml` — não precisa configurar no n8n.

---

## Configurar Credenciais Google Calendar <a name="google-calendar"></a>

1. [console.cloud.google.com](https://console.cloud.google.com) → ative a **Google Calendar API**
2. IAM & Admin → Service Accounts → Create → baixe o JSON
3. Do JSON, copie `client_email` → `GOOGLE_SA_EMAIL` e `private_key` → `GOOGLE_SA_PRIVATE_KEY` no `.env`
4. No Google Calendar da dona: Configurações → Compartilhar → adicione o e-mail do Service Account com permissão **"Ver todos os detalhes"**
5. Copie o **ID da agenda** → `GOOGLE_CALENDAR_ID` no `.env`

---

## Placeholders para Substituir <a name="placeholders"></a>

Abra `system_prompt.txt` e substitua **antes de colar no nó "11 · Montar Prompt Gemini"**:

| Placeholder | O que colocar |
|---|---|
| `[NOME_ESTUDIO]` | Nome completo do estúdio |
| `[INSERIR ENDEREÇO COMPLETO]` | Endereço com bairro e referências |
| `[INSERIR TABELA COMPLETA AQUI]` | Planos, preços, frequências e formas de pagamento |
| `[NOME_DONA]` | Nome da proprietária (ex: "Camila") |
| `[INSERIR — apenas para handoff]` | Número ou e-mail da responsável |

---

## Deploy em Produção <a name="deploy"></a>

### Opção 1 — Oracle Cloud Free Tier (GRATUITO permanente) <a name="oracle"></a>

> **Recomendado.** 4 OCPUs ARM + 24GB RAM gratuitos forever — muito mais que o necessário.

#### 1. Provisionar VM

1. Crie conta em [cloud.oracle.com](https://cloud.oracle.com) (cartão necessário — não é cobrado)
2. Compute → Instances → **Create Instance**
   - Shape: `VM.Standard.A1.Flex` | OCPUs: **4** | RAM: **24 GB**
   - OS: **Ubuntu 22.04 (aarch64)**
   - Gere par de chaves SSH e baixe a chave privada

#### 2. Liberar portas no Oracle

Security List da VCN → Ingress Rules → TCP 80 e TCP 443.

```bash
# No Ubuntu da VM, também libere no iptables:
sudo iptables -I INPUT -p tcp --dport 80 -j ACCEPT
sudo iptables -I INPUT -p tcp --dport 443 -j ACCEPT
sudo apt-get install -y iptables-persistent
sudo netfilter-persistent save
```

#### 3. Instalar Docker e subir a stack

```bash
ssh -i chave.pem ubuntu@<IP_ORACLE>

curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker ubuntu && newgrp docker

git clone <url-do-repo> /opt/pilates-bot
cd /opt/pilates-bot
cp .env.example .env && nano .env  # preencha todos os valores

docker compose up -d
docker compose logs -f
```

---

### Opção 2 — Hetzner CX22 (~R$26/mês) <a name="hetzner"></a>

```bash
# Servidor: CX22, Ubuntu 22.04, região Nuremberg ou Helsinki
ssh root@<IP_HETZNER>
curl -fsSL https://get.docker.com | sh

git clone <url-do-repo> /opt/pilates-bot
cd /opt/pilates-bot && cp .env.example .env && nano .env
docker compose up -d
```

---

### Opção 3 — Railway / Render (gratuito com limitações) <a name="railway"></a>

> Não recomendado para produção — Railway Free suspende após 500h/mês; Render Free dorme após 15 min. Use apenas para testes.

---

## Configurar Domínio e HTTPS com Caddy <a name="caddy"></a>

### 1. DNS — crie registros A no seu registrador

```
evo.seudominio.com.br    A    <IP_VPS>
n8n.seudominio.com.br    A    <IP_VPS>
minio.seudominio.com.br  A    <IP_VPS>
files.seudominio.com.br  A    <IP_VPS>
```

### 2. Edite o Caddyfile

```bash
nano /opt/pilates-bot/Caddyfile
# Substitua "seu-dominio.com" pelos seus subdomínios reais
```

### 3. Atualize o .env com os domínios reais

```
EVOLUTION_URL=https://evo.seudominio.com.br
N8N_HOST=n8n.seudominio.com.br
MINIO_ENDPOINT=https://files.seudominio.com.br
```

### 4. Reinicie

```bash
docker compose down && docker compose up -d
```

O Caddy obtém e renova certificados SSL automaticamente via Let's Encrypt. Zero configuração extra.

---

## Checklist Final de Go-Live <a name="checklist"></a>

### Infraestrutura
- [ ] VPS provisionada e acessível via SSH
- [ ] Docker instalado e stack subindo sem erros (`docker compose ps`)
- [ ] Portas 80 e 443 abertas (VPS + firewall do provedor)
- [ ] DNS propagado: `nslookup evo.seudominio.com` retorna o IP correto
- [ ] HTTPS funcionando: `https://n8n.seudominio.com` abre sem aviso de certificado

### WhatsApp
- [ ] Instância `pilates` criada na Evolution API
- [ ] QR Code escaneado com sucesso com o WhatsApp do estúdio
- [ ] Status `open` em: `GET /instance/fetchInstances`

### n8n
- [ ] Credencial **"Postgres Pilates Bot"** criada e testada
- [ ] Workflow importado e **ativado**
- [ ] Placeholders substituídos no system prompt (nó 11)
- [ ] Webhook URL configurada: `https://n8n.seudominio.com/webhook/evolution`

### Banco
- [ ] Tabelas existem: `\dt` no psql retorna as 5 tabelas
- [ ] Bucket `pilates` criado no MinIO com acesso público de leitura

### Teste end-to-end
- [ ] "Olá" pelo WhatsApp → bot responde em < 5 segundos
- [ ] Fluxo de agendamento → registro em `interesses_agendamento`
- [ ] Cancelamento com < 4h → mensagem de bloqueio correta
- [ ] Palavra "atendente" → handoff + dona recebe notificação
- [ ] Foto de comprovante → upload no MinIO + registro em `clientes`

### Backup
```bash
# Adicione ao crontab do host (crontab -e):
0 3 * * * docker exec $(docker ps -qf name=postgres) pg_dump -U pilates_admin pilates_bot | gzip > /backups/pilates_$(date +\%Y\%m\%d).sql.gz
0 4 * * * find /backups -name "pilates_*.sql.gz" -mtime +7 -delete
```

---

## Custos e Limites <a name="custos"></a>

| Configuração | Custo/mês | Capacidade |
|---|---|---|
| Oracle Cloud Free Tier | **R$ 0** | 4 OCPU, 24GB RAM — ~500 conversas/dia |
| Hetzner CX22 | **~R$ 26** | 2 vCPU, 4GB RAM — ~50 conversas/dia |
| Gemini 1.5 Flash (60 msgs/dia) | **~R$ 0,40** | 15 req/min gratuitos |
| Google Calendar API | **R$ 0** | 1M requests/mês gratuitos |
| Domínio .com.br | **~R$ 3/mês** (amortizado) | — |

**Total Oracle + domínio: ~R$ 3/mês**

---

## Perguntas Frequentes <a name="faq"></a>

**O WhatsApp pode ser banido?**
Para volumes baixos (< 200 msgs/dia), o risco é praticamente nulo com Baileys. Para garantia de ToS, use a Meta Cloud API oficial (gratuita até 1.000 conversas por usuário/mês).

**Como pausar o bot e retomar atendimento humano?**
O bot detecta automaticamente palavras como "atendente" e ativa o flag `is_human_takeover=true` no Redis. Para retomar o bot após atendimento humano, adicione um nó que detecte um comando da dona (ex: `/bot on`) e resete o flag.

**Como atualizar preços/serviços?**
Edite o `systemPrompt` no nó **"11 · Montar Prompt Gemini"** no n8n. Nenhum reinício necessário — a mudança vale na próxima mensagem recebida.

**Como ver logs de conversa?**
```sql
SELECT * FROM logs_conversa ORDER BY criado_em DESC LIMIT 50;
```
Ou no n8n: menu Executions → selecione qualquer execução para inspecionar nó a nó.