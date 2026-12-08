const path = require('path');
const fs = require('fs');
// 用 Node 22 内置的 sqlite，避免 better-sqlite3 需要本地编译工具链
const { DatabaseSync } = require('node:sqlite');

const dataDir = path.join(__dirname, '..', 'data');
if (!fs.existsSync(dataDir)) {
  fs.mkdirSync(dataDir, { recursive: true });
}

const db = new DatabaseSync(path.join(dataDir, 'auth.db'));
db.exec('PRAGMA journal_mode = WAL');

db.exec(`
CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  email TEXT NOT NULL UNIQUE,
  phone TEXT,
  password_hash TEXT NOT NULL,
  salt TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  last_login_at INTEGER
);

CREATE TABLE IF NOT EXISTS verify_codes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  email TEXT NOT NULL,
  purpose TEXT NOT NULL,
  code TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  used INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_codes_email ON verify_codes (email, purpose);

CREATE TABLE IF NOT EXISTS sessions (
  token TEXT PRIMARY KEY,
  user_id INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL
);
`);

// 老库缺少的列在这里补上；SQLite 的 ADD COLUMN 不支持 IF NOT EXISTS，先查表结构
const EXTRA_COLUMNS = [
  ['phone', 'TEXT'],
  ['nickname', 'TEXT'],
  ['avatar', 'TEXT'],
  ['signature', 'TEXT'],
  ['gender', 'TEXT'],
  ['birthday', 'TEXT']
];
const userColumns = db.prepare('PRAGMA table_info(users)').all();
for (let i = 0; i < EXTRA_COLUMNS.length; i++) {
  const name = EXTRA_COLUMNS[i][0];
  let exists = false;
  for (let j = 0; j < userColumns.length; j++) {
    if (userColumns[j].name === name) {
      exists = true;
    }
  }
  if (!exists) {
    db.exec(`ALTER TABLE users ADD COLUMN ${name} ${EXTRA_COLUMNS[i][1]}`);
  }
}
// SQLite 的 UNIQUE 索引允许多个 NULL，老用户没手机号也能共存
db.exec('CREATE UNIQUE INDEX IF NOT EXISTS idx_users_phone ON users (phone)');

module.exports = db;
