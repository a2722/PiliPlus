import 'dart:async' show Timer;
import 'dart:convert' show jsonDecode;
import 'dart:io' show Platform;

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/main.dart';
import 'package:PiliPlus/plugin/linux_webview.dart';
import 'package:PiliPlus/utils/login_debug.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 极验验证码弹窗，同时支持 v3（fullpage）与 v4（gcaptcha4）。
///
/// 历史坑：
/// - v4 的 gt4.js 含中文，iOS WKWebView 的 loadHTMLString 会被当 UTF-16，
///   子资源继承 UTF-16 导致脚本静默不加载（WebKit bug 137756）。
///   解决：初始 HTML 保持纯 ASCII，验证码脚本一律由 Dart 通过
///   evaluateJavascript 注入（字符串走原生通道，不受文档编码影响）。
/// - 极验 token 与页面 origin 绑定：origin 必须是 passport.bilibili.com，
///   否则 pass_token 会被服务端判定无效（-105）。
///   解决：initialData 带 baseUrl=https://passport.bilibili.com/，本地秒开。
/// - text/plain 载体（robots.txt）上 callHandler 会静默失效、console 也会丢，
///   因此结果不依赖任何 JS->Dart 回调，而是由 Dart 主动轮询
///   window.__piliGt（step / result / error），保证拿得到全过程。
class GeetestWebviewDialog extends StatefulWidget {
  const GeetestWebviewDialog(
    this.gt,
    this.challenge, {
    super.key,
    this.isV4 = true,
  });

  final String gt;
  final String challenge;
  final bool isV4;

  @override
  State<GeetestWebviewDialog> createState() => _GeetestWebviewDialogState();

  static Future<Map<String, dynamic>?> geetest(
    String gt,
    String challenge, {
    bool isV4 = true,
  }) {
    return showDialog<Map<String, dynamic>>(
      context: Get.context!,
      builder: (context) =>
          GeetestWebviewDialog(gt, challenge, isV4: isV4),
    );
  }
}

class _GeetestWebviewDialogState extends State<GeetestWebviewDialog> {
  bool _injected = false;
  bool _done = false;
  bool _stateSeen = false;
  bool _missingLogged = false;
  int _probeNulls = 0;
  String _lastStep = '';
  Timer? _pollTimer;

  static const _v4JsUri = 'https://static.geetest.com/v4/gt4.js';
  static const _v3JsUri =
      'https://static.geetest.com/static/js/fullpage.0.0.0.js';
  static const _v3ConfigUri = 'https://api.geetest.com/gettype.php';

  // 纯 ASCII 的本地载体页：秒开、无网络依赖，baseUrl 决定 origin。
  static const String _carrierHtml =
      '<!DOCTYPE html><html><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width,initial-scale=1,'
      'maximum-scale=1,user-scalable=no">'
      '<style>html,body{margin:0;padding:0;background:#fff;'
      'font-family:-apple-system,sans-serif}'
      '#cap{width:100%;min-height:340px;display:flex;align-items:center;'
      'justify-content:center}'
      '#W{color:#999;font-size:13px;padding:24px;text-align:center}'
      '#E{color:#e63946;font-size:14px;padding:12px;text-align:center}'
      '</style></head><body><div id="W">loading captcha...</div>'
      '<div id="cap"></div><div id="E"></div></body></html>';

  static const String _probeJs = '''
(function(){
  try {
    var s = window.__piliGt;
    if (!s) return 'null';
    return JSON.stringify(s);
  } catch (e) { return 'null'; }
})();
''';

  // ---------- 注入脚本（iOS：本地载体页建好后 evaluateJavascript 执行） ----------

