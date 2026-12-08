import { common } from '@kit.AbilityKit';
import { promptAction, router } from '@kit.ArkUI';
import {
  CategoryItem,
  CATEGORY_SEEDS,
  TYPE_EXPENSE,
  TYPE_INCOME,
  COLOR_PRIMARY,
  COLOR_TEXT,
  COLOR_SUB,
  COLOR_BG,
  COLOR_CARD,
  COLOR_DANGER
} from '../model/LedgerModel';
import { LedgerDb } from '../db/LedgerDb';

interface MgrParams {
  type?: number;
}

/** 可选的分类图标 */
const ICON_CHOICES: string[] = ['🍜', '🍚', '☕', '🍰', '🚌', '🚇', '🚕', '🛍️',
  '👕', '🏠', '💡', '💧', '🎮', '🎵', '🎬', '💊',
  '🏥', '📚', '✏️', '🎁', '📦', '🐱', '🐶', '✈️',
  '🏖️', '⚽', '🏃', '📱', '💻', '🎧', '🧴', '🧾'];

@Entry
@Component
struct CategoryMgr {
  @State billType: number = TYPE_EXPENSE;
  @State categories: CategoryItem[] = [];
  @State newName: string = '';
  @State newIcon: string = ICON_CHOICES[0];
  /** 大于 0 表示正在编辑该 id 的分类图标/名称 */
  @State editingId: number = -1;
  @State loading: boolean = false;

  aboutToAppear(): void {
    let params: MgrParams | undefined = undefined;
    try {
      params = router.getParams() as MgrParams;
    } catch (err) {
      params = undefined;
    }
    if (params !== undefined && params.type !== undefined) {
      this.billType = params.type;
    }
    this.loadCategories();
  }

  obtainContext(): common.UIAbilityContext | undefined {
    try {
      return getContext(this) as common.UIAbilityContext;
    } catch (err) {
      return undefined;
    }
  }

  /** 图标按每行 7 个切分，保证在 360vp 左右宽度下不会被裁掉 */
  chunkIcons(icons: string[]): string[][] {
    const rows: string[][] = [];
    for (let i = 0; i < icons.length; i += 7) {
      rows.push(icons.slice(i, i + 7));
    }
    return rows;
  }

  async loadCategories(): Promise<void> {    try {
      const context = this.obtainContext();
      this.categories = await LedgerDb.queryCategories(context, this.billType);
      console.info(`[LedgerBook] category mgr type=${this.billType} count=${this.categories.length}`);
    } catch (err) {
      console.error(`[LedgerBook] category mgr load failed: ${(err as Error).message}`);
    }
  }

  switchType(type: number): void {
    if (this.billType === type) {
      return;
    }
    this.billType = type;
    this.categories = [];
    this.loadCategories();
  }

  startEdit(item: CategoryItem): void {
    this.editingId = item.id;
    this.newName = item.name;
    this.newIcon = item.icon;
    console.info(`[LedgerBook] category edit start id=${item.id} icon=${item.icon}`);
  }

  cancelEdit(): void {
    this.editingId = -1;
    this.newName = '';
    this.newIcon = ICON_CHOICES[0];
  }

  async addCategory(): Promise<void> {
    const name: string = this.newName.trim();
    if (name.length === 0) {
      promptAction.showToast({ message: '请输入分类名称' });
      return;
    }
    if (name.length > 6) {
      promptAction.showToast({ message: '名称最多 6 个字' });
      return;
    }
    for (let i = 0; i < this.categories.length; i++) {
      if (this.categories[i].name === name && this.categories[i].id !== this.editingId) {
        promptAction.showToast({ message: '该分类已存在' });
        return;
      }
    }
    this.loading = true;
    try {
      const context = this.obtainContext();
      if (this.editingId > 0) {
        await LedgerDb.updateCategory(context, this.editingId, name, this.newIcon);
        console.info(`[LedgerBook] category updated id=${this.editingId} name=${name} icon=${this.newIcon}`);
        this.cancelEdit();
        await this.loadCategories();
        promptAction.showToast({ message: '已保存修改' });
      } else {
        const id: number = await LedgerDb.insertCategory(context, name, this.newIcon, this.billType);
        console.info(`[LedgerBook] category added id=${id} name=${name} icon=${this.newIcon}`);
        this.newName = '';
        await this.loadCategories();
        promptAction.showToast({ message: `已添加 ${name}` });
      }
    } catch (err) {
      console.error(`[LedgerBook] category save failed: ${(err as Error).message}`);
      promptAction.showToast({ message: '保存失败，请重试' });
    }
    this.loading = false;
  }

