import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';
import 'dotenv/config';
import pool from './db.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

// 幂等建表：schema.sql 全部为 CREATE ... IF NOT EXISTS，可安全重复执行。
// backend 启动时会调用一次（见 index.js），保证新表/索引自动补齐；
// 也保留 CLI 用法 `npm run init-db`（本地开发 / 手动执行）。
export async function initDb() {
  const sql = fs.readFileSync(path.join(__dirname, '..', 'schema.sql'), 'utf8');
  await pool.query(sql);
}

const invokedDirectly =
  process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);

if (invokedDirectly) {
  initDb()
    .then(async () => {
      console.log('[init-db] 数据库表结构已就绪');
      await pool.end();
    })
    .catch((e) => {
      console.error('[init-db] 失败:', e.message);
      process.exit(1);
    });
}
