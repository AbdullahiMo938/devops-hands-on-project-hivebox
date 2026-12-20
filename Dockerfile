# Node 22 LTS (Node 20 reached end of life in April 2026) on a slim base.
FROM node:22-slim

ENV NODE_ENV=production
WORKDIR /app

# Install only production dependencies, exactly as pinned in package-lock.json.
# --ignore-scripts skips the "prepare" (husky) script, a dev-only tool.
COPY package*.json ./
RUN npm ci --omit=dev --ignore-scripts && npm cache clean --force

# Copy only the app code (see also .dockerignore).
COPY --chown=node:node src/ ./src/

# Run as the unprivileged "node" user instead of root.
USER node

EXPOSE 3000
CMD ["node", "src/server.js"]