  String _injectV4() => '''
(function(){
  var S = window.__piliGt = { step: 'inject-start', t: Date.now(), result: null, error: null };
  function setStep(s){ S.step = s; S.t = Date.now(); }
  function fail(m){ S.error = String(m); setStep('fail'); }
  window.onerror = function(m, src, line, col){ fail('jserror ' + m + ' @' + line + ':' + col); return false; };
  window.onunhandledrejection = function(e){ fail('reject ' + (e && e.reason)); };
  if (location.host !== 'passport.bilibili.com') { fail('wrong-origin ' + location.href); return; }
  var w = document.getElementById('W'); if (w) w.textContent = '';
  setStep('inject-start ' + location.host + ' ' + document.characterSet);
  var s = document.createElement('script');
  s.charset = 'UTF-8';
  s.src = '$_v4JsUri';
  s.onload = function(){
    setStep('script-onload typeof=' + (typeof initGeetest4));
    if (typeof initGeetest4 !== 'function') { fail('initGeetest4 missing'); return; }
    try {
      initGeetest4({captchaId:'${widget.gt}', product:'bind', protocol:'https://', language:'zho', hideBar:[]}, function(c){
        setStep('init-callback');
        try { c.appendTo('#cap'); } catch(e){ fail('append ' + e); return; }
        setStep('appended');
        c.onSuccess(function(){
          try { S.result = c.getValidate(); setStep('success'); } catch(e){ fail('getValidate ' + e); }
        });
        c.onError(function(e){ fail('gt-error ' + JSON.stringify(e || {})); });
        c.onClose(function(){ S.closed = true; setStep('closed'); });
        c.onReady(function(){ setStep('ready'); });
        try { c.showCaptcha(); } catch(e){ fail('showCaptcha ' + e); }
        setStep('showCaptcha-called');
      });
    } catch(e){ fail('init-throw ' + e); }
  };
  s.onerror = function(){ fail('script-onerror'); };
  document.head.appendChild(s);
  setStep('script-appended');
})();
''';

  String _injectV3() => '''
(function(){
  var S = window.__piliGt = { step: 'inject-start', t: Date.now(), result: null, error: null };
  function setStep(s){ S.step = s; S.t = Date.now(); }
  function fail(m){ S.error = String(m); setStep('fail'); }
  window.onerror = function(m, src, line, col){ fail('jserror ' + m + ' @' + line + ':' + col); return false; };
  if (location.host !== 'passport.bilibili.com') { fail('wrong-origin ' + location.href); return; }
  var w = document.getElementById('W'); if (w) w.textContent = '';
  setStep('inject-start ' + location.host);
  var ts = Date.now();
  window['geetest_' + ts] = function(d){
    setStep('config-jsonp ' + (d && d.status));
    if (!d || d.status !== 'success') { fail('config-bad ' + JSON.stringify(d || {})); return; }
    var cfg = Object.assign({gt:'${widget.gt}', challenge:'${widget.challenge}', offline:false, new_captcha:true, product:'bind', width:'100%', https:true, protocol:'https://'}, d.data || {});
    try {
      var obj = Geetest(cfg);
      obj.onSuccess(function(){ S.result = obj.getValidate(); setStep('success'); });
      obj.onError(function(o){ fail('gt-error ' + JSON.stringify(o || {})); });
      obj.onClose(function(){ S.closed = true; setStep('closed'); });
      obj.onReady(function(){ setStep('ready'); obj.verify(); });
      setStep('geetest-created');
    } catch(e){ fail('geetest-throw ' + e); }
  };
  var s1 = document.createElement('script'); s1.charset = 'UTF-8'; s1.src = '$_v3JsUri';
  s1.onload = function(){
    setStep('fullpage-onload');
    var s2 = document.createElement('script'); s2.charset = 'UTF-8';
    s2.src = '$_v3ConfigUri?gt=${widget.gt}&callback=geetest_' + ts;
    s2.onerror = function(){ fail('config-onerror'); };
    document.head.appendChild(s2);
    setStep('config-appended');
  };
  s1.onerror = function(){ fail('script-onerror'); };
  document.head.appendChild(s1);
  setStep('script-appended');
})();
''';

  // ---------- Linux 用的静态 HTML ----------

  static String _htmlV4(String gt) =>
      '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
      '<style>html,body{margin:0;padding:0;background:#fff}#cap{width:100%;min-height:320px;display:flex;align-items:center;justify-content:center}#E{color:#e63946;text-align:center;padding:16px}</style>'
      '</head><body><div id="cap"></div><div id="E"></div><script>'
      'R=(n,o)=>window.PiliPlus.postMessage(n+":"+JSON.stringify(o));'
      'window.onerror=function(m,s,l,c,e){R("jserror",String(m)+" @ "+l+":"+c);return false;};'
      'function boot(){R("log","gt4 loaded");'
      'if(typeof initGeetest4!=="function"){document.getElementById("E").textContent="验证码脚本加载失败";return;}'
      'initGeetest4({captchaId:"$gt",product:"bind",protocol:"https://",language:"zho",hideBar:[]},function(c){'
      'c.appendTo("#cap");c.onSuccess(function(){R("success",c.getValidate());});'
      'c.onError(function(e){R("error",e);});c.onClose(function(){R("close",{});});c.showCaptcha();});}'
      '</script><script src="$_v4JsUri" onload="boot()" onerror="document.getElementById(\'E\').textContent=\'验证码脚本加载失败\'"></script>'
      '</body></html>';

