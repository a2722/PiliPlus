# 给上游提 PR：iOS 密码登录极验 v4 修复

> 分支：`a2722:feat/ios-geetest4-login` → `bggRGjQaUbCoE:main`
> 状态：6 files changed，Able to merge（已真机验证可登录）

## 方法一：点这个链接（标题/正文已预填，最省事）

https://github.com/bggRGjQaUbCoE/PiliPlus/compare/main...a2722:PiliPlus:feat/ios-geetest4-login?expand=1&title=feat(login)%3A%20support%20geetest4%20for%20password%20login%20risk%20verification&body=%23%23%20%E8%83%8C%E6%99%AF%0A2026-11%20%E8%B5%B7%EF%BC%8C%E5%AF%86%E7%A0%81%E7%99%BB%E5%BD%95%E8%BF%94%E5%9B%9E%20data.status%3D1%EF%BC%88scene%3DsecLogin%EF%BC%89%EF%BC%8C%E9%9C%80%E8%A6%81%E5%85%88%E8%BF%87%E6%9E%81%E9%AA%8C%EF%BC%88recaptcha_type%3Dgeetest4%EF%BC%89%E6%89%8D%E8%83%BD%E5%8F%91%E7%9F%AD%E4%BF%A1%E9%AA%8C%E8%AF%81%E7%A0%81%E3%80%82%E5%BD%93%E5%89%8D%20main%20%E5%8F%AA%E5%A4%84%E7%90%86%20status%3D%3D2%EF%BC%8C%E4%B8%94%E6%9E%81%E9%AA%8C%E5%8F%AA%E5%AE%9E%E7%8E%B0%E4%BA%86%20v3%E3%80%82%0A%0A%23%23%20%E4%BF%AE%E5%A4%8D%0A1.%20status%3D%3D1%20%E8%B5%B0%E5%8E%9F%E7%94%9F%20safecenter%EF%BC%9AsafeCenterGetInfo%20%E2%86%92%20preCapture%20%E2%86%92%20%E6%9E%81%E9%AA%8C%20%E2%86%92%20safeCenterSmsCode(sms_type%3Dscene)%20%E2%86%92%20safeCenterSecVerify%20%E2%86%92%20exchange_cookie%EF%BC%88%E7%94%A8%20Set-Cookie%20%E7%9A%84%20SESSDATA%2FDedeUserID%20%E5%BB%BA%E7%AB%8B%E8%B4%A6%E5%8F%B7%EF%BC%89%E3%80%82%0A2.%20%E6%9E%81%E9%AA%8C%20v4%EF%BC%9AgetCaptcha%20%E5%A2%9E%E5%8A%A0%20recaptchaType%EF%BC%9BisV4%20%E8%B7%B3%E8%BF%87%20gettype.php%EF%BC%88v3%20%E6%8E%A5%E5%8F%A3%E5%AF%B9%20v4%20%E7%9A%84%20gt%20%E4%BC%9A%E8%BF%94%E5%9B%9E%20error_34%EF%BC%89%EF%BC%9Bv4%20%E5%9B%9E%E4%BC%A0%20%7Blot_number%2Ccaptcha_output%2Cpass_token%2Cgen_time%7D%EF%BC%8Cv3%20%E8%B7%AF%E5%BE%84%E4%B8%8D%E5%8F%98%E3%80%82%0A3.%20sms%2Fsend%20%E7%9A%84%20v4%20%E5%AD%97%E6%AE%B5%E5%BF%85%E9%A1%BB%E5%B8%A6%20gee_%20%E5%89%8D%E7%BC%80%EF%BC%9Agee_lot_number%20%2F%20gee_captcha_output%20%2F%20gee_pass_token%20%2F%20gee_gen_time%EF%BC%88%E6%97%A0%E5%89%8D%E7%BC%80%E4%BC%9A%E8%A2%AB%E5%BF%BD%E7%95%A5%E5%B9%B6%E8%BF%94%E5%9B%9E%20-105%EF%BC%89%E3%80%82%0A4.%20iOS%20WebView%EF%BC%9AinitialData%2FloadHTMLString%20%E7%9A%84%20baseUrl%20%E4%B8%8D%E6%94%B9%E5%8F%98%20origin%EF%BC%88%E5%AE%9E%E9%99%85%E6%98%AF%20about%3Ablank%EF%BC%89%EF%BC%9BuseShouldOverrideUrlLoading%3Dtrue%20%E4%B8%94%E6%9C%AA%E6%B3%A8%E5%86%8C%E5%9B%9E%E8%B0%83%E6%97%B6%EF%BC%8C%E6%8F%92%E4%BB%B6%E6%8A%8A%20Dart%20%E8%BF%94%E5%9B%9E%E7%9A%84%20null%20%E8%A7%A3%E6%9E%90%E6%88%90%20WKNavigationActionPolicy.cancel%EF%BC%8C%E6%89%80%E6%9C%89%E5%AF%BC%E8%88%AA%E8%A2%AB%E5%8F%96%E6%B6%88%E3%80%82%E6%94%B9%E4%B8%BA%E7%9C%9F%E5%AE%9E%E5%8A%A0%E8%BD%BD%20passport.bilibili.com%2Frobots.txt%EF%BC%8C%E7%A1%AE%E8%AE%A4%20location.host%20%E5%90%8E%E5%86%8D%E6%B3%A8%E5%85%A5%20gt4%EF%BC%9B%E7%BB%93%E6%9E%9C%E7%94%B1%20Dart%20%E8%BD%AE%E8%AF%A2%20window.__piliGt%20%E8%AF%BB%E5%8F%96%EF%BC%88callHandler%2Fconsole%20%E5%9C%A8%20text%2Fplain%20%E4%B8%8A%E4%BC%9A%E9%9D%99%E9%BB%98%E5%A4%B1%E6%95%88%EF%BC%89%E3%80%82%0A5.%20geetest_ios.patch%EF%BC%9A%E5%88%A0%E9%99%A4%E6%8A%8A%E5%BC%B9%E7%AA%97%E6%94%B9%E6%88%90%E5%8E%9F%E7%94%9F%20v3%20SDK%20%E7%9A%84%20hunk%EF%BC%88%E4%BC%9A%E7%BB%95%E8%BF%87%20v4%20%E5%AE%9E%E7%8E%B0%EF%BC%8C%E4%B8%94%E4%B8%8A%E4%B8%8B%E6%96%87%E5%B7%B2%E4%B8%8D%E5%8C%B9%E9%85%8D%E5%AF%BC%E8%87%B4%E6%9E%84%E5%BB%BA%E5%A4%B1%E8%B4%A5%EF%BC%89%E3%80%82%0A%0A%23%23%20%E9%AA%8C%E8%AF%81%0A%E7%9C%9F%E6%9C%BA%20iPhone%20%E4%BE%A7%E8%BD%BD%EF%BC%9A%E4%B8%8A%E6%B8%B8%20main%20%2B%20%E6%9C%AC%20PR%20%E6%94%B9%E5%8A%A8%EF%BC%8C%E7%BC%96%E8%AF%91%E9%80%9A%E8%BF%87%EF%BC%9B%E5%AF%86%E7%A0%81%E7%99%BB%E5%BD%95%20%E2%86%92%20%E6%9E%81%E9%AA%8C%20v4%20%E5%8F%AF%E7%82%B9%E9%80%89%20%E2%86%92%20%E6%94%B6%E5%88%B0%E7%9F%AD%E4%BF%A1%20%E2%86%92%20%E8%BE%93%E5%85%A5%E9%AA%8C%E8%AF%81%E7%A0%81%20%E2%86%92%20%E7%99%BB%E5%BD%95%E6%88%90%E5%8A%9F%E3%80%82v3%20%E8%B7%AF%E5%BE%84%E6%9C%AA%E6%94%B9%E3%80%82%0A%0Afix%20%233408%0Afix%20%233505%0Afix%20%233550%0Afix%20%233616

