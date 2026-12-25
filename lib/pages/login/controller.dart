import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/common/dial_prefix.dart';
import 'package:PiliPlus/common/widgets/button/icon_button.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/radio_widget.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/login.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/login/captcha_config.dart';
import 'package:PiliPlus/models/login/model.dart';
import 'package:PiliPlus/pages/login/geetest/geetest_webview_dialog.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/login_debug.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class LoginPageController extends GetxController
    with GetSingleTickerProviderStateMixin {
  final TextEditingController telTextController = TextEditingController();
  final TextEditingController usernameTextController = TextEditingController();
  final TextEditingController passwordTextController = TextEditingController();
  final TextEditingController smsCodeTextController = TextEditingController();
  final TextEditingController cookieTextController = TextEditingController();

  /// iOS 中文键盘的短信自动填充会把整段验证码重复插入（flutter#176872）。
  /// 正常验证码长度 <= 6；出现 8 位以上且前后两半完全相同时，收敛为一半。
  static void dedupeSmsCode(String value, TextEditingController controller) {
    if (value.length < 8 || value.length.isOdd) return;
    final half = value.length ~/ 2;
    if (value.substring(0, half) != value.substring(half)) return;
    final fixed = value.substring(0, half);
    controller.value = TextEditingValue(
      text: fixed,
      selection: TextSelection.collapsed(offset: fixed.length),
    );
  }

  void onSmsCodeChanged(String value) {
    dedupeSmsCode(value, smsCodeTextController);
  }

  late final codeInfo =
      LoadingState<({String authCode, String url})>.loading().obs;

  late final TabController tabController;

  late final CaptchaDataModel captchaData = CaptchaDataModel();
  late final RxInt qrCodeLeftTime = 180.obs;
  late final RxString statusQRCode = ''.obs;

  late var selectedCountryCodeId = Login.dialPrefix.first;
  late String captchaKey = '';
  late final RxInt smsSendCooldown = 0.obs;
  late int smsSendTimestamp = 0;

  // 定时器
  Timer? qrCodeTimer;
  Timer? smsSendCooldownTimer;

  bool _isReq = false;
  bool _isVerifyingCaptcha = false;

  @override
  void onInit() {
    super.onInit();
    tabController = TabController(length: 4, vsync: this)
      ..addListener(_handleTabChange);
  }

  @override
  void onClose() {
    tabController
      ..removeListener(_handleTabChange)
      ..dispose();
    qrCodeTimer?.cancel();
    smsSendCooldownTimer?.cancel();
    telTextController.dispose();
    usernameTextController.dispose();
    passwordTextController.dispose();
    smsCodeTextController.dispose();
    cookieTextController.dispose();
    super.onClose();
  }

  Future<void> refreshQRCode() async {
    final res = await LoginHttp.getHDcode();
    if (res case Success(:final response)) {
      qrCodeTimer?.cancel();
      codeInfo.value = res;
      qrCodeTimer = Timer.periodic(const Duration(milliseconds: 1000), (t) {
        final left = 180 - t.tick;
        if (left <= 0) {
          t.cancel();
          statusQRCode.value = '二维码已过期，请刷新';
          qrCodeLeftTime.value = 0;
          return;
        }
        qrCodeLeftTime.value = left;
        if (_isReq || tabController.index != 2) return;

        _isReq = true;
        LoginHttp.codePoll(response.authCode).then((value) async {
          _isReq = false;
          if (value['status']) {
            t.cancel();
            statusQRCode.value = '扫码成功';
            await setAccount(
              value['data'],
              value['data']['cookie_info']['cookies'],
            );
            Get.back();
          } else if (value['code'] == 86038) {
            t.cancel();
            qrCodeLeftTime.value = 0;
          } else {
            statusQRCode.value = value['msg'];
          }
        });
      });
    }
  }

  void _handleTabChange() {
    if (tabController.index == 2) {
      if (qrCodeTimer == null || !qrCodeTimer!.isActive) {
        refreshQRCode();
      }
    }
  }

  // 申请极验验证码
  Future<void> getCaptcha(
    String geeGt,
    String geeChallenge,
    VoidCallback onSuccess, {
    bool canRefreshRegistration = false,
    String? recaptchaType,
  }) async {
    if (_isVerifyingCaptcha || isClosed) return;
    _isVerifyingCaptcha = true;
    var succeeded = false;
    final bool isV4 = recaptchaType == 'geetest4';
    loginLog('captcha.start', <String, dynamic>{
      'gt': geeGt,
      'challenge': maskValue(geeChallenge),
      'token': maskValue(captchaData.token),
      'canRefreshRegistration': canRefreshRegistration,
      'isIOS': Platform.isIOS,
      'recaptchaType': recaptchaType,
      'isV4': isV4,
    });
    try {
      captchaData
        ..validate = null
        ..seccode = null
        ..geetest = null;
      LoginCaptcha session = (
        gt: geeGt,
        challenge: geeChallenge,
        token: captchaData.token,
      );
      // v4 的 gt 不被 v3 的 gettype.php 识别，会误判 error_34，
      // 因此只对 v3 做「配置失效则整套刷新」的兜底（#3484）。
      if (Platform.isIOS && canRefreshRegistration && !isV4) {
        // Only SMS verification supports a new registration from preCapture.
        final resolved = await resolveLoginCaptcha(
          session,
          isUnavailable: LoginHttp.isGeetestConfigUnavailable,
          refresh: () async {
            if (isClosed) return null;
            final res = await LoginHttp.preCapture();
            return res['status'] == true
                ? parseLoginCaptcha(res['data'])
                : null;
          },
        );
        if (isClosed) return;
        if (resolved == null) {
          loginLog('captcha.resolveFailed', 'preCapture 未返回可用的极验配置');
          await copyLoginLog();
          SmartDialog.showToast('验证码服务暂时不可用，请稍后重试或使用扫码登录');
          return;
        }
        session = resolved;
        loginLog('captcha.resolved', <String, dynamic>{
          'gt': resolved.gt,
          'challenge': maskValue(resolved.challenge),
        });
      }

      final res = await GeetestWebviewDialog.geetest(
        session.gt,
        session.challenge,
        isV4: isV4,
      );
      loginLog('captcha.dialogResult', res == null ? 'null / closed' : res);
      if (res == null || isClosed) {
        // 用户关闭验证弹窗（尤其空白页）时，把 webview 诊断日志带到剪贴板
        await copyLoginLog();
        return;
      }
      if (isV4) {
        // 极验 v4：{lot_number, captcha_output, pass_token, gen_time}
        final lotNumber = res['lot_number'];
        final captchaOutput = res['captcha_output'];
        final passToken = res['pass_token'];
        final genTime = res['gen_time'];
        if (lotNumber is! String ||
            lotNumber.isEmpty ||
            captchaOutput is! String ||
            captchaOutput.isEmpty ||
            passToken is! String ||
            passToken.isEmpty ||
            genTime is! String ||
            genTime.isEmpty) {
          loginLog('captcha.invalid', res);
          SmartDialog.showToast('验证结果不完整，请重试');
          return;
        }
        captchaData
          ..validate = null
          ..seccode = null
          ..token = session.token
          ..lotNumber = lotNumber
          ..captchaOutput = captchaOutput
          ..passToken = passToken
          ..genTime = genTime
          ..geetest = GeetestData(
            challenge: session.challenge,
            gt: session.gt,
          );
        loginLog('captcha.ok', <String, dynamic>{
          'type': 'geetest4',
          'lotNumber': lotNumber,
          'captchaOutput': captchaOutput,
          'passToken': maskValue(passToken),
          'genTime': genTime,
        });
      } else {
        // 极验 v3：{geetest_challenge, geetest_validate, geetest_seccode}
        final v3Challenge = res['geetest_challenge'];
        final v3Validate = res['geetest_validate'];
        final v3Seccode = res['geetest_seccode'];
        if (v3Validate is! String ||
            v3Validate.isEmpty ||
            v3Seccode is! String ||
            v3Seccode.isEmpty) {
          loginLog('captcha.invalid', res);
          SmartDialog.showToast('验证结果不完整，请重试');
          return;
        }
        captchaData
          ..lotNumber = null
          ..captchaOutput = null
          ..passToken = null
          ..genTime = null
          ..token = session.token
          ..validate = v3Validate
          ..seccode = v3Seccode
          ..geetest = GeetestData(
            challenge: v3Challenge is String && v3Challenge.isNotEmpty
                ? v3Challenge
                : session.challenge,
            gt: session.gt,
          );
        loginLog('captcha.ok', <String, dynamic>{
          'type': 'geetest',
          'validate': v3Validate,
          'seccode': maskValue(v3Seccode),
          'challenge': v3Challenge,
        });
      }
      succeeded = true;
      SmartDialog.showToast('验证成功');
    } catch (e, s) {
      loginLog('captcha.exception', '$e\n$s');
      await copyLoginLog();
      if (!isClosed) {
        SmartDialog.showToast('加载验证码失败，请稍后重试或使用扫码登录');
      }
    } finally {
      _isVerifyingCaptcha = false;
    }
    if (succeeded && !isClosed) onSuccess();
  }

  static String validateCookie(String cookie) {
    return cookie
        .split(';')
        .where((e) {
          try {
            Cookie.fromSetCookieValue(e.trim());
          } catch (_) {
            return false;
          }
          return true;
        })
        .join(';');
  }

  // cookie登录
  Future<void> loginByCookie() async {
    if (cookieTextController.text.isEmpty) {
      SmartDialog.showToast('cookie不能为空');
      return;
    }
    try {
      final result = await Request().get(
        "/x/member/web/account",
        options: Options(
          headers: {
            "cookie": validateCookie(cookieTextController.text),
          },
          extra: {'account': AnonymousAccount()},
        ),
      );
      if (result.data['code'] == 0) {
        try {
          await LoginAccount(
            BiliCookieJar.fromJson(
              Map.fromEntries(
                cookieTextController.text.split(';').map((item) {
                  final list = item.split('=');
                  return MapEntry(list.first, list.skip(1).join());
                }),
              ),
            ),
            null,
            null,
          ).onChange();
          if (!Accounts.main.isLogin) await switchAccountDialog(Get.context!);
          SmartDialog.showToast('登录成功');
          Get.back();
        } catch (e) {
          SmartDialog.showToast("登录失败: $e");
        }
      } else {
        SmartDialog.showToast("哔哩哔哩登录已失效，请重新登录");
      }
    } catch (e) {
      SmartDialog.showToast("获取哔哩哔哩用户信息失败，可前往账号管理重试");
    }
  }

  /// 手动把本次会话的登录诊断日志复制到剪贴板（长按"使用账号密码登录"触发）。
  Future<void> copyLoginLogToClipboard() async {
    final bool ok = await copyLoginLog();
    SmartDialog.showToast(ok ? '登录诊断日志已复制到剪贴板' : '复制失败，请重试');
  }

  /// 风控 WebView 验证完成后，用 passport 域拿到的 cookie 直接建立账号。
  Future<void> _saveCookieAccount(Map<String, String> cookies) async {
    try {
      SmartDialog.showToast('正在保存身份信息');
      await LoginAccount(
        BiliCookieJar.fromJson(cookies),
        null,
        null,
      ).onChange();
      if (!Accounts.main.isLogin) await switchAccountDialog(Get.context!);
      SmartDialog.showToast('登录成功');
      Get.back();
    } catch (e, s) {
      loginLog('loginByPassword.riskVerify.saveFailed', '$e\n$s');
      SmartDialog.showToast('登录失败: $e');
    }
  }

  // app端密码登录
  Future<void> loginByPassword() async {
    String username = usernameTextController.text;
    String password = passwordTextController.text;
    if (username.isEmpty || password.isEmpty) {
      SmartDialog.showToast('用户名或密码不能为空');
      return;
    }
    // if ((passwordFormKey.currentState as FormState).validate()) {
    loginLog('loginByPassword.start', <String, dynamic>{
      'user': maskValue(username),
      'pwdLen': password.length,
      'geeChallenge': captchaData.geetest?.challenge,
      'geeValidate': captchaData.validate,
      'geeSeccode': captchaData.seccode,
      'recaptchaToken': maskValue(captchaData.token),
      'lotNumber': captchaData.lotNumber,
      'captchaOutput': captchaData.captchaOutput,
      'passToken': maskValue(captchaData.passToken),
      'genTime': captchaData.genTime,
    });
    final webKeyRes = await LoginHttp.getWebKey();
    if (!webKeyRes['status']) {
      loginLog('loginByPassword.webKeyFailed', webKeyRes);
      SmartDialog.showToast(webKeyRes['msg']);
      return;
    }
    String salt = webKeyRes['data']['hash'];
    String key = webKeyRes['data']['key'];
    final res = await LoginHttp.loginByPwd(
      username: username,
      password: password,
      key: key,
      salt: salt,
      geeValidate: captchaData.validate,
      geeSeccode: captchaData.seccode,
      geeChallenge: captchaData.geetest?.challenge,
      recaptchaToken: captchaData.token,
      lotNumber: captchaData.lotNumber,
      captchaOutput: captchaData.captchaOutput,
      passToken: captchaData.passToken,
      genTime: captchaData.genTime,
    );
    loginLog('loginByPassword.result', res);
    if (res['status']) {
      final data = res['data'];
      if (data == null) {
        loginLog('loginByPassword.emptyData', res['msg']);
        SmartDialog.showToast('登录异常，接口未返回数据：${res["msg"]}');
        return;
      }
      // 服务端风控二次验证（B 站 2026-11 起）：status=1 + scene=secLogin。
      // 与 status=2 不同：这里走 /x/safecenter/sec/verify 验证短信，再用
      // /x/passport-login/web/exchange_cookie 换登录 cookie（无需 request_id/source）。
      if (data['status'] == 1) {
        final String? riskUrl =
            data['url'] is String ? (data['url'] as String) : null;
        if (riskUrl == null || riskUrl.isEmpty) {
          SmartDialog.showToast('风控验证地址为空，请尝试扫码或 Cookie 登录');
          return;
        }
        final Uri riskUri = Uri.parse(riskUrl);
        final String? tmpToken = riskUri.queryParameters['tmp_token'];
        final String scene = riskUri.queryParameters['scene'] ?? 'secLogin';
        final String source =
            riskUri.queryParameters['source'] ?? 'main_web';
        final String goUrl = riskUri.queryParameters['gourl'] ?? '';
        loginLog('loginByPassword.secLogin.required', <String, dynamic>{
          'message': data['message'],
          'url': riskUrl,
          'tmpToken': maskValue(tmpToken),
          'scene': scene,
          'source': source,
        });
        await copyLoginLog();
        if (tmpToken == null || tmpToken.isEmpty) {
          SmartDialog.showToast('风控验证参数缺失，请尝试扫码或 Cookie 登录');
          return;
        }
        final safeCenterRes = await LoginHttp.safeCenterGetInfo(
          tmpCode: tmpToken,
        );
        if (!safeCenterRes['status']) {
          SmartDialog.showToast(
            "获取安全验证信息失败，请尝试其它登录方式\n"
            "(${safeCenterRes['code']}) ${safeCenterRes['msg']}",
          );
          return;
        }
        final dynamic accountInfo = safeCenterRes['data']['account_info'];
        if (accountInfo['tel_verify'] != true) {
          SmartDialog.showToast('当前账号未支持手机号验证，请尝试其它登录方式');
          return;
        }
        final String hindTel = "${accountInfo['hide_tel'] ?? '未能获取手机号'}";

        final TextEditingController textFieldController =
            TextEditingController();
        String captchaKey = '';
        showDialog(
          context: Get.context!,
          builder: (context) => AlertDialog(
            titlePadding: const EdgeInsets.only(
              left: 16,
              top: 18,
              right: 16,
              bottom: 12,
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            actionsPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            title: const Text("本次登录需要验证您的手机号", textAlign: TextAlign.center),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(hindTel, style: const TextStyle(fontSize: 18)),
                TextField(
                  style: const TextStyle(fontSize: 15),
                  controller: textFieldController,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  onChanged: (value) =>
                      dedupeSmsCode(value, textFieldController),
                  decoration: InputDecoration(
                    hintText: "请输入短信验证码",
                    hintStyle: const TextStyle(fontSize: 15),
                    suffixIcon: iconButton(
                      icon: const Icon(Icons.clear),
                      size: 32,
                      onPressed: textFieldController.clear,
                    ),
                    suffixIconConstraints: const BoxConstraints(
                      maxHeight: 32,
                      maxWidth: 32,
                    ),
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                child: const Text("发送验证码"),
                onPressed: () async {
                  // 设备/账号被信任时，风控短信可能不需要极验：先直接发一次
                  final directRes = await LoginHttp.safeCenterSmsCode(
                    smsType: scene,
                    tmpCode: tmpToken,
                    refererUrl: riskUrl,
                  );
                  if (directRes['status']) {
                    SmartDialog.showToast("短信验证码已发送，请查收");
                    captchaKey = directRes['data']['captcha_key'];
                    return;
                  }
                  loginLog('sendSmsCode.directFailed', directRes);
                  final preCaptureRes = await LoginHttp.preCapture();
                  if (!preCaptureRes['status'] ||
                      preCaptureRes['data'] == null) {
                    SmartDialog.showToast(
                      "获取验证码失败，请尝试其它登录方式\n"
                      "(${preCaptureRes['code']}) ${preCaptureRes['msg']}",
                    );
                    return;
                  }
                  final String geeGt = preCaptureRes['data']['gee_gt'];
                  final String geeChallenge =
                      preCaptureRes['data']['gee_challenge'];
                  final String? recaptchaType =
                      preCaptureRes['data']['recaptcha_type'];
                  captchaData.token = preCaptureRes['data']['recaptcha_token'];
                  if (!isGeeArgumentValid(geeGt, geeChallenge)) {
                    SmartDialog.showToast("获取极验参数为空，请尝试其它登录方式");
                    return;
                  }
                  getCaptcha(
                    geeGt,
                    geeChallenge,
                    () async {
                      loginLog(
                        'secLogin.sendSms.start',
                        <String, dynamic>{
                          'smsType': scene,
                          'geeChallenge': captchaData.geetest?.challenge,
                          'lotNumber': captchaData.lotNumber,
                          'captchaOutput': captchaData.captchaOutput,
                          'passToken': maskValue(captchaData.passToken),
                          'genTime': captchaData.genTime,
                          'recaptchaToken': maskValue(captchaData.token),
                        },
                      );
                      final sendRes = await LoginHttp.safeCenterSmsCode(
                        smsType: scene,
                        tmpCode: tmpToken,
                        geeChallenge: captchaData.geetest?.challenge,
                        geeSeccode: captchaData.seccode,
                        geeValidate: captchaData.validate,
                        recaptchaToken: captchaData.token,
                        lotNumber: captchaData.lotNumber,
                        captchaOutput: captchaData.captchaOutput,
                        passToken: captchaData.passToken,
                        genTime: captchaData.genTime,
                        refererUrl: riskUrl,
                      );
                      if (!sendRes['status']) {
                        SmartDialog.showToast(
                          "发送短信验证码失败，请尝试其它登录方式\n"
                          "(${sendRes['code']}) ${sendRes['msg']}",
                        );
                        return;
                      }
                      SmartDialog.showToast("短信验证码已发送，请查收");
                      captchaKey = sendRes['data']['captcha_key'];
                    },
                    canRefreshRegistration: true,
                    recaptchaType: recaptchaType,
                  );
                },
              ),
              TextButton(
                onPressed: Get.back,
                child: Text(
                  "取消",
                  style: TextStyle(
                    color: ThemeUtils.theme.colorScheme.outline,
                  ),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final String? code = textFieldController.text;
                  if (code == null || code.isEmpty) {
                    SmartDialog.showToast("请输入短信验证码");
                    return;
                  }
                  final verifyRes = await LoginHttp.safeCenterSecVerify(
                    verifyType: 'sms',
                    tmpCode: tmpToken,
                    captchaKey: captchaKey,
                    code: code,
                  );
                  if (!verifyRes['status']) {
                    SmartDialog.showToast(
                      "验证短信验证码失败，请尝试其它登录方式\n"
                      "(${verifyRes['code']}) ${verifyRes['msg']}",
                    );
                    return;
                  }
                  final dynamic verifyCode = verifyRes['data']?['code'];
                  if (verifyCode == null) {
                    SmartDialog.showToast('验证未返回登录凭证，请尝试其它登录方式');
                    return;
                  }
                  SmartDialog.showToast("验证成功，正在登录");
                  final cookieRes = await LoginHttp.webExchangeCookie(
                    source: source,
                    code: '$verifyCode',
                    goUrl: goUrl,
                  );
                  if (cookieRes['status'] != true) {
                    SmartDialog.showToast(
                      "换取登录凭证失败，请尝试扫码或 Cookie 登录\n"
                      "${cookieRes['msg'] ?? ''}",
                    );
                    return;
                  }
                  Get.back();
                  await _saveCookieAccount(
                    Map<String, String>.from(cookieRes['cookies'] as Map),
                  );
                },
                child: const Text("确认"),
              ),
            ],
          ),
        ).whenComplete(textFieldController.dispose);
        return;
      }
      if (data['status'] == 2) {
        SmartDialog.showToast(data['message']);
        loginLog('loginByPassword.riskVerify.safeCenter', <String, dynamic>{
          'message': data['message'],
          'url': data['url'],
        });
        // return;
        //{"code":0,"message":"0","ttl":1,"data":{"status":2,"message":"本次登录环境存在风险, 需使用手机号进行验证或绑定","url":"https://passport.bilibili.com/h5-app/passport/risk/verify?tmp_token=9e785433940891dfa78f033fb7928181&request_id=e5a6d6480df04097870be56c6e60f7ef&source=risk","token_info":null,"cookie_info":null,"sso":null,"is_new":false,"is_tourist":false}}
        String url = data['url']!;
        Uri currentUri = Uri.parse(url);
        final safeCenterRes = await LoginHttp.safeCenterGetInfo(
          tmpCode: currentUri.queryParameters['tmp_token']!,
        );
        //{"code":0,"message":"0","ttl":1,"data":{"account_info":{"hide_tel":"111*****111","hide_mail":"aaa*****aaaa.aaa","bind_mail":true,"bind_tel":true,"tel_verify":true,"mail_verify":true,"unneeded_check":false,"bind_safe_question":false,"mid":1111111},"member_info":{"nickname":"xxxxxxx","face":"https://i0.hdslb.com/bfs/face/xxxxxxx.jpg","realname_status":false},"sns_info":{"bind_google":false,"bind_fb":false,"bind_apple":false,"bind_qq":true,"bind_weibo":true,"bind_wechat":false},"account_safe":{"score":80}}}
        if (!safeCenterRes['status']) {
          SmartDialog.showToast(
            "获取安全验证信息失败，请尝试其它登录方式\n"
            "(${safeCenterRes['code']}) ${safeCenterRes['msg']}",
          );
          return;
        }
        Map<String, String> accountInfo = {
          "hindTel": safeCenterRes['data']['account_info']!["hide_tel"],
          "hindMail": safeCenterRes['data']['account_info']!["hide_mail"],
        };
        if (!safeCenterRes['data']['account_info']!['tel_verify']) {
          SmartDialog.showToast("当前账号未支持手机号验证，请尝试其它登录方式");
          return;
        }

        TextEditingController textFieldController = TextEditingController();
        String captchaKey = '';
        showDialog(
          context: Get.context!,
          builder: (context) => AlertDialog(
            titlePadding: const .only(left: 16, top: 18, right: 16, bottom: 12),
            contentPadding: const .symmetric(horizontal: 16),
            actionsPadding: const .symmetric(horizontal: 16, vertical: 12),
            title: const Text("本次登录需要验证您的手机号", textAlign: .center),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  accountInfo['hindTel'] ?? '未能获取手机号',
                  style: const TextStyle(fontSize: 18),
                ),
                // 带有清空按钮的输入框
                TextField(
                  style: const TextStyle(fontSize: 15),
                  controller: textFieldController,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  onChanged: (value) =>
                      dedupeSmsCode(value, textFieldController),
                  decoration: InputDecoration(
                    hintText: "请输入短信验证码",
                    hintStyle: const TextStyle(fontSize: 15),
                    suffixIcon: iconButton(
                      icon: const Icon(Icons.clear),
                      size: 32,
                      onPressed: textFieldController.clear,
                    ),
                    suffixIconConstraints: const BoxConstraints(
                      maxHeight: 32,
                      maxWidth: 32,
                    ),
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                child: const Text("发送验证码"),
                onPressed: () async {
                  final preCaptureRes = await LoginHttp.preCapture();
                  if (!preCaptureRes['status'] ||
                      preCaptureRes['data'] == null) {
                    SmartDialog.showToast(
                      "获取验证码失败，请尝试其它登录方式\n"
                      "(${preCaptureRes['code']}) ${preCaptureRes['msg']} ${preCaptureRes['data']}",
                    );
                    return;
                  }
                  String geeGt = preCaptureRes['data']['gee_gt'];
                  String geeChallenge = preCaptureRes['data']['gee_challenge'];
                  captchaData.token = preCaptureRes['data']['recaptcha_token'];
                  if (!isGeeArgumentValid(geeGt, geeChallenge)) {
                    SmartDialog.showToast(
                      "获取极验参数为空，请尝试其它登录方式\n"
                      "(${preCaptureRes['code']}) ${preCaptureRes['msg']} ${preCaptureRes['data']}",
                    );
                    return;
                  }

                  getCaptcha(
                    geeGt,
                    geeChallenge,
                    () async {
                      final safeCenterSendSmsCodeRes =
                          await LoginHttp.safeCenterSmsCode(
                            tmpCode: currentUri.queryParameters['tmp_token']!,
                            geeChallenge: captchaData.geetest?.challenge,
                            geeSeccode: captchaData.seccode,
                            geeValidate: captchaData.validate,
                            recaptchaToken: captchaData.token,
                            lotNumber: captchaData.lotNumber,
                            captchaOutput: captchaData.captchaOutput,
                            passToken: captchaData.passToken,
                            genTime: captchaData.genTime,
                            refererUrl: url,
                          );
                      if (!safeCenterSendSmsCodeRes['status']) {
                        SmartDialog.showToast(
                          "发送短信验证码失败，请尝试其它登录方式\n"
                          "(${safeCenterSendSmsCodeRes['code']}) ${safeCenterSendSmsCodeRes['msg']}",
                        );
                        return;
                      }
                      SmartDialog.showToast("短信验证码已发送，请查收");
                      captchaKey =
                          safeCenterSendSmsCodeRes['data']['captcha_key'];
                    },
                    canRefreshRegistration: true,
                    recaptchaType: preCaptureRes['data']['recaptcha_type'],
                  );
                },
              ),
              TextButton(
                onPressed: Get.back,
                child: Text(
                  "取消",
                  style: TextStyle(color: ThemeUtils.theme.colorScheme.outline),
                ),
              ),
              TextButton(
                onPressed: () async {
                  String? code = textFieldController.text;
                  if (code.isEmpty) {
                    SmartDialog.showToast("请输入短信验证码");
                    return;
                  }
                  final safeCenterSmsVerifyRes =
                      await LoginHttp.safeCenterSmsVerify(
                        code: code,
                        tmpCode: currentUri.queryParameters['tmp_token']!,
                        requestId: currentUri.queryParameters['request_id']!,
                        source: currentUri.queryParameters['source']!,
                        captchaKey: captchaKey,
                        refererUrl: url,
                      );
                  if (!safeCenterSmsVerifyRes['status']) {
                    SmartDialog.showToast(
                      "验证短信验证码失败，请尝试其它登录方式\n"
                      "(${safeCenterSmsVerifyRes['code']}) ${safeCenterSmsVerifyRes['msg']}",
                    );
                    return;
                  }
                  SmartDialog.showToast("验证成功，正在登录");
                  final oauth2AccessTokenRes =
                      await LoginHttp.oauth2AccessToken(
                        code: safeCenterSmsVerifyRes['data']['code'],
                      );
                  if (!oauth2AccessTokenRes['status']) {
                    SmartDialog.showToast(
                      "登录失败，请尝试其它登录方式\n"
                      "(${oauth2AccessTokenRes['code']}) ${oauth2AccessTokenRes['msg']}",
                    );
                    return;
                  }
                  final data = oauth2AccessTokenRes['data'];
                  if (data['token_info'] == null ||
                      data['cookie_info'] == null) {
                    SmartDialog.showToast(
                      '登录异常，接口未返回身份信息，可能是因为账号风控，请尝试其它登录方式。\n${oauth2AccessTokenRes["msg"]}，\n $data',
                    );
                    return;
                  }
                  Get.back();
                  SmartDialog.showToast('正在保存身份信息');
                  TextInput.finishAutofillContext();
                  await setAccount(
                    data['token_info'],
                    data['cookie_info']['cookies'],
                  );
                  Get.back();
                },
                child: const Text("确认"),
              ),
            ],
          ),
        ).whenComplete(textFieldController.dispose);

        return;
      }
      if (data['token_info'] == null || data['cookie_info'] == null) {
        loginLog('loginByPassword.noIdentity', <String, dynamic>{
          'status': data['status'],
          'message': data['message'],
          'msg': res['msg'],
          'data': data,
        });
        await copyLoginLog();
        SmartDialog.showToast(
          '登录异常，接口未返回身份信息，可能是因为账号风控，请尝试其它登录方式。\n'
          '（诊断日志已复制到剪贴板，可直接粘贴反馈）\n${res["msg"]}，\n $data',
        );
        return;
      }
      loginLog('loginByPassword.success', <String, dynamic>{
        'hasTokenInfo': true,
        'cookieCount': (data['cookie_info']['cookies'] as List).length,
      });
      SmartDialog.showToast('正在保存身份信息');
      TextInput.finishAutofillContext();
      await setAccount(data['token_info'], data['cookie_info']['cookies']);
      Get.back();
    } else {
      // handle login result
      switch (res['code']) {
        case 0:
          // login success
          break;
        case -105:
          loginLog('loginByPassword.captchaRequired', res);
          String captureUrl = res['data']['url'];
          Uri captureUri = Uri.parse(captureUrl);
          captchaData.token = captureUri.queryParameters['recaptcha_token']!;
          String geeGt = captureUri.queryParameters['gee_gt']!;
          String geeChallenge = captureUri.queryParameters['gee_challenge']!;

          getCaptcha(
            geeGt,
            geeChallenge,
            loginByPassword,
            recaptchaType: captureUri.queryParameters['recaptcha_type'],
          );
          break;
        default:
          loginLog('loginByPassword.failed', res);
          SmartDialog.showToast(res['msg']);
          // login failed
          break;
      }
    }
    // }
  }

  // 短信验证码登录
  Future<void> loginBySmsCode() async {
    if (telTextController.text.isEmpty) {
      SmartDialog.showToast('手机号不能为空');
      return;
    }
    if (captchaKey.isEmpty) {
      SmartDialog.showToast('请先点击获取验证码');
      return;
    }
    if (smsCodeTextController.text.isEmpty) {
      SmartDialog.showToast('验证码不能为空');
      return;
    }
    if (DateTime.now().millisecondsSinceEpoch - smsSendTimestamp >
        1000 * 60 * 5) {
      SmartDialog.showToast('验证码已过期，请重新获取');
      return;
    }
    final webKeyRes = await LoginHttp.getWebKey();
    if (!webKeyRes['status']) {
      loginLog('loginBySmsCode.webKeyFailed', webKeyRes);
      SmartDialog.showToast(webKeyRes['msg']);
      return;
    }
    String key = webKeyRes['data']['key'];
    final res = await LoginHttp.loginBySms(
      tel: telTextController.text,
      code: smsCodeTextController.text,
      captchaKey: captchaKey,
      cid: selectedCountryCodeId.countryId,
      key: key,
    );
    loginLog('loginBySmsCode.result', res);
    if (res['status']) {
      SmartDialog.showToast('登录成功');
      final data = res['data'];
      await setAccount(data['token_info'], data['cookie_info']['cookies']);
      Get.back();
    } else {
      SmartDialog.showToast(res['msg']);
    }
  }

  // app端验证码
  Future<void> sendSmsCode() async {
    if (telTextController.text.isEmpty) {
      SmartDialog.showToast('手机号不能为空');
      return;
    }
    // String? guestId;
    // final webKeyRes = await LoginHttp.getWebKey();
    // if (!webKeyRes['status']) {
    //   SmartDialog.showToast(webKeyRes['msg']);
    // } else {
    //   String key = webKeyRes['data']['key'];
    //   final guestIdRes = await LoginHttp.getGuestId(key);
    //   if (!guestIdRes['status']) {
    //     SmartDialog.showToast(guestIdRes['msg']);
    //   } else {
    //     guestId = guestIdRes['data']['guest_id'];
    //   }
    // }
    // final preCaptureRes = await LoginHttp.preCapture();
    // if (!preCaptureRes['status']) {
    //   SmartDialog.showToast("获取验证码失败，请尝试其它登录方式\n"
    //       "(${preCaptureRes['code']}) ${preCaptureRes['msg']}");
    //   return;
    // }
    // String geeGt = preCaptureRes['data']['gee_gt']!;
    // String geeChallenge = preCaptureRes['data']['gee_challenge'];
    // captchaData.token = preCaptureRes['data']['recaptcha_token']!;

    // getCaptcha(geeGt, geeChallenge, () async {

    // final safeCenterSendSmsCodeRes =
    // await LoginHttp.safeCenterSmsCode(
    //   tmpCode: currentUri.queryParameters['tmp_token']!,
    //   geeChallenge: geeChallenge,
    //   geeSeccode: captchaData.seccode!,
    //   geeValidate: captchaData.validate!,
    //   recaptchaToken: captchaData.token!,
    //   refererUrl: url,
    // );
    // if (!safeCenterSendSmsCodeRes['status']) {
    //   SmartDialog.showToast("发送短信验证码失败，请尝试其它登录方式\n"
    //       "(${safeCenterSendSmsCodeRes['code']}) ${safeCenterSendSmsCodeRes['msg']}");
    //   return;
    // }
    // SmartDialog.showToast("短信验证码已发送，请查收");
    // captchaKey = safeCenterSendSmsCodeRes['data']['captcha_key'];

    final res = await LoginHttp.sendSmsCode(
      tel: telTextController.text,
      cid: selectedCountryCodeId.countryId,
      // deviceTouristId: guestId,
      geeValidate: captchaData.validate,
      geeSeccode: captchaData.seccode,
      geeChallenge: captchaData.geetest?.challenge,
      recaptchaToken: captchaData.token,
      lotNumber: captchaData.lotNumber,
      captchaOutput: captchaData.captchaOutput,
      passToken: captchaData.passToken,
      genTime: captchaData.genTime,
    );
    if (res['status']) {
      SmartDialog.showToast('发送成功');
      smsSendTimestamp = DateTime.now().millisecondsSinceEpoch;
      smsSendCooldown.value = 60;
      captchaKey = res['data']['captcha_key'];
      smsSendCooldownTimer = Timer.periodic(const Duration(seconds: 1), (
        timer,
      ) {
        smsSendCooldown.value = 60 - timer.tick;
        if (smsSendCooldown <= 0) {
          smsSendCooldownTimer?.cancel();
          smsSendCooldown.value = 0;
        }
      });
    } else {
      // handle login result
      switch (res['code']) {
        case 0:
        case -105:
          String? captureUrl = res['data']?['recaptcha_url'];
          String? geeGt;
          String? geeChallenge;
          String? recaptchaType;
          if (captureUrl != null && captureUrl.isNotEmpty) {
            Uri captureUri = Uri.parse(captureUrl);
            captchaData.token = captureUri.queryParameters['recaptcha_token'];
            geeGt = captureUri.queryParameters['gee_gt'];
            geeChallenge = captureUri.queryParameters['gee_challenge'];
            recaptchaType = captureUri.queryParameters['recaptcha_type'];
          }

          if (!isGeeArgumentValid(geeGt, geeChallenge)) {
            if (kDebugMode) {
              debugPrint(
                '验证信息错误：${res["msg"]}\n返回内容：${res["data"]}，尝试另一个验证码接口',
              );
            }
            final preCaptureRes = await LoginHttp.preCapture();
            if (!preCaptureRes['status'] || preCaptureRes['data'] == null) {
              SmartDialog.showToast(
                "获取验证码失败，请尝试其它登录方式\n"
                "(${preCaptureRes['code']}) ${preCaptureRes['msg']} ${preCaptureRes['data']}",
              );
              return;
            }
            geeGt = preCaptureRes['data']['gee_gt'];
            geeChallenge = preCaptureRes['data']['gee_challenge'];
            recaptchaType = preCaptureRes['data']['recaptcha_type'];
            captchaData.token = preCaptureRes['data']['recaptcha_token'];
          }

          if (!isGeeArgumentValid(geeGt, geeChallenge)) {
            SmartDialog.showToast("获取验证码失败，请尝试其它登录方式\n");
            return;
          }

          getCaptcha(
            geeGt!,
            geeChallenge!,
            sendSmsCode,
            canRefreshRegistration: true,
            recaptchaType: recaptchaType,
          );
          break;
        default:
          SmartDialog.showToast(res['msg']);
          break;
      }
    }
  }

  bool isGeeArgumentValid(String? geeGt, String? geeChallenge) {
    return geeGt?.isNotEmpty == true &&
        geeChallenge?.isNotEmpty == true &&
        captchaData.token?.isNotEmpty == true;
  }

  Future<void> setAccount(Map tokenInfo, List cookieInfo) async {
    final account = LoginAccount(
      BiliCookieJar.fromList(cookieInfo),
      tokenInfo['access_token'],
      tokenInfo['refresh_token'],
    );
    await Future.wait([?account.onChange(), AnonymousAccount().delete()]);
    for (int i = 0; i < AccountType.values.length; i++) {
      if (Accounts.accountMode[i].mid == account.mid) {
        Accounts.accountMode[i] = account;
      }
    }
    if (Accounts.main.isLogin) {
      SmartDialog.showToast('登录成功');
    } else {
      SmartDialog.showToast('登录成功, 请先设置账号模式');
      await switchAccountDialog(Get.context!);
    }
  }

  static Future<void>? switchAccountDialog(
    BuildContext parentContext, {
    bool instantSwitch = false,
  }) {
    // if (Accounts.account.isEmpty) {
    //   SmartDialog.showToast('请先登录');
    //   return Get.toNamed('/loginPage');
    // }
    final selectAccount = List.of(Accounts.accountMode);
    final options = {
      AnonymousAccount(): '0',
      ...Accounts.account.toMap().map(
        (k, v) => MapEntry(v, k as String),
      ),
    };
    bool quickSelect = selectAccount.every((e) => e == selectAccount.first);
    final fetchingProfiles = <int>{};
    void applySelection() {
      for (final type in AccountType.values) {
        final index = type.index;
        final account = quickSelect
            ? selectAccount.first
            : selectAccount[index];
        if (account != Accounts.accountMode[index]) {
          Accounts.set(type, account);
        }
      }
    }

    void applyQuick(Account account) {
      selectAccount.fillRange(0, selectAccount.length, account);
      applySelection();
      Get.back();
    }
    return showDialog(
      context: parentContext,
      builder: (context) {
        final colorScheme = ColorScheme.of(context);
        // 账号前显示缓存的头像；缺失的头像/昵称在后台拉取并刷新弹窗
        Widget buildLeading(Account account) {
          if (account is LoginAccount) {
            final face = Accounts.getAccountProfile(account.mid).face;
            return NetworkImgLayer(
              type: .avatar,
              width: 26,
              height: 26,
              src: face,
            );
          }
          return Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colorScheme.onInverseSurface.withValues(alpha: 0.4),
            ),
            child: Icon(
              Icons.person_outline,
              size: 16,
              color: colorScheme.onSurfaceVariant,
            ),
          );
        }

        for (final account in options.keys) {
          if (account is LoginAccount && fetchingProfiles.add(account.mid)) {
            final cached = Accounts.getAccountProfile(account.mid);
            if (cached.face == null || cached.uname == null) {
              Accounts.fetchAccountProfile(account).whenComplete(() {
                if (context.mounted) (context as Element).markNeedsBuild();
              });
            }
          }
        }
        return AlertDialog(
          title: Row(
            crossAxisAlignment: .start,
            children: [
              Text.rich(
                style: const TextStyle(height: 1.5),
                TextSpan(
                  children: [
                    const TextSpan(text: '账号切换'),
                    TextSpan(
                      text: '\nmid为0时使用匿名',
                      style: TextStyle(
                        fontSize: 14,
                        color: colorScheme.outline,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: .compact,
                  tapTargetSize: .shrinkWrap,
                ),
                onPressed: () {
                  quickSelect = !quickSelect;
                  (context as Element).markNeedsBuild();
                },
                child: Text(quickSelect ? '详细' : '快速'),
              ),
              IconButton(
                visualDensity: .compact,
                tooltip: '登录',
                onPressed: () async {
                  Get.back();
                  await Get.toNamed('/loginPage');
                  if (parentContext.mounted) {
                    switchAccountDialog(
                      parentContext,
                      instantSwitch: instantSwitch,
                    );
                  }
                },
                iconSize: 18,
                icon: Icon(Icons.login_outlined, color: colorScheme.secondary),
              ),
            ],
          ),
          titlePadding: const .only(left: 22, top: 16, right: 22, bottom: 3),
          contentPadding: const .symmetric(vertical: 5),
          actionsPadding: const .only(left: 16, right: 16, bottom: 10),
          content: SingleChildScrollView(
            child: AnimatedSize(
              curve: Curves.easeIn,
              alignment: .topCenter,
              duration: const Duration(milliseconds: 200),
              child: quickSelect
                  ? Builder(
                      builder: (context) => RadioGroup<Account>(
                        groupValue: selectAccount[0],
                        onChanged: (v) {
                          if (instantSwitch) return;
                          selectAccount.fillRange(0, selectAccount.length, v);
                          (context as Element).markNeedsBuild();
                        },
                        child: Column(
                          crossAxisAlignment: .start,
                          children: options.entries
                              .map(
                                (entry) => RadioWidget<Account>(
                                  value: entry.key,
                                  title: entry.value,
                                  leading: buildLeading(entry.key),
                                  onTap: instantSwitch
                                      ? () => applyQuick(entry.key)
                                      : null,
                                  mainAxisSize: .max,
                                  padding: PlatformUtils.isDesktop
                                      ? const .only(left: 12)
                                      : const .only(
                                          left: 12,
                                          top: 2,
                                          bottom: 2,
                                        ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: .start,
                      children: AccountType.values
                          .map(
                            (e) => Builder(
                              builder: (context) => RadioGroup<Account>(
                                groupValue: selectAccount[e.index],
                                onChanged: (v) {
                                  selectAccount[e.index] = v!;
                                  (context as Element).markNeedsBuild();
                                },
                                child: WrapRadioOptionsGroup<Account>(
                                  groupTitle: e.title,
                                  options: options,
                                  leadingBuilder: buildLeading,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
            ),
          ),
          actions: instantSwitch && quickSelect
              ? null
              : [
                  TextButton(
                    onPressed: Get.back,
                    child: Text(
                      '取消',
                      style: TextStyle(color: colorScheme.outline),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Get.back();
                      applySelection();
                    },
                    child: const Text('确定'),
                  ),
                ],
        );
      },
    );
  }
}
