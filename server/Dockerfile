# 构建上下文为 server/（见 docker-compose.yml 的 build.context）
# 分层设计：package.json 单独一层，仅依赖变化时才重装；代码改动只影响最后几层，
# 配合 CI 的 layer cache 实现「只重建改动部分」。
# 基础镜像用 digest 固定，避免 node:22-alpine 上游更新造成构建结果漂移。

FROM node:22-alpine@sha256:fe4f6d74e20370acb04ad889077d14d0f64a9c8ea6a42bc60cddf1e844699914 AS deps
WORKDIR /app
COPY package.json ./
RUN npm install --omit=dev

FROM node:22-alpine@sha256:fe4f6d74e20370acb04ad889077d14d0f64a9c8ea6a42bc60cddf1e844699914
WORKDIR /app
ENV NODE_ENV=production
COPY --from=deps /app/node_modules ./node_modules
COPY package.json ./
COPY src ./src
COPY schema.sql ./schema.sql
RUN mkdir -p /data/uploads
EXPOSE 3000
CMD ["node", "src/index.js"]
