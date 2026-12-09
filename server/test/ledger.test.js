const { test } = require('node:test');
const assert = require('node:assert');
const express = require('express');
const { DatabaseSync } = require('node:sqlite');
const createLedgerRouter = require('../src/ledger');

/** 构造一个只挂账本路由的测试服务，用请求头 x-user 模拟登录用户 */
async function withLedger(fn, existingDb) {
  const db = existingDb || new DatabaseSync(':memory:');
  const app = express();
  app.use(express.json({ limit: '4mb' }));
  app.use(createLedgerRouter(db, (req, res) => {
    const userId = Number(req.headers['x-user']);
    if (!Number.isInteger(userId) || userId <= 0) {
      res.status(401).json({ ok: false, message: '未登录' });
      return null;
    }
    return { user_id: userId };
  }));
  const server = app.listen(0, '127.0.0.1');
  await new Promise((resolve) => server.once('listening', resolve));
  const base = `http://127.0.0.1:${server.address().port}`;
  try {
    await fn({ db, base });
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
}

async function call(base, userId, method, path, body) {
  const headers = {};
  if (userId !== undefined && userId !== null) {
    headers['x-user'] = String(userId);
  }
  const options = { method: method, headers: headers };
  if (body !== undefined) {
    headers['Content-Type'] = 'application/json';
    options.body = JSON.stringify(body);
  }
  const response = await fetch(base + path, options);
  return { status: response.status, body: await response.json() };
}

/** 2026-12-05 12:00 本地时间，测试数据统一用这个月 */
function at(year, month, day) {
  return new Date(year, month - 1, day, 12, 0, 0).getTime();
}

const DEC_START = at(2026, 12, 1);
const JAN_START = at(2027, 1, 1);

test('账本接口未登录返回 401', async () => {
  await withLedger(async ({ base }) => {
    const res = await call(base, undefined, 'GET', '/bills?start=0&end=1');
    assert.equal(res.status, 401);
    assert.equal(res.body.ok, false);
  });
});

test('未设置预算时返回 0 和空分类列表', async () => {
  await withLedger(async ({ base }) => {
    const res = await call(base, 1, 'GET', '/budget?month=2026-12');
    assert.equal(res.status, 200);
    assert.equal(res.body.data.amount, 0);
    assert.deepEqual(res.body.data.items, []);
  });
});

test('总预算与分类预算可一起保存并读回', async () => {
  await withLedger(async ({ base }) => {
    const save = await call(base, 1, 'PUT', '/budget', {
      month: '2026-12',
      amount: 1000,
      items: [
        { categoryId: 1, amount: 300 },
        { categoryId: 3, amount: 200.5 }
      ]
    });
    assert.equal(save.status, 200);

    const read = await call(base, 1, 'GET', '/budget?month=2026-12');
    assert.equal(read.body.data.amount, 1000);
    assert.equal(read.body.data.items.length, 2);
    const dining = read.body.data.items.find((item) => item.categoryId === 1);
    assert.equal(dining.name, '餐饮');
    assert.equal(dining.amount, 300);
  });
});

test('只提交总预算时保留已有分类预算', async () => {
  await withLedger(async ({ base }) => {
    await call(base, 1, 'PUT', '/budget', {
      month: '2026-12',
      amount: 1000,
      items: [{ categoryId: 1, amount: 300 }]
    });
    await call(base, 1, 'PUT', '/budget', { month: '2026-12', amount: 800 });

    const read = await call(base, 1, 'GET', '/budget?month=2026-12');
    assert.equal(read.body.data.amount, 800);
    assert.equal(read.body.data.items.length, 1);
    assert.equal(read.body.data.items[0].amount, 300);
  });
});

test('items 传空数组清除全部分类预算，总预算保留', async () => {
  await withLedger(async ({ base }) => {
    await call(base, 1, 'PUT', '/budget', {
      month: '2026-12',
      amount: 1000,
      items: [{ categoryId: 1, amount: 300 }]
    });
    await call(base, 1, 'PUT', '/budget', { month: '2026-12', amount: 1000, items: [] });

    const read = await call(base, 1, 'GET', '/budget?month=2026-12');
    assert.equal(read.body.data.amount, 1000);
    assert.deepEqual(read.body.data.items, []);
  });
});

test('总预算金额为 0 时只清除总预算', async () => {
  await withLedger(async ({ base }) => {
    await call(base, 1, 'PUT', '/budget', {
      month: '2026-12',
      amount: 1000,
      items: [{ categoryId: 1, amount: 300 }]
    });
    await call(base, 1, 'PUT', '/budget', { month: '2026-12', amount: 0 });

    const read = await call(base, 1, 'GET', '/budget?month=2026-12');
    assert.equal(read.body.data.amount, 0);
    assert.equal(read.body.data.items.length, 1);
  });
});

test('旧库 budgets 表自动迁移，原总预算变成 category_id=0', async () => {
  const db = new DatabaseSync(':memory:');
  db.exec('CREATE TABLE budgets (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, ' +
    'month TEXT NOT NULL, amount REAL NOT NULL, UNIQUE (user_id, month))');
  db.prepare('INSERT INTO budgets (user_id, month, amount) VALUES (?, ?, ?)').run(7, '2026-12', 800);

  await withLedger(async ({ base }) => {
    const res = await call(base, 7, 'GET', '/budget?month=2026-12');
    assert.equal(res.body.data.amount, 800);
    assert.deepEqual(res.body.data.items, []);
  }, db);
});

test('账单新增、查询与跨用户隔离', async () => {
  await withLedger(async ({ base }) => {
    await call(base, 1, 'POST', '/bills', {
      amount: 35.5, type: 0, categoryId: 1, accountId: 2,
      date: at(2026, 12, 5), remark: '午饭'
    });
    await call(base, 2, 'POST', '/bills', {
      amount: 99, type: 0, categoryId: 3, accountId: 1,
      date: at(2026, 12, 6), remark: '别人的账单'
    });

    const mine = await call(base, 1, 'GET', `/bills?start=${DEC_START}&end=${JAN_START}`);
    assert.equal(mine.body.data.bills.length, 1);
    assert.equal(mine.body.data.bills[0].amount, 35.5);
    assert.equal(mine.body.data.bills[0].categoryName, '餐饮');

    const other = await call(base, 2, 'GET', `/bills?start=${DEC_START}&end=${JAN_START}`);
    assert.equal(other.body.data.bills.length, 1);
    assert.equal(other.body.data.bills[0].remark, '别人的账单');
  });
});

test('月度汇总按收入支出分别统计', async () => {
  await withLedger(async ({ base }) => {
    await call(base, 1, 'POST', '/bills', {
      amount: 35.5, type: 0, categoryId: 1, accountId: 2, date: at(2026, 12, 5), remark: ''
    });
    await call(base, 1, 'POST', '/bills', {
      amount: 14, type: 0, categoryId: 2, accountId: 2, date: at(2026, 12, 6), remark: ''
    });
    await call(base, 1, 'POST', '/bills', {
      amount: 1000, type: 1, categoryId: 10, accountId: 4, date: at(2026, 12, 1), remark: '工资'
    });

    const res = await call(base, 1, 'GET', `/summary?start=${DEC_START}&end=${JAN_START}`);
    assert.equal(res.body.data.expense, 49.5);
    assert.equal(res.body.data.income, 1000);
    assert.equal(res.body.data.balance, 950.5);
  });
});

test('分类支出占比按金额倒序返回', async () => {
  await withLedger(async ({ base }) => {
    await call(base, 1, 'POST', '/bills', {
      amount: 80, type: 0, categoryId: 3, accountId: 2, date: at(2026, 12, 5), remark: ''
    });
    await call(base, 1, 'POST', '/bills', {
      amount: 20, type: 0, categoryId: 1, accountId: 2, date: at(2026, 12, 6), remark: ''
    });

    const res = await call(base, 1, 'GET', `/share?start=${DEC_START}&end=${JAN_START}`);
    assert.equal(res.body.data.shares[0].categoryId, 3);
    assert.equal(res.body.data.shares[0].amount, 80);
    assert.equal(res.body.data.shares[1].categoryId, 1);
  });
});

test('近 N 个月趋势覆盖指定月份区间', async () => {
  await withLedger(async ({ base }) => {
    await call(base, 1, 'POST', '/bills', {
      amount: 60, type: 0, categoryId: 1, accountId: 2, date: at(2026, 10, 10), remark: ''
    });
    await call(base, 1, 'POST', '/bills', {
      amount: 40, type: 0, categoryId: 1, accountId: 2, date: at(2026, 12, 10), remark: ''
    });

    const res = await call(base, 1, 'GET', '/trend?month=2026-12&months=3');
    const points = res.body.data.points;
    assert.equal(points.length, 3);
    assert.equal(points[0].month, '2026-10');
    assert.equal(points[0].expense, 60);
    assert.equal(points[2].month, '2026-12');
    assert.equal(points[2].expense, 40);
  });
});

test('自定义分类可增改删，内置分类受保护', async () => {
  await withLedger(async ({ base }) => {
    const created = await call(base, 1, 'POST', '/categories', { name: '话费', icon: '📱', type: 0 });
    const id = created.body.data.id;
    assert.ok(id >= 100);

    const listed = await call(base, 1, 'GET', '/categories?type=0');
    assert.ok(listed.body.data.categories.some((item) => item.id === id && item.name === '话费'));

    const renamed = await call(base, 1, 'PUT', `/categories/${id}`, { name: '通讯', icon: '📞' });
    assert.equal(renamed.status, 200);

    const builtin = await call(base, 1, 'PUT', '/categories/1', { name: '改名', icon: '' });
    assert.equal(builtin.status, 400);

    const builtinDelete = await call(base, 1, 'DELETE', '/categories/1');
    assert.equal(builtinDelete.status, 400);

    const removed = await call(base, 1, 'DELETE', `/categories/${id}`);
    assert.equal(removed.status, 200);
  });
});

test('账单照片按需返回，非法格式被拒绝', async () => {
  await withLedger(async ({ base }) => {
    const image = 'data:image/png;base64,AAAA';
    const created = await call(base, 1, 'POST', '/bills', {
      amount: 12, type: 0, categoryId: 1, accountId: 2, date: at(2026, 12, 5), remark: '', image: image
    });
    const id = created.body.data.id;

    const list = await call(base, 1, 'GET', `/bills?start=${DEC_START}&end=${JAN_START}`);
    assert.equal(list.body.data.bills[0].hasImage, true);

    const photo = await call(base, 1, 'GET', `/bills/${id}/image`);
    assert.equal(photo.body.data.image, image);

    const invalid = await call(base, 1, 'POST', '/bills', {
      amount: 12, type: 0, categoryId: 1, accountId: 2, date: at(2026, 12, 5), remark: '',
      image: 'http://example.com/a.png'
    });
    assert.equal(invalid.status, 400);
  });
});
