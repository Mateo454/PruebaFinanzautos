FROM node:22.12.0-alpine3.21@sha256:51eff88af6dff26f59316b6e356188ffa2c422bd3c3b76f2556a2e7e89d080bd

RUN apk upgrade --no-cache

WORKDIR /app

COPY --chown=node:node package.json package-lock.json ./

RUN npm ci --omit=dev --no-audit --no-fund \
  && npm cache clean --force \
  && rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx /root/.npm \
  && chown -R node:node /app

COPY --chown=node:node app.js ./
COPY --chown=node:node lib ./lib
COPY --chown=node:node files ./files

USER node

ENV HOST=0.0.0.0 PORT=4000
EXPOSE 4000

HEALTHCHECK --interval=30s --timeout=3s --retries=3 CMD wget -qO- http://127.0.0.1:4000/health || exit 1

CMD ["node", "app.js"]
