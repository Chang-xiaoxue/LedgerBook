const express = require('express');
const crypto = require('crypto');
const dotenv = require('dotenv');
const db = require('./db');
const { hashPassword, verifyPassword, passwordStrength } = require('./password');
const { sendVerifyCode } = require('./mailer');
const createLedgerRouter = require('./ledger');

dotenv.config();

const app = express();
app.use(express.json());

const EMAIL_RE = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/;
const CODE_TTL_MS = 10 * 60 * 1000;
const SESSION_TTL_MS = 7 * 24 * 3600 * 1000;
const RESEND_INTERVAL_MS = 60 * 1000;

function ok(res, data) {
  res.json({ ok: true, data: data });
}

function fail(res, status, message) {
  res.status(status).json({ ok: false, message: message });
}

function newToken() {
  return crypto.randomBytes(24).toString('hex');
}

function createSession(userId) {
  const token = newToken();
  const now = Date.now();
  db.prepare('INSERT INTO sessions (token, user_id, expires_at, created_at) VALUES (?, ?, ?, ?)')
    .run(token, userId, now + SESSION_TTL_MS, now);
  return token;
}

/** 注册：发送邮箱验证码 */
app.post('/api/auth/send-code', async (req, res) => {
  const email = String(req.body.email || '').trim().toLowerCase();
  if (!EMAIL_RE.test(email)) {
    return fail(res, 400, '邮箱格式不正确');
  }
  const exists = db.prepare('SELECT id FROM users WHERE email = ?').get(email);
  if (exists) {
    return fail(res, 409, '该邮箱已注册，请直接登录');
  }
  const last = db.prepare(
    'SELECT created_at FROM verify_codes WHERE email = ? AND purpose = ? ORDER BY id DESC LIMIT 1'
  ).get(email, 'register');
  if (last && Date.now() - last.created_at < RESEND_INTERVAL_MS) {
    const wait = Math.ceil((RESEND_INTERVAL_MS - (Date.now() - last.created_at)) / 1000);
    return fail(res, 429, `发送太频繁，请 ${wait} 秒后再试`);
  }
  const code = String(Math.floor(100000 + Math.random() * 900000));
  const now = Date.now();
  db.prepare(
    'INSERT INTO verify_codes (email, purpose, code, expires_at, used, created_at) VALUES (?, ?, ?, ?, 0, ?)'
  ).run(email, 'register', code, now + CODE_TTL_MS, now);
  try {
    const result = await sendVerifyCode(email, code);
    return ok(res, { sent: true, delivered: result.delivered });
  } catch (err) {
    console.error('send mail failed:', err.message);
    return fail(res, 500, '验证码邮件发送失败，请检查服务端 SMTP 配置');
  }
});

/** 注册：校验验证码 + 密码强度，写入用户表 */
app.post('/api/auth/register', (req, res) => {
  const email = String(req.body.email || '').trim().toLowerCase();
  const code = String(req.body.code || '').trim();
  const password = String(req.body.password || '');

  if (!EMAIL_RE.test(email)) {
    return fail(res, 400, '邮箱格式不正确');
  }
  if (db.prepare('SELECT id FROM users WHERE email = ?').get(email)) {
    return fail(res, 409, '该邮箱已注册，请直接登录');
  }
  const strength = passwordStrength(password);
  if (strength === 'weak' || strength === 'invalid') {
    return fail(res, 400, '密码强度不足，至少需要 8 位且包含字母和数字');
  }
  const record = db.prepare(
    'SELECT id, code, expires_at FROM verify_codes WHERE email = ? AND purpose = ? AND used = 0 ORDER BY id DESC LIMIT 1'
  ).get(email, 'register');
  if (!record) {
    return fail(res, 400, '请先获取验证码');
  }
  if (Date.now() > record.expires_at) {
    return fail(res, 400, '验证码已过期，请重新获取');
  }
  if (record.code !== code) {
    return fail(res, 400, '验证码不正确');
  }

  const { hash, salt } = hashPassword(password);
  const now = Date.now();
  const info = db.prepare(
    'INSERT INTO users (email, password_hash, salt, created_at, last_login_at) VALUES (?, ?, ?, ?, ?)'
  ).run(email, hash, salt, now, now);
  db.prepare('UPDATE verify_codes SET used = 1 WHERE id = ?').run(record.id);
  const token = createSession(info.lastInsertRowid);
  console.log(`[auth] 注册成功 email=${email} id=${info.lastInsertRowid}`);
  return ok(res, { token: token, email: email });
});

/** 登录：邮箱 + 密码 */
app.post('/api/auth/login', (req, res) => {
  const email = String(req.body.email || '').trim().toLowerCase();
  const password = String(req.body.password || '');
  if (!EMAIL_RE.test(email) || password.length === 0) {
    return fail(res, 400, '请输入邮箱和密码');
  }
  const user = db.prepare('SELECT id, email, password_hash, salt FROM users WHERE email = ?').get(email);
  if (!user) {
    return fail(res, 401, '邮箱或密码不正确');
  }
  if (!verifyPassword(password, user.salt, user.password_hash)) {
    return fail(res, 401, '邮箱或密码不正确');
  }
  db.prepare('UPDATE users SET last_login_at = ? WHERE id = ?').run(Date.now(), user.id);
  const token = createSession(user.id);
  console.log(`[auth] 登录成功 email=${email}`);
  return ok(res, { token: token, email: user.email });
});

/** 校验 token，返回当前用户 */
function authUser(req, res) {
  const header = String(req.headers.authorization || '');
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (token.length === 0) {
    fail(res, 401, '未登录');
    return null;
  }
  const row = db.prepare(
    'SELECT s.user_id AS user_id, s.expires_at AS expires_at, u.email AS email FROM sessions s ' +
    'JOIN users u ON u.id = s.user_id WHERE s.token = ?'
  ).get(token);
  if (!row) {
    fail(res, 401, '登录状态已失效，请重新登录');
    return null;
  }
  if (Date.now() > row.expires_at) {
    db.prepare('DELETE FROM sessions WHERE token = ?').run(token);
    fail(res, 401, '登录已过期，请重新登录');
    return null;
  }
  return row;
}

app.get('/api/auth/profile', (req, res) => {
  const user = authUser(req, res);
  if (user === null) {
    return;
  }
  return ok(res, { email: user.email });
});

app.post('/api/auth/logout', (req, res) => {
  const header = String(req.headers.authorization || '');
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  db.prepare('DELETE FROM sessions WHERE token = ?').run(token);
  return ok(res, { logout: true });
});

// 账本数据（账单、分类、预算）全部存在服务端数据库，按登录用户隔离
app.use('/api/ledger', createLedgerRouter(db, authUser));

app.get('/api/health', (req, res) => {
  return ok(res, { status: 'up', time: Date.now() });
});

const port = Number(process.env.PORT || 3000);
app.listen(port, '0.0.0.0', () => {
  console.log(`[auth] 服务已启动 http://0.0.0.0:${port}`);
});
