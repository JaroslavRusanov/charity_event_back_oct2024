# Деплой на VPS (Ubuntu 24.04)

Ниже адрес сервера, домен и имя SSH-пользователя обозначены плейсхолдерами:

- `<SERVER_IP>` — IP-адрес VPS;
- `<SERVER_DOMAIN>` — домен/хост, указывающий A-записью на `<SERVER_IP>`;
- `<SSH_USER>` — пользователь с `sudo` и группой `docker`.

Схема: Docker Compose (`app` + `caddy`). Наружу открыты только порты 80/443, Caddy терминирует HTTPS и проксирует `/api/*` и `/api-docs*` в контейнер приложения, а также раздаёт статику фронтенда.

## 0. Базовая настройка сервера

Подключиться под администратором сервера и создать рабочего пользователя (если его ещё нет):

```bash
adduser <SSH_USER>
usermod -aG sudo <SSH_USER>
```

Скопировать SSH-ключ новому пользователю и проверить вход по ключу в отдельном терминале.

Файрвол:

```bash
ufw allow OpenSSH
ufw allow 80/tcp
ufw allow 443/tcp
ufw enable
```

После проверки входа под `<SSH_USER>` по ключу отключить парольный вход. На Ubuntu 24.04 проверьте drop-in файлы, иначе `50-cloud-init.conf` может перебить настройку:

```bash
sudo grep -rn -E 'PasswordAuthentication|PermitRootLogin' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/
sudo sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf
sudo sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf
sudo sshd -t
sudo sshd -T | grep -E 'passwordauthentication|permitrootlogin|pubkeyauthentication'
sudo systemctl reload ssh
```

Ожидаемо в выводе `sshd -T`: `passwordauthentication no`, `permitrootlogin no`, `pubkeyauthentication yes`.

## 1. Установить Docker

```bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker $USER
```

Перелогиниться по SSH (чтобы применилась группа `docker`), проверить: `docker run --rm hello-world`.

## 2. Получить код на сервере

```bash
sudo mkdir -p /opt/charity_back
sudo chown "$USER:$USER" /opt/charity_back
git clone https://github.com/JaroslavRusanov/charity_event_back_oct2024.git /opt/charity_back
cd /opt/charity_back
```

Фронтенд (отдельный репозиторий) — в `/opt/charity_frontend`:

```bash
sudo mkdir -p /opt/charity_frontend
sudo chown "$USER:$USER" /opt/charity_frontend
git clone https://github.com/JaroslavRusanov/Charity-market-platform.git /opt/charity_frontend
```

## 3. Создать `.env` на сервере

```bash
cd /opt/charity_back
cat > .env <<EOF
JWT_SECRET=$(openssl rand -hex 32)
SIMULATE_ERRORS=false
SITE_ADDRESS=<SERVER_DOMAIN>
EOF
chmod 600 .env
```

- `JWT_SECRET` обязателен — без него сервер не стартует.
- `SIMULATE_ERRORS=false` отключает намеренные `500`-е.
- `SITE_ADDRESS` — домен для Caddy (тогда включается HTTPS) или `:80` для локального HTTP.
- `.env` в git не попадает.

A-запись `<SERVER_DOMAIN>` должна указывать на `<SERVER_IP>` до первого запуска, иначе Caddy не выпустит сертификат.

## 4. Запуск

```bash
cd /opt/charity_back
docker compose up -d --build
docker compose ps
docker compose logs --tail=30 app
```

Проверка:

```bash
curl -s -o /dev/null -w 'frontend: %{http_code}\n' "https://<SERVER_DOMAIN>/"
curl -s -o /dev/null -w 'SPA fallback: %{http_code}\n' "https://<SERVER_DOMAIN>/catalog"
curl -s -o /dev/null -w 'api-docs: %{http_code}\n' "https://<SERVER_DOMAIN>/api-docs/"

TOKEN=$(curl -s -X POST "https://<SERVER_DOMAIN>/api/auth" \
  -H 'Content-Type: application/json' \
  -d '{"login":"testUser0@test.com","password":"password0"}' \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')
echo "token length: ${#TOKEN}"

curl -s -o /dev/null -w 'GET /api/request: %{http_code}\n' \
  "https://<SERVER_DOMAIN>/api/request" -H "Authorization: Bearer $TOKEN"
```

Ожидаемо: `200` на всех шагах, токен получен.

## 5. Фронтенд

- В `src/API/RTKQuery/routes.ts` используется относительный `apiPath = "/"` — запросы идут на тот же origin (`/api/...`).
- В `docker-compose.yml` дистрибутив смонтирован в Caddy: `/opt/charity_frontend/dist:/srv:ro`.
- Для локальной разработки `npm run dev` проксирует `/api` на `http://localhost:4040`; переопределить можно переменной `VITE_API_PROXY_TARGET`.

Сборка и загрузка статики вручную (если не через CI):

```bash
cd /path/to/Charity-market-platform
npm ci && npm run build
tar -czf - -C dist . | ssh -i ~/.ssh/id_ed25519 <SSH_USER>@<SERVER_IP> \
  'mkdir -p /opt/charity_frontend/dist && tar -xzf - -C /opt/charity_frontend/dist'
```

## 6. Автодеплой через GitHub Actions

Workflow `.github/workflows/deploy.yml` есть в обоих репозиториях. Пуш в `main` (или ручной запуск **Actions → Run workflow**) запускает деплой.

В **Settings → Secrets and variables → Actions** каждого репозитория должны быть секреты:

| Secret | Значение |
|---|---|
| `SSH_HOST` | `<SERVER_IP>` |
| `SSH_USER` | `<SSH_USER>` |
| `SSH_KNOWN_HOSTS` | вывод `ssh-keyscan -t ed25519 <SERVER_IP>` |
| `SSH_PRIVATE_KEY` | приватный deploy-ключ (без passphrase) |

Публичный ключ добавляется в `/home/<SSH_USER>/.ssh/authorized_keys` на сервере (желательно с префиксом `restrict`).

Что делает бэкенд-workflow:

```bash
cd /opt/charity_back
git pull --ff-only
docker compose up -d --build
docker compose exec -T caddy caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile
# smoke test: curl https://$SITE_ADDRESS/api-docs/
```

Фронтенд-workflow: `npm ci && npm run build` на раннере, затем заливает `dist` в `/opt/charity_frontend/dist` на сервере и делает smoke test главной страницы (адрес берётся из `SITE_ADDRESS` в `/opt/charity_back/.env`).

## 7. Обновление вручную

```bash
cd /opt/charity_back
git pull
docker compose up -d --build
docker compose exec -T caddy caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile
```

## 8. HTTPS и домен

- `SITE_ADDRESS=<SERVER_DOMAIN>` в `/opt/charity_back/.env`.
- A-запись `<SERVER_DOMAIN>` → `<SERVER_IP>`.
- Порты `80` и `443` открыты в `ufw` и опубликованы в `docker-compose.yml`.
- Caddy сам получает и продлевает сертификат Let's Encrypt по HTTP-01/TLS-ALPN-01 и редиректит HTTP → HTTPS.

## Особенности и ограничения

- Данные хранятся в памяти контейнера: рестарт/редеплой сбрасывает избранное и всё остальное.
- Тестовые учётки (`testUser{0..23}@test.com` / `password{i}`) — демо-стенд, не для реальных данных.
- Логи приложения: `docker compose logs -f app` (ротация `json-file` 10 MB × 3 настроена в compose).
- Остановка: `docker compose down` (данные Caddy в volumes сохраняются).
