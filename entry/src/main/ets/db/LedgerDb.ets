import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import {
  AccountItem,
  AccountSeed,
  BillDraft,
  BillItem,
  BudgetRow,
  CategoryItem,
  CategoryRow,
  CUSTOM_CATEGORY_ID_BASE,
  CategorySeed,
  CategoryShare,
  MonthSummary,
  ACCOUNT_SEEDS,
  CATEGORY_SEEDS,
  TYPE_EXPENSE,
  TYPE_INCOME
} from '../model/LedgerModel';

const DB_NAME: string = 'ledger.db';
const DB_VERSION: number = 1;

const SQL_CREATE_CATEGORY: string =
  'CREATE TABLE IF NOT EXISTS t_category (' +
  'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
  'name TEXT NOT NULL, ' +
  'type INTEGER NOT NULL, ' +
  'icon TEXT NOT NULL DEFAULT \'\', ' +
  'sort INTEGER NOT NULL DEFAULT 0)';

const SQL_CREATE_ACCOUNT: string =
  'CREATE TABLE IF NOT EXISTS t_account (' +
  'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
  'name TEXT NOT NULL, ' +
  'icon TEXT NOT NULL DEFAULT \'\')';

const SQL_CREATE_BILL: string =
  'CREATE TABLE IF NOT EXISTS t_bill (' +
  'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
  'amount REAL NOT NULL, ' +
  'type INTEGER NOT NULL, ' +
  'category_id INTEGER NOT NULL, ' +
  'account_id INTEGER NOT NULL, ' +
  'date INTEGER NOT NULL, ' +
  'remark TEXT NOT NULL DEFAULT \'\', ' +
  'created_at INTEGER NOT NULL)';

const SQL_CREATE_BUDGET: string =
  'CREATE TABLE IF NOT EXISTS t_budget (' +
  'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
  'month TEXT NOT NULL, ' +
  'category_id INTEGER NOT NULL DEFAULT 0, ' +
  'amount REAL NOT NULL)';

/** 账单日期索引：月度查询与统计全靠它 */
const SQL_CREATE_BILL_INDEX: string = 'CREATE INDEX IF NOT EXISTS idx_bill_date ON t_bill (date)';

/**
 * 数据库入口：单例持有 RdbStore，负责建库、预置数据与全部增删改查。
 * 统计一律交给 SQL 聚合，不在内存里遍历。
 *
 * 降级策略：预览器（Previewer）不支持 relationalStore，打开数据库会失败。
 * 此时自动切换到内存存储，界面、分类、记账流程仍可完整运行；
 * 真机上一切照旧走 SQLite。
 */
export class LedgerDb {
  private static store: relationalStore.RdbStore | undefined = undefined;
  private static opening: Promise<relationalStore.RdbStore> | undefined = undefined;
  private static memoryMode: boolean = false;
  private static memoryBills: BillItem[] = [];
  private static memoryNextId: number = 1;
  /** 内存模式下用于落盘的 JSON 文件路径（预览器专用，真机不会走到） */
  private static memoryFile: string | undefined = undefined;
  private static budgetFile: string | undefined = undefined;
  private static categoryFile: string | undefined = undefined;
  private static memoryBudgets: BudgetRow[] = [];
  private static memoryCategories: CategoryRow[] = [];
  private static diskLoaded: boolean = false;

  private static async getStore(context: common.Context): Promise<relationalStore.RdbStore> {
    if (LedgerDb.store !== undefined) {
      return LedgerDb.store;
    }
    if (LedgerDb.opening === undefined) {
      LedgerDb.opening = LedgerDb.open(context);
    }
    return await LedgerDb.opening;
  }

  /** 取数据库；取不到或超时就标记内存模式并返回 undefined */
  private static async storeOrMemory(context: common.Context | undefined): Promise<relationalStore.RdbStore | undefined> {
    if (context === undefined || LedgerDb.memoryMode) {
      LedgerDb.memoryMode = true;
      await LedgerDb.ensureDiskLoaded(context);
      return undefined;
    }
    try {
      // 预览器里 getRdbStore 是 mock 实现，可能不返回也不抛错，
      // 用超时兜底；真机首次建库较慢，给足 5 秒避免误降级导致数据不落盘
      return await LedgerDb.withTimeout(LedgerDb.getStore(context), 5000);
    } catch (err) {
      LedgerDb.memoryMode = true;
      LedgerDb.store = undefined;
      LedgerDb.opening = undefined;
      await LedgerDb.ensureDiskLoaded(context);
      return undefined;
    }
  }

