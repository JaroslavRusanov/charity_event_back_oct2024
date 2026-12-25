# Требования и ассеты к "Благотворительному React-ивенту джунов", 2024

**Тема хакатона - Помощь пожилым людям**

## Дизайн

[Фигма](https://www.figma.com/design/8GhqLYG4S1bGwuwTpFlzrH/%D0%9C%D0%B0%D1%80%D0%BA%D0%B5%D1%82%D0%BF%D0%BB%D0%B5%D0%B9%D1%81-%D0%B7%D0%B0%D0%BF%D1%80%D0%BE%D1%81%D0%BE%D0%B2-%D0%BE-%D0%BF%D0%BE%D0%BC%D0%BE%D1%89%D0%B8?node-id=2-2&node-type=canvas&t=PxezvoMSq26STuDC-0)

Список экранов:
- логин;
- каталог запросов о помощи (запросы могут отображаться гридом, списком или на карте);
- страница одного запроса;
- страница профиля юзера;

## Бэкенд

- Лежит [вот тут](https://natticharity.eveloth.ru)
- [API-дока](https://natticharity.eveloth.ru/api-docs/)

## Требования
- общетехнические - [тут](./requirements/Common.md)
- ❗подробные - [тут](./requirements/user-scenarios.md)

## Установка и запуск бэкенда

Требования: Node.js 20+ и npm (либо Docker).

### Локально

1. Установить зависимости:
   ```bash
   npm install
   ```
2. Создать `.env` на основе примера и задать `JWT_SECRET`:
   ```bash
   cp .env-example .env
   # JWT_SECRET — обязателен, иначе сервер не стартует. Сгенерировать:
   openssl rand -hex 32
   ```
   `SIMULATE_ERRORS=true` включает намеренные `500`-е (каждый 5-й запрос) для проверки обработки ошибок на фронте; `false` — отключает. `PORT` по умолчанию `4040`.
3. Собрать и запустить:
   ```bash
   npm run build
   npm run dev   # разработка (nodemon + ts-node)
   ```
   Для запуска собранной версии:
   ```bash
   npm start     # node build/index.js
   ```

### Через Docker (локально или на сервере)

```bash
git clone https://github.com/JaroslavRusanov/charity_event_back_oct2024.git
cd charity_event_back_oct2024

cp .env-example .env
# в .env задать JWT_SECRET (обязательно), SITE_ADDRESS и SIMULATE_ERRORS=false для сервера
# пример: sed -i "s/^JWT_SECRET=.*/JWT_SECRET=$(openssl rand -hex 32)/" .env
# SITE_ADDRESS=:80 — локальный HTTP; SITE_ADDRESS=example.com — HTTPS на домене

docker compose up -d --build
docker compose ps
docker compose logs --tail=30 app
```

Контейнеры:
- `charity_back` — Express API на `4040` (наружу не публикуется, доступен только внутри Docker-сети);
- `charity_caddy` — Caddy на `80`/`443`: проксирует `/api/*` и `/api-docs*` на `app:4040`, раздаёт статику фронта из `/opt/charity_frontend/dist`, автоматически выпускает HTTPS-сертификат для `SITE_ADDRESS`.

Проверка:
- локально: http://localhost:4040/api-docs/
- на сервере: `https://<SERVER_DOMAIN>/api-docs/`
- авторизация: `testUser0@test.com` / `password0`

Автодеплой: пуш в `main` запускает GitHub Actions (`.github/workflows/deploy.yml`) — сервер делает `git pull`, `docker compose up -d --build` и перезагружает Caddy. Секреты и первичная настройка VPS — в [DEPLOY.md](./DEPLOY.md).

## OpenAPI спецификация
- файл: `./apispec2.yaml`
- эндпоинт: `/api-docs/` (после запуска бэка переходите на http://localhost:4040/api-docs/)
