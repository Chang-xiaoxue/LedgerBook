const { sendMail } = require('./mailer');

const DAY_MS = 24 * 3600 * 1000;
const TOP_LIMIT = 5;
const THEME = '#2F6BFF';

const SQL_REPORT_LOG = 'CREATE TABLE IF NOT EXISTS report_log (' +
  'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
  'user_id INTEGER NOT NULL, ' +
  'month TEXT NOT NULL, ' +
  'sent_at INTEGER NOT NULL, ' +
  'UNIQUE (user_id, month))';

function initTables(db) {
  db.exec(SQL_REPORT_LOG);
}

/** 'YYYY-MM' 格式校验并换算成当月时间区间 [start, end) */
function monthRange(month) {
  const matched = /^(\d{4})-(\d{2})$/.exec(String(month || ''));
  if (!matched) {
    return null;
  }
  const year = Number(matched[1]);
  const mon = Number(matched[2]);
  if (mon < 1 || mon > 12) {
    return null;
  }
  return {
    key: `${year}-${mon < 10 ? '0' + mon : mon}`,
    label: `${year}年${mon}月`,
    start: new Date(year, mon - 1, 1).getTime(),
    end: new Date(year, mon, 1).getTime()
  };
}

function previousMonthKey(month) {
  const matched = /^(\d{4})-(\d{2})$/.exec(String(month || ''));
  if (!matched) {
    return '';
  }
  let year = Number(matched[1]);
  let mon = Number(matched[2]) - 1;
  if (mon === 0) {
    mon = 12;
    year -= 1;
  }
  return `${year}-${mon < 10 ? '0' + mon : mon}`;
}

/** 以本地时区计算上一个自然月 */
function lastMonthKey(date) {
  const year = date.getMonth() === 0 ? date.getFullYear() - 1 : date.getFullYear();
  const mon = date.getMonth() === 0 ? 12 : date.getMonth();
  return `${year}-${mon < 10 ? '0' + mon : mon}`;
}

function money(value) {
  return (Math.round(Number(value || 0) * 100) / 100).toFixed(2);
}

function querySummary(db, userId, start, end) {
  const rows = db.prepare(
    'SELECT type, SUM(amount) AS total, COUNT(*) AS cnt FROM bills ' +
    'WHERE user_id = ? AND date >= ? AND date < ? GROUP BY type'
  ).all(userId, start, end);
  let expense = 0;
  let income = 0;
  let count = 0;
  for (let i = 0; i < rows.length; i++) {
    if (rows[i].type === 0) {
      expense = rows[i].total || 0;
    } else if (rows[i].type === 1) {
      income = rows[i].total || 0;
    }
    count += rows[i].cnt || 0;
  }
  return { expense: expense, income: income, count: count };
}

/** 汇总某用户某月的收支数据 */
function buildReport(db, userId, month, resolveCategory) {
  const range = monthRange(month);
  if (range === null) {
    throw new Error('月份格式不正确，应为 YYYY-MM');
  }
  const current = querySummary(db, userId, range.start, range.end);
  const prevRange = monthRange(previousMonthKey(range.key));
  const previous = prevRange === null ?
    { expense: 0, income: 0, count: 0 } :
    querySummary(db, userId, prevRange.start, prevRange.end);

  const rows = db.prepare(
    'SELECT category_id AS cid, SUM(amount) AS total, COUNT(*) AS cnt FROM bills ' +
    'WHERE user_id = ? AND type = 0 AND date >= ? AND date < ? ' +
    'GROUP BY category_id ORDER BY total DESC'
  ).all(userId, range.start, range.end);

  const categories = [];
  for (let i = 0; i < rows.length; i++) {
    const meta = resolveCategory(db, userId, rows[i].cid);
    const percent = current.expense > 0 ? rows[i].total / current.expense * 100 : 0;
    categories.push({
      name: meta.name,
      icon: meta.icon,
      amount: rows[i].total,
      count: rows[i].cnt,
      percent: percent
    });
  }

  const budgetRow = db.prepare('SELECT amount FROM budgets WHERE user_id = ? AND month = ? AND category_id = 0')
    .get(userId, range.key);
  const budget = budgetRow ? budgetRow.amount : 0;

  let diffPercent = 0;
  if (previous.expense > 0) {
    diffPercent = (current.expense - previous.expense) / previous.expense * 100;
  }

  return {
    month: range.key,
    label: range.label,
    expense: current.expense,
    income: current.income,
    balance: current.income - current.expense,
    count: current.count,
    topCategories: categories.slice(0, TOP_LIMIT),
    categoryCount: categories.length,
    budget: budget,
    budgetLeft: budget - current.expense,
    prevExpense: previous.expense,
    diffPercent: diffPercent
  };
}

