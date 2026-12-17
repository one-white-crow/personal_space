import express from 'express';
import cors from 'cors';
import 'dotenv/config';
import authRouter from './auth.js';
import dataRouter from './data.js';
import filesRouter from './files.js';
import hotRouter from './hot.js';
import { initDb } from './initDb.js';

const app = express();
const PORT = Number(process.env.PORT || 3000);

app.use(cors());
app.use(express.json({ limit: '2mb' }));

// 健康检查
app.get('/api/health', (req, res) => {
  res.json({ ok: true, ts: new Date().toISOString() });
});

app.use('/api/auth', authRouter);
app.use('/api', hotRouter);
app.use('/api', dataRouter);
app.use('/api', filesRouter);

// 统一 404
app.use((req, res) => res.status(404).json({ error: 'Not Found' }));

// 统一错误处理
app.use((err, req, res, next) => {
  console.error('[server]', err.message);
  res.status(500).json({ error: '服务内部错误' });
});

// 启动前幂等建表：schema.sql 全部为 IF NOT EXISTS，已有库也能自动补齐新增表/索引
try {
  await initDb();
  console.log('[server] 数据库表结构已就绪');
} catch (e) {
  console.error('[server] 数据库初始化失败:', e.message);
  process.exit(1);
}

app.listen(PORT, () => {
  console.log(`[server] 咕嘎管家后端已启动，端口 ${PORT}`);
});
