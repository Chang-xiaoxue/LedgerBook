const express = require('express');
const crypto = require('crypto');
const dotenv = require('dotenv');
const db = require('./db');
const { hashPassword, verifyPassword, passwordStrength } = require('./password');
const { sendVerifyCode } = require('./mailer');
const createLedgerRouter = require('./ledger');
const { startScheduler } = require('./report');

dotenv.config();

const app = express();
// 头像以 base64 存数据库，压缩后约几十 KB，这里放宽请求体上限
app.use(express.json({ limit: '4mb' }));

const EMAIL_RE = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/;
const PHONE_RE = /^1[3-9]\d{9}$/;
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
  // register：注册验证码；reset：忘记密码验证码
  const purpose = String(req.body.purpose || 'register') === 'reset' ? 'reset' : 'register';
  if (!EMAIL_RE.test(email)) {
    return fail(res, 400, '邮箱格式不正确');
  }
  const exists = db.prepare('SELECT id FROM users WHERE email = ?').get(email);
  if (purpose === 'register' && exists) {
    return fail(res, 409, '该邮箱已注册，请直接登录');
  }
  if (purpose === 'reset' && !exists) {
    return fail(res, 404, '该邮箱尚未注册');
  }
  const last = db.prepare(
    'SELECT created_at FROM verify_codes WHERE email = ? AND purpose = ? ORDER BY id DESC LIMIT 1'
  ).get(email, purpose);
  if (last && Date.now() - last.created_at < RESEND_INTERVAL_MS) {
    const wait = Math.ceil((RESEND_INTERVAL_MS - (Date.now() - last.created_at)) / 1000);
    return fail(res, 429, `发送太频繁，请 ${wait} 秒后再试`);
  }
  const code = String(Math.floor(100000 + Math.random() * 900000));
  const now = Date.now();
  db.prepare(
    'INSERT INTO verify_codes (email, purpose, code, expires_at, used, created_at) VALUES (?, ?, ?, ?, 0, ?)'
  ).run(email, purpose, code, now + CODE_TTL_MS, now);
  try {
    const result = await sendVerifyCode(email, code);
    return ok(res, { sent: true, delivered: result.delivered });
  } catch (err) {
    console.error('send mail failed:', err.message);
    return fail(res, 500, '验证码邮件发送失败，请检查服务端 SMTP 配置');
  }
});

/** 注册：手机号 + 邮箱验证码，写入用户表 */
app.post('/api/auth/register', (req, res) => {
  const email = String(req.body.email || '').trim().toLowerCase();
  const phone = String(req.body.phone || '').trim();
  const code = String(req.body.code || '').trim();
  const password = String(req.body.password || '');

  if (!EMAIL_RE.test(email)) {
    return fail(res, 400, '邮箱格式不正确');
  }
  if (!PHONE_RE.test(phone)) {
    return fail(res, 400, '请输入正确的 11 位手机号');
  }
  if (db.prepare('SELECT id FROM users WHERE email = ?').get(email)) {
    return fail(res, 409, '该邮箱已注册，请直接登录');
  }
  if (db.prepare('SELECT id FROM users WHERE phone = ?').get(phone)) {
    return fail(res, 409, '该手机号已被注册');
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
    'INSERT INTO users (email, phone, password_hash, salt, created_at, last_login_at) VALUES (?, ?, ?, ?, ?, ?)'
  ).run(email, phone, hash, salt, now, now);
  db.prepare('UPDATE verify_codes SET used = 1 WHERE id = ?').run(record.id);
  const token = createSession(info.lastInsertRowid);
  console.log(`[auth] 注册成功 email=${email} phone=${phone} id=${info.lastInsertRowid}`);
  return ok(res, { token: token, email: email, phone: phone });
});

/** 登录：账号支持邮箱或手机号 */
app.post('/api/auth/login', (req, res) => {
  const account = String(req.body.account || req.body.email || '').trim().toLowerCase();
  const password = String(req.body.password || '');
  if (account.length === 0 || password.length === 0) {
    return fail(res, 400, '请输入账号和密码');
  }
  const user = db.prepare(
    'SELECT id, email, phone, password_hash, salt FROM users WHERE email = ? OR phone = ?'
  ).get(account, account);
  if (!user) {
    return fail(res, 401, '账号或密码不正确');
  }
  if (!verifyPassword(password, user.salt, user.password_hash)) {
    return fail(res, 401, '账号或密码不正确');
  }
  db.prepare('UPDATE users SET last_login_at = ? WHERE id = ?').run(Date.now(), user.id);
  const token = createSession(user.id);
  console.log(`[auth] 登录成功 account=${account}`);
  return ok(res, { token: token, email: user.email, phone: user.phone });
});

