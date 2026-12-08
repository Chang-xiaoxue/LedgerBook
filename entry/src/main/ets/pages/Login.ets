import { common } from '@kit.AbilityKit';
import { promptAction, router } from '@kit.ArkUI';
import { AuthApi, AuthResult, AuthStore } from '../service/AuthApi';
import { EmailUtil, PhoneUtil } from '../model/AuthModel';
import {
  COLOR_PRIMARY,
  COLOR_TEXT,
  COLOR_SUB,
  COLOR_BG,
  COLOR_CARD,
  COLOR_DANGER
} from '../model/LedgerModel';

@Entry
@Component
struct Login {
  /** 账号：邮箱或手机号 */
  @State account: string = '';
  @State password: string = '';
  @State submitting: boolean = false;
  @State errorText: string = '';

  aboutToAppear(): void {
    this.checkLoggedIn();
  }

  obtainContext(): common.UIAbilityContext | undefined {
    try {
      return getContext(this) as common.UIAbilityContext;
    } catch (err) {
      return undefined;
    }
  }

  /** 已经登录过就直接进首页，避免每次启动都要输密码 */
  async checkLoggedIn(): Promise<void> {
    try {
      const context = this.obtainContext();
      if (context === undefined) {
        return;
      }
      const token: string = await AuthStore.token(context);
      if (token.length > 0) {
        router.replaceUrl({ url: 'pages/Index' });
      }
    } catch (err) {
      console.error(`[LedgerBook] read token failed: ${(err as Error).message}`);
    }
  }

  async doLogin(): Promise<void> {
    const account: string = this.account.trim();
    if (!EmailUtil.isValid(account) && !PhoneUtil.isValid(account)) {
      this.errorText = '请输入正确的邮箱或手机号';
      return;
    }
    if (this.password.length === 0) {
      this.errorText = '请输入密码';
      return;
    }
    this.submitting = true;
    this.errorText = '';
    try {
      const result: AuthResult = await AuthApi.login(account, this.password);
      if (!result.ok) {
        this.errorText = result.message;
        promptAction.showToast({ message: result.message });
        this.submitting = false;
        return;
      }
      const context = this.obtainContext();
      if (context !== undefined) {
        await AuthStore.save(context, result.data.token as string, result.data.email as string);
      }
      console.info(`[LedgerBook] login ok email=${result.data.email}`);
      router.replaceUrl({ url: 'pages/Index' });
    } catch (err) {
      this.errorText = (err as Error).message;
    }
    this.submitting = false;
  }

  build() {
    Column() {
      Column({ space: 8 }) {
        Text('记账本')
          .fontSize(30)
          .fontWeight(FontWeight.Bold)
          .fontColor(COLOR_TEXT)
        Text('登录后继续记录你的每一笔')
          .fontSize(13)
          .fontColor(COLOR_SUB)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ top: 96, bottom: 32 })

      Column({ space: 14 }) {
        TextInput({ text: this.account, placeholder: '邮箱或手机号' })
          .type(InputType.Normal)
          .fontSize(14)
          .backgroundColor('#F2F4F8')
          .borderRadius(10)
          .height(46)
          .padding({ left: 12, right: 12 })
          .onChange((value: string) => {
            this.account = value;
          })

        TextInput({ text: this.password, placeholder: '密码' })
          .type(InputType.Password)
          .fontSize(14)
          .backgroundColor('#F2F4F8')
          .borderRadius(10)
          .height(46)
          .padding({ left: 12, right: 12 })
          .onChange((value: string) => {
            this.password = value;
          })

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(12)
            .fontColor(COLOR_DANGER)
            .width('100%')
        }

        Button(this.submitting ? '登录中...' : '登录')
          .fontSize(15)
          .fontColor(Color.White)
          .backgroundColor(COLOR_PRIMARY)
          .width('100%')
          .height(46)
          .borderRadius(10)
          .enabled(!this.submitting)
          .onClick(() => {
            this.doLogin();
          })

        Row() {
          Blank()
          Text('忘记密码？')
            .fontSize(13)
            .fontColor(COLOR_PRIMARY)
            .onClick(() => {
              router.pushUrl({ url: 'pages/ResetPassword' });
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding(16)
      .backgroundColor(COLOR_CARD)
      .borderRadius(16)

      Row({ space: 4 }) {
        Text('还没有账号？')
          .fontSize(13)
          .fontColor(COLOR_SUB)
        Text('立即注册')
          .fontSize(13)
          .fontColor(COLOR_PRIMARY)
          .fontWeight(FontWeight.Medium)
          .onClick(() => {
            router.pushUrl({ url: 'pages/Register' });
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .margin({ top: 20 })

      Blank()
    }
    .width('100%')
    .height('100%')
    .padding({ left: 20, right: 20 })
    .backgroundColor(COLOR_BG)
  }
}
