/**
 * 认证相关常量与校验规则。
 * 服务端 src/password.js 用的是同一套规则，两边必须保持一致。
 */

/** 认证服务地址：模拟器访问宿主机用 10.0.2.2；真机要改成电脑的局域网 IP */
export const AUTH_BASE_URL: string = 'http://10.0.2.2:3000';

export const PWD_INVALID: number = 0;
export const PWD_WEAK: number = 1;
export const PWD_MEDIUM: number = 2;
export const PWD_STRONG: number = 3;

export class PasswordUtil {
  /** 高级：>=10 位且大小写、数字、符号齐全；中级：>=8 位含字母和数字；简单：>=6 位 */
  static level(password: string): number {
    if (password.length < 6) {
      return PWD_INVALID;
    }
    const hasLower: boolean = new RegExp('[a-z]').test(password);
    const hasUpper: boolean = new RegExp('[A-Z]').test(password);
    const hasDigit: boolean = new RegExp('[0-9]').test(password);
    const hasSymbol: boolean = new RegExp('[^A-Za-z0-9]').test(password);
    if (password.length >= 10 && hasLower && hasUpper && hasDigit && hasSymbol) {
      return PWD_STRONG;
    }
    if (password.length >= 8 && (hasLower || hasUpper) && hasDigit) {
      return PWD_MEDIUM;
    }
    return PWD_WEAK;
  }

  static label(level: number): string {
    if (level === PWD_STRONG) {
      return '高级';
    }
    if (level === PWD_MEDIUM) {
      return '中级';
    }
    if (level === PWD_WEAK) {
      return '简单';
    }
    return '不合格';
  }

  static color(level: number): string {
    if (level === PWD_STRONG) {
      return '#22A06B';
    }
    if (level === PWD_MEDIUM) {
      return '#F5A524';
    }
    return '#E5484D';
  }

  static hint(level: number): string {
    if (level === PWD_STRONG) {
      return '很强，可以放心使用';
    }
    if (level === PWD_MEDIUM) {
      return '可以注册，建议再加符号和大写字母提升到高级';
    }
    if (level === PWD_WEAK) {
      return '太简单：至少 8 位并包含字母和数字才能注册';
    }
    return '至少 6 位，建议 8 位以上并混合字母、数字、符号';
  }
}

export class EmailUtil {
  static isValid(email: string): boolean {
    return new RegExp('^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$').test(email.trim());
  }
}

/** 手机号校验，规则与服务端 src/server.js 的 PHONE_RE 保持一致 */
export class PhoneUtil {
  static isValid(phone: string): boolean {
    return new RegExp('^1[3-9]\\d{9}$').test(phone.trim());
  }
}
