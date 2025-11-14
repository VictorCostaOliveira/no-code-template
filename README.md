# Base No-Code Config

Este repositório provê a base de infraestrutura, via Docker Swarm, para executar a Evolution API, n8n, Postgres, Redis e o proxy reverso Traefik com certificados automáticos. O conjunto de scripts automatiza o provisionamento da rede, o deploy das stacks e o cuidado com reinícios forçados quando necessário.

## Estrutura do repositório

- `setup.sh`: carrega variáveis de ambiente, garante que o nó local seja manager do Swarm, cria a rede `public_net`, faz deploy/redeploy dos cinco stacks e cria os bancos `evolution` e `n8n_fila`.
- `restart.sh`: utilitário para redeploy ou restart forçado de serviços específicos (ou de todos) já publicados no Swarm, respeitando o `.env`.
- `docker-compose-postgres.yaml`: define o stack `postgres` com imagem `postgres:14`, volume `postgres_data` e parâmetros básicos.
- `docker-compose-evolution.yaml`: descreve o serviço da Evolution API (`atendai/evolution-api`), com configuração extensa via variáveis de ambiente, integração com Redis, Postgres, S3 e Traefik.
- `docker-compose-n8n.yaml`: publica os serviços `n8n_editor`, `n8n_webhook` e `n8n_worker`, conectados a Postgres e Redis, prontos para publicação via Traefik.
- `docker-compose-traefik.yaml`: configura o Traefik 2.x em modo Swarm, tratando certificados via Let's Encrypt e expondo as portas 80/443.
- `docker-compose-redis.yaml`: stack simples com Redis persistido (`redis_data`) e disponível na rede `public_net`.
- `restart-evolution.service`: unidade systemd que executa `restart.sh all --force`, garantindo que o Swarm aplique os serviços em caso de reboot ou falha.

## Pré-requisitos

- Servidor com Docker 20.10+ e Docker Swarm inicializado.
- Usuário com permissão para executar `docker` e `systemctl`.
- DNS configurado no seu provedor apontando todos os domínios utilizados (Evolution, n8n editor, n8n webhook, etc.) para o IP do servidor **antes** de rodar o setup.

## Observação
- Pode alterar as variaveis direto no compose caso veja necessidade, nem todas as ENVs do compose estão no `.env.example`

## Passo a passo de setup

1. **Clonar o repositório**

   ```bash
   git clone git@github.com:VictorCostaOliveira/no-code-template.git
   cd no-code-template
   ```

2. **Preparar o arquivo de variáveis**

   ```bash
   cp .env.example .env
   nano .env
   ```

   - Preencha senhas e chaves (`POSTGRES_PASSWORD`, `N8N_DB_PASSWORD`, `EVOLUTION_AUTHENTICATION_API_KEY`, etc.).
   - Ajuste os domínios (`EVOLUTION_SERVER_URL`, `N8N_HOST`, `N8N_EDITOR_URL`, `N8N_WEBHOOK_URL`) conforme os registros DNS criados.
   - Caso utilize provedores externos (S3, RabbitMQ), substitua os placeholders com os endpoints reais.

3. **Tornar os scripts executáveis (se necessário)**

   ```bash
   chmod +x setup.sh restart.sh
   ```

4. **Executar o setup**

   ```bash
   ./setup.sh
   ```

   O script irá:
   - Carregar o `.env`.
   - Garantir que o nó seja manager do Swarm.
   - Criar (ou reutilizar) a rede `public_net`.
   - Fazer deploy dos stacks Postgres, Evolution, n8n, Traefik e Redis.
   - Aguardar o Postgres ficar disponível e criar os bancos `evolution` e `n8n_fila`.

> Sempre que você alterar qualquer variável de ambiente, execute novamente `./setup.sh` para que o Swarm receba as atualizações.

## Serviço systemd `restart-evolution`

Para garantir que os serviços sejam reimplantados automaticamente após um reboot:

```bash
sudo cp restart-evolution.service /etc/systemd/system/restart-evolution.service
sudo systemctl daemon-reload
sudo systemctl enable restart-evolution.service
sudo systemctl start restart-evolution.service
sudo systemctl status restart-evolution.service
```

- O serviço executa `/bin/bash --login -c 'chmod +x restart.sh && ./restart.sh all --force'` no diretório `/root/evolution` (ajuste o caminho se necessário).
- Com o serviço habilitado, o Swarm recebe um `docker service update --force` em todos os serviços relevantes sempre que a máquina inicializa.

## Operações de manutenção

- **Redeploy controlado**: use `./restart.sh <alvo> --redeploy` para republicar o stack a partir do compose (por exemplo, após alterar o `.env` ou o YAML).
- **Restart rápido**: `./restart.sh <alvo> --force` força o update do serviço sem reprovisionar o compose.
- **Verificação do Traefik**: confirme os certificados em `acme.json` e o dashboard (quando liberado) para garantir emissão correta.

Lembre-se: qualquer alteração nas variáveis de ambiente exige uma nova execução do `./setup.sh` para manter as stacks alinhadas com a configuração desejada.


