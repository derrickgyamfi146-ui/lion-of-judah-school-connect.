# Build the TypeScript API with development tooling in a disposable stage.
FROM node:22-bookworm-slim AS build
WORKDIR /app

COPY package.json tsconfig.json tsconfig.build.json ./
RUN npm install --no-audit --no-fund

COPY src ./src
RUN npm run build

# Runtime image contains only compiled API code and production dependencies.
FROM node:22-bookworm-slim AS runtime
WORKDIR /app

ENV NODE_ENV=production
ENV PORT=8080

LABEL org.opencontainers.image.title="Lion of Judah School Connect API" \
      org.opencontainers.image.description="Trusted API for the offline-first Lion of Judah school application" \
      org.opencontainers.image.source="https://github.com/derrickgyamfi146-ui/lion-of-judah-school-connect"

COPY package.json ./
RUN npm install --omit=dev --no-audit --no-fund \
    && npm cache clean --force

COPY --from=build --chown=node:node /app/dist ./dist

USER node
EXPOSE 8080

# Readiness includes the PostgreSQL connection, not just a live Node process.
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:' + (process.env.PORT || 8080) + '/ready').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"

CMD ["node", "dist/index.js"]
