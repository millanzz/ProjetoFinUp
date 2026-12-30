import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:FinUp/core/relogio.dart';
import 'package:FinUp/core/texto.dart';
import 'package:FinUp/models/lancamento_model.dart';
import 'package:FinUp/services/busca.dart';
import 'package:FinUp/services/exportacao.dart';

LancamentoModel l(String titulo, double valor, DateTime data,
        {bool receita = false, bool pago = true, String? categoria = 'Compras', int? parcela, bool cartao = false}) =>
    LancamentoModel(
      id: '$titulo-$data', titulo: titulo, valor: valor, data: data, pago: pago, categoria: categoria,
      tipo: receita ? TipoLancamento.receita : TipoLancamento.despesa,
      parcelaGrupo: parcela == null ? null : 'g', parcelaNumero: parcela, parcelaTotal: parcela == null ? null : 10,
      cartaoId: cartao ? '1' : null, cartaoNome: cartao ? 'Cartão da casa' : null,
      compraEm: cartao ? DateTime(2026, 9, 22) : null,
    );

/// Com SAIDA_EXPORTACAO, grava os arquivos para conferir em outros programas.
void _guardar(String nome, List<int> bytes) {
  final pasta = Platform.environment['SAIDA_EXPORTACAO'];
  if (pasta != null) File('$pasta/$nome').writeAsBytesSync(bytes);
}

