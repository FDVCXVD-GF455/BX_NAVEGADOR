import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

void main() => runApp(const BxApp());

class BxApp extends StatelessWidget {
  const BxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BX Navegador',
      theme: ThemeData.dark(useMaterial3: true),
      home: const BxTela(),
    );
  }
}

class BxTela extends StatefulWidget {
  const BxTela({super.key});

  @override
  State<BxTela> createState() => _BxTelaState();
}

class _BxTelaState extends State<BxTela> {
  late final WebViewController controle;
  final List<String> links = [];
  final TextEditingController campo = TextEditingController();
  String estado = 'Abra um episodio e de play.';

  @override
  void initState() {
    super.initState();
    controle = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (req) {
          _checar(req.url);
          return NavigationDecision.navigate;
        },
        onPageStarted: (url) => campo.text = url,
      ))
      ..addJavaScriptChannel('BX', onMessageReceived: (msg) => _checar(msg.message))
      ..setOnConsoleMessage((m) {})
      ..loadRequest(Uri.parse('https://berryanimes.com/'));
  }

  void _checar(String url) {
    if (url.toLowerCase().contains('.m3u8') && !links.contains(url)) {
      setState(() => links.add(url));
    }
  }

  Future<void> _vigiar() async {
    await controle.runJavaScript('''
      (function() {
        if (window.__bx) return;
        window.__bx = true;
        var of = window.fetch;
        window.fetch = function(u) {
          try { BX.postMessage(String(u && u.url ? u.url : u)); } catch(e) {}
          return of.apply(this, arguments);
        };
        var oo = XMLHttpRequest.prototype.open;
        XMLHttpRequest.prototype.open = function(m, u) {
          try { BX.postMessage(String(u)); } catch(e) {}
          return oo.apply(this, arguments);
        };
      })();
    ''');
  }

  void _ir() {
    var t = campo.text.trim();
    if (t.isEmpty) return;
    if (!t.startsWith('http')) t = 'https://$t';
    controle.loadRequest(Uri.parse(t));
  }

  Future<void> _baixar(String url) async {
    setState(() => estado = 'Baixando...');
    try {
      final pasta = await getExternalStorageDirectory();
      final destino =
          '${pasta!.path}/video_${DateTime.now().millisecondsSinceEpoch}.ts';
      final dio = Dio();
      final lista = await dio.get<String>(url);
      final base = url.substring(0, url.lastIndexOf('/') + 1);
      final linhas = (lista.data ?? '')
          .split('\n')
          .where((l) => l.isNotEmpty && !l.startsWith('#'))
          .toList();
      final arq = File(destino).openWrite();
      for (var i = 0; i < linhas.length; i++) {
        final l = linhas[i];
        final alvo = l.startsWith('http') ? l : base + l;
        final r = await dio.get<List<int>>(alvo,
            options: Options(responseType: ResponseType.bytes));
        arq.add(r.data!);
        setState(() => estado = 'Baixando ${i + 1} de ${linhas.length}');
      }
      await arq.close();
      setState(() => estado = 'Pronto: $destino');
    } catch (e) {
      setState(() => estado = 'Falha: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: campo,
          decoration: const InputDecoration(hintText: 'Digite um endereco'),
          onSubmitted: (_) => _ir(),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            flex: 3,
            child: WebViewWidget(controller: controle),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(child: Text(estado)),
                TextButton(onPressed: _vigiar, child: const Text('Vigiar')),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: ListView(
              children: links
                  .map((u) => ListTile(
                        title: Text(u, maxLines: 2, overflow: TextOverflow.ellipsis),
                        trailing: const Icon(Icons.download),
                        onTap: () => _baixar(u),
                      ))
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }
}
