import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import {
  AccountItem,
  BillDraft,
  BillItem,
  CategoryItem,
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
 */
export class LedgerDb {
  private static store: relationalStore.RdbStore | undefined = undefined;
  private static opening: Promise<relationalStore.RdbStore> | undefined = undefined;

  static async getStore(context: common.Context): Promise<relationalStore.RdbStore> {
    if (LedgerDb.store !== undefined) {
      return LedgerDb.store;
    }
    if (LedgerDb.opening === undefined) {
      LedgerDb.opening = LedgerDb.open(context);
    }
    return await LedgerDb.opening;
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

  static async queryCategories(context: common.Context, type: number): Promise<CategoryItem[]> {
    const store: relationalStore.RdbStore = await LedgerDb.getStore(context);
    const resultSet: relationalStore.ResultSet =
      await store.querySql('SELECT id, name, icon FROM t_category WHERE type = ? ORDER BY sort ASC, id ASC', [type]);
    const list: CategoryItem[] = [];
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

  static async queryAccounts(context: common.Context): Promise<AccountItem[]> {
    const store: relationalStore.RdbStore = await LedgerDb.getStore(context);
    const resultSet: relationalStore.ResultSet = await store.querySql('SELECT id, name FROM t_account ORDER BY id ASC');
    const list: AccountItem[] = [];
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
  static async queryBills(context: common.Context, start: number, end: number): Promise<BillItem[]> {
    const store: relationalStore.RdbStore = await LedgerDb.getStore(context);
    const sql: string = 'SELECT b.id AS id, b.amount AS amount, b.type AS type, b.category_id AS category_id, ' +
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
  static async queryMonthSummary(context: common.Context, start: number, end: number): Promise<MonthSummary> {
    const store: relationalStore.RdbStore = await LedgerDb.getStore(context);
    const sql: string = 'SELECT type, SUM(amount) AS total FROM t_bill WHERE date >= ? AND date < ? GROUP BY type';
    const resultSet: relationalStore.ResultSet = await store.querySql(sql, [start, end]);
    let expense: number = 0;
    let income: number = 0;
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

  static async addBill(context: common.Context, bill: BillDraft): Promise<number> {
    const store: relationalStore.RdbStore = await LedgerDb.getStore(context);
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

  static async updateBill(context: common.Context, id: number, bill: BillDraft): Promise<void> {
    const store: relationalStore.RdbStore = await LedgerDb.getStore(context);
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

  static async deleteBill(context: common.Context, id: number): Promise<void> {
    const store: relationalStore.RdbStore = await LedgerDb.getStore(context);
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('t_bill');
    predicates.equalTo('id', id);
    await store.delete(predicates);
  }
}