/** 忘记密码：邮箱验证码重置密码，成功后作废该用户全部登录态 */
app.post('/api/auth/reset-password', (req, res) => {
  const email = String(req.body.email || '').trim().toLowerCase();
  const code = String(req.body.code || '').trim();
  const password = String(req.body.password || '');

  if (!EMAIL_RE.test(email)) {
    return fail(res, 400, '邮箱格式不正确');
  }
  const strength = passwordStrength(password);
  if (strength === 'weak' || strength === 'invalid') {
    return fail(res, 400, '密码强度不足，至少需要 8 位且包含字母和数字');
  }
  const user = db.prepare('SELECT id FROM users WHERE email = ?').get(email);
  if (!user) {
    return fail(res, 404, '该邮箱尚未注册');
  }
  const record = db.prepare(
    'SELECT id, code, expires_at FROM verify_codes WHERE email = ? AND purpose = ? AND used = 0 ORDER BY id DESC LIMIT 1'
  ).get(email, 'reset');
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
  db.prepare('UPDATE users SET password_hash = ?, salt = ? WHERE id = ?').run(hash, salt, user.id);
  db.prepare('UPDATE verify_codes SET used = 1 WHERE id = ?').run(record.id);
  db.prepare('DELETE FROM sessions WHERE user_id = ?').run(user.id);
  console.log(`[auth] 重置密码成功 email=${email}`);
  return ok(res, { reset: true });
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
    'SELECT s.user_id AS user_id, s.expires_at AS expires_at, u.email AS email, u.phone AS phone ' +
    'FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.token = ?'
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
  const row = db.prepare(
    'SELECT email, phone, nickname, avatar, signature, gender, birthday, created_at FROM users WHERE id = ?'
  ).get(user.user_id);
  return ok(res, {
    email: row.email,
    phone: row.phone || '',
    nickname: row.nickname || '',
    avatar: row.avatar || '',
    signature: row.signature || '',
    gender: row.gender || '',
    birthday: row.birthday || '',
    createdAt: row.created_at
  });
});

/** 更新个人资料：昵称、头像、个性签名、性别、生日 */
app.put('/api/auth/profile', (req, res) => {
  const user = authUser(req, res);
  if (user === null) {
    return;
  }
  const nickname = String(req.body.nickname === undefined ? '' : req.body.nickname).trim();
  const avatar = String(req.body.avatar === undefined ? '' : req.body.avatar);
  const signature = String(req.body.signature === undefined ? '' : req.body.signature).trim();
  const gender = String(req.body.gender === undefined ? '' : req.body.gender).trim();
  const birthday = String(req.body.birthday === undefined ? '' : req.body.birthday).trim();

  if (nickname.length > 20) {
    return fail(res, 400, '昵称最多 20 个字');
  }
  if (signature.length > 50) {
    return fail(res, 400, '个性签名最多 50 个字');
  }
  if (gender.length > 0 && gender !== 'male' && gender !== 'female' && gender !== 'secret') {
    return fail(res, 400, '性别取值不正确');
  }
  if (birthday.length > 0 && !/^\d{4}-\d{2}-\d{2}$/.test(birthday)) {
    return fail(res, 400, '生日格式应为 YYYY-MM-DD');
  }
  if (avatar.length > 0 && !/^data:image\/(png|jpeg|webp);base64,/.test(avatar)) {
    return fail(res, 400, '头像格式不正确');
  }
  if (avatar.length > 3 * 1024 * 1024) {
    return fail(res, 400, '头像图片过大，请重新选择');
  }

  db.prepare(
    'UPDATE users SET nickname = ?, avatar = ?, signature = ?, gender = ?, birthday = ? WHERE id = ?'
  ).run(nickname, avatar, signature, gender, birthday, user.user_id);
  console.log(`[auth] 资料已更新 email=${user.email}`);
  return ok(res, { updated: true });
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
  startScheduler(db, createLedgerRouter.categoryMeta);
});
