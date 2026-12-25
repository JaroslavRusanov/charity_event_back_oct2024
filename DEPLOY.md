# Деплой на VPS (Ubuntu 24.04, IP <SERVER_IP>)

Схема: Docker Compose (`app` + `caddy`). Наружу открыт только порт 80, Caddy проксирует запросы на контейнер приложения. Доступ по IP без HTTPS (TLS появится после подключения домена, см. раздел в конце).

## 0. Закоммитить и запушить изменения локально

```bash
git add -A
git commit -m "Prepare Docker deployment"
git push
```

## 1. Базовая настройка сервера (первый вход под root)

Подключиться: `ssh <SSH_USER>@<SERVER_IP>`.

```bash
# пользователь <SSH_USER> (если ещё не создан провайдером)
adduser <SSH_USER>
usermod -aG sudo <SSH_USER>
```


Только после проверки входа под `<SSH_USER>` по ключу (в отдельном терминале, не закрывая текущую сессию) отключить парольный вход. На Ubuntu 24.04 проверьте drop-in файлы, иначе `50-cloud-init.conf` может перебить настройку:

```bash
sudo grep -rn -E 'PasswordAuthentication|PermitRootLogin' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/
sudo sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf
sudo sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/' /etc/ssh/sshd_config
sudo sshd -t
sudo sshd -T | grep -E 'passwordauthentication|permitrootlogin|pubkeyauthentication'
sudo systemctl reload ssh
```

Ожидаемо в выводе `sshd -T`: `passwordauthentication no`, `permitrootlogin no`, `pubkeyauthentication yes`.

## 2. Установить Docker (под <SSH_USER>)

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

## 3. Получить код на сервере

```bash
sudo mkdir -p /opt/charity_back
sudo chown $USER:$USER /opt/charity_back
```

Если репозиторий приватный — сгенерировать ключ на сервере и добавить его как Deploy Key в GitHub:

```bash
ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519
cat ~/.ssh/id_ed25519.pub
```

Затем:

```bash
git clone git@github.com:JaroslavRusanov/charity_event_back_oct2024.git /opt/charity_back
cd /opt/charity_back
```

Альтернатива без git на сервере — отправить файлы с локальной машины:

```bash
rsync -av --delete \
  --exclude node_modules --exclude build --exclude .git --exclude .env \
  ./ <SSH_USER>@<SERVER_IP>:/opt/charity_back/
```

## 4. Создать `.env` на сервере

```bash
cd /opt/charity_back
cat > .env <<EOF
JWT_SECRET=$(openssl rand -hex 32)
SIMULATE_ERRORS=false
EOF
chmod 600 .env
```

`SIMULATE_ERRORS=false` отключает намеренные `500`-е; по умолчанию в `docker-compose.yml` уже `false`, так что эта строка опциональна. `.env` в git не попадает.

## 5. Запуск

```bash
cd /opt/charity_back
docker compose up -d --build
docker compose ps
docker compose logs -f app
```

## 5.1. Фронтенд (React/Vite)

Фронтенд раздаётся тем же Caddy на порту 80: `/api/*` и `/api-docs*` проксируются в `app:4040`, остальное — статика из `/srv` с SPA-fallback на `index.html`.

- Репозиторий фронта на сервере: `/home/<SSH_USER>/charity_frontend` (`/opt` недоступен без sudo-пароля).
- В `src/API/RTKQuery/routes.ts` используется относительный `apiPath = "/"`, поэтому запросы идут на тот же origin (`/api/...`).
- В `docker-compose.yml` дистрибутив смонтирован в Caddy: `/home/<SSH_USER>/charity_frontend/dist:/srv:ro`.

Сборка и загрузка статики (выполняется на локальной машине, `rsync` на сервере не установлен):

```bash
cd /path/to/Charity-market-platform
npm ci && npm run build
tar -czf - -C dist . | ssh -i ~/.ssh/id_ed25519 <SSH_USER>@<SERVER_IP> \
  'rm -rf /home/<SSH_USER>/charity_frontend/dist && mkdir -p /home/<SSH_USER>/charity_frontend/dist && tar -xzf - -C /home/<SSH_USER>/charity_frontend/dist'

# обновить исходники на сервере (по желанию)
ssh -i ~/.ssh/id_ed25519 <SSH_USER>@<SERVER_IP> 'cd /home/<SSH_USER>/charity_frontend && git pull --ff-only'
```

Для локальной разработки `npm run dev` проксирует `/api` на `http://<SERVER_IP>` (см. `vite.config.ts`).

## 6. Проверка с локальной машины

```bash
curl -s -o /dev/null -w 'frontend: %{http_code}\n' http://<SERVER_IP>/
curl -s -o /dev/null -w 'SPA fallback: %{http_code}\n' http://<SERVER_IP>/catalog
curl -s -o /dev/null -w 'api-docs: %{http_code}\n' http://<SERVER_IP>/api-docs/

TOKEN=$(curl -s -X POST http://<SERVER_IP>/api/auth \
  -H 'Content-Type: application/json' \
  -d '{"login":"testUser0@test.com","password":"password0"}' \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')
echo "token length: ${#TOKEN}"

curl -s -o /dev/null -w 'GET /api/request: %{http_code}\n' \
  http://<SERVER_IP>/api/request -H "Authorization: Bearer $TOKEN"

curl -s -o /dev/null -w 'GET /api/user/favourites: %{http_code}\n' \
  http://<SERVER_IP>/api/user/favourites -H "Authorization: Bearer $TOKEN"
```

Ожидаемо: `api-docs: 200`, длина токена > 0, остальные запросы `200`.

Swagger UI: <http://<SERVER_IP>/api-docs/>

## 7. Обновление

```bash
cd /opt/charity_back
git pull
docker compose up -d --build
```

## 8. Когда появится домен и HTTPS

1. A-запись домена (например, `api.example.com`) → `<SERVER_IP>`.
2. В `Caddyfile` заменить `:80` на `example.com` (блоки `handle` оставить как есть — Caddy сам редиректит HTTP на HTTPS и получит сертификат).

3. В `docker-compose.yml` у сервиса `caddy` добавить проброс 443:

   ```yaml
   ports:
     - "80:80"
     - "443:443"
   ```

4. `docker compose up -d`. Caddy сам получит сертификат Let's Encrypt.

## Особенности и ограничения

- Данные хранятся в памяти контейнера: рестарт/редеплой сбрасывает избранное и всё остальное.
- Тестовые учётки публично известны (`testUser{0..23}@test.com` / `password{i}`) — это демо-стенд, не для реальных данных.
- Без домена трафик идёт по HTTP открытым текстом: токены и пароли видны в сети.
- Логи приложения: `docker compose logs -f app` (ротация `json-file` 10 MB × 3 настроена в compose).
- Остановка: `docker compose down` (данные Caddy в volumes сохраняются).
