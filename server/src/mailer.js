const nodemailer = require('nodemailer');

let transporter = null;

function getTransporter() {
  const host = process.env.SMTP_HOST;
  const user = process.env.SMTP_USER;
  const pass = process.env.SMTP_PASS;
  if (!host || !user || !pass || pass === 'your_smtp_auth_code') {
    return null;
  }
  if (transporter === null) {
    transporter = nodemailer.createTransport({
      host: host,
      port: Number(process.env.SMTP_PORT || 465),
      secure: Number(process.env.SMTP_PORT || 465) === 465,
      auth: { user: user, pass: pass }
    });
  }
  return transporter;
}

/** 发送验证码邮件；没有配置 SMTP 且开启 DEV_PRINT_CODE 时只打印到控制台 */
async function sendVerifyCode(email, code) {
  const client = getTransporter();
  if (client === null) {
    if (process.env.DEV_PRINT_CODE === 'false') {
      throw new Error('SMTP 未配置，无法发送验证码');
    }
    console.log(`[dev] 验证码 ${code} -> ${email}（未配置 SMTP，仅打印）`);
    return { delivered: false };
  }
  await client.sendMail({
    from: `"记账本" <${process.env.SMTP_USER}>`,
    to: email,
    subject: '记账本注册验证码',
    text: `你的验证码是 ${code}，10 分钟内有效。如果不是你本人操作，请忽略这封邮件。`,
    html: `<p>你的验证码是 <b style="font-size:20px;letter-spacing:2px">${code}</b></p>
<p>10 分钟内有效。如果不是你本人操作，请忽略这封邮件。</p>`
  });
  return { delivered: true };
}

/** 发送任意 HTML 邮件（月度报告等）；未配置 SMTP 时只打印日志 */
async function sendMail(to, subject, html) {
  const client = getTransporter();
  if (client === null) {
    console.log(`[dev] 未发送邮件（SMTP 未配置）subject=${subject} to=${to}`);
    return { delivered: false };
  }
  await client.sendMail({
    from: `"记账本" <${process.env.SMTP_USER}>`,
    to: to,
    subject: subject,
    html: html
  });
  return { delivered: true };
}

module.exports = { sendVerifyCode, sendMail };