function bar(percent, color) {
  const width = Math.max(0, Math.min(100, percent));
  return '<table role="presentation" cellpadding="0" cellspacing="0" border="0" width="100%" ' +
    'style="background:#EEF1F6;border-radius:3px;height:6px"><tr>' +
    `<td width="${width.toFixed(1)}%" style="background:${color};border-radius:3px;height:6px"></td>` +
    '<td></td></tr></table>';
}

function statCell(title, value, color) {
  return '<td width="33.33%" align="center" style="padding:12px 4px">' +
    `<div style="font-size:11px;color:#8A93A5;padding-bottom:4px">${title}</div>` +
    `<div style="font-size:17px;font-weight:bold;color:${color}">¥${value}</div>` +
    '</td>';
}

/** 生成邮件 HTML，只用表格与内联样式，避免邮件客户端兼容问题 */
function renderHtml(report, user) {
  const nick = user.nickname && user.nickname.length > 0 ? user.nickname : user.email;
  const diffText = report.prevExpense > 0 ?
    (report.diffPercent >= 0 ?
      `支出比上月多 ${report.diffPercent.toFixed(1)}%` :
      `支出比上月少 ${Math.abs(report.diffPercent).toFixed(1)}%`) :
    '上月没有支出记录';

  let rows = '';
  for (let i = 0; i < report.topCategories.length; i++) {
    const item = report.topCategories[i];
    rows += '<tr>' +
      `<td style="padding:7px 0;font-size:13px;color:#333A48">${item.icon} ${item.name}</td>` +
      `<td align="right" style="padding:7px 0;font-size:13px;color:#333A48">¥${money(item.amount)}</td>` +
      `<td align="right" style="padding:7px 0 7px 10px;font-size:12px;color:#8A93A5" width="40">` +
      `${item.percent.toFixed(1)}%</td>` +
      '</tr>' +
      `<tr><td colspan="3" style="padding:0 0 6px 0">${bar(item.percent, THEME)}</td></tr>`;
  }
  if (rows.length === 0) {
    rows = '<tr><td style="padding:10px 0;font-size:13px;color:#8A93A5">本月没有支出记录</td></tr>';
  }

  let budgetBlock = '';
  if (report.budget > 0) {
    const usedPercent = report.budget > 0 ? report.expense / report.budget * 100 : 0;
    const over = report.budgetLeft < 0;
    budgetBlock =
      '<div style="padding:16px;background:#F7F9FC;border-radius:10px;margin-top:14px">' +
      '<div style="font-size:12px;color:#8A93A5;padding-bottom:6px">预算执行</div>' +
      `<div style="font-size:13px;color:#333A48;padding-bottom:8px">预算 ¥${money(report.budget)}，` +
      `已用 ¥${money(report.expense)}（${usedPercent.toFixed(1)}%）</div>` +
      bar(usedPercent, over ? '#E5484D' : THEME) +
      `<div style="font-size:12px;color:${over ? '#E5484D' : '#1FA97A'};padding-top:8px">` +
      (over ? `超支 ¥${money(-report.budgetLeft)}` : `剩余 ¥${money(report.budgetLeft)}`) +
      '</div></div>';
  }

  return '<!DOCTYPE html><html><head><meta charset="utf-8"></head>' +
    '<body style="margin:0;padding:20px 12px;background:#F1F3F7;' +
    'font-family:-apple-system,BlinkMacSystemFont,\'PingFang SC\',\'Microsoft YaHei\',sans-serif">' +
    '<table role="presentation" cellpadding="0" cellspacing="0" border="0" width="100%">' +
    '<tr><td align="center">' +
    '<table role="presentation" cellpadding="0" cellspacing="0" border="0" width="560" ' +
    'style="max-width:560px;background:#FFFFFF;border-radius:14px;overflow:hidden">' +
    `<tr><td style="background:${THEME};padding:22px 22px 18px 22px">` +
    `<div style="font-size:18px;font-weight:bold;color:#FFFFFF">${report.label}收支报告</div>` +
    `<div style="font-size:12px;color:#D8E4FF;padding-top:6px">${nick} · 记账本</div>` +
    '</td></tr>' +
    '<tr><td style="padding:8px 14px 0 14px">' +
    '<table role="presentation" cellpadding="0" cellspacing="0" border="0" width="100%"><tr>' +
    statCell('总支出', money(report.expense), '#333A48') +
    statCell('总收入', money(report.income), '#1FA97A') +
    statCell('结余', money(report.balance), report.balance < 0 ? '#E5484D' : THEME) +
    '</tr></table></td></tr>' +
    '<tr><td style="padding:4px 22px 0 22px">' +
    `<div style="font-size:12px;color:#8A93A5">本月共 ${report.count} 笔记录，${diffText}</div></td></tr>` +
    '<tr><td style="padding:14px 22px 0 22px">' +
    '<div style="font-size:13px;font-weight:bold;color:#333A48;padding-bottom:8px">支出构成' +
    (report.categoryCount > TOP_LIMIT ? `（前 ${TOP_LIMIT} 项）` : '') + '</div>' +
    '<table role="presentation" cellpadding="0" cellspacing="0" border="0" width="100%">' +
    rows + '</table></td></tr>' +
    `<tr><td style="padding:0 22px">${budgetBlock}</td></tr>` +
    '<tr><td style="padding:18px 22px 22px 22px">' +
    '<div style="font-size:11px;color:#A8B0C0;border-top:1px solid #EDF0F5;padding-top:12px">' +
    '本邮件由记账本每月 1 日自动汇总发送，如需关闭可在个人信息页反馈。</div>' +
    '</td></tr></table></td></tr></table></body></html>';
}

/** 发送单个用户的月度报告，成功后在 report_log 落一条记录防重复 */
async function sendMonthlyReport(db, user, month, resolveCategory) {
  const report = buildReport(db, user.id, month, resolveCategory);
  if (report.count === 0) {
    return { month: report.month, label: report.label, sent: false, delivered: false, reason: '该月没有记账记录' };
  }
  const html = renderHtml(report, user);
  const result = await sendMail(user.email, `${report.label}收支报告`, html);
  db.prepare('INSERT OR REPLACE INTO report_log (user_id, month, sent_at) VALUES (?, ?, ?)')
    .run(user.id, report.month, Date.now());
  console.log(`[report] 已发送 ${report.month} 报告 -> ${user.email} delivered=${result.delivered}`);
  return {
    month: report.month,
    label: report.label,
    sent: true,
    delivered: result.delivered,
    expense: report.expense,
    income: report.income,
    count: report.count
  };
}

/**
 * 每月 1 日 8 点之后给所有用户补发上月报告。
 * 每 30 分钟检查一次，report_log 保证同一用户同一个月只发一次。
 */
function startScheduler(db, resolveCategory) {
  initTables(db);
  const tick = () => {
    const now = new Date();
    if (now.getDate() !== 1 || now.getHours() < 8) {
      return;
    }
    const month = lastMonthKey(now);
    const users = db.prepare('SELECT id, email, nickname FROM users').all();
    for (let i = 0; i < users.length; i++) {
      const sent = db.prepare('SELECT id FROM report_log WHERE user_id = ? AND month = ?')
        .get(users[i].id, month);
      if (sent) {
        continue;
      }
      sendMonthlyReport(db, users[i], month, resolveCategory).catch((err) => {
        console.error(`[report] 发送失败 user=${users[i].email} ${err.message}`);
      });
    }
  };
  setInterval(tick, 30 * 60 * 1000);
  console.log('[report] 月报调度器已启动：每月 1 日 8 点后补发上月报告');
}

module.exports = {
  initTables,
  monthRange,
  previousMonthKey,
  lastMonthKey,
  buildReport,
  renderHtml,
  sendMonthlyReport,
  startScheduler
};
