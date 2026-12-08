import { common } from '@kit.AbilityKit';
import { promptAction, router } from '@kit.ArkUI';
import { AuthApi, AuthResult, AuthStore } from '../service/AuthApi';
import {
  EmailUtil,
  PhoneUtil,
  PasswordUtil,
  PWD_INVALID,
  PWD_WEAK,
  PWD_MEDIUM,
  PWD_STRONG
} from '../model/AuthModel';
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
struct Register {
  @State email: string = '';
  @State phone: string = '';
  @State code: string = '';
  @State password: string = '';
  @State submitting: boolean = false;
  @State sending: boolean = false;
  @State countdown: number = 0;
  @State errorText: string = '';
  private timerId: number = -1;

  aboutToDisappear(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  obtainContext(): common.UIAbilityContext | undefined {
    try {
      return getContext(this) as common.UIAbilityContext;
    } catch (err) {
      return undefined;
    }
  }

  startCountdown(): void {
    this.countdown = 60;
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
    }
    this.timerId = setInterval(() => {
      if (this.countdown <= 1) {
        this.countdown = 0;
        clearInterval(this.timerId);
        this.timerId = -1;
        return;
      }
      this.countdown -= 1;
    }, 1000);
  }

  async sendCode(): Promise<void> {
    const email: string = this.email.trim();
    if (!EmailUtil.isValid(email)) {
      this.errorText = '请输入正确的邮箱地址';
      return;
    }
    this.sending = true;
    this.errorText = '';
    try {
      const result: AuthResult = await AuthApi.sendCode(email);
      if (!result.ok) {
        this.errorText = result.message;
        promptAction.showToast({ message: result.message });
        this.startCountdown();
        this.sending = false;
        return;
      }
      this.startCountdown();
      promptAction.showToast({ message: '验证码已发送，请查收邮箱' });
      console.info(`[LedgerBook] send code to ${email} delivered=${result.data.delivered}`);
    } catch (err) {
      this.errorText = (err as Error).message;
    }
    this.sending = false;
  }

  async doRegister(): Promise<void> {
    const email: string = this.email.trim();
    if (!EmailUtil.isValid(email)) {
      this.errorText = '请输入正确的邮箱地址';
      return;
    }
    const phone: string = this.phone.trim();
    if (!PhoneUtil.isValid(phone)) {
      this.errorText = '请输入正确的 11 位手机号';
      return;
    }
    if (this.code.trim().length !== 6) {
      this.errorText = '请输入 6 位验证码';
      return;
    }
    if (PasswordUtil.level(this.password) < PWD_MEDIUM) {
      this.errorText = '密码强度不足：至少 8 位并包含字母和数字';
      return;
    }
    this.submitting = true;
    this.errorText = '';
    try {
      const result: AuthResult = await AuthApi.register(email, phone, this.code.trim(), this.password);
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
      console.info(`[LedgerBook] register ok email=${result.data.email}`);
      promptAction.showToast({ message: '注册成功' });
      router.replaceUrl({ url: 'pages/Index' });
    } catch (err) {
      this.errorText = (err as Error).message;
    }
    this.submitting = false;
  }

  @Builder
  strengthBar() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        ForEach([1, 2, 3], (index: number) => {
          Divider()
            .strokeWidth(4)
            .color(PasswordUtil.level(this.password) >= index ?
              PasswordUtil.color(PasswordUtil.level(this.password)) : '#E4E7EC')
            .layoutWeight(1)
        }, (index: number) => `pwd-level-${index}`)
      }
      .width('100%')

      Row() {
        Text(this.password.length === 0 ? '未输入密码' :
          `强度：${PasswordUtil.label(PasswordUtil.level(this.password))}`)
          .fontSize(11)
          .fontColor(this.password.length === 0 ? COLOR_SUB :
            PasswordUtil.color(PasswordUtil.level(this.password)))
        Blank()
        Text('简单 / 中级 / 高级')
          .fontSize(11)
          .fontColor(COLOR_SUB)
      }
      .width('100%')

      Text(PasswordUtil.hint(PasswordUtil.level(this.password)))
        .fontSize(11)
        .fontColor(COLOR_SUB)
        .width('100%')
    }
    .width('100%')
  }

  build() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(26)
          .fontColor(COLOR_TEXT)
          .padding({ left: 4, right: 12 })
          .onClick(() => {
            router.back();
          })
        Blank()
        Text('注册账号')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(COLOR_TEXT)
        Blank()
        Text('')
          .width(42)
      }
      .width('100%')
      .height(52)

      Column({ space: 14 }) {
        TextInput({ text: this.email, placeholder: '邮箱地址' })
          .type(InputType.Email)
          .fontSize(14)
          .backgroundColor('#F2F4F8')
          .borderRadius(10)
          .height(46)
          .padding({ left: 12, right: 12 })
          .onChange((value: string) => {
            this.email = value;
          })

        TextInput({ text: this.phone, placeholder: '手机号' })
          .type(InputType.PhoneNumber)
          .maxLength(11)
          .fontSize(14)
          .backgroundColor('#F2F4F8')
          .borderRadius(10)
          .height(46)
          .padding({ left: 12, right: 12 })
          .onChange((value: string) => {
            this.phone = value;
          })

        Row({ space: 8 }) {
          TextInput({ text: this.code, placeholder: '6 位验证码' })
            .type(InputType.Number)
            .maxLength(6)
            .fontSize(14)
            .backgroundColor('#F2F4F8')
            .borderRadius(10)
            .height(46)
            .layoutWeight(1)
            .padding({ left: 12, right: 12 })
            .onChange((value: string) => {
              this.code = value;
            })
          Button(this.countdown > 0 ? `${this.countdown}s` : '获取验证码')
            .fontSize(13)
            .fontColor(this.countdown > 0 ? COLOR_SUB : COLOR_PRIMARY)
            .backgroundColor(this.countdown > 0 ? '#F2F4F8' : '#EEF3FF')
            .height(46)
            .width(104)
            .padding({ left: 0, right: 0 })
            .borderRadius(10)
            .enabled(this.countdown === 0 && !this.sending)
            .onClick(() => {
              this.sendCode();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        TextInput({ text: this.password, placeholder: '设置密码' })
          .type(InputType.Password)
          .fontSize(14)
          .backgroundColor('#F2F4F8')
          .borderRadius(10)
          .height(46)
          .padding({ left: 12, right: 12 })
          .onChange((value: string) => {
            this.password = value;
          })

        this.strengthBar()

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(12)
            .fontColor(COLOR_DANGER)
            .width('100%')
        }

        Button(this.submitting ? '注册中...' : '注册并登录')
          .fontSize(15)
          .fontColor(Color.White)
          .backgroundColor(PasswordUtil.level(this.password) < PWD_MEDIUM ? '#A9C0F5' : COLOR_PRIMARY)
          .width('100%')
          .height(46)
          .borderRadius(10)
          .enabled(!this.submitting && PasswordUtil.level(this.password) >= PWD_MEDIUM)
          .onClick(() => {
            this.doRegister();
          })
      }
      .width('100%')
      .padding(16)
      .backgroundColor(COLOR_CARD)
      .borderRadius(16)

      Text('注册需要邮箱验证码；手机号用于登录，密码只会以加盐哈希形式保存在服务端数据库')
        .fontSize(11)
        .fontColor(COLOR_SUB)
        .width('100%')
        .margin({ top: 12 })

      Blank()
    }
    .width('100%')
    .height('100%')
    .padding({ left: 20, right: 20 })
    .backgroundColor(COLOR_BG)
  }
}
