const crypto = require('crypto');

/** 用 scrypt 加盐哈希，数据库里只存哈希和盐 */
function hashPassword(password, salt) {
  const useSalt = salt || crypto.randomBytes(16).toString('hex');
  const hash = crypto.scryptSync(password, useSalt, 64).toString('hex');
  return { hash, salt: useSalt };
}

function verifyPassword(password, salt, hash) {
  const computed = crypto.scryptSync(password, salt, 64).toString('hex');
  const a = Buffer.from(computed, 'hex');
  const b = Buffer.from(hash, 'hex');
  if (a.length !== b.length) {
    return false;
  }
  return crypto.timingSafeEqual(a, b);
}

/**
 * 密码强度与 App 端保持同一套规则：
 * strong 高级：>=10 位，且大写、小写、数字、符号齐全
 * medium 中级：>=8 位，且包含字母和数字
 * weak   简单：>=6 位
 * invalid 不合格
 */
function passwordStrength(password) {
  const text = String(password || '');
  const length = [...text].length;
  const hasLower = /[a-z]/.test(text);
  const hasUpper = /[A-Z]/.test(text);
  const hasDigit = /\d/.test(text);
  const hasSymbol = /[^A-Za-z0-9]/.test(text);
  if (length >= 10 && hasLower && hasUpper && hasDigit && hasSymbol) {
    return 'strong';
  }
  if (length >= 8 && (hasLower || hasUpper) && hasDigit) {
    return 'medium';
  }
  if (length >= 6) {
    return 'weak';
  }
  return 'invalid';
}

module.exports = { hashPassword, verifyPassword, passwordStrength };
