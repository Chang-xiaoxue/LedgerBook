const express = require('express');
const { sendMonthlyReport, lastMonthKey, monthRange } = require('./report');

/**
 * 账本数据全部落在服务端 SQLite，按用户隔离。
 * 这里的内置分类、账户需与 App 端 LedgerModel.ets 保持一致，
 * 客户端只传 id，名称与图标由服务端补齐，避免两端定义漂移。
 */
const CATEGORY_SEEDS = [
  { name: '餐饮', type: 0, icon: '🍜' },
  { name: '交通', type: 0, icon: '🚌' },
  { name: '购物', type: 0, icon: '🛍️' },
  { name: '居住', type: 0, icon: '🏠' },
  { name: '娱乐', type: 0, icon: '🎮' },
  { name: '医疗', type: 0, icon: '💊' },
  { name: '学习', type: 0, icon: '📚' },
  { name: '人情', type: 0, icon: '🎁' },
  { name: '其他', type: 0, icon: '📦' },
  { name: '工资', type: 1, icon: '💰' },
  { name: '兼职', type: 1, icon: '💼' },
  { name: '理财', type: 1, icon: '📈' },
  { name: '红包', type: 1, icon: '🧧' },
  { name: '其他', type: 1, icon: '📦' }
];

const ACCOUNT_SEEDS = [
  { name: '现金' },
  { name: '微信' },
  { name: '支付宝' },
  { name: '银行卡' }
];

/** 自定义分类 id 从 100 起，与 App 端 CUSTOM_CATEGORY_ID_BASE 对齐 */
const CUSTOM_ID_BASE = 100;

const SQL_TABLES = [
  'CREATE TABLE IF NOT EXISTS bills (' +
    'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
    'user_id INTEGER NOT NULL, ' +
    'amount REAL NOT NULL, ' +
    'type INTEGER NOT NULL, ' +
    'category_id INTEGER NOT NULL, ' +
    'account_id INTEGER NOT NULL, ' +
    'date INTEGER NOT NULL, ' +
    'remark TEXT NOT NULL DEFAULT \'\', ' +
    'image TEXT NOT NULL DEFAULT \'\', ' +
    'created_at INTEGER NOT NULL)',
  'CREATE INDEX IF NOT EXISTS idx_bills_user_date ON bills (user_id, date)',
  'CREATE TABLE IF NOT EXISTS categories (' +
    'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
    'user_id INTEGER NOT NULL, ' +
    'name TEXT NOT NULL, ' +
    'type INTEGER NOT NULL, ' +
    'icon TEXT NOT NULL DEFAULT \'\', ' +
    'sort INTEGER NOT NULL DEFAULT 0)',
  'CREATE TABLE IF NOT EXISTS budgets (' +
    'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
    'user_id INTEGER NOT NULL, ' +
    'month TEXT NOT NULL, ' +
    'category_id INTEGER NOT NULL DEFAULT 0, ' +
    'amount REAL NOT NULL, ' +
    'UNIQUE (user_id, month, category_id))'
];

function initTables(db) {
  for (let i = 0; i < SQL_TABLES.length; i++) {
    db.exec(SQL_TABLES[i]);
  }
  // 老库升级：bills 早期没有 image 列，缺列时补上
  const columns = db.prepare('PRAGMA table_info(bills)').all();
  let hasImage = false;
  for (let i = 0; i < columns.length; i++) {
    if (columns[i].name === 'image') {
      hasImage = true;
    }
  }
  if (!hasImage) {
    db.exec('ALTER TABLE bills ADD COLUMN image TEXT NOT NULL DEFAULT \'\'');
    console.log('[ledger] bills 表已补充 image 列');
  }
  // 老库升级：budgets 早期只有整月总预算，缺 category_id 时重建表并迁移老数据
  const budgetColumns = db.prepare('PRAGMA table_info(budgets)').all();
  let hasCategoryId = false;
  for (let i = 0; i < budgetColumns.length; i++) {
    if (budgetColumns[i].name === 'category_id') {
      hasCategoryId = true;
    }
  }
  if (!hasCategoryId) {
    db.exec('ALTER TABLE budgets RENAME TO budgets_old');
    db.exec('CREATE TABLE budgets (' +
      'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
      'user_id INTEGER NOT NULL, ' +
      'month TEXT NOT NULL, ' +
      'category_id INTEGER NOT NULL DEFAULT 0, ' +
      'amount REAL NOT NULL, ' +
      'UNIQUE (user_id, month, category_id))');
    db.exec('INSERT INTO budgets (user_id, month, category_id, amount) ' +
      'SELECT user_id, month, 0, amount FROM budgets_old');
    db.exec('DROP TABLE budgets_old');
    console.log('[ledger] budgets 表已升级为分类预算');
  }
}

