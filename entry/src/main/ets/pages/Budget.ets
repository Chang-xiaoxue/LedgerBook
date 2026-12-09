import { common } from '@kit.AbilityKit';
import { promptAction, router } from '@kit.ArkUI';
import {
  BudgetInfo,
  BudgetItem,
  CategoryItem,
  DateUtil,
  TYPE_EXPENSE,
  COLOR_PRIMARY,
  COLOR_TEXT,
  COLOR_SUB,
  COLOR_BG,
  COLOR_CARD,
  COLOR_DANGER
} from '../model/LedgerModel';
import { LedgerDb } from '../db/LedgerDb';

/** 从首页传入的预算参数 */
interface BudgetParams {
  month?: string;
  amount?: number;
  label?: string;
}

/** 分类预算编辑行 */
interface CategoryBudgetRow {
  id: number;
  name: string;
  icon: string;
  amountText: string;
}

const QUICK_BUDGETS: number[] = [500, 1000, 2000, 3000, 5000];

@Entry
@Component
struct Budget {
  @State monthKey: string = '';
  @State monthLabel: string = '';
  @State amountText: string = '';
  @State rows: CategoryBudgetRow[] = [];
  @State submitting: boolean = false;
  @State loading: boolean = true;

  aboutToAppear(): void {
    this.readParams();
    this.loadData();
  }

  readParams(): void {
    let params: BudgetParams | undefined = undefined;
    try {
      params = router.getParams() as BudgetParams;
    } catch (err) {
      params = undefined;
    }
    if (params === undefined || params.month === undefined) {
      this.monthKey = DateUtil.monthKey(DateUtil.monthStart(0));
      this.monthLabel = DateUtil.monthLabel(0);
      return;
    }
    this.monthKey = params.month;
    this.monthLabel = params.label === undefined ? params.month : params.label;
    if (params.amount !== undefined && params.amount > 0) {
      this.amountText = this.trimAmount(params.amount);
    }
  }

  obtainContext(): common.UIAbilityContext | undefined {
    try {
      return getContext(this) as common.UIAbilityContext;
    } catch (err) {
      return undefined;
    }
  }

  /** 12.50 → 12.5，1000 → 1000 */
  trimAmount(value: number): string {
    return `${Math.round(value * 100) / 100}`;
  }

  /** 读取该月总预算与各分类预算，并列出全部支出分类供编辑 */
  async loadData(): Promise<void> {
    const context = this.obtainContext();
    try {
      const info: BudgetInfo = await LedgerDb.queryBudget(context, this.monthKey);
      this.amountText = info.amount > 0 ? this.trimAmount(info.amount) : '';
      const categories: CategoryItem[] = await LedgerDb.queryCategories(context, TYPE_EXPENSE);
      const rows: CategoryBudgetRow[] = [];
      for (let i = 0; i < categories.length; i++) {
        const category: CategoryItem = categories[i];
        let text: string = '';
        for (let j = 0; j < info.items.length; j++) {
          if (info.items[j].categoryId === category.id) {
            text = this.trimAmount(info.items[j].amount);
          }
        }
        rows.push({ id: category.id, name: category.name, icon: category.icon, amountText: text });
      }
      this.rows = rows;
    } catch (err) {
      promptAction.showToast({ message: '预算加载失败，请重试' });
    }
    this.loading = false;
  }

  async saveBudget(clearTotal: boolean): Promise<void> {
    const totalText: string = clearTotal ? '' : this.amountText.trim();
    let amount: number = 0;
    if (totalText.length > 0) {
      amount = Number(totalText);
      if (isNaN(amount) || amount <= 0) {
        promptAction.showToast({ message: '请输入大于 0 的整月预算' });
        return;
      }
    }
    // 分类预算整体替换：留空或 0 表示该分类不限额
    const items: BudgetItem[] = [];
    for (let i = 0; i < this.rows.length; i++) {
      const row: CategoryBudgetRow = this.rows[i];
      const text: string = row.amountText.trim();
      if (text.length === 0) {
        continue;
      }
      const value: number = Number(text);
      if (isNaN(value) || value < 0) {
        promptAction.showToast({ message: `「${row.name}」预算金额不正确` });
        return;
      }
      if (value > 0) {
        items.push({ categoryId: row.id, name: row.name, icon: row.icon, amount: value });
      }
    }
    this.submitting = true;
    try {
      const context = this.obtainContext();
      await LedgerDb.saveBudget(context, this.monthKey, amount, items);
      console.info(`[LedgerBook] budget saved month=${this.monthKey} amount=${amount} items=${items.length}`);
      promptAction.showToast({ message: clearTotal ? '总预算已清除' : '预算已保存' });
      router.back();
    } catch (err) {
      console.error(`[LedgerBook] budget save failed: ${(err as Error).message}`);
      promptAction.showToast({ message: '保存失败，请重试' });
      this.submitting = false;
    }
  }

