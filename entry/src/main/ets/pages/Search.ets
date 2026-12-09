import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import {
  BillItem,
  CategoryItem,
  DateUtil,
  Money,
  CATEGORY_SEEDS,
  TYPE_EXPENSE,
  TYPE_INCOME,
  COLOR_PRIMARY,
  COLOR_TEXT,
  COLOR_SUB,
  COLOR_BG,
  COLOR_CARD,
  COLOR_INCOME
} from '../model/LedgerModel';
import { LedgerDb } from '../db/LedgerDb';

/** 收支筛选：-1 全部，0 支出，1 收入 */
const TYPE_ALL: number = -1;

@Entry
@Component
struct SearchPage {
  @State keyword: string = '';
  @State typeFilter: number = TYPE_ALL;
  @State categoryId: number = -1;
  @State exactText: string = '';
  @State minText: string = '';
  @State maxText: string = '';
  @State allBills: BillItem[] = [];
  @State categories: CategoryItem[] = [];
  @State loaded: boolean = false;

  aboutToAppear(): void {
    this.buildCategories();
    this.loadCategories();
    this.loadAllBills();
  }

  /** 内置分类先铺出来，数据库可用时再补上自定义分类 */
  buildCategories(): void {
    const list: CategoryItem[] = [];
    for (let i = 0; i < CATEGORY_SEEDS.length; i++) {
      list.push({ id: i + 1, name: CATEGORY_SEEDS[i].name, icon: CATEGORY_SEEDS[i].icon });
    }
    this.categories = list;
  }

  async loadCategories(): Promise<void> {
    try {
      const context = this.obtainContext();
      const expense: CategoryItem[] = await LedgerDb.queryCategories(context, TYPE_EXPENSE);
      const income: CategoryItem[] = await LedgerDb.queryCategories(context, TYPE_INCOME);
      const list: CategoryItem[] = [];
      for (let i = 0; i < expense.length; i++) {
        list.push(expense[i]);
      }
      for (let i = 0; i < income.length; i++) {
        list.push(income[i]);
      }
      if (list.length > 0) {
        this.categories = list;
      }
    } catch (err) {
      console.error(`[LedgerBook] search categories failed: ${(err as Error).message}`);
    }
  }

  obtainContext(): common.UIAbilityContext | undefined {
    try {
      return getContext(this) as common.UIAbilityContext;
    } catch (err) {
      return undefined;
    }
  }

  /** 一次取全部账单，筛选在内存里做：数据量小，切条件即时响应 */
  async loadAllBills(): Promise<void> {
    try {
      const context = this.obtainContext();
      const end: number = Date.now() + 24 * 3600 * 1000;
      this.allBills = await LedgerDb.queryBills(context, 0, end);
      console.info(`[LedgerBook] search pool=${this.allBills.length}`);
    } catch (err) {
      console.error(`[LedgerBook] search load failed: ${(err as Error).message}`);
    }
    this.loaded = true;
  }

  results(): BillItem[] {
    const list: BillItem[] = [];
    const keyword: string = this.keyword.trim();
    const exact: number = this.exactText.length > 0 ? Number(this.exactText) : -1;
    const min: number = this.minText.length > 0 ? Number(this.minText) : -1;
    const max: number = this.maxText.length > 0 ? Number(this.maxText) : -1;
    for (let i = 0; i < this.allBills.length; i++) {
      const bill: BillItem = this.allBills[i];
      if (this.typeFilter !== TYPE_ALL && bill.type !== this.typeFilter) {
        continue;
      }
      if (this.categoryId >= 0 && bill.categoryId !== this.categoryId) {
        continue;
      }
      if (keyword.length > 0 &&
        !(bill.remark.includes(keyword) || bill.categoryName.includes(keyword) ||
          bill.accountName.includes(keyword))) {
        continue;
      }
      if (!isNaN(exact) && exact >= 0) {
        // 填了精确金额时只保留金额相同的记录，区间条件不再参与
        if (Math.abs(bill.amount - exact) > 0.005) {
          continue;
        }
      } else {
        if (!isNaN(min) && min >= 0 && bill.amount < min) {
          continue;
        }
        if (!isNaN(max) && max >= 0 && bill.amount > max) {
          continue;
        }
      }
      list.push(bill);
      if (list.length >= 200) {
        break;
      }
    }
    return list;
  }

  resultTotal(list: BillItem[]): string {
    let net: number = 0;
    for (let i = 0; i < list.length; i++) {
      net += list[i].type === TYPE_EXPENSE ? -list[i].amount : list[i].amount;
    }
    return `合计 ${Money.signed(net)}`;
  }

  resetFilter(): void {
    this.keyword = '';
    this.typeFilter = TYPE_ALL;
    this.categoryId = -1;
    this.exactText = '';
    this.minText = '';
    this.maxText = '';
  }

  goEdit(item: BillItem): void {
    router.pushUrl({
      url: 'pages/AddBill',
      params: {
        editId: item.id,
        amount: item.amount,
        type: item.type,
        categoryId: item.categoryId,
        accountId: item.accountId,
        date: item.date,
        remark: item.remark
      }
    });
  }

  @Builder
  topBar() {
    Row() {
      Text('‹')
        .fontSize(26)
        .fontColor(COLOR_TEXT)
        .padding({ left: 8, right: 8 })
        .onClick(() => {
          router.back();
        })
      Blank()
      Text('搜索账单')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(COLOR_TEXT)
      Blank()
      Text('重置')
        .fontSize(13)
        .fontColor(COLOR_SUB)
        .padding({ left: 8, right: 8 })
        .onClick(() => {
          this.resetFilter();
        })
    }
    .width('100%')
    .height(52)
    .padding({ left: 8, right: 8 })
  }