  /**
   * 预览器没有 SQLite，内存数据一关就没了。
   * 这里把内存账单序列化成 JSON 存到应用沙箱，下次启动读回来，
   * 让预览器里的记账数据可以跨会话保留；真机走数据库，不会执行到这里。
   */
  private static async ensureDiskLoaded(context: common.Context | undefined): Promise<void> {
    if (LedgerDb.diskLoaded) {
      return;
    }
    LedgerDb.diskLoaded = true;
    if (context === undefined) {
      return;
    }
    LedgerDb.memoryFile = `${context.filesDir}/preview_bills.json`;
    LedgerDb.budgetFile = `${context.filesDir}/preview_budget.json`;
    LedgerDb.categoryFile = `${context.filesDir}/preview_categories.json`;

    const billText: string | undefined = LedgerDb.readText(LedgerDb.memoryFile);
    if (billText !== undefined) {
      try {
        const list: BillItem[] = JSON.parse(billText) as BillItem[];
        if (list.length > 0) {
          LedgerDb.memoryBills = list;
          let maxId: number = 0;
          for (let i = 0; i < list.length; i++) {
            if (list[i].id > maxId) {
              maxId = list[i].id;
            }
          }
          LedgerDb.memoryNextId = maxId + 1;
        }
        console.info(`[LedgerBook] preview storage loaded bills=${list.length}`);
      } catch (err) {
        console.error(`[LedgerBook] preview bills parse failed: ${(err as Error).message}`);
      }
    }

    const budgetText: string | undefined = LedgerDb.readText(LedgerDb.budgetFile);
    if (budgetText !== undefined) {
      try {
        const rows: BudgetRow[] = JSON.parse(budgetText) as BudgetRow[];
        LedgerDb.memoryBudgets = rows;
        console.info(`[LedgerBook] preview storage loaded budgets=${rows.length}`);
      } catch (err) {
        console.error(`[LedgerBook] preview budget parse failed: ${(err as Error).message}`);
      }
    }

    const categoryText: string | undefined = LedgerDb.readText(LedgerDb.categoryFile);
    if (categoryText !== undefined) {
      try {
        const rows: CategoryRow[] = JSON.parse(categoryText) as CategoryRow[];
        LedgerDb.memoryCategories = rows;
        console.info(`[LedgerBook] preview storage loaded categories=${rows.length}`);
      } catch (err) {
        console.error(`[LedgerBook] preview category parse failed: ${(err as Error).message}`);
      }
    }
  }