function ok(res, data) {
  res.json({ ok: true, data: data });
}

function fail(res, status, message) {
  res.status(status).json({ ok: false, message: message });
}

function toAmount(value) {
  const num = Number(value);
  if (!Number.isFinite(num) || num <= 0) {
    return null;
  }
  return Math.round(num * 100) / 100;
}

function toInt(value) {
  const num = Number(value);
  if (!Number.isInteger(num)) {
    return null;
  }
  return num;
}

/** 解析 YYYY-MM 为该月 1 日的本地时间，格式不对返回 null */
function monthAnchor(text) {
  const matched = /^(\d{4})-(\d{2})$/.exec(text);
  if (!matched) {
    return null;
  }
  return new Date(Number(matched[1]), Number(matched[2]) - 1, 1);
}

/** 账单照片以 data URL 形式提交，限制文本长度约 700KB（约 500KB 图片） */
const IMAGE_MAX_LENGTH = 700 * 1024;

/** 返回 '' 表示没有照片，null 表示格式不合法或过大 */
function toImage(value) {
  if (value === undefined || value === null) {
    return '';
  }
  const text = String(value).trim();
  if (text.length === 0) {
    return '';
  }
  if (text.indexOf('data:image/') !== 0 || text.length > IMAGE_MAX_LENGTH) {
    return null;
  }
  return text;
}

/** 内置分类与自定义分类合并后的元信息 */
function categoryMeta(db, userId, categoryId) {
  if (categoryId >= 1 && categoryId <= CATEGORY_SEEDS.length) {
    return CATEGORY_SEEDS[categoryId - 1];
  }
  const row = db.prepare('SELECT name, icon FROM categories WHERE id = ? AND user_id = ?')
    .get(categoryId, userId);
  if (!row) {
    return { name: '未分类', icon: '📦' };
  }
  return { name: row.name, icon: row.icon };
}

function accountName(accountId) {
  if (accountId >= 1 && accountId <= ACCOUNT_SEEDS.length) {
    return ACCOUNT_SEEDS[accountId - 1].name;
  }
  return '现金';
}

