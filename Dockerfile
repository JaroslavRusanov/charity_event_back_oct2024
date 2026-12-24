FROM node:20-alpine AS build

WORKDIR /app

COPY package*.json ./
RUN npm ci

COPY tsconfig.json index.ts ./
COPY src ./src

RUN npx tsc

FROM node:20-alpine

WORKDIR /app
ENV NODE_ENV=production

COPY package*.json ./
RUN npm ci --omit=dev

COPY --from=build /app/build ./build
COPY apispec2.yaml ./

ENV PORT=4040
EXPOSE 4040

USER node

CMD ["node", "build/index.js"]