  static String _htmlV3(String gt, String challenge) {
    final ts = DateTime.now().millisecondsSinceEpoch;
    return '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"></head>'
        '<style>#E{color:red;text-align:center;padding:16px}</style>'
        '<body><div id="E"></div><script>'
        'R=(n,o)=>window.PiliPlus.postMessage(n+":"+JSON.stringify(o));'
        'var C,S,T,t;'
        'T=()=>{if(C&&S&&!t){t=Geetest(C).onSuccess(()=>R("success",t.getValidate())).onError(o=>R("error",o)).onClose(o=>R("close",o));t.onReady(()=>t.verify())}};'
        'geetest_$ts=(d)=>{if(!d||d.status!="success"){R("error",JSON.stringify(d));return};'
        'C=Object.assign({gt:"$gt",challenge:"$challenge",offline:false,new_captcha:true,product:"bind",width:"100%",https:true,protocol:"https://"},d.data);T()};'
        'G=()=>{S=1;T()};'
        'E=()=>{document.getElementById("E").textContent="验证码加载失败";R("error","v3 script load failed")};'
        '</script>'
        '<script src="$_v3JsUri" onload="G()" onerror="E()"></script>'
        '<script src="$_v3ConfigUri?gt=$gt&callback=geetest_$ts" onerror="E()"></script>'
        '</body></html>';
  }

  Future<void> _inject(InAppWebViewController ctr, String how, {bool force = false}) async {
    if (_done) return;
    if (_injected && !force) return;
    _injected = true;
    try {
      await ctr.evaluateJavascript(
        source: widget.isV4 ? _injectV4() : _injectV3(),
      );
      loginLog('gt.injected', '$how/${widget.isV4 ? 'v4' : 'v3'}');
    } catch (e) {
      loginLog('gt.injectFailed', '$how: $e');
    }
  }