  async removeCategory(item: CategoryItem): Promise<void> {
    try {
      const context = this.obtainContext();
      const used: number = await LedgerDb.countBillsByCategory(context, item.id);
      if (used > 0) {
        promptAction.showToast({ message: `已有 ${used} 条账单使用该分类，无法删除` });
        return;
      }
      await LedgerDb.deleteCategory(context, item.id);
      console.info(`[LedgerBook] category deleted id=${item.id}`);
      await this.loadCategories();
      promptAction.showToast({ message: `已删除 ${item.name}` });
    } catch (err) {
      console.error(`[LedgerBook] category delete failed: ${(err as Error).message}`);
      promptAction.showToast({ message: '删除失败，请重试' });
    }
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
      Text('分类管理')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(COLOR_TEXT)
      Blank()
      Text('')
        .width(42)
    }
    .width('100%')
    .height(52)
    .padding({ left: 8, right: 8 })
  }

  @Builder
  typeSwitch() {
    Row({ space: 8 }) {
      Button('支出分类')
        .fontSize(13)
        .fontColor(this.billType === TYPE_EXPENSE ? Color.White : COLOR_TEXT)
        .backgroundColor(this.billType === TYPE_EXPENSE ? COLOR_PRIMARY : '#F2F4F8')
        .height(32)
        .layoutWeight(1)
        .padding({ left: 0, right: 0 })
        .borderRadius(10)
        .onClick(() => {
          this.switchType(TYPE_EXPENSE);
        })
      Button('收入分类')
        .fontSize(13)
        .fontColor(this.billType === TYPE_INCOME ? Color.White : COLOR_TEXT)
        .backgroundColor(this.billType === TYPE_INCOME ? COLOR_PRIMARY : '#F2F4F8')
        .height(32)
        .layoutWeight(1)
        .padding({ left: 0, right: 0 })
        .borderRadius(10)
        .onClick(() => {
          this.switchType(TYPE_INCOME);
        })
    }
    .width('100%')
  }

  @Builder
  categoryList() {
    Column() {
      ForEach(this.categories, (item: CategoryItem) => {
        Row({ space: 12 }) {
          Text(item.icon)
            .fontSize(18)
            .width(36)
            .height(36)
            .textAlign(TextAlign.Center)
            .backgroundColor('#F2F4F8')
            .borderRadius(18)

          Text(item.name)
            .fontSize(14)
            .fontColor(COLOR_TEXT)
            .layoutWeight(1)

          if (item.id <= CATEGORY_SEEDS.length) {
            Text('内置')
              .fontSize(11)
              .fontColor(COLOR_SUB)
              .backgroundColor('#F2F4F8')
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(9)
          } else {
            Text('修改')
              .fontSize(12)
              .fontColor(COLOR_PRIMARY)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .onClick(() => {
                this.startEdit(item);
              })
            Text('删除')
              .fontSize(12)
              .fontColor(COLOR_DANGER)
              .padding({ left: 4, right: 4, top: 4, bottom: 4 })
              .onClick(() => {
                this.removeCategory(item);
              })
          }
        }
        .width('100%')
        .padding({ top: 10, bottom: 10 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          // 整行可点：自定义分类点一下进入编辑，避免只有小文字才能点到
          if (item.id > CATEGORY_SEEDS.length) {
            this.startEdit(item);
          }
        })
      }, (item: CategoryItem) => `${item.id}-${item.name}`)
    }
    .width('100%')
  }

  @Builder
  addCard() {
    Column({ space: 12 }) {
      Row() {
        Text(this.editingId > 0 ? '编辑分类' : '新增分类')
          .fontSize(12)
          .fontColor(COLOR_SUB)
        Blank()
        if (this.editingId > 0) {
          Text('取消编辑')
            .fontSize(12)
            .fontColor(COLOR_SUB)
            .onClick(() => {
              this.cancelEdit();
            })
        }
      }
      .width('100%')

      Row({ space: 8 }) {
        Text(this.newIcon)
          .fontSize(20)
          .width(44)
          .height(44)
          .textAlign(TextAlign.Center)
          .backgroundColor('#F2F4F8')
          .borderRadius(12)

        TextInput({ text: this.newName, placeholder: '分类名称，最多 6 个字' })
          .fontSize(14)
          .placeholderColor('#C4C9D2')
          .backgroundColor('#F2F4F8')
          .borderRadius(10)
          .height(44)
          .layoutWeight(1)
          .padding({ left: 12, right: 12 })
          .focusOnTouch(true)
          .enableKeyboardOnFocus(true)
          .onChange((value: string) => {
            this.newName = value;
          })

        Button(this.editingId > 0 ? '保存' : '添加')
          .fontSize(13)
          .fontColor(Color.White)
          .backgroundColor(COLOR_PRIMARY)
          .height(44)
          .width(60)
          .padding({ left: 0, right: 0 })
          .borderRadius(10)
          .enabled(!this.loading)
          .onClick(() => {
            this.addCategory();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text('选个图标')
        .fontSize(12)
        .fontColor(COLOR_SUB)
        .width('100%')

      // 用固定列数的网格而不是横向 Scroll：点击区域更大，也不会被滚动手势吞掉点击
      Column({ space: 8 }) {
        ForEach(this.chunkIcons(ICON_CHOICES), (row: string[]) => {
          Row({ space: 8 }) {
            ForEach(row, (icon: string) => {
              Button(icon)
                .fontSize(18)
                .width(40)
                .height(40)
                .padding(0)
                .backgroundColor(this.newIcon === icon ? '#DCE6FF' : '#F2F4F8')
                .borderColor(this.newIcon === icon ? COLOR_PRIMARY : '#00000000')
                .borderWidth(1.5)
                .borderRadius(10)
                .onClick(() => {
                  this.newIcon = icon;
                  console.info(`[LedgerBook] category icon pick=${icon}`);
                })
            }, (icon: string) => `${icon}-${this.newIcon === icon}`)
          }
          .width('100%')
        }, (row: string[]) => {
          let key: string = '';
          for (let i = 0; i < row.length; i++) {
            key += `${row[i]}`;
          }
          return `icon-row-${key}-${this.newIcon}`;
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(16)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
  }

  build() {
    Column() {
      this.topBar()
      // 分类多的时候新增区会被挤出屏幕，必须可滚动，否则图标选择器根本点不到
      Scroll() {
        Column({ space: 12 }) {
          this.typeSwitch()
          // 新增区放在列表上方：进来就能看到图标选择器，不用先滚动
          this.addCard()
          Column() {
            this.categoryList()
            Text('自定义分类可以删除；已被账单使用的分类需先删掉相关账单')
              .fontSize(11)
              .fontColor(COLOR_SUB)
              .margin({ top: 6, bottom: 4 })
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 6, bottom: 8 })
          .backgroundColor(COLOR_CARD)
          .borderRadius(16)
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 24 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_BG)
  }
}