module.exports = function createLedgerRouter(db, authUser) {
  initTables(db);
  const router = express.Router();

  // 所有账本接口都必须带登录 token
  router.use((req, res, next) => {
    const user = authUser(req, res);
    if (user === null) {
      return;
    }
    req.userId = user.user_id;
    next();
  });

  /** 账单列表：区间为 [start, end) */
  router.get('/bills', (req, res) => {
    const start = toInt(req.query.start);
    const end = toInt(req.query.end);
    if (start === null || end === null) {
      return fail(res, 400, '时间区间不合法');
    }
    const rows = db.prepare(
      'SELECT id, amount, type, category_id, account_id, date, remark, ' +
      '(image <> \'\') AS has_image FROM bills ' +
      'WHERE user_id = ? AND date >= ? AND date < ? ORDER BY date DESC, id DESC'
    ).all(req.userId, start, end);
    const list = rows.map((row) => {
      const meta = categoryMeta(db, req.userId, row.category_id);
      return {
        id: row.id,
        amount: row.amount,
        type: row.type,
        categoryId: row.category_id,
        categoryName: meta.name,
        icon: meta.icon,
        accountId: row.account_id,
        accountName: accountName(row.account_id),
        date: row.date,
        remark: row.remark,
        hasImage: row.has_image === 1
      };
    });
    return ok(res, { bills: list });
  });

  /** 新增账单 */
  router.post('/bills', (req, res) => {
    const amount = toAmount(req.body.amount);
    const type = toInt(req.body.type);
    const categoryId = toInt(req.body.categoryId);
    const accountId = toInt(req.body.accountId);
    const date = toInt(req.body.date);
    const remark = String(req.body.remark || '');
    const image = toImage(req.body.image);
    if (amount === null || type === null || categoryId === null || accountId === null || date === null) {
      return fail(res, 400, '账单参数不完整');
    }
    if (image === null) {
      return fail(res, 400, '照片格式不正确或超过大小限制');
    }
    const info = db.prepare(
      'INSERT INTO bills (user_id, amount, type, category_id, account_id, date, remark, image, created_at) ' +
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)'
    ).run(req.userId, amount, type, categoryId, accountId, date, remark, image, Date.now());
    console.log(`[ledger] 新增账单 user=${req.userId} id=${Number(info.lastInsertRowid)} image=${image.length}`);
    return ok(res, { id: Number(info.lastInsertRowid) });
  });

  /** 修改账单 */
  router.put('/bills/:id', (req, res) => {
    const id = toInt(req.params.id);
    const amount = toAmount(req.body.amount);
    const type = toInt(req.body.type);
    const categoryId = toInt(req.body.categoryId);
    const accountId = toInt(req.body.accountId);
    const date = toInt(req.body.date);
    const remark = String(req.body.remark || '');
    // 编辑时未提交 image 表示不动原照片，提交空串表示删除照片
    const hasImageField = req.body.image !== undefined;
    const image = toImage(req.body.image);
    if (id === null || amount === null || type === null || categoryId === null ||
      accountId === null || date === null) {
      return fail(res, 400, '账单参数不完整');
    }
    if (image === null) {
      return fail(res, 400, '照片格式不正确或超过大小限制');
    }
    let info = null;
    if (hasImageField) {
      info = db.prepare(
        'UPDATE bills SET amount = ?, type = ?, category_id = ?, account_id = ?, date = ?, remark = ?, image = ? ' +
        'WHERE id = ? AND user_id = ?'
      ).run(amount, type, categoryId, accountId, date, remark, image, id, req.userId);
    } else {
      info = db.prepare(
        'UPDATE bills SET amount = ?, type = ?, category_id = ?, account_id = ?, date = ?, remark = ? ' +
        'WHERE id = ? AND user_id = ?'
      ).run(amount, type, categoryId, accountId, date, remark, id, req.userId);
    }
    if (info.changes === 0) {
      return fail(res, 404, '账单不存在');
    }
    return ok(res, { updated: true });
  });

  /** 删除账单 */
  router.delete('/bills/:id', (req, res) => {
    const id = toInt(req.params.id);
    if (id === null) {
      return fail(res, 400, '账单 id 不合法');
    }
    db.prepare('DELETE FROM bills WHERE id = ? AND user_id = ?').run(id, req.userId);
    return ok(res, { deleted: true });
  });

  /** 单笔账单的照片：列表接口不返回大字段，进详情/编辑时单独取 */
  router.get('/bills/:id/image', (req, res) => {
    const id = toInt(req.params.id);
    if (id === null) {
      return fail(res, 400, '账单 id 不合法');
    }
    const row = db.prepare('SELECT image FROM bills WHERE id = ? AND user_id = ?').get(id, req.userId);
    if (!row) {
      return fail(res, 404, '账单不存在');
    }
    return ok(res, { image: row.image });
  });

  /** 月度汇总 */
  router.get('/summary', (req, res) => {
    const start = toInt(req.query.start);
    const end = toInt(req.query.end);
    if (start === null || end === null) {
      return fail(res, 400, '时间区间不合法');
    }
    const rows = db.prepare(
      'SELECT type, SUM(amount) AS total FROM bills WHERE user_id = ? AND date >= ? AND date < ? GROUP BY type'
    ).all(req.userId, start, end);
    let expense = 0;
    let income = 0;
    for (let i = 0; i < rows.length; i++) {
      if (rows[i].type === 0) {
        expense = rows[i].total;
      } else if (rows[i].type === 1) {
        income = rows[i].total;
      }
    }
    return ok(res, { expense: expense, income: income, balance: income - expense });
  });

  /** 统计页：某月各分类支出占比 */
  router.get('/share', (req, res) => {
    const start = toInt(req.query.start);
    const end = toInt(req.query.end);
    if (start === null || end === null) {
      return fail(res, 400, '时间区间不合法');
    }
    const rows = db.prepare(
      'SELECT category_id AS cid, SUM(amount) AS total FROM bills ' +
      'WHERE user_id = ? AND type = 0 AND date >= ? AND date < ? ' +
      'GROUP BY category_id ORDER BY total DESC'
    ).all(req.userId, start, end);
    const list = rows.map((row) => {
      const meta = categoryMeta(db, req.userId, row.cid);
      return { categoryId: row.cid, name: meta.name, icon: meta.icon, amount: row.total };
    });
    return ok(res, { shares: list });
  });

  /** 近 N 个月收支趋势，末尾是 month 指定月（不传则当前月），供统计页画趋势图 */
  router.get('/trend', (req, res) => {
    let months = toInt(req.query.months);
    if (months === null) {
      months = 6;
    }
    months = Math.max(1, Math.min(12, months));
    const anchor = monthAnchor(String(req.query.month || ''));
    const base = anchor === null ? new Date() : anchor;
    const points = [];
    for (let i = months - 1; i >= 0; i--) {
      const first = new Date(base.getFullYear(), base.getMonth() - i, 1);
      const start = first.getTime();
      const end = new Date(first.getFullYear(), first.getMonth() + 1, 1).getTime();
      const rows = db.prepare(
        'SELECT type, SUM(amount) AS total FROM bills WHERE user_id = ? AND date >= ? AND date < ? GROUP BY type'
      ).all(req.userId, start, end);
      let expense = 0;
      let income = 0;
      for (let j = 0; j < rows.length; j++) {
        if (rows[j].type === 0) {
          expense = rows[j].total;
        } else if (rows[j].type === 1) {
          income = rows[j].total;
        }
      }
      points.push({
        month: `${first.getFullYear()}-${String(first.getMonth() + 1).padStart(2, '0')}`,
        label: `${first.getMonth() + 1}月`,
        expense: expense,
        income: income
      });
    }
    return ok(res, { points: points });
  });

  /** 分类列表：内置 + 自定义 */
  router.get('/categories', (req, res) => {
    const type = toInt(req.query.type);
    if (type === null) {
      return fail(res, 400, '分类类型不合法');
    }
    const list = [];
    for (let i = 0; i < CATEGORY_SEEDS.length; i++) {
      if (CATEGORY_SEEDS[i].type === type) {
        list.push({ id: i + 1, name: CATEGORY_SEEDS[i].name, icon: CATEGORY_SEEDS[i].icon });
      }
    }
    const rows = db.prepare(
      'SELECT id, name, icon FROM categories WHERE user_id = ? AND type = ? ORDER BY sort ASC, id ASC'
    ).all(req.userId, type);
    for (let i = 0; i < rows.length; i++) {
      list.push({ id: rows[i].id, name: rows[i].name, icon: rows[i].icon });
    }
    return ok(res, { categories: list });
  });

  /** 新增自定义分类 */
  router.post('/categories', (req, res) => {
    const name = String(req.body.name || '').trim();
    const icon = String(req.body.icon || '');
    const type = toInt(req.body.type);
    if (name.length === 0 || type === null) {
      return fail(res, 400, '分类名称和类型不能为空');
    }
    const row = db.prepare('SELECT COALESCE(MAX(id), ?) AS max_id FROM categories WHERE user_id = ?')
      .get(CUSTOM_ID_BASE - 1, req.userId);
    const id = Math.max(row.max_id + 1, CUSTOM_ID_BASE);
    db.prepare('INSERT INTO categories (id, user_id, name, type, icon, sort) VALUES (?, ?, ?, ?, ?, ?)')
      .run(id, req.userId, name, type, icon, 0);
    console.log(`[ledger] 新增分类 user=${req.userId} id=${id} name=${name}`);
    return ok(res, { id: id });
  });

  /** 修改自定义分类名称与图标 */
  router.put('/categories/:id', (req, res) => {
    const id = toInt(req.params.id);
    const name = String(req.body.name || '').trim();
    const icon = String(req.body.icon || '');
    if (id === null || name.length === 0) {
      return fail(res, 400, '分类参数不合法');
    }
    if (id < CUSTOM_ID_BASE) {
      return fail(res, 400, '内置分类不可修改');
    }
    const info = db.prepare('UPDATE categories SET name = ?, icon = ? WHERE id = ? AND user_id = ?')
      .run(name, icon, id, req.userId);
    if (info.changes === 0) {
      return fail(res, 404, '分类不存在');
    }
    return ok(res, { updated: true });
  });

  /** 删除自定义分类 */
  router.delete('/categories/:id', (req, res) => {
    const id = toInt(req.params.id);
    if (id === null) {
      return fail(res, 400, '分类 id 不合法');
    }
    if (id < CUSTOM_ID_BASE) {
      return fail(res, 400, '内置分类不可删除');
    }
    db.prepare('DELETE FROM categories WHERE id = ? AND user_id = ?').run(id, req.userId);
    return ok(res, { deleted: true });
  });

  /** 某分类下的账单条数，删除分类前校验 */
  router.get('/categories/:id/count', (req, res) => {
    const id = toInt(req.params.id);
    if (id === null) {
      return fail(res, 400, '分类 id 不合法');
    }
    const row = db.prepare('SELECT COUNT(*) AS c FROM bills WHERE user_id = ? AND category_id = ?')
      .get(req.userId, id);
    return ok(res, { count: row.c });
  });

  /** 查询月度预算：amount 为整月总预算，items 为各分类预算 */
  router.get('/budget', (req, res) => {
    const month = String(req.query.month || '');
    if (month.length === 0) {
      return fail(res, 400, '月份不能为空');
    }
    const rows = db.prepare('SELECT category_id, amount FROM budgets WHERE user_id = ? AND month = ?')
      .all(req.userId, month);
    let amount = 0;
    const items = [];
    for (let i = 0; i < rows.length; i++) {
      if (rows[i].category_id === 0) {
        amount = rows[i].amount;
        continue;
      }
      const meta = categoryMeta(db, req.userId, rows[i].category_id);
      items.push({
        categoryId: rows[i].category_id,
        name: meta.name,
        icon: meta.icon,
        amount: rows[i].amount
      });
    }
    return ok(res, { amount: amount, items: items });
  });

  /**
   * 保存月度预算：amount 是整月总预算（0 表示清除），
   * items 传了才整体替换分类预算，每一项金额为 0 表示清除该分类。
   */
  router.put('/budget', (req, res) => {
    const month = String(req.body.month || '');
    const amount = Number(req.body.amount);
    const items = Array.isArray(req.body.items) ? req.body.items : null;
    if (month.length === 0 || !Number.isFinite(amount) || amount < 0) {
      return fail(res, 400, '预算参数不合法');
    }
    db.prepare('DELETE FROM budgets WHERE user_id = ? AND month = ? AND category_id = 0')
      .run(req.userId, month);
    if (amount > 0) {
      db.prepare('INSERT INTO budgets (user_id, month, category_id, amount) VALUES (?, ?, 0, ?)')
        .run(req.userId, month, Math.round(amount * 100) / 100);
    }
    if (items !== null) {
      db.prepare('DELETE FROM budgets WHERE user_id = ? AND month = ? AND category_id > 0')
        .run(req.userId, month);
      const insert = db.prepare(
        'INSERT INTO budgets (user_id, month, category_id, amount) VALUES (?, ?, ?, ?)'
      );
      for (let i = 0; i < items.length; i++) {
        const categoryId = toInt(items[i].categoryId);
        const itemAmount = Number(items[i].amount);
        if (categoryId === null || categoryId <= 0 || !Number.isFinite(itemAmount) || itemAmount <= 0) {
          continue;
        }
        insert.run(req.userId, month, categoryId, Math.round(itemAmount * 100) / 100);
      }
    }
    return ok(res, { saved: true });
  });

  /** 手动触发月度报告：不传 month 时默认上一个自然月 */
  router.post('/report/send', async (req, res) => {
    let month = String(req.body.month || '').trim();
    if (month.length === 0) {
      month = lastMonthKey(new Date());
    }
    if (monthRange(month) === null) {
      return fail(res, 400, '月份格式不正确，应为 YYYY-MM');
    }
    const user = db.prepare('SELECT id, email, nickname FROM users WHERE id = ?').get(req.userId);
    if (!user) {
      return fail(res, 404, '用户不存在');
    }
    try {
      const result = await sendMonthlyReport(db, user, month, categoryMeta);
      if (!result.sent) {
        return fail(res, 400, result.reason || '该月没有可发送的数据');
      }
      return ok(res, result);
    } catch (err) {
      console.error(`[report] 手动发送失败 user=${user.email} ${err.message}`);
      return fail(res, 500, '报告发送失败，请检查服务端 SMTP 配置');
    }
  });

  return router;
};

// 报告模块需要复用分类名称解析
module.exports.categoryMeta = categoryMeta;
