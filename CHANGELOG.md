# CHANGELOG

> 自 2026-12-04 起，每次构建成功的版本在此记录（版本号 + 改动摘要）。
> 注：GitHub Actions 的 artifact 只保留 90 天，更早的版本仅剩代码历史。

## 2026-12-25

### 2.2.1+5737
- 主页头像长按进入的账号切换弹窗：快速模式下点击账号直接完成切换并关闭弹窗，不再显示底部「取消 / 确定」按钮；切到详细模式仍保留原有按钮与逐项选择
- 「我的」页和设置里的账号切换逻辑保持不变
- 主页头像长按判定从默认 500ms 缩短到 200ms

### 2.2.1+5735
- 修复未登录状态下长按首页头像只弹「点击登录」提示的问题：只要以前登录过账号（本地存有账号），长按也会弹出账号切换小框（带缓存头像）
- 从未登录过（本地无任何账号）时保持原样

### 2.2.1+5733
- 首页顶部栏/侧边栏头像支持长按弹出账号切换小框（单击仍进入「我的」）
- 账号切换弹窗中每个账号前显示头像（走本地图片缓存）；匿名账号显示占位图标
- 新增账号头像/昵称缓存（accountProfileCache）：主账号登录/刷新时写入；旧账号首次打开弹窗后台拉取并缓存，之后直接显示
## 2026-12-14

### 2.2.1+5730
- 搜索页注意力保护改为「本次启动内只隐藏第一次」：首次进入隐藏热搜/搜索发现；双击空白、搜索一次、或第二次进入搜索页后解锁，整个启动内保持
- 修复返回首页再进搜索又变回隐藏的问题（状态提升到本次启动）
- 搜索页与动态页空白处显示提示「双击以显示隐藏内容」
## 2026-12-09

### 2.2.1+5728
- 注意力保护：隐藏底部「动态」tab 的红点/未读数、首页铃铛的未读红点
- 注意力保护：首次进入动态页显示空白（顶部动态分类保留）；双击空白、切到别的底部 tab 再回来、或切换动态分类 tab 后恢复
- 设置项副标题同步更新

### 2.2.1+5726
- 修复 iOS 短信验证码自动填充会输入两次的问题（Flutter #176872：iOS 中文键盘对验证码做双次投递）
- 验证码输入框改为数字键盘 + `AutofillHints.oneTimeCode`，并加去重兜底（长度 ≥ 8 且前后两半相同 → 收敛为一半）
- 覆盖风控短信弹窗（status=1 / status=2）和短信登录 tab
## 2026-12-07

### 2.2.1+5724
- 设置项「启动后前两次推荐置空」更名为「注意力保护」
- 开启后，首次进入搜索页不显示「大家都在搜 / 搜索发现」（搜索历史保留）
- 恢复显示的条件：触发一次搜索并返回，或本次打开中第二次点击搜索栏
- 关闭时行为完全不变
## 2026-12-04

### 2.2.1+5718 ✅ 2026-12-04 实机验证通过（极验 v4 → 短信 → 登录成功）
- **关键修复**：`/x/safecenter/common/sms/send` 的 geetest4 字段必须带 `gee_` 前缀
  （`gee_lot_number` / `gee_captcha_output` / `gee_pass_token` / `gee_gen_time`）。
  之前发的是无前缀字段，被服务端忽略 → 一直 `-105 验证码错误`。
  依据：B 站 `passport-h5` 风控页源码（chunk `9448` / `1546`）。
- v4 时不再发送 `gee_challenge/gee_seccode/gee_validate`（与 h5 一致）
- 极验结果回传链路已验证：弹窗自动关闭 = `gt.success` 被 Dart 轮询拿到
- 已发布 Release：https://github.com/a2722/PiliPlus/releases/tag/v2.2.1%2B5718

### 2.2.1+5716
- **根因**：iOS 插件在 `useShouldOverrideUrlLoading=true` 且未注册 `shouldOverrideUrlLoading` 时，把 Dart 的 null 解析成 `WKNavigationActionPolicy.cancel`，**所有导航被取消**，文档永远停在 `about:blank`（origin=null → 极验 token 无效 / -105）
- 关闭 `useShouldOverrideUrlLoading`（极验弹窗 & 风控页 webview 都改），导航恢复
- 配合 +5713 的 origin 闸门：真实加载 `passport.bilibili.com/robots.txt` 后再注入极验

### 2.2.1+5713
- 修复：`initialData` 的 `baseUrl` 不改变文档 origin（实测 `location.host=about:blank`），导致极验 token 无效（-105）
- 改为真实导航 `https://passport.bilibili.com/robots.txt`，并加 **origin 闸门**：`location.host` 确认后才注入极验
- 5 秒未就绪自动回退加载 `https://passport.bilibili.com/`；12 秒仍不对打 `gt.originTimeout`
- 加载遮罩（「正在加载验证码…」），等待期不再白屏
- 注入幂等（同一文档重复注入直接返回），避免重复弹窗

### 2.2.1+5711
- 极验结果改为「Dart 轮询 JS 全局变量」回传（`window.__piliGt` 的 `step/result/error`），不再依赖 `callHandler`/`console`（在 text/plain 载体上都会静默失效）
- 载体改为本地 `initialData` + `baseUrl=https://passport.bilibili.com/`：秒开（不再有 4 秒空白），且 origin 正确（极验 token 有效）
- 新增 `gt.jsStep` 过程日志（script-onload / init-callback / appended / ready / success / fail），可定位卡点
- `secLogin.sendSms.start` 打印实际提交的 v4 字段
- 修复前两版「极验点选成功但 success 不回传」的根因：回传通道不可靠

### 2.2.1+5708
- 极验回传改为纯 `console.log('GTMSG:...')`（不再依赖 `callHandler`；text/plain 页面上 `callHandler` 会静默失效）
- 修复：极验点选成功但 success 无法回传、`safeCenterSmsCode` 不执行的问题
- 载体 `robots.txt`（origin=passport.bilibili.com，保证极验 token 有效）

### 2.2.1+5704
- 密码登录风控（status=1 / scene=secLogin）改走原生 safecenter 流程：
  `safeCenterGetInfo -> preCapture -> 极验 -> safeCenterSmsCode(sms_type=secLogin) -> safeCenterSecVerify -> exchange_cookie`
- 极验 v4 载体改用 `https://passport.bilibili.com/robots.txt`（真实 origin，保证极验 token 被服务端认可）
- webview `callHandler` 失败时用 console 兜底（`GTMSG:` 协议），确保极验 success 能回传
- 极验 webview 全量诊断日志（生命周期 + JS 注入每一步 + fetch 探测）
- CI：默认 `macos-26`（arm64）；容量拥堵时临时 `macos-26-intel`