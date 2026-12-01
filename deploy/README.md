# Colocar no ar na Oracle Cloud (Always Free)

O sistema roda numa VM gratuita da Oracle com três contêineres: **PostgreSQL**, o
**sistema** (FastAPI + front) e o **Caddy** (HTTPS automático). Logo enviada, backups e
banco ficam em volumes do Docker, que sobrevivem a reinícios e atualizações.

Custo: zero, desde que se use só recursos marcados como *Always Free*.

## 1. Conta e VM

1. Crie a conta em <https://www.oracle.com/cloud/free/>. Pedem cartão só para verificar
   identidade. **Escolha a região com cuidado** (ex.: *Brazil East – São Paulo*): a conta
   grátis fica presa a ela.
2. *Compute → Instances → Create instance*:
   - **Image:** Canonical Ubuntu 24.04.
   - **Shape:** *Ampere* → `VM.Standard.A1.Flex`, **1 OCPU e 6 GB** (sobra para 5 pessoas
     e deixa cota livre). Se der *Out of capacity*, tente outro *Availability Domain* ou
     mais tarde; em último caso, `VM.Standard.E2.1.Micro` (1 GB, também grátis) funciona
     com swap (passo 3).
   - **Networking:** crie VCN nova com sub-rede pública e marque *Assign a public IPv4 address*.
   - **SSH keys:** *Generate a key pair* e **baixe a chave privada** (sem ela não entra na VM).
3. Anote o **IP público** da instância.

## 2. Liberar as portas 80 e 443

São dois firewalls.

**Na Oracle:** *Networking → Virtual Cloud Networks → (sua VCN) → Security Lists →
Default Security List → Add Ingress Rules*:

| Source CIDR | Protocol | Destination port |
|---|---|---|
| `0.0.0.0/0` | TCP | `80` |
| `0.0.0.0/0` | TCP | `443` |

**Na VM** (a imagem Ubuntu da Oracle bloqueia tudo menos SSH). Entre por SSH:

```bash
ssh -i caminho/da/chave.key ubuntu@IP_PUBLICO
```

e rode:

```bash
sudo iptables -I INPUT 6 -m state --state NEW -p tcp --dport 80 -j ACCEPT
sudo iptables -I INPUT 6 -m state --state NEW -p tcp --dport 443 -j ACCEPT
sudo netfilter-persistent save
```

## 3. Docker (e swap, se a VM for pequena)

```bash
sudo apt update && sudo apt install -y docker.io docker-compose-v2 git
sudo usermod -aG docker ubuntu && exit     # saia e entre de novo pelo ssh
```

Só na VM de 1 GB (`E2.1.Micro`):

```bash
sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile
sudo mkswap /swapfile && sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
```

## 4. Domínio grátis (DuckDNS)

O HTTPS precisa de um nome. Em <https://www.duckdns.org>, entre com sua conta (GitHub/Google),
crie um subdomínio (ex.: `casasopa`) e coloque o **IP público da VM** no campo *current ip*.
O endereço fica `https://casasopa.duckdns.org`.

> O IP público da Oracle não muda enquanto a instância existir. Para garantir mesmo se
> ela for recriada, reserve um em *Networking → Reserved Public IPs* (também grátis).

## 5. Subir o sistema

```bash
git clone https://github.com/Davignc/casa-sopa-app.git
cd casa-sopa-app/deploy
cp .env.example .env
openssl rand -hex 24                          # cole em POSTGRES_PASSWORD
openssl rand -base64 48 | tr -d '\n/+='; echo # cole em SECRET_KEY
nano .env                                     # preencha DOMINIO, POSTGRES_PASSWORD e SECRET_KEY
chmod 600 .env

docker compose up -d --build                  # 1ª vez leva alguns minutos
docker compose ps                             # os três devem ficar "running"/"healthy"
```

As migrations rodam sozinhas a cada subida. Com `ENVIRONMENT=production` os dados de
exemplo (`0003`) **não** são inseridos.

Crie a primeira administradora (a senha é pedida no terminal):

```bash
docker compose exec app python -m app.cli criar-admin --nome "Nome" --email admin@exemplo.org --telefone 16999990000
```

Abra `https://SEU_DOMINIO` e entre. As vendedoras são cadastradas na tela **Usuários**.

## Dia a dia

| O quê | Comando (na pasta `deploy/`) |
|---|---|
| Atualizar para a versão nova do GitHub | `git pull && docker compose up -d --build` |
| Ver logs | `docker compose logs -f app` |
| Reiniciar | `docker compose restart app` |
| Parar tudo | `docker compose down` (os dados ficam nos volumes) |

Os contêineres voltam sozinhos se a VM reiniciar.

**Nunca rode `docker compose down -v`**: o `-v` apaga os volumes, ou seja, o banco inteiro.

## Backups

Com `BACKUP_ENABLED=true`, o sistema faz `pg_dump` todo domingo às 3h e guarda os 8 últimos
no volume `dados` (situação e execução manual em **Configurações**). Esses arquivos ficam na
mesma VM: se a conta ou a VM se perder, eles vão junto. De vez em quando copie o mais recente
para fora, do seu computador:

```bash
ssh -i chave.key ubuntu@IP_PUBLICO "docker compose -f casa-sopa-app/deploy/docker-compose.yml exec -T app sh -c 'ls -t /data/backups/*.dump | head -1 | xargs cat'" > casa_sopa.dump
```

Restaurar um backup (apaga o conteúdo atual do banco):

```bash
docker compose stop app
docker compose exec -T db pg_restore -U casa_sopa -d casa_sopa --clean --if-exists < casa_sopa.dump
docker compose start app
```

## Pontos de atenção da Oracle

- **VM ociosa pode ser recolhida.** A Oracle pode desligar instâncias *Always Free* com uso
  muito baixo de CPU, rede e memória por 7 dias seguidos. Um sistema de 5 pessoas usa pouco,
  então isso pode acontecer. Se acontecer, a instância é *parada* (não apagada): é só ligá-la
  de novo no painel. Outra saída é converter a conta para *Pay As You Go*: as instâncias
  deixam de ser recolhidas e continuam sem custo dentro dos limites grátis, mas aí um recurso
  pago criado por engano passa a ser cobrado.
- **Segurança da VM:** acesso só por chave SSH (o padrão). O banco e o app não têm portas
  abertas, só o Caddy (80/443).
