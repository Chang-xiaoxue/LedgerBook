import { common } from '@kit.AbilityKit';
import { promptAction, router } from '@kit.ArkUI';
import {
  DateUtil,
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

const QUICK_BUDGETS: number[] = [500, 1000, 2000, 3000, 5000];

@Entry
@Component
struct Budget {
  @State monthKey: string = '';
  @State monthLabel: string = '';
  @State amountText: string = '';
  @State submitting: boolean = false;

  aboutToAppear(): void {
    this.readParams();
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
    this.amountText = params.amount === undefined || params.amount <= 0 ? '' : params.amount.toFixed(0);
  }

  obtainContext(): common.UIAbilityContext | undefined {
    try {
      return getContext(this) as common.UIAbilityContext;
    } catch (err) {
      return undefined;
    }
  }

  async saveBudget(clear: boolean): Promise<void> {
    const amount: number = clear ? 0 : Number(this.amountText);
    if (!clear && (isNaN(amount) || amount <= 0)) {
      promptAction.showToast({ message: '请输入大于 0 的金额' });
      return;
    }
    this.submitting = true;
    try {
      const context = this.obtainContext();
      await LedgerDb.saveBudget(context, this.monthKey, amount);
      console.info(`[LedgerBook] budget saved month=${this.monthKey} amount=${amount}`);
      promptAction.showToast({ message: clear ? '预算已清除' : '预算已保存' });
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

  build() {
    Column() {
      this.topBar()
      Column({ space: 12 }) {
        this.amountCard()
        Text('预算按月保存，首页会用进度条显示本月已用额度；超出预算时进度条变红。')
          .fontSize(12)
          .fontColor(COLOR_SUB)
          .lineHeight(18)
          .width('100%')
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16, top: 4 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_BG)
  }
}
