FROM node:24-bookworm-slim

# Prisma's migration engine needs OpenSSL.
RUN apt-get update \
    && apt-get install -y --no-install-recommends openssl \
    && rm -rf /var/lib/apt/lists/*

ENV NODE_ENV=production
WORKDIR /app
RUN chown node:node /app
USER node

COPY --chown=node:node package.json package-lock.json prisma.config.js ./
COPY --chown=node:node prisma ./prisma
# prisma.config.js reads DATABASE_URL; the build only generates the client, so a placeholder is enough.
RUN DATABASE_URL=postgresql://build:build@localhost:5432/build npm ci --omit=dev

COPY --chown=node:node openapi.yaml ./
COPY --chown=node:node src ./src
# Work order photos. docker-compose mounts a volume here so they survive a rebuild.
RUN mkdir uploads

EXPOSE 3000

HEALTHCHECK --interval=10s --timeout=5s --start-period=20s --retries=5 \
    CMD node -e "fetch('http://localhost:3000/api/health').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"

# Apply pending migrations, load demo users (idempotent), then start the API.
CMD ["sh", "-c", "npx prisma migrate deploy && npx prisma db seed && node src/server.js"]
