import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

void main() => runApp(const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Directionality(textDirection: TextDirection.rtl, child: Home()),
    ));

const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/140.0 Safari/537.36';

// يبحث عن روابط الفيديو والصور الكبيرة داخل الصفحة
const js = r'''
(function () {
  var out = [], html = document.documentElement.innerHTML;
  var keys = ['browser_native_hd_url', 'playable_url_quality_hd',
              'browser_native_sd_url', 'playable_url'];
  for (var i = 0; i < keys.length; i++) {
    var m = html.match(new RegExp('"' + keys[i] + '":"([^"]+)"'));
    if (m) { out.push({u: JSON.parse('"' + m[1] + '"'), v: true}); break; }
  }
  document.querySelectorAll('img').forEach(function (im) {
    if (im.src.indexOf('scontent') > -1 && im.naturalWidth >= 400)
      out.push({u: im.src, v: false});
  });
  return JSON.stringify(out);
})();
''';

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final input = TextEditingController();
  final web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setUserAgent(ua);
  final found = <String, bool>{}; // الرابط -> هل هو فيديو
  bool busy = false;

  void open() {
    final uri = Uri.tryParse(input.text.trim());
    final h = uri?.host ?? '';
    final ok = uri?.scheme == 'https' &&
        (h == 'fb.watch' || h == 'facebook.com' || h.endsWith('.facebook.com'));
    if (!ok) return say('الصق رابط فيسبوك صحيح');
    setState(found.clear);
    web.loadRequest(uri!);
  }

  Future<void> scan() async {
    try {
      dynamic r = await web.runJavaScriptReturningResult(js);
      while (r is String) {
        r = jsonDecode(r);
      }
      setState(() {
        for (final e in r as List) {
          found[e['u'] as String] = e['v'] as bool;
        }
      });
      say('العدد المكتشف: ${found.length}');
    } catch (e) {
      say('تعذر الفحص: $e');
    }
  }

  Future<void> download() async {
    setState(() => busy = true);
    var done = 0;
    final client = http.Client();
    try {
      if (!await Gal.requestAccess()) return say('لازم تسمح بالحفظ');
      final dir = await getTemporaryDirectory();
      for (final item in found.entries) {
        final req = http.Request('GET', Uri.parse(item.key))
          ..headers['User-Agent'] = ua;
        final res = await client.send(req);
        if (res.statusCode != 200) continue;
        final name = 'fb_${DateTime.now().microsecondsSinceEpoch}';
        final file = File('${dir.path}/$name.${item.value ? 'mp4' : 'jpg'}');
        await res.stream.pipe(file.openWrite());
        item.value
            ? await Gal.putVideo(file.path)
            : await Gal.putImage(file.path);
        await file.delete();
        done++;
      }
      say('تم حفظ $done من ${found.length}');
    } catch (e) {
      say('صار خطأ: $e');
    } finally {
      client.close();
      if (mounted) setState(() => busy = false);
    }
  }

  void say(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('حفظ من فيسبوك')),
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: TextField(
                controller: input,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  hintText: 'https://...',
                  suffixIcon: IconButton(
                      icon: const Icon(Icons.search), onPressed: open),
                ),
                onSubmitted: (_) => open(),
              ),
            ),
            Expanded(child: WebViewWidget(controller: web)),
            if (busy) const LinearProgressIndicator(),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                OutlinedButton(
                    onPressed: busy ? null : scan, child: const Text('فحص')),
                FilledButton(
                    onPressed: busy || found.isEmpty ? null : download,
                    child: Text('تحميل (${found.length})')),
              ]),
            ),
          ]),
        ),
      );
}