  private static readText(path: string): string | undefined {
    try {
      if (!fs.accessSync(path)) {
        return undefined;
      }
      const stat: fs.Stat = fs.statSync(path);
      if (stat.size <= 0) {
        return undefined;
      }
      const file: fs.File = fs.openSync(path, fs.OpenMode.READ_ONLY);
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      fs.readSync(file.fd, buffer);
      fs.closeSync(file);
      return util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buffer));
    } catch (err) {
      console.error(`[LedgerBook] read ${path} failed: ${(err as Error).message}`);
      return undefined;
    }
  }

  private static writeText(path: string, text: string): void {
    try {
      const file: fs.File = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, text);
      fs.closeSync(file);
    } catch (err) {
      console.error(`[LedgerBook] write ${path} failed: ${(err as Error).message}`);
    }
  }

  /** 内存数据有变更时写回 JSON 文件；写失败不影响界面 */
  private static persistMemory(): void {
    const path: string | undefined = LedgerDb.memoryFile;
    if (path === undefined) {
      return;
    }
    LedgerDb.writeText(path, JSON.stringify(LedgerDb.memoryBills));
    console.info(`[LedgerBook] preview storage saved bills=${LedgerDb.memoryBills.length}`);
  }

  private static persistBudgets(): void {
    const path: string | undefined = LedgerDb.budgetFile;
    if (path === undefined) {
      return;
    }
    LedgerDb.writeText(path, JSON.stringify(LedgerDb.memoryBudgets));
  }

  private static persistCategories(): void {
    const path: string | undefined = LedgerDb.categoryFile;
    if (path === undefined) {
      return;
    }
    LedgerDb.writeText(path, JSON.stringify(LedgerDb.memoryCategories));
  }

  /** 新增自定义分类，返回新 id */
  static async insertCategory(context: common.Context | undefined, name: string, icon: string,
    type: number): Promise<number> {
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    if (store === undefined) {
      let maxId: number = CUSTOM_CATEGORY_ID_BASE;
      for (let i = 0; i < LedgerDb.memoryCategories.length; i++) {
        if (LedgerDb.memoryCategories[i].id > maxId) {
          maxId = LedgerDb.memoryCategories[i].id;
        }
      }
      const id: number = maxId + 1;
      LedgerDb.memoryCategories.push({ id: id, name: name, icon: icon, type: type });
      LedgerDb.persistCategories();
      return id;
    }
    const values: relationalStore.ValuesBucket = {
      'name': name,
      'type': type,
      'icon': icon,
      'sort': 0
    };
    const rowId: number = await store.insert('t_category', values);
    if (rowId < 0) {
      throw new Error('insert category failed');
    }
    return rowId;
  }

  /** 修改自定义分类的名称和图标 */
  static async updateCategory(context: common.Context | undefined, id: number, name: string,
    icon: string): Promise<void> {
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    if (store === undefined) {
      for (let i = 0; i < LedgerDb.memoryCategories.length; i++) {
        if (LedgerDb.memoryCategories[i].id === id) {
          LedgerDb.memoryCategories[i].name = name;
          LedgerDb.memoryCategories[i].icon = icon;
        }
      }
      LedgerDb.persistCategories();
      for (let i = 0; i < LedgerDb.memoryBills.length; i++) {
        if (LedgerDb.memoryBills[i].categoryId === id) {
          LedgerDb.memoryBills[i].categoryName = name;
          LedgerDb.memoryBills[i].icon = icon;
        }
      }
      LedgerDb.persistMemory();
      return;
    }
    await store.executeSql('UPDATE t_category SET name = ?, icon = ? WHERE id = ?', [name, icon, id]);
  }

  /** 删除自定义分类；内置分类不允许删除 */
  static async deleteCategory(context: common.Context | undefined, id: number): Promise<void> {
    // 真机上分类自增 id 从 1 开始，前 CATEGORY_SEEDS.length 个就是内置分类
    if (id <= CATEGORY_SEEDS.length) {
      throw new Error('内置分类不可删除');
    }
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    if (store === undefined) {
      const remain: CategoryRow[] = [];
      for (let i = 0; i < LedgerDb.memoryCategories.length; i++) {
        if (LedgerDb.memoryCategories[i].id !== id) {
          remain.push(LedgerDb.memoryCategories[i]);
        }
      }
      LedgerDb.memoryCategories = remain;
      LedgerDb.persistCategories();
      return;
    }
    await store.executeSql('DELETE FROM t_category WHERE id = ?', [id]);
  }

  /** 统计某个分类下已有多少条账单，用于删除前校验 */
  static async countBillsByCategory(context: common.Context | undefined, categoryId: number): Promise<number> {
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    if (store === undefined) {
      let count: number = 0;
      for (let i = 0; i < LedgerDb.memoryBills.length; i++) {
        if (LedgerDb.memoryBills[i].categoryId === categoryId) {
          count++;
        }
      }
      return count;
    }
    const resultSet: relationalStore.ResultSet =
      await store.querySql('SELECT COUNT(*) AS c FROM t_bill WHERE category_id = ?', [categoryId]);
    let count: number = 0;
    if (resultSet.goToFirstRow()) {
      count = resultSet.getLong(resultSet.getColumnIndex('c'));
    }
    resultSet.close();
    return count;
  }

  /** 查询某个月的预算金额，未设置返回 0 */
  static async queryBudget(context: common.Context | undefined, month: string): Promise<number> {
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    if (store === undefined) {
      for (let i = 0; i < LedgerDb.memoryBudgets.length; i++) {
        if (LedgerDb.memoryBudgets[i].month === month) {
          return LedgerDb.memoryBudgets[i].amount;
        }
      }
      return 0;
    }
    const resultSet: relationalStore.ResultSet =
      await store.querySql('SELECT amount FROM t_budget WHERE month = ? AND category_id = 0 LIMIT 1', [month]);
    let amount: number = 0;
    if (resultSet.goToFirstRow()) {
      amount = resultSet.getDouble(resultSet.getColumnIndex('amount'));
    }
    resultSet.close();
    return amount;
  }

  /** 保存月度预算；金额为 0 表示清除 */
  static async saveBudget(context: common.Context | undefined, month: string, amount: number): Promise<void> {
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    if (store === undefined) {
      const remain: BudgetRow[] = [];
      for (let i = 0; i < LedgerDb.memoryBudgets.length; i++) {
        if (LedgerDb.memoryBudgets[i].month !== month) {
          remain.push(LedgerDb.memoryBudgets[i]);
        }
      }
      if (amount > 0) {
        remain.push({ month: month, amount: amount });
      }
      LedgerDb.memoryBudgets = remain;
      LedgerDb.persistBudgets();
      return;
    }
    await store.executeSql('DELETE FROM t_budget WHERE month = ? AND category_id = 0', [month]);
    if (amount > 0) {
      const values: relationalStore.ValuesBucket = {
        'month': month,
        'category_id': 0,
        'amount': amount
      };
      await store.insert('t_budget', values);
    }
  }

  private static withTimeout(task: Promise<relationalStore.RdbStore>,
    timeoutMs: number): Promise<relationalStore.RdbStore> {
    return new Promise<relationalStore.RdbStore>((resolve: (store: relationalStore.RdbStore) => void,
      reject: (reason: Error) => void) => {
      let settled: boolean = false;
      setTimeout(() => {
        if (!settled) {
          settled = true;
          reject(new Error('打开数据库超时'));
        }
      }, timeoutMs);
      task.then((store: relationalStore.RdbStore) => {
        if (!settled) {
          settled = true;
          resolve(store);
        }
      }).catch((err: Error) => {
        if (!settled) {
          settled = true;
          reject(err);
        }
      });
    });
  }

  private static async open(context: common.Context): Promise<relationalStore.RdbStore> {
    const config: relationalStore.StoreConfig = {
      name: DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S1
    };
    const store: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
    await store.executeSql(SQL_CREATE_CATEGORY);
    await store.executeSql(SQL_CREATE_ACCOUNT);
    await store.executeSql(SQL_CREATE_BILL);
    await store.executeSql(SQL_CREATE_BUDGET);
    await store.executeSql(SQL_CREATE_BILL_INDEX);

    // version 为 0 表示全新库，写入预置分类与账户
    if (store.version === 0) {
      await LedgerDb.seedCategories(store);
      await LedgerDb.seedAccounts(store);
      store.version = DB_VERSION;
    }

    // 健康检查：预览器里这些接口都是空壳 mock，写入不会生效、查询也拿不到行。
    // 预置完分类后仍读不到数据，说明当前环境存不了东西，直接抛错切内存模式，
    // 否则会出现「保存提示成功但列表永远为空」的假象。
    const check: relationalStore.ResultSet = await store.querySql('SELECT COUNT(*) AS c FROM t_category');
    let total: number = 0;
    if (check.goToFirstRow()) {
      total = check.getLong(check.getColumnIndex('c'));
    }
    check.close();
    if (total <= 0) {
      throw new Error('数据存储不可用');
    }

    LedgerDb.store = store;
    return store;
  }

  private static async seedCategories(store: relationalStore.RdbStore): Promise<void> {
    const resultSet: relationalStore.ResultSet = await store.querySql('SELECT COUNT(*) AS c FROM t_category');
    let count: number = 0;
    if (resultSet.goToFirstRow()) {
      count = resultSet.getLong(resultSet.getColumnIndex('c'));
    }
    resultSet.close();
    if (count > 0) {
      return;
    }
    for (let i = 0; i < CATEGORY_SEEDS.length; i++) {
      const seed = CATEGORY_SEEDS[i];
      const values: relationalStore.ValuesBucket = {
        'name': seed.name,
        'type': seed.type,
        'icon': seed.icon,
        'sort': i
      };
      await store.insert('t_category', values);
    }
  }

  private static async seedAccounts(store: relationalStore.RdbStore): Promise<void> {
    const resultSet: relationalStore.ResultSet = await store.querySql('SELECT COUNT(*) AS c FROM t_account');
    let count: number = 0;
    if (resultSet.goToFirstRow()) {
      count = resultSet.getLong(resultSet.getColumnIndex('c'));
    }
    resultSet.close();
    if (count > 0) {
      return;
    }
    for (let i = 0; i < ACCOUNT_SEEDS.length; i++) {
      const seed = ACCOUNT_SEEDS[i];
      const values: relationalStore.ValuesBucket = {
        'name': seed.name,
        'icon': seed.icon
      };
      await store.insert('t_account', values);
    }
  }

  /** 内存模式下分类 id 与预置数据下标一一对应，保证与数据库模式的表现一致 */
  private static memCategory(id: number): CategorySeed | undefined {
    const index: number = id - 1;
    if (index >= 0 && index < CATEGORY_SEEDS.length) {
      return CATEGORY_SEEDS[index];
    }
    return undefined;
  }

  private static memAccount(id: number): AccountSeed | undefined {
    const index: number = id - 1;
    if (index >= 0 && index < ACCOUNT_SEEDS.length) {
      return ACCOUNT_SEEDS[index];
    }
    return undefined;
  }

  static async queryCategories(context: common.Context | undefined, type: number): Promise<CategoryItem[]> {
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    const list: CategoryItem[] = [];
    if (store === undefined) {
      for (let i = 0; i < CATEGORY_SEEDS.length; i++) {
        if (CATEGORY_SEEDS[i].type === type) {
          list.push({ id: i + 1, name: CATEGORY_SEEDS[i].name, icon: CATEGORY_SEEDS[i].icon });
        }
      }
      for (let i = 0; i < LedgerDb.memoryCategories.length; i++) {
        const row: CategoryRow = LedgerDb.memoryCategories[i];
        if (row.type === type) {
          list.push({ id: row.id, name: row.name, icon: row.icon });
        }
      }
      return list;
    }
    const resultSet: relationalStore.ResultSet =
      await store.querySql('SELECT id, name, icon FROM t_category WHERE type = ? ORDER BY sort ASC, id ASC', [type]);
    while (resultSet.goToNextRow()) {
      const item: CategoryItem = {
        id: resultSet.getLong(resultSet.getColumnIndex('id')),
        name: resultSet.getString(resultSet.getColumnIndex('name')),
        icon: resultSet.getString(resultSet.getColumnIndex('icon'))
      };
      list.push(item);
    }
    resultSet.close();
    return list;
  }

  static async queryAccounts(context: common.Context | undefined): Promise<AccountItem[]> {
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    const list: AccountItem[] = [];
    if (store === undefined) {
      for (let i = 0; i < ACCOUNT_SEEDS.length; i++) {
        list.push({ id: i + 1, name: ACCOUNT_SEEDS[i].name });
      }
      return list;
    }
    const resultSet: relationalStore.ResultSet = await store.querySql('SELECT id, name FROM t_account ORDER BY id ASC');
    while (resultSet.goToNextRow()) {
      const item: AccountItem = {
        id: resultSet.getLong(resultSet.getColumnIndex('id')),
        name: resultSet.getString(resultSet.getColumnIndex('name'))
      };
      list.push(item);
    }
    resultSet.close();
    return list;
  }

  /** 查询某个月区间内的全部账单，按时间倒序 */
  static async queryBills(context: common.Context | undefined, start: number, end: number): Promise<BillItem[]> {
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    if (store === undefined) {
      const memoryList: BillItem[] = [];
      for (let i = 0; i < LedgerDb.memoryBills.length; i++) {
        const bill: BillItem = LedgerDb.memoryBills[i];
        if (bill.date >= start && bill.date < end) {
          memoryList.push(bill);
        }
      }
      memoryList.sort((a: BillItem, b: BillItem) => {
        if (a.date !== b.date) {
          return b.date - a.date;
        }
        return b.id - a.id;
      });
      console.info(`[LedgerBook] memory query ${memoryList.length}/${LedgerDb.memoryBills.length} ` +
        `range=${start}~${end}`);
      return memoryList;
    }
    const sql: string = 'SELECT b.id AS id, b.amount AS amount, b.type AS type, b.category_id AS category_id, ' +
      'b.account_id AS account_id, ' +
      'b.date AS date, b.remark AS remark, c.name AS category_name, c.icon AS icon, a.name AS account_name ' +
      'FROM t_bill b ' +
      'LEFT JOIN t_category c ON b.category_id = c.id ' +
      'LEFT JOIN t_account a ON b.account_id = a.id ' +
      'WHERE b.date >= ? AND b.date < ? ' +
      'ORDER BY b.date DESC, b.id DESC';
    const resultSet: relationalStore.ResultSet = await store.querySql(sql, [start, end]);
    const list: BillItem[] = [];
    while (resultSet.goToNextRow()) {
      const item: BillItem = {
        id: resultSet.getLong(resultSet.getColumnIndex('id')),
        amount: resultSet.getDouble(resultSet.getColumnIndex('amount')),
        type: resultSet.getLong(resultSet.getColumnIndex('type')),
        categoryId: resultSet.getLong(resultSet.getColumnIndex('category_id')),
        categoryName: resultSet.getString(resultSet.getColumnIndex('category_name')),
        icon: resultSet.getString(resultSet.getColumnIndex('icon')),
        accountId: resultSet.getLong(resultSet.getColumnIndex('account_id')),
        accountName: resultSet.getString(resultSet.getColumnIndex('account_name')),
        date: resultSet.getLong(resultSet.getColumnIndex('date')),
        remark: resultSet.getString(resultSet.getColumnIndex('remark'))
      };
      list.push(item);
    }
    resultSet.close();
    return list;
  }

  /** 月度汇总：一条 GROUP BY 搞定，不在内存里累加 */
  static async queryMonthSummary(context: common.Context | undefined, start: number, end: number): Promise<MonthSummary> {
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    let expense: number = 0;
    let income: number = 0;
    if (store === undefined) {
      for (let i = 0; i < LedgerDb.memoryBills.length; i++) {
        const bill: BillItem = LedgerDb.memoryBills[i];
        if (bill.date < start || bill.date >= end) {
          continue;
        }
        if (bill.type === TYPE_EXPENSE) {
          expense += bill.amount;
        } else if (bill.type === TYPE_INCOME) {
          income += bill.amount;
        }
      }
      return { expense: expense, income: income, balance: income - expense };
    }
    const sql: string = 'SELECT type, SUM(amount) AS total FROM t_bill WHERE date >= ? AND date < ? GROUP BY type';
    const resultSet: relationalStore.ResultSet = await store.querySql(sql, [start, end]);
    while (resultSet.goToNextRow()) {
      const type: number = resultSet.getLong(resultSet.getColumnIndex('type'));
      const total: number = resultSet.getDouble(resultSet.getColumnIndex('total'));
      if (type === TYPE_EXPENSE) {
        expense = total;
      } else if (type === TYPE_INCOME) {
        income = total;
      }
    }
    resultSet.close();
    return { expense: expense, income: income, balance: income - expense };
  }

  /** 统计页：某月各分类支出合计，按金额倒序 */
  static async queryCategoryShare(context: common.Context | undefined,
    start: number, end: number): Promise<CategoryShare[]> {
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    const list: CategoryShare[] = [];
    if (store === undefined) {
      for (let i = 0; i < LedgerDb.memoryBills.length; i++) {
        const bill: BillItem = LedgerDb.memoryBills[i];
        if (bill.type !== TYPE_EXPENSE || bill.date < start || bill.date >= end) {
          continue;
        }
        let hit: CategoryShare | undefined = undefined;
        for (let j = 0; j < list.length; j++) {
          if (list[j].categoryId === bill.categoryId) {
            hit = list[j];
            break;
          }
        }
        if (hit === undefined) {
          list.push({ categoryId: bill.categoryId, name: bill.categoryName,
            icon: bill.icon, amount: bill.amount });
        } else {
          hit.amount += bill.amount;
        }
      }
      list.sort((a: CategoryShare, b: CategoryShare) => b.amount - a.amount);
      return list;
    }
    const sql: string = 'SELECT b.category_id AS cid, c.name AS cname, c.icon AS cicon, SUM(b.amount) AS total ' +
      'FROM t_bill b LEFT JOIN t_category c ON b.category_id = c.id ' +
      'WHERE b.type = ? AND b.date >= ? AND b.date < ? ' +
      'GROUP BY b.category_id ORDER BY total DESC';
    const resultSet: relationalStore.ResultSet = await store.querySql(sql, [TYPE_EXPENSE, start, end]);
    while (resultSet.goToNextRow()) {
      list.push({
        categoryId: resultSet.getLong(resultSet.getColumnIndex('cid')),
        name: resultSet.getString(resultSet.getColumnIndex('cname')),
        icon: resultSet.getString(resultSet.getColumnIndex('cicon')),
        amount: resultSet.getDouble(resultSet.getColumnIndex('total'))
      });
    }
    resultSet.close();
    return list;
  }

  static async addBill(context: common.Context | undefined, bill: BillDraft): Promise<number> {    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    if (store === undefined) {
      const category: CategorySeed | undefined = LedgerDb.memCategory(bill.categoryId);
      const account: AccountSeed | undefined = LedgerDb.memAccount(bill.accountId);
      const item: BillItem = {
        id: LedgerDb.memoryNextId,
        amount: bill.amount,
        type: bill.type,
        categoryId: bill.categoryId,
        categoryName: category === undefined ? '未分类' : category.name,
        icon: category === undefined ? '📦' : category.icon,
        accountId: bill.accountId,
        accountName: account === undefined ? '现金' : account.name,
        date: bill.date,
        remark: bill.remark
      };
      LedgerDb.memoryNextId++;
      LedgerDb.memoryBills.push(item);
      console.info(`[LedgerBook] memory add id=${item.id} date=${item.date} total=${LedgerDb.memoryBills.length}`);
      LedgerDb.persistMemory();
      return item.id;
    }
    const values: relationalStore.ValuesBucket = {
      'amount': bill.amount,
      'type': bill.type,
      'category_id': bill.categoryId,
      'account_id': bill.accountId,
      'date': bill.date,
      'remark': bill.remark,
      'created_at': Date.now()
    };
    return await store.insert('t_bill', values);
  }

  static async updateBill(context: common.Context | undefined, id: number, bill: BillDraft): Promise<void> {
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    if (store === undefined) {
      const category: CategorySeed | undefined = LedgerDb.memCategory(bill.categoryId);
      const account: AccountSeed | undefined = LedgerDb.memAccount(bill.accountId);
      for (let i = 0; i < LedgerDb.memoryBills.length; i++) {
        if (LedgerDb.memoryBills[i].id !== id) {
          continue;
        }
        const item: BillItem = LedgerDb.memoryBills[i];
        item.amount = bill.amount;
        item.type = bill.type;
        item.categoryId = bill.categoryId;
        item.categoryName = category === undefined ? '未分类' : category.name;
        item.icon = category === undefined ? '📦' : category.icon;
        item.accountId = bill.accountId;
        item.accountName = account === undefined ? '现金' : account.name;
        item.date = bill.date;
        item.remark = bill.remark;
        LedgerDb.persistMemory();
        return;
      }
      return;
    }
    const values: relationalStore.ValuesBucket = {
      'amount': bill.amount,
      'type': bill.type,
      'category_id': bill.categoryId,
      'account_id': bill.accountId,
      'date': bill.date,
      'remark': bill.remark
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('t_bill');
    predicates.equalTo('id', id);
    await store.update(values, predicates);
  }

  static async deleteBill(context: common.Context | undefined, id: number): Promise<void> {
    const store: relationalStore.RdbStore | undefined = await LedgerDb.storeOrMemory(context);
    if (store === undefined) {
      const remain: BillItem[] = [];
      for (let i = 0; i < LedgerDb.memoryBills.length; i++) {
        if (LedgerDb.memoryBills[i].id !== id) {
          remain.push(LedgerDb.memoryBills[i]);
        }
      }
      LedgerDb.memoryBills = remain;
      LedgerDb.persistMemory();
      return;
    }
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('t_bill');
    predicates.equalTo('id', id);
    await store.delete(predicates);
  }
}