void main() {
  setUp(() => Relogio.agora = () => DateTime(2026, 12, 15, 10));
  tearDown(() => Relogio.agora = DateTime.now);

  final exemplo = [
    l('Salário', 5200, DateTime(2026, 12, 5), receita: true, categoria: 'Salário'),
    l('Geladeira', 189.9, DateTime(2026, 12, 10), pago: false, parcela: 3, cartao: true),
    l('=SOMA(A1:A9)', 0.1, DateTime(2026, 12, 3)),
    l('Pão & "leite" <integral> 🍞\u0007', 0.2, DateTime(2026, 12, 20), pago: false, categoria: null),
    l('Descrição bem comprida para quebrar em mais de uma linha no PDF, com umapalavragigantescasemnenhumespacoparacortarnomeio', 1234567.89, DateTime(2024, 2, 29)),
    l('Freela', 300, DateTime(2026, 12, 28), receita: true, pago: false, categoria: 'Freelance'),
  ];

  test('EXP-01 linhas: sinal, situação, parcela, cartão e dia da compra', () {
    final x = [for (final e in exemplo) LinhaExportada(e)];
    expect([for (final e in x) e.situacao], ['Recebido', 'Atrasado', 'Pago', 'Em aberto', 'Pago', 'A receber']);
    expect([for (final e in x) e.centavos], [520000, -18990, -10, -20, -123456789, 30000]);
    expect([x[1].parcela, x[1].cartao, x[1].compra], ['3/10', 'Cartão da casa', DateTime(2026, 9, 22)]);
    expect([x[0].parcela, x[0].cartao, x[0].compra], ['', '', null]);
    expect(x[3].categoria, 'Sem categoria');
    final r = Exportacao.resumo(x);
    expect([for (final e in r) '${e.tipo} ${e.categoria} ${e.centavos}'], [
      'Receita Salário 520000', 'Receita Freelance 30000', 'Despesa Compras -123475789', 'Despesa Sem categoria -20',
    ]);
  });

  test('EXP-02 planilha: datas e valores são números, texto nunca vira fórmula', () {
    final bytes = montarPlanilha([for (final e in exemplo) LinhaExportada(e)]);
    _guardar('exemplo.xlsx', bytes);
    final zip = ZipDecoder().decodeBytes(bytes);
    String parte(String n) => utf8.decode(zip.findFile(n)!.content);
    final aba = parte('xl/worksheets/sheet1.xml');
    expect('<row>'.allMatches(aba).length, 7);
    expect(aba, isNot(contains('<f>')));
    expect(aba, contains('=SOMA(A1:A9)</t>'));
    expect(aba, contains('Pão &amp; &quot;leite&quot; &lt;integral&gt; 🍞</t>'), reason: 'sem o caractere de controle');
    expect(aba, contains('<c s="2"><v>46361</v></c>'), reason: '05/12/2026');
    expect(aba, contains('<c s="2"><v>45351</v></c>'), reason: '29/02/2024');
    expect(aba, contains('<c s="3"><v>-189.9</v></c>'));
    expect(aba, contains('<autoFilter ref="A1:I7"/>'));
    expect(parte('xl/worksheets/sheet2.xml'), contains('<c s="5"><v>-1229258.09</v></c>'), reason: 'saldo');
  });

  test('EXP-03 PDF: 5 mil lançamentos em várias páginas, sem demorar', () async {
    Uint8List fonte(String n) => File('assets/fonts/pdf-$n.ttf').readAsBytesSync();
    Future<Uint8List> pdf(List<LancamentoModel> x) => montarPdf((
          linhas: [for (final e in x) LinhaExportada(e)],
          titulo: 'dezembro de 2026', geradoEm: Relogio.hoje, normal: fonte('regular'), negrito: fonte('bold'),
        ));
    final curto = await pdf(exemplo);
    _guardar('exemplo.pdf', curto);
    expect(latin1.decode(curto.sublist(0, 5)), '%PDF-');
    expect(curto.length, lessThan(120000), reason: 'só as letras usadas');
    final sw = Stopwatch()..start();
    final longo = await pdf([for (var i = 0; i < 5000; i++) l('Compra número $i', i + 0.5, DateTime(2026, 1 + i % 12, 1 + i % 28), parcela: i % 9 == 0 ? 2 : null)]);
    _guardar('longo.pdf', longo);
    expect(sw.elapsed, lessThan(const Duration(seconds: 20)));
    await pdf(const []);
  });

  test('EXP-04 nomes dos arquivos', () {
    String n(String t) => Exportacao.nomeDoArquivo(t, FormatoArquivo.planilha);
    expect(n('dezembro de 2026'), 'FinUp-dezembro-2026.xlsx');
    expect(n('outubro a dezembro de 2026'), 'FinUp-outubro-a-dezembro-2026.xlsx');
    expect(n('busca “Pão & café”'), 'FinUp-busca-pao-cafe.xlsx');
    expect(n('01/12/2026 a 15/12/2026'), 'FinUp-01-12-2026-a-15-12-2026.xlsx');
    expect(n('../../🍞'), 'FinUp.xlsx');
    expect(n('busca “${'a' * 90}”').length, lessThan(75));
  });

  test('EXP-05 enviar deixa só a última cópia no aparelho, e a limpeza apaga até a do sistema', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final temp = Directory.systemTemp.createTempSync('finup_teste');
    addTearDown(() => temp.deleteSync(recursive: true));
    final canais = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const pasta = MethodChannel('plugins.flutter.io/path_provider');
    const enviar = MethodChannel('dev.fluttercommunity.plus/share');
    canais.setMockMethodCallHandler(pasta, (_) async => temp.path);
    final enviados = <Map>[];
    canais.setMockMethodCallHandler(enviar, (c) async {
      enviados.add(c.arguments as Map);
      return 'ok';
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      canais.setMockMethodCallHandler(pasta, null);
      canais.setMockMethodCallHandler(enviar, null);
    });
    List<String> arquivos() => [
          for (final f in temp.listSync(recursive: true))
            if (f is File) f.uri.pathSegments.last,
        ]..sort();

    for (final titulo in ['novembro de 2026', 'dezembro de 2026']) {
      await SaidaArquivo().enviar(await Exportacao.gerar([l('Luz', 1, DateTime(2026, 12))], FormatoArquivo.planilha, titulo), null);
    }
    expect((enviados.last['paths'] as List).single, endsWith('FinUp-dezembro-2026.xlsx'));
    expect(enviados.last['mimeTypes'], [FormatoArquivo.planilha.mime]);
    expect(arquivos(), ['FinUp-dezembro-2026.xlsx']);

    File('${temp.path}/share_plus/copia.xlsx').createSync(recursive: true);
    File('${temp.path}/outro.txt').createSync();
    await SaidaArquivo.limparTemporarios();
    expect(arquivos(), ['outro.txt']);
    await SaidaArquivo.limparTemporarios();
  });

  test('BUS-U1 destaque sem acento e filtros viram parâmetros', () {
    String m(String s, String b) =>
        [for (final p in Texto.destacar(s, Texto.palavras(b))) p.achado ? '[${p.texto}]' : p.texto].join();
    expect(m('Farmácia São João', 'farmacia SAO'), '[Farmácia] [São] João');
    expect(m('Mercado', 'mer erca'), '[Merca]do');
    expect(m('Aluguel', 'zzz'), 'Aluguel');
    expect(Texto.palavras(r' R$ 1.450,00  luz luz '), ['1.450,00', 'luz']);

    expect(const FiltroBusca(texto: '  ').vazio, isTrue);
    expect(const FiltroBusca(intervalo: Intervalo.datas).vazio, isTrue, reason: 'nenhuma data escolhida');
    const f = FiltroBusca(texto: ' pão & café ', categorias: {'Saúde', 'Outros'}, min: 10, max: 99.9);
    expect(f.parametros, [
      'q=p%C3%A3o+%26+caf%C3%A9', 'categoria=Sa%C3%BAde', 'categoria=Outros', 'categoria=Sem+categoria',
      'min=10.00', 'max=99.90',
    ]);
    expect(Intervalo.tresMeses.inicio, DateTime(2026, 10));
    expect(const FiltroBusca(intervalo: Intervalo.ano).fim, DateTime(2026, 12, 31));
    expect(rotuloDatas(null, DateTime(2026, 12, 15)), 'Até 15/12/2026');
  });
}
