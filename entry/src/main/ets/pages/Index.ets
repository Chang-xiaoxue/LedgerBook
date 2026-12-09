import { promptAction, router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import {
  BillItem,
  DayGroup,
  MonthSummary,
  BudgetInfo,
  BudgetItem,
  CategoryShare,
  DateUtil,
  Money,
  TYPE_EXPENSE,
  COLOR_PRIMARY,
  COLOR_TEXT,
  COLOR_SUB,
  COLOR_BG,
  COLOR_CARD,
  COLOR_DANGER,
  COLOR_INCOME
} from '../model/LedgerModel';
import { LedgerDb } from '../db/LedgerDb';

/** 首页的分类预算提醒行：用量达到 80% 才进入提醒列表 */
interface BudgetAlert {
  categoryId: number;
  name: string;
  icon: string;
  budget: number;
  spent: number;
  percent: number;
}

@Entry
@Component
struct Index {
  /** 相对当前月份的偏移：0 本月，-1 上月 */
  @State monthOffset: number = 0;
  @State groups: DayGroup[] = [];
  @State summary: MonthSummary = { expense: 0, income: 0, balance: 0 };
  @State budget: number = 0;
  @State budgetAlerts: BudgetAlert[] = [];
  @State loaded: boolean = false;

  aboutToAppear(): void {
    this.loadData();
  }

  onPageShow(): void {
    // 从记账页返回时刷新
    this.loadData();
  }

  /** 预览器里可能拿不到 AbilityContext，此时数据层会自动走内存模式 */
  obtainContext(): common.UIAbilityContext | undefined {
    try {
      return getContext(this) as common.UIAbilityContext;
    } catch (err) {
      return undefined;
    }
  }

  async loadData(): Promise<void> {
    try {
      const context = this.obtainContext();
      const start: number = DateUtil.monthStart(this.monthOffset);
      const end: number = DateUtil.monthEnd(this.monthOffset);
      const bills: BillItem[] = await LedgerDb.queryBills(context, start, end);
      this.summary = await LedgerDb.queryMonthSummary(context, start, end);
      this.groups = this.groupBills(bills);
      try {
        const info: BudgetInfo = await LedgerDb.queryBudget(context, DateUtil.monthKey(start));
        this.budget = info.amount;
        const shares: CategoryShare[] = await LedgerDb.queryCategoryShare(context, start, end);
        this.budgetAlerts = this.buildAlerts(info.items, shares);
      } catch (err) {
        this.budget = 0;
        this.budgetAlerts = [];
      }
      console.info(`[LedgerBook] home bills=${bills.length} groups=${this.groups.length} ` +
        `expense=${this.summary.expense} budget=${this.budget} alerts=${this.budgetAlerts.length}`);
    } catch (err) {
      promptAction.showToast({ message: `数据加载失败：${(err as Error).message}` });
    }
    this.loaded = true;
  }

  /** 分类预算与本月分类支出对比，用量达到 80% 的进入提醒列表 */
  buildAlerts(items: BudgetItem[], shares: CategoryShare[]): BudgetAlert[] {
    const alerts: BudgetAlert[] = [];
    for (let i = 0; i < items.length; i++) {
      if (items[i].amount <= 0) {
        continue;
      }
      let spent: number = 0;
      for (let j = 0; j < shares.length; j++) {
        if (shares[j].categoryId === items[i].categoryId) {
          spent = shares[j].amount;
        }
      }
      const percent: number = spent / items[i].amount * 100;
      if (percent < 80) {
        continue;
      }
      alerts.push({
        categoryId: items[i].categoryId,
        name: items[i].name,
        icon: items[i].icon,
        budget: items[i].amount,
        spent: spent,
        percent: percent
      });
    }
    // 按使用比例从高到低排，超支最严重的排最前
    for (let i = 1; i < alerts.length; i++) {
      const current: BudgetAlert = alerts[i];
      let j: number = i - 1;
      while (j >= 0 && alerts[j].percent < current.percent) {
        alerts[j + 1] = alerts[j];
        j--;
      }
      alerts[j + 1] = current;
    }
    return alerts;
  }

  /** 按日分组，并算出每天的小计 */
  groupBills(bills: BillItem[]): DayGroup[] {
    const groups: DayGroup[] = [];
    let lastKey: string = '';
    for (let i = 0; i < bills.length; i++) {
      const bill: BillItem = bills[i];
      const key: string = DateUtil.dayKey(bill.date);
      if (i === 0 || key !== lastKey) {
        const group: DayGroup = {
          key: key,
          dateLabel: DateUtil.dayLabel(bill.date),
          totalText: '',
          items: []
        };
        groups.push(group);
        lastKey = key;
      }
      groups[groups.length - 1].items.push(bill);
    }
    for (let i = 0; i < groups.length; i++) {
      groups[i].totalText = this.dayTotalText(groups[i].items);
    }
    return groups;
  }

  dayTotalText(items: BillItem[]): string {
    let net: number = 0;
    for (let i = 0; i < items.length; i++) {
      net += items[i].type === TYPE_EXPENSE ? -items[i].amount : items[i].amount;
    }
    return `合计 ${Money.signed(net)}`;
  }

  changeMonth(delta: number): void {
    this.monthOffset += delta;
    this.loadData();
  }

  goAddBill(): void {
    router.pushUrl({ url: 'pages/AddBill' });
  }

  goStats(): void {
    router.pushUrl({ url: 'pages/Stats' });
  }

  goSearch(): void {
    router.pushUrl({ url: 'pages/Search' });
  }

  /** 个人信息与退出登录都在该页面 */
  goProfile(): void {
    router.pushUrl({ url: 'pages/Profile' });
  }

  goBudget(): void {
    router.pushUrl({
      url: 'pages/Budget',
      params: {
        month: DateUtil.monthKey(DateUtil.monthStart(this.monthOffset)),
        amount: this.budget,
        label: DateUtil.monthLabel(this.monthOffset)
      }
    });
  }

  /** 预算使用百分比，进度条最多到 100 */
  budgetPercent(): number {
    if (this.budget <= 0) {
      return 0;
    }
    return Math.min(100, this.summary.expense / this.budget * 100);
  }

  /** 超支时返回负的剩余额度文案 */
  budgetLeftText(): string {
    const left: number = this.budget - this.summary.expense;
    if (left >= 0) {
      return `剩余 ¥${Money.format(left)}`;
    }
    return `超支 ¥${Money.format(-left)}`;
  }

  /** 带上原账单字段进入编辑，编辑页不再多查一次库 */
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

  confirmDelete(item: BillItem): void {
    AlertDialog.show({
      title: '删除账单',
      message: `确定删除「${item.categoryName} ${Money.format(item.amount)}」这笔记录吗？`,
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: COLOR_DANGER,
        action: () => {
          this.removeBill(item);
        }
      }
    });
  }

  async removeBill(item: BillItem): Promise<void> {
    try {
      const context = this.obtainContext();
      await LedgerDb.deleteBill(context, item.id);
      await this.loadData();
      promptAction.showToast({ message: '已删除' });
    } catch (err) {
      promptAction.showToast({ message: '删除失败' });
    }
  }

  @Builder
  monthBar() {
    Row() {
      Text('搜索')
        .fontSize(12)
        .fontColor(COLOR_PRIMARY)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .onClick(() => {
          this.goSearch();
        })
      Blank()
      Row({ space: 2 }) {
        Text('‹')
          .fontSize(24)
          .fontColor(COLOR_TEXT)
          .padding({ left: 8, right: 8 })
          .onClick(() => {
            this.changeMonth(-1);
          })
        Text(DateUtil.monthLabel(this.monthOffset))
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(COLOR_TEXT)
        Text('›')
          .fontSize(24)
          .fontColor(COLOR_TEXT)
          .padding({ left: 8, right: 8 })
          .onClick(() => {
            this.changeMonth(1);
          })
      }
      Blank()
      Row({ space: 2 }) {
        Text('统计')
          .fontSize(12)
          .fontColor(COLOR_PRIMARY)
          .padding({ left: 8, right: 8, top: 6, bottom: 6 })
          .onClick(() => {
            this.goStats();
          })
        Text('账号')
          .fontSize(12)
          .fontColor(COLOR_SUB)
          .padding({ left: 4, right: 12, top: 6, bottom: 6 })
          .onClick(() => {
            this.goProfile();
          })
      }
    }
    .width('100%')
    .height(56)
    .padding({ left: 4, right: 4 })
  }

  @Builder
  summaryCard() {
    Column({ space: 14 }) {
      Column({ space: 2 }) {
        Text('本月支出')
          .fontSize(12)
          .fontColor('#FFFFFFCC')
        Row({ space: 3 }) {
          Text('¥')
            .fontSize(16)
            .fontColor(Color.White)
            .margin({ top: 8 })
          Text(Money.format(this.summary.expense))
            .fontSize(32)
            .fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
        }
        .alignItems(VerticalAlign.Top)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Row() {
        Column({ space: 2 }) {
          Text('本月收入')
            .fontSize(11)
            .fontColor('#FFFFFFB3')
          Text(`¥${Money.format(this.summary.income)}`)
            .fontSize(14)
            .fontColor(Color.White)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 2 }) {
          Text('本月结余')
            .fontSize(11)
            .fontColor('#FFFFFFB3')
          Text(`¥${Money.format(this.summary.balance)}`)
            .fontSize(14)
            .fontColor(Color.White)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
    }
    .width('100%')
    .padding(18)
    .borderRadius(16)
    .backgroundColor(COLOR_PRIMARY)
  }

  @Builder
  budgetCard() {
    Column({ space: 8 }) {
      Row() {
        Text('本月预算')
          .fontSize(13)
          .fontColor(COLOR_TEXT)
        Blank()
        Text(this.budget > 0 ? `¥${Money.format(this.budget)}` : '未设置')
          .fontSize(13)
          .fontColor(this.budget > 0 ? COLOR_TEXT : COLOR_SUB)
        Button(this.budget > 0 ? '调整' : '设置')
          .fontSize(12)
          .fontColor(COLOR_PRIMARY)
          .backgroundColor('#EEF3FF')
          .height(26)
          .width(48)
          .padding({ left: 0, right: 0 })
          .borderRadius(13)
          .margin({ left: 8 })
          .onClick(() => {
            this.goBudget();
          })
      }
      .width('100%')

      if (this.budget > 0) {
        Progress({ value: this.budgetPercent(), total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(8)
          .color(this.summary.expense > this.budget ? COLOR_DANGER : COLOR_PRIMARY)
          .backgroundColor('#EEF0F3')
        Row() {
          Text(`已用 ¥${Money.format(this.summary.expense)}`)
            .fontSize(11)
            .fontColor(COLOR_SUB)
          Blank()
          Text(this.budgetLeftText())
            .fontSize(11)
            .fontColor(this.summary.expense > this.budget ? COLOR_DANGER : COLOR_SUB)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
  }

  @Builder
  alertCard() {
    Column({ space: 10 }) {
      Row() {
        Text('预算提醒')
          .fontSize(13)
          .fontColor(COLOR_TEXT)
          .fontWeight(FontWeight.Medium)
        Blank()
        Text('分类预算')
          .fontSize(11)
          .fontColor(COLOR_SUB)
      }
      .width('100%')

      ForEach(this.budgetAlerts, (alert: BudgetAlert) => {
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            Text(alert.icon)
              .fontSize(15)
            Text(alert.name)
              .fontSize(13)
              .fontColor(COLOR_TEXT)
            Blank()
            Text(alert.percent >= 100 ? `超支 ¥${Money.format(alert.spent - alert.budget)}` :
              `已用 ${Math.round(alert.percent)}%`)
              .fontSize(12)
              .fontColor(alert.percent >= 100 ? COLOR_DANGER : COLOR_INCOME)
          }
          .width('100%')

          Progress({ value: Math.min(100, alert.percent), total: 100, type: ProgressType.Linear })
            .width('100%')
            .height(6)
            .color(alert.percent >= 100 ? COLOR_DANGER : COLOR_INCOME)
            .backgroundColor('#EEF0F3')

          Row() {
            Text(`已用 ¥${Money.format(alert.spent)}`)
              .fontSize(10)
              .fontColor(COLOR_SUB)
            Blank()
            Text(`预算 ¥${Money.format(alert.budget)}`)
              .fontSize(10)
              .fontColor(COLOR_SUB)
          }
          .width('100%')
        }
        .width('100%')
      }, (alert: BudgetAlert) => `${alert.categoryId}-${alert.spent}-${alert.budget}`)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
  }

  @Builder
  dayHeader(group: DayGroup) {
    Row() {
      Text(group.dateLabel)
        .fontSize(12)
        .fontColor(COLOR_SUB)
      Blank()
      Text(group.totalText)
        .fontSize(12)
        .fontColor(COLOR_SUB)
    }
    .width('100%')
    .padding({ top: 14, bottom: 6 })
    .backgroundColor(COLOR_CARD)
  }

  @Builder
  billRow(item: BillItem) {
    Row({ space: 12 }) {
      Text(item.icon)
        .fontSize(19)
        .width(40)
        .height(40)
        .textAlign(TextAlign.Center)
        .backgroundColor('#F2F4F8')
        .borderRadius(20)

      Column({ space: 3 }) {
        Text(item.categoryName)
          .fontSize(15)
          .fontColor(COLOR_TEXT)
          .fontWeight(FontWeight.Medium)
        Row({ space: 4 }) {
          Text(item.remark.length > 0 ? item.remark : item.accountName)
            .fontSize(11)
            .fontColor(COLOR_SUB)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (item.hasImage) {
            Text('📷')
              .fontSize(11)
          }
        }
        .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(`${item.type === TYPE_EXPENSE ? '-' : '+'}${Money.format(item.amount)}`)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(item.type === TYPE_EXPENSE ? COLOR_TEXT : COLOR_INCOME)

      // 独立按钮作为编辑入口：列表行本身的 onClick 在预览器里不触发
      Button('编辑')
        .fontSize(12)
        .fontColor(COLOR_PRIMARY)
        .backgroundColor('#EEF3FF')
        .height(26)
        .width(52)
        .padding({ left: 0, right: 0 })
        .borderRadius(13)
        .margin({ left: 4 })
        .onClick(() => {
          this.goEdit(item);
        })
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  deleteAction(item: BillItem) {
    Row() {
      Text('删除')
        .fontSize(14)
        .fontColor(Color.White)
    }
    .width(76)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(COLOR_DANGER)
    .onClick(() => {
      this.confirmDelete(item);
    })
  }

  @Builder
  billList() {
    List({ space: 0 }) {
      ForEach(this.groups, (group: DayGroup) => {
        ListItemGroup({ header: this.dayHeader(group) }) {
          ForEach(group.items, (item: BillItem) => {
            ListItem() {
              this.billRow(item)
            }
            .swipeAction({ end: this.deleteAction(item) })
          }, // key 必须带上金额/分类/备注：只用 id 时内容变了 key 没变，ArkUI 会复用旧节点不刷新
          (item: BillItem) => `${item.id}-${item.amount}-${item.categoryId}-${item.remark}-${item.hasImage ? 1 : 0}`)
        }
      }, // 分组 key 同样要带上条目数与合计，否则分组子树整体不会重建
      (group: DayGroup) => `${group.key}-${group.items.length}-${group.totalText}`)
    }
    .layoutWeight(1)
    .width('100%')
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
    .padding({ left: 14, right: 14 })
    .scrollBar(BarState.Off)
    .divider({ strokeWidth: 0.5, color: '#EEF0F3', startMargin: 56 })
  }

  @Builder
  emptyView() {
    Column({ space: 10 }) {
      Text('📝')
        .fontSize(42)
      Text('这个月还没有记录')
        .fontSize(15)
        .fontColor(COLOR_TEXT)
      Text('点右下角的 + 记下第一笔')
        .fontSize(12)
        .fontColor(COLOR_SUB)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column() {
        this.monthBar()
        Column({ space: 12 }) {
          this.summaryCard()
          this.budgetCard()
          if (this.budgetAlerts.length > 0) {
            this.alertCard()
          }
          if (this.groups.length === 0) {
            this.emptyView()
          } else {
            this.billList()
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16, bottom: 16 })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(COLOR_BG)

      Button({ type: ButtonType.Circle }) {
        Text('＋')
          .fontSize(28)
          .fontColor(Color.White)
      }
      .width(56)
      .height(56)
      .backgroundColor(COLOR_PRIMARY)
      .margin({ right: 20, bottom: 28 })
      .shadow({ radius: 12, color: '#33000000', offsetY: 4 })
      .onClick(() => {
        this.goAddBill();
      })
    }
    .width('100%')
    .height('100%')
  }
}
