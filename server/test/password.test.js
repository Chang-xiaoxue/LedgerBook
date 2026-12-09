const { test } = require('node:test');
const assert = require('node:assert');
const { hashPassword, verifyPassword, passwordStrength } = require('../src/password');

test('密码强度分级与注册门槛一致', () => {
  assert.equal(passwordStrength('abc12'), 'invalid');
  assert.equal(passwordStrength('abcdef'), 'weak');
  assert.equal(passwordStrength('123456'), 'weak');
  assert.equal(passwordStrength('abcd1234'), 'medium');
  assert.equal(passwordStrength('Abcd1234!@'), 'strong');
});

test('scrypt 加盐哈希可校验，错误密码不通过', () => {
  const first = hashPassword('Abcd1234!@');
  const second = hashPassword('Abcd1234!@');
  // 每次生成独立盐，同一密码的哈希也不相同
  assert.notEqual(first.hash, second.hash);
  assert.equal(verifyPassword('Abcd1234!@', first.salt, first.hash), true);
  assert.equal(verifyPassword('Abcd1234!', first.salt, first.hash), false);
});