  @Builder
  topBar() {
    Row() {
      Text('取消')
        .fontSize(15)
        .fontColor(COLOR_SUB)
        .onClick(() => {
          router.back();
        })
      Blank()
      Text('月度预算')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(COLOR_TEXT)
      Blank()
      Text('保存')
        .fontSize(15)
        .fontColor(COLOR_PRIMARY)
        .fontWeight(FontWeight.Medium)
        .onClick(() => {
          this.saveBudget(false);
        })
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 16 })
  }

  @Builder
  amountCard() {
    Column({ space: 12 }) {
      Row() {
        Text(this.monthLabel)
          .fontSize(13)
          .fontColor(COLOR_SUB)
        Blank()
        if (this.amountText.length > 0) {
          Text('清除')
            .fontSize(12)
            .fontColor(COLOR_DANGER)
            .onClick(() => {
              this.saveBudget(true);
            })
        }
      }
      .width('100%')

      Row({ space: 4 }) {
        Text('¥')
          .fontSize(22)
          .fontColor(COLOR_TEXT)
          .margin({ top: 10 })
        TextInput({ text: this.amountText, placeholder: '0.00' })
          .type(InputType.NUMBER_DECIMAL)
          .fontSize(30)
          .fontWeight(FontWeight.Bold)
          .fontColor(COLOR_TEXT)
          .placeholderColor('#C4C9D2')
          .backgroundColor('#00000000')
          .padding(0)
          .layoutWeight(1)
          .height(52)
          .focusOnTouch(true)
          .enableKeyboardOnFocus(true)
          .onChange((value: string) => {
            this.amountText = value;
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Divider()
        .strokeWidth(0.5)
        .color('#EEF0F3')

      Text('常用额度')
        .fontSize(12)
        .fontColor(COLOR_SUB)
        .width('100%')

      Row({ space: 8 }) {
        ForEach(QUICK_BUDGETS, (value: number) => {
          Button(`${value}`)
            .fontSize(13)
            .fontColor(this.amountText === `${value}` ? Color.White : COLOR_TEXT)
            .backgroundColor(this.amountText === `${value}` ? COLOR_PRIMARY : '#F2F4F8')
            .height(34)
            .layoutWeight(1)
            .padding({ left: 0, right: 0 })
            .borderRadius(10)
            .onClick(() => {
              this.amountText = `${value}`;
            })
        }, (value: number) => `${value}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
  }

  @Builder
  categoryCard() {
    Column() {
      Row() {
        Text('分类预算')
          .fontSize(13)
          .fontColor(COLOR_TEXT)
          .fontWeight(FontWeight.Medium)
        Blank()
        Text('留空表示不限额')
          .fontSize(10)
          .fontColor(COLOR_SUB)
      }
      .width('100%')
      .padding({ bottom: 4 })

      ForEach(this.rows, (row: CategoryBudgetRow) => {
        Row({ space: 10 }) {
          Text(row.icon)
            .fontSize(16)
            .width(32)
            .height(32)
            .textAlign(TextAlign.Center)
            .backgroundColor('#F2F4F8')
            .borderRadius(16)
          Text(row.name)
            .fontSize(14)
            .fontColor(COLOR_TEXT)
            .layoutWeight(1)
          Text('¥')
            .fontSize(13)
            .fontColor(COLOR_SUB)
          TextInput({ text: row.amountText, placeholder: '不限额' })
            .type(InputType.NUMBER_DECIMAL)
            .fontSize(14)
            .fontColor(COLOR_TEXT)
            .placeholderColor('#C4C9D2')
            .backgroundColor('#00000000')
            .textAlign(TextAlign.End)
            .width(96)
            .height(36)
            .focusOnTouch(true)
            .enableKeyboardOnFocus(true)
            .onChange((value: string) => {
              row.amountText = value;
            })
        }
        .width('100%')
        .height(48)
        .alignItems(VerticalAlign.Center)
      }, (row: CategoryBudgetRow) => `${row.id}`)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 6 })
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
  }

  build() {
    Column() {
      this.topBar()
      Scroll() {
        Column({ space: 12 }) {
          this.amountCard()
          if (this.loading) {
            Text('加载中…')
              .fontSize(12)
              .fontColor(COLOR_SUB)
              .width('100%')
              .textAlign(TextAlign.Center)
              .padding(12)
          } else {
            this.categoryCard()
          }
          Text('预算按月保存；分类用量超过 80% 时首页会提醒，超出后标红显示超支金额。')
            .fontSize(12)
            .fontColor(COLOR_SUB)
            .lineHeight(18)
            .width('100%')
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 16 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_BG)
  }
}
