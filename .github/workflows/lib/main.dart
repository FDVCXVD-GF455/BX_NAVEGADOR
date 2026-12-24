import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:webview_flutter/webview_flutter.dart';

void main() => runApp(const BxApp());

class BxApp extends StatelessWidget {
  const BxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Dovin',
      theme: ThemeData.dark(useMaterial3: true),
      home: const BxTela(),
    );
  }
}

class Qualidade {
  final String nome;
  final int altura;
  final String url;
  Qualidade(this.nome, this.altura, this.url);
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
  String? selecionado;
  List<Qualidade> qualidades = [];
  bool baixando = false;

  static const String _espiao = '''
(function() {
  if (window.__bx) return;
  window.__bx = true;
  function avisa(u) {
    try {
      var s = String(u);
      if (s.toLowerCase().indexOf('.m3u8') >= 0) { BX.postMessage(s); }
    } catch (e) {}
  }
  var of = window.fetch;
  if (of) {
    window.fetch = function(u) {
      avisa(u && u.url ? u.url : u);
      return of.apply(this, arguments);
    };
  }
  var oo = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function(m, u) {
    avisa(u);
    return oo.apply(this, arguments);
  };
  try {
    var d = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
    if (d && d.set) {
      Object.defineProperty(HTMLMediaElement.prototype, 'src', {
        set: function(v) { avisa(v); return d.set.call(this, v); },
        get: d.get
      });
    }
  } catch (e) {}
})();
''';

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
        onPageFinished: (url) => _vigiar(),
      ))
      ..addJavaScriptChannel('BX',
          onMessageReceived: (msg) => _checar(msg.message))
      ..loadRequest(Uri.parse('https://berryanimes.com/'));
  }

  void _checar(String url) {
    if (url.toLowerCase().contains('.m3u8') && !links.contains(url)) {
      setState(() {
        links.add(url);
        selecionado ??= url;
        estado = 'Video encontrado! Toque em Baixar.';
      });
      if (selecionado == url) _carregarQualidades(url);
    }
  }

  Future<void> _vigiar() async {
    try {
      await controle.runJavaScript(_espiao);
    } catch (_) {}
  }

  void _ir() {
    var t = campo.text.trim();
    if (t.isEmpty) return;
    if (!t.startsWith('http')) t = 'https://$t';
    controle.loadRequest(Uri.parse(t));
  }

  String _absoluta(String base, String l) {
    if (l.startsWith('http')) return l;
    return Uri.parse(base).resolve(l).toString();
  }

  Future<void> _carregarQualidades(String url) async {
    try {
      final r = await Dio().get<String>(url);
      final linhas = (r.data ?? '').split('\n');
      final lista = <Qualidade>[];
      for (var i = 0; i < linhas.length; i++) {
        final l = linhas[i];
        if (l.startsWith('#EXT-X-STREAM-INF')) {
          final m = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(l);
          final altura = m != null ? int.parse(m.group(2)!) : 0;
          if (i + 1 < linhas.length) {
            final alvo = linhas[i + 1].trim();
            if (alvo.isNotEmpty && !alvo.startsWith('#')) {
              lista.add(Qualidade(
                  altura > 0 ? '${altura}p' : 'Padrao', altura,
                  _absoluta(url, alvo)));
            }
          }
        }
      }
      lista.sort((a, b) => b.altura.compareTo(a.altura));
      setState(() => qualidades = lista);
    } catch (_) {
      setState(() => qualidades = []);
    }
  }

  Future<void> _escolher() async {
    if (selecionado == null) {
      setState(() => estado = 'Nenhum video encontrado ainda. De play.');
      return;
    }
    if (qualidades.isEmpty) {
      _baixar(selecionado!);
      return;
    }
    final q = await showModalBottomSheet<Qualidade>(
      context: context,
      builder: (c) => ListView(
        shrinkWrap: true,
        children: qualidades
            .map((q) => ListTile(
                  title: Text(q.nome),
                  onTap: () => Navigator.pop(c, q),
                ))
            .toList(),
      ),
    );
    if (q != null) _baixar(q.url);
  }

  Future<void> _baixar(String url) async {
    if (baixando) return;
    setState(() {
      baixando = true;
      estado = 'Baixando...';
    });
    try {
      await Permission.storage.request();
      final pasta = await getExternalStorageDirectory();
      final destino =
          '${pasta!.path}/video_${DateTime.now().millisecondsSinceEpoch}.ts';
      final dio = Dio();
      final lista = await dio.get<String>(url);
      final linhas = (lista.data ?? '')
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && !l.startsWith('#'))
          .toList();
      final arq = File(destino).openWrite();
      for (var i = 0; i < linhas.length; i++) {
        final alvo = _absoluta(url, linhas[i]);
        final r = await dio.get<List<int>>(alvo,
            options: Options(responseType: ResponseType.bytes));
        arq.add(r.data!);
        setState(() => estado = 'Baixando ${i + 1} de ${linhas.length}');
      }
      await arq.close();
      setState(() => estado = 'Pronto: $destino');
    } catch (e) {
      setState(() => estado = 'Falha: $e');
    } finally {
      setState(() => baixando = false);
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: baixando ? null : _escolher,
                icon: const Icon(Icons.download),
                label: Text(qualidades.isEmpty
                    ? 'Baixar'
                    : 'Baixar (${qualidades.length} qualidades)'),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: ListView(
              children: links
                  .map((u) => ListTile(
                        selected: u == selecionado,
                        title: Text(u,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        onTap: () {
                          setState(() => selecionado = u);
                          _carregarQualidades(u);
                        },
                      ))
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }
}