打开后：
1. 确认 base 是 `bggRGjQaUbCoE/PiliPlus:main`，compare 是 `a2722:PiliPlus:feat/ios-geetest4-login`
2. 点绿色 **Create pull request**，再确认一次

如果标题/正文没有自动填上，用方法二。

## 方法二：手动填

**标题**（复制这一行）：

`feat(login): support geetest4 for password login risk verification`

**正文**（复制下面代码框里的全部内容）：

``markdown
## 背景
2026-11 起，密码登录返回 data.status=1（scene=secLogin），需要先过极验（recaptcha_type=geetest4）才能发短信验证码。当前 main 只处理 status==2，且极验只实现了 v3。

## 修复
1. status==1 走原生 safecenter：safeCenterGetInfo → preCapture → 极验 → safeCenterSmsCode(sms_type=scene) → safeCenterSecVerify → exchange_cookie（用 Set-Cookie 的 SESSDATA/DedeUserID 建立账号）。
2. 极验 v4：getCaptcha 增加 recaptchaType；isV4 跳过 gettype.php（v3 接口对 v4 的 gt 会返回 error_34）；v4 回传 {lot_number,captcha_output,pass_token,gen_time}，v3 路径不变。
3. sms/send 的 v4 字段必须带 gee_ 前缀：gee_lot_number / gee_captcha_output / gee_pass_token / gee_gen_time（无前缀会被忽略并返回 -105）。
4. iOS WebView：initialData/loadHTMLString 的 baseUrl 不改变 origin（实际是 about:blank）；useShouldOverrideUrlLoading=true 且未注册回调时，插件把 Dart 返回的 null 解析成 WKNavigationActionPolicy.cancel，所有导航被取消。改为真实加载 passport.bilibili.com/robots.txt，确认 location.host 后再注入 gt4；结果由 Dart 轮询 window.__piliGt 读取（callHandler/console 在 text/plain 上会静默失效）。
5. geetest_ios.patch：删除把弹窗改成原生 v3 SDK 的 hunk（会绕过 v4 实现，且上下文已不匹配导致构建失败）。

## 验证
真机 iPhone 侧载：上游 main + 本 PR 改动，编译通过；密码登录 → 极验 v4 可点选 → 收到短信 → 输入验证码 → 登录成功。v3 路径未改。

fix #3408
fix #3505
fix #3550
fix #3616
``

## 创建之后

- 正文里的 `fix #3408` 等会让这 4 个 issue 自动出现关联记录：**#3408 #3505 #3550 #3616**
- 不需要再逐个留言；维护者合并后会自动关闭
- 把 PR 链接发回来，我检查描述和 diff 有没有问题

## 备注

- PR 只改 6 个登录相关文件，不含首页推荐/设置等其他功能
- PR 不含调试日志代码；带完整日志的版本已备份在 fork 分支 `backup/login-debug`
- 本地备份目录：`C:\Users\Dina\Desktop\---0.99.1---\login-debug-backup-2.2.1+5718`