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
/// 关键坑：v4 的 gt4.js 含中文（198 个 CJK 字符）。iOS WKWebView 用
/// loadHTMLString(initialData) 时页面被当作 UTF-16，子资源也继承 UTF-16，
/// 含非 ASCII 的 JS 会解析失败并「静默不加载」（WebKit bug 137756）。
/// 因此 iOS 上改为 loadRequest 加载一个真实 UTF-8 页面，再用
/// evaluateJavascript 注入极验，保证 gt4.js 以 UTF-8 解析。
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

  static const _v4JsUri = 'https://static.geetest.com/v4/gt4.js';
  static const _v3JsUri =
      'https://static.geetest.com/static/js/fullpage.0.0.0.js';
  static const _v3ConfigUri = 'https://api.geetest.com/gettype.php';

  // ---------- 注入脚本（iOS：loadRequest 后 evaluateJavascript 执行） ----------

  String _injectV4() => '''
(function(){
  function R(n,o){ try{ window.flutter_inappwebview.callHandler(n,o); }catch(e){} }
  try{
    document.documentElement.innerHTML =
      '<head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no"><style>html,body{margin:0;padding:0;background:#fff}#cap{width:100%;min-height:340px;display:flex;align-items:center;justify-content:center}#E{position:fixed;inset:0;display:flex;align-items:center;justify-content:center;color:#e63946;font-size:14px;padding:16px;text-align:center}</style></head>'
      + '<body><div id="cap"></div><div id="E"></div></body>';
  }catch(e){}
  window.onerror=function(m,s,l,c,e){ R('jserror', String(m)+' @ '+l+':'+c); return false; };
  R('log','inject v4 start');
  var s=document.createElement('script');
  s.charset='UTF-8';
  s.src='$_v4JsUri';
  s.onload=function(){
    R('log','gt4.js loaded');
    if(typeof initGeetest4!=='function'){ var el=document.getElementById('E'); if(el)el.textContent='验证码脚本加载失败'; R('jserror','initGeetest4 missing'); return; }
    initGeetest4({captchaId:'${widget.gt}',product:'bind',protocol:'https://',language:'zho',hideBar:[]}, function(c){
      c.appendTo('#cap');
      c.onSuccess(function(){ try{ R('success', c.getValidate()); }catch(e){ R('error', String(e)); } });
      c.onError(function(e){ R('error', e); });
      c.onClose(function(){ R('close', {}); });
      c.showCaptcha();
    });
  };
  s.onerror=function(){ var el=document.getElementById('E'); if(el)el.textContent='验证码脚本加载失败'; R('error','gt4 script load failed'); };
  document.head.appendChild(s);
})();
''';

  String _injectV3() => '''
(function(){
  function R(n,o){ try{ window.flutter_inappwebview.callHandler(n,o); }catch(e){} }
  try{
    document.documentElement.innerHTML =
      '<head><meta name="viewport" content="width=device-width,initial-scale=1"><style>html,body{margin:0;padding:0;background:#fff}#E{color:red;text-align:center;padding:16px}</style></head>'
      + '<body><div id="E"></div></body>';
  }catch(e){}
  R('log','inject v3 start');
  var ts = Date.now();
  window['geetest_'+ts] = function(d){
    if(!d||d.status!='success'){ R('error', JSON.stringify(d||{})); return; }
    var cfg = Object.assign({gt:'${widget.gt}',challenge:'${widget.challenge}',offline:false,new_captcha:true,product:'bind',width:'100%',https:true,protocol:'https://'}, d.data||{});
    var obj = Geetest(cfg);
    obj.onSuccess(function(){ R('success', obj.getValidate()); });
    obj.onError(function(o){ R('error', o); });
    obj.onClose(function(o){ R('close', o); });
    obj.onReady(function(){ obj.verify(); });
  };
  var s1=document.createElement('script'); s1.charset='UTF-8';
  s1.src='$_v3JsUri';
  s1.onload=function(){
    R('log','v3 fullpage loaded');
    var s2=document.createElement('script'); s2.charset='UTF-8';
    s2.src='$_v3ConfigUri?gt=${widget.gt}&callback=geetest_'+ts;
    s2.onerror=function(){ var el=document.getElementById('E'); if(el)el.textContent='验证码脚本加载失败'; };
    document.head.appendChild(s2);
  };
  s1.onerror=function(){ var el=document.getElementById('E'); if(el)el.textContent='验证码脚本加载失败'; R('error','v3 script load failed'); };
  document.head.appendChild(s1);
})();
''';

  // ---------- Linux 用的静态 HTML（LinuxWebview 走 initialHtml） ----------

  static String _htmlV4(String gt) =>
      '<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">'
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
    return '<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width"></head>'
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
  @override
  Widget build(BuildContext context) {
    loginLog('geetest.open', <String, dynamic>{
      'gt': widget.gt,
      'challenge': maskValue(widget.challenge),
      'isV4': widget.isV4,
    });

    if (Platform.isLinux) {
      final html =
          widget.isV4 ? _htmlV4(widget.gt) : _htmlV3(widget.gt, widget.challenge);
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
                  loginLog('geetest.success', data);
                  Get.back(result: data);
                } catch (e) {
                  loginLog('geetest.decodeError', '$e / $dataStr');
                }
              } else if (msgStr.startsWith("error:")) {
                loginLog('geetest.error', msgStr);
              } else if (msgStr.startsWith("jserror:")) {
                loginLog('geetest.jsError', msgStr);
              } else if (msgStr.startsWith("log:")) {
                loginLog('geetest.js', msgStr);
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
          // 用真实 UTF-8 页面作为载体，避免 loadHTMLString 的 UTF-16 子资源 bug
          initialUrlRequest: URLRequest(
            url: WebUri('https://passport.bilibili.com/robots.txt'),
          ),
          initialSettings: InAppWebViewSettings(
            clearCache: true,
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
            thirdPartyCookiesEnabled: false,
            saveFormData: false,
            safeBrowsingEnabled: false,
            isFraudulentWebsiteWarningEnabled: false,
            domStorageEnabled: true,
            databaseEnabled: false,
            cacheEnabled: false,
            cacheMode: .LOAD_NO_CACHE,
            horizontalScrollBarEnabled: false,
            verticalScrollBarEnabled: false,
            overScrollMode: .NEVER,
            pageZoom: 1,
          ),
          onLoadStart: (ctr, url) {
            loginLog('geetest.loadStart', url?.toString() ?? '');
          },
          onLoadStop: (ctr, url) async {
            final u = url?.toString() ?? '';
            loginLog('geetest.loadStop', u);
            if (_injected) return;
            _injected = true;
            final js = widget.isV4 ? _injectV4() : _injectV3();
            try {
              await ctr.evaluateJavascript(source: js);
              loginLog('geetest.injected', widget.isV4 ? 'v4' : 'v3');
            } catch (e) {
              loginLog('geetest.injectFailed', '$e');
            }
          },
          onConsoleMessage: (ctr, msg) {
            loginLog('geetest.console', '${msg.messageLevel}: ${msg.message}');
          },
          onReceivedError: (ctr, req, err) {
            loginLog('geetest.receivedError', <String, dynamic>{
              'url': req.url.toString(),
              'type': err.type.toString(),
              'desc': err.description,
            });
          },
          onWebViewCreated: (ctr) {
            loginLog('geetest.webViewCreated', 'ok');
            ctr
              ..addJavaScriptHandler(
                handlerName: 'success',
                callback: (args) {
                  if (args.isNotEmpty) {
                    if (args[0] case Map<String, dynamic> data) {
                      loginLog('geetest.success', data);
                      Get.back(result: data);
                      return;
                    }
                  }
                  loginLog('geetest.invalidResult', args);
                },
              )
              ..addJavaScriptHandler(
                handlerName: 'error',
                callback: (args) => loginLog('geetest.error', args),
              )
              ..addJavaScriptHandler(
                handlerName: 'jserror',
                callback: (args) => loginLog('geetest.jsError', args),
              )
              ..addJavaScriptHandler(
                handlerName: 'log',
                callback: (args) => loginLog('geetest.js', args),
              )
              ..addJavaScriptHandler(
                handlerName: 'close',
                callback: (args) => Get.back(),
              );
          },
        ),
        Positioned(
          left: 8,
          top: 8,
          child: IconButton(
            icon: const Icon(Icons.close),
            onPressed: Get.back,
            tooltip: '关闭',
          ),
        ),
      ],
    );
  }
}