  @Builder
  filterCard() {
    Column({ space: 12 }) {
      TextInput({ text: this.keyword, placeholder: '搜索备注、分类或账户' })
        .fontSize(14)
        .placeholderColor('#C4C9D2')
        .backgroundColor('#F2F4F8')
        .borderRadius(10)
        .height(44)
        .padding({ left: 12, right: 12 })
        .focusOnTouch(true)
        .enableKeyboardOnFocus(true)
        .onChange((value: string) => {
          this.keyword = value;
        })

      Row({ space: 8 }) {
        this.typeChip('全部', TYPE_ALL)
        this.typeChip('支出', TYPE_EXPENSE)
        this.typeChip('收入', TYPE_INCOME)
      }
      .width('100%')

      Row({ space: 8 }) {
        Text('¥')
          .fontSize(14)
          .fontColor(COLOR_SUB)
        TextInput({ text: this.exactText, placeholder: '输入金额，精确匹配' })
          .type(InputType.NUMBER_DECIMAL)
          .fontSize(13)
          .backgroundColor('#F2F4F8')
          .borderRadius(10)
          .height(40)
          .layoutWeight(1)
          .padding({ left: 10, right: 10 })
          .onChange((value: string) => {
            this.exactText = value;
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 8 }) {
        TextInput({ text: this.minText, placeholder: '最低金额' })
          .type(InputType.NUMBER_DECIMAL)
          .fontSize(13)
          .backgroundColor('#F2F4F8')
          .borderRadius(10)
          .height(40)
          .layoutWeight(1)
          .padding({ left: 10, right: 10 })
          .onChange((value: string) => {
            this.minText = value;
          })
        Text('—')
          .fontSize(13)
          .fontColor(COLOR_SUB)
        TextInput({ text: this.maxText, placeholder: '最高金额' })
          .type(InputType.NUMBER_DECIMAL)
          .fontSize(13)
          .backgroundColor('#F2F4F8')
          .borderRadius(10)
          .height(40)
          .layoutWeight(1)
          .padding({ left: 10, right: 10 })
          .onChange((value: string) => {
            this.maxText = value;
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Row({ space: 8 }) {
          Button('全部分类')
            .fontSize(12)
            .fontColor(this.categoryId < 0 ? Color.White : COLOR_TEXT)
            .backgroundColor(this.categoryId < 0 ? COLOR_PRIMARY : '#F2F4F8')
            .height(30)
            .padding({ left: 12, right: 12 })
            .borderRadius(15)
            .onClick(() => {
              this.categoryId = -1;
            })
          ForEach(this.categories, (item: CategoryItem) => {
            Button(`${item.icon} ${item.name}`)
              .fontSize(12)
              .fontColor(this.categoryId === item.id ? Color.White : COLOR_TEXT)
              .backgroundColor(this.categoryId === item.id ? COLOR_PRIMARY : '#F2F4F8')
              .height(30)
              .padding({ left: 12, right: 12 })
              .borderRadius(15)
              .onClick(() => {
                this.categoryId = item.id;
              })
          }, (item: CategoryItem) => `${item.id}-${this.categoryId === item.id}`)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
  }

  @Builder
  typeChip(label: string, value: number) {
    Button(label)
      .fontSize(12)
      .fontColor(this.typeFilter === value ? Color.White : COLOR_TEXT)
      .backgroundColor(this.typeFilter === value ? COLOR_PRIMARY : '#F2F4F8')
      .height(30)
      .padding({ left: 16, right: 16 })
      .borderRadius(15)
      .onClick(() => {
        this.typeFilter = value;
      })
  }

  @Builder
  billRow(item: BillItem) {
    Row({ space: 12 }) {
      Text(item.icon)
        .fontSize(18)
        .width(38)
        .height(38)
        .textAlign(TextAlign.Center)
        .backgroundColor('#F2F4F8')
        .borderRadius(19)

      Column({ space: 3 }) {
        Text(item.categoryName)
          .fontSize(14)
          .fontColor(COLOR_TEXT)
          .fontWeight(FontWeight.Medium)
        Text(`${DateUtil.dayKey(item.date)} · ${item.remark.length > 0 ? item.remark : item.accountName}`)
          .fontSize(11)
          .fontColor(COLOR_SUB)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(`${item.type === TYPE_EXPENSE ? '-' : '+'}${Money.format(item.amount)}`)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(item.type === TYPE_EXPENSE ? COLOR_TEXT : COLOR_INCOME)
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.goEdit(item);
    })
  }

  @Builder
  resultCard() {
    Column() {
      Row() {
        Text(`找到 ${this.results().length} 条`)
          .fontSize(12)
          .fontColor(COLOR_SUB)
        Blank()
        Text(this.resultTotal(this.results()))
          .fontSize(12)
          .fontColor(COLOR_SUB)
      }
      .width('100%')
      .padding({ top: 12, bottom: 4 })

      if (this.results().length === 0) {
        Column({ space: 8 }) {
          Text('🔍')
            .fontSize(34)
          Text('没有符合条件的记录')
            .fontSize(13)
            .fontColor(COLOR_SUB)
        }
        .width('100%')
        .height(160)
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(this.results(), (item: BillItem) => {
            ListItem() {
              this.billRow(item)
            }
          }, (item: BillItem) => `${item.id}-${item.amount}-${item.categoryId}-${item.remark}`)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .divider({ strokeWidth: 0.5, color: '#EEF0F3', startMargin: 50 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 14, right: 14, bottom: 8 })
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
  }

  build() {
    Column() {
      this.topBar()
      Column({ space: 12 }) {
        this.filterCard()
        this.resultCard()
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16, bottom: 12 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_BG)
  }
}
