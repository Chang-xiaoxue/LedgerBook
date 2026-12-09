const { test } = require('node:test');
const assert = require('node:assert');
const { DatabaseSync } = require('node:sqlite');
const createLedgerRouter = require('../src/ledger');
const {
  monthRange,
  previousMonthKey,
  lastMonthKey,
  buildReport,
  renderHtml
} = require('../src/report');

/** 建一个带账本表的空库，createLedgerRouter 会顺带执行建表 */
function createDb() {
  const db = new DatabaseSync(':memory:');
  createLedgerRouter(db, () => null);
  return db;
}

function at(year, month, day) {
  return new Date(year, month - 1, day, 12, 0, 0).getTime();
}

test('月份区间解析与非法输入', () => {
  const range = monthRange('2026-12');
  assert.equal(range.key, '2026-12');
  assert.equal(range.label, '2026年12月');
  assert.equal(range.start, at(2026, 12, 1) - 12 * 3600 * 1000);
  assert.equal(range.end, at(2027, 1, 1) - 12 * 3600 * 1000);

  assert.equal(monthRange('2026-13'), null);
  assert.equal(monthRange('2026-1'), null);
  assert.equal(monthRange('abc'), null);
});

test('上个月与上月键跨年正确', () => {
  assert.equal(previousMonthKey('2026-01'), '2025-12');
  assert.equal(previousMonthKey('2026-12'), '2026-11');
  assert.equal(lastMonthKey(new Date(2026, 0, 15)), '2025-12');
  assert.equal(lastMonthKey(new Date(2026, 11, 15)), '2026-11');
});

test('月报汇总预算、分类与环比', () => {
  const db = createDb();
  const userId = 3;
  const insert = db.prepare(
    'INSERT INTO bills (user_id, amount, type, category_id, account_id, date, remark, image, created_at) ' +
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)'
  );
  insert.run(userId, 80, 0, 3, 2, at(2026, 11, 10), '', '', Date.now());
  insert.run(userId, 60, 0, 1, 2, at(2026, 12, 5), '', '', Date.now());
  insert.run(userId, 40, 0, 1, 2, at(2026, 12, 20), '', '', Date.now());
  insert.run(userId, 1000, 1, 10, 4, at(2026, 12, 1), '工资', '', Date.now());
  db.prepare('INSERT INTO budgets (user_id, month, category_id, amount) VALUES (?, ?, 0, ?)')
    .run(userId, '2026-12', 150);

  const report = buildReport(db, userId, '2026-12', createLedgerRouter.categoryMeta);
  assert.equal(report.expense, 100);
  assert.equal(report.income, 1000);
  assert.equal(report.balance, 900);
  assert.equal(report.count, 3);
  assert.equal(report.budget, 150);
  assert.equal(report.budgetLeft, 50);
  assert.equal(report.topCategories[0].name, '餐饮');
  assert.equal(report.topCategories[0].amount, 100);
  assert.equal(report.diffPercent, 25);

  const html = renderHtml(report, '测试用户');
  assert.ok(html.includes('2026年12月收支报告'));
  assert.ok(html.includes('餐饮'));
  assert.ok(html.includes('预算执行'));
});