  void _startPolling(InAppWebViewController ctr) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 400),
      (_) => _probe(ctr),
    );
  }

  Future<void> _probe(InAppWebViewController ctr) async {
    if (_done || !mounted) return;
    String? raw;
    try {
      final dynamic r = await ctr.evaluateJavascript(source: _probeJs);
      if (r is String) raw = r;
    } catch (_) {}
    if (raw == null || raw.isEmpty || raw == 'null') {
      _probeNulls++;
      if (_injected && !_stateSeen && !_missingLogged && _probeNulls >= 6) {
        _missingLogged = true;
        loginLog(
          'gt.stateMissing',
          'injected but window.__piliGt is null (evaluateJavascript not effective)',
        );
      }
      return;
    }
    dynamic state;
    try {
      state = jsonDecode(raw);
    } catch (e) {
      loginLog('gt.stateParseFail', '$e / $raw');
      return;
    }
    if (state is! Map) return;
    _stateSeen = true;
    final String step = '${state['step']}';
    if (step != _lastStep) {
      _lastStep = step;
      loginLog('gt.jsStep', <String, dynamic>{
        'step': step,
        'error': state['error'],
        'hasResult': state['result'] != null,
      });
    }
    final dynamic result = state['result'];
    if (result is Map) {
      final data = Map<String, dynamic>.from(result);
      loginLog('gt.success', data);
      _finish(data);
    } else if (state['closed'] == true) {
      _finish(null);
    }
  }

  void _finish(Map<String, dynamic>? result) {
    if (_done) return;
    _done = true;
    _pollTimer?.cancel();
    if (!mounted) return;
    Get.back(result: result);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    loginLog('gt.build', <String, dynamic>{
      'gt': widget.gt,
      'challenge': maskValue(widget.challenge),
      'isV4': widget.isV4,
    });

    if (Platform.isLinux) {
      final html = widget.isV4
          ? _htmlV4(widget.gt)
          : _htmlV3(widget.gt, widget.challenge);
      return AlertDialog(
        title: const Text('验证码'),
        content: SizedBox(
          width: 320,
          height: 420,
          child: LinuxWebview(
            initialHtml: html,
            userAgent: BrowserUa.mob,
            incognito: true,
            onWebMessageReceived: (msg) {
              final msgStr = msg.toString();
              if (msgStr.startsWith("success:")) {
                final dataStr = msgStr.substring("success:".length);
                try {
                  final data = jsonDecode(dataStr);
                  loginLog('gt.success', data);
                  Get.back(result: data);
                } catch (e) {
                  loginLog('gt.decodeError', '$e / $dataStr');
                }
              } else if (msgStr.startsWith("error:")) {
                loginLog('gt.error', msgStr);
              } else if (msgStr.startsWith("jserror:")) {
                loginLog('gt.jsError', msgStr);
              } else if (msgStr.startsWith("log:")) {
                loginLog('gt.js', msgStr);
              } else if (msgStr.startsWith('close:')) {
                Get.back();
              }
            },
          ),
        ),
      );
    }

    return Stack(
      children: [
        InAppWebView(
          webViewEnvironment: webViewEnvironment,
          initialData: InAppWebViewInitialData(
            data: _carrierHtml,
            mimeType: 'text/html',
            encoding: 'utf-8',
            baseUrl: WebUri('https://passport.bilibili.com/'),
          ),
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            useHybridComposition: true,
            useShouldOverrideUrlLoading: true,
            userAgent: BrowserUa.mob,
            mixedContentMode: .MIXED_CONTENT_ALWAYS_ALLOW,
            incognito: false,
            allowFileAccess: false,
            allowsLinkPreview: false,
            allowContentAccess: false,
            useOnDownloadStart: false,
            geolocationEnabled: false,
            thirdPartyCookiesEnabled: true,
            sharedCookiesEnabled: true,
            saveFormData: false,
            safeBrowsingEnabled: false,
            isFraudulentWebsiteWarningEnabled: false,
            domStorageEnabled: true,
            databaseEnabled: true,
            cacheEnabled: true,
            horizontalScrollBarEnabled: false,
            verticalScrollBarEnabled: false,
            overScrollMode: .NEVER,
            pageZoom: 1,
          ),
          onWebViewCreated: (ctr) {
            loginLog('gt.webViewCreated', 'ok');
            _startPolling(ctr);
            // 本地载体页通常立刻 onLoadStop；这里再兜底两次。
            Timer(const Duration(milliseconds: 900), () {
              _inject(ctr, 'timer900');
            });
            Timer(const Duration(milliseconds: 3000), () {
              if (!_stateSeen && !_done) {
                _inject(ctr, 'timer3000', force: true);
              }
            });
            ctr
              ..addJavaScriptHandler(
                handlerName: 'success',
                callback: (args) {
                  if (args.isNotEmpty) {
                    if (args[0] case Map<String, dynamic> data) {
                      loginLog('gt.success', data);
                      _finish(data);
                      return;
                    }
                  }
                  loginLog('gt.invalidResult', args);
                },
              )
              ..addJavaScriptHandler(
                handlerName: 'error',
                callback: (args) => loginLog('gt.error', args),
              )
              ..addJavaScriptHandler(
                handlerName: 'jserror',
                callback: (args) => loginLog('gt.jsError', args),
              )
              ..addJavaScriptHandler(
                handlerName: 'log',
                callback: (args) => loginLog('gt.js', args),
              )
              ..addJavaScriptHandler(
                handlerName: 'close',
                callback: (args) => _finish(null),
              );
          },
          onLoadStart: (ctr, url) {
            loginLog('gt.loadStart', url?.toString() ?? '');
          },
          onLoadStop: (ctr, url) async {
            loginLog('gt.loadStop', url?.toString() ?? '');
            await _inject(ctr, 'loadStop');
          },
          onReceivedError: (ctr, req, err) {
            loginLog('gt.receivedError', <String, dynamic>{
              'url': req.url.toString(),
              'type': err.type.toString(),
              'desc': err.description,
            });
          },
          onReceivedHttpError: (ctr, req, resp) {
            loginLog('gt.httpError', <String, dynamic>{
              'url': req.url.toString(),
              'status': resp.statusCode,
            });
          },
          onConsoleMessage: (ctr, msg) {
            final String m = msg.message;
            loginLog('gt.console', m);
            if (m.startsWith('GTMSG:')) {
              loginLog('gt.consoleMsg', m.substring('GTMSG:'.length));
            }
          },
          onUpdateVisitedHistory: (ctr, url, isReload) {
            loginLog('gt.history', <String, dynamic>{
              'url': url?.toString(),
              'isReload': isReload,
            });
          },
        ),
        Positioned(
          left: 8,
          top: 8,
          child: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => _finish(null),
            tooltip: '关闭',
          ),
        ),
      ],
    );
  }
}
