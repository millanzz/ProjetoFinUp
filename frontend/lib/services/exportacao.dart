import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute, defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:share_plus/share_plus.dart';

import '../core/formatters.dart';
import '../core/relogio.dart';
import '../core/texto.dart';
import '../models/lancamento_model.dart';

enum FormatoArquivo {
  planilha('xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
  pdf('pdf', 'application/pdf');

  final String extensao;
  final String mime;

  const FormatoArquivo(this.extensao, this.mime);
}

class ArquivoExportado {
  final String nome;
  final String mime;
  final Uint8List bytes;
  final int quantidade;

  const ArquivoExportado(this.nome, this.mime, this.bytes, this.quantidade);
}

/// Um lançamento como aparece no arquivo.
class LinhaExportada {
  final DateTime data;
  final String descricao;
  final String categoria;
  final bool receita;

  /// Negativo nas despesas: somar a coluna dá o saldo.
  final int centavos;
  final String situacao;
  final String parcela;
  final String cartao;
  final DateTime? compra;

  LinhaExportada(LancamentoModel l)
      : data = l.data,
        descricao = l.titulo,
        categoria = l.categoria ?? 'Sem categoria',
        receita = l.isReceita,
        centavos = (l.valor * 100).round() * (l.isReceita ? 1 : -1),
        situacao = l.pago
            ? (l.isReceita ? 'Recebido' : 'Pago')
            : l.atrasado
                ? 'Atrasado'
                : (l.isReceita ? 'A receber' : 'Em aberto'),
        parcela = l.isParcela ? '${l.parcelaNumero}/${l.parcelaTotal}' : '',
        cartao = l.cartaoNome ?? '',
        compra = l.compraEm;

  String get tipo => receita ? 'Receita' : 'Despesa';
}

/// Gera a planilha e o PDF dos lançamentos, no próprio aparelho.
class Exportacao {
  Exportacao._();

  static const colunas = [
    'Data', 'Descrição', 'Categoria', 'Tipo', 'Valor',
    'Situação', 'Parcela', 'Cartão', 'Data da compra',
  ];

  static Future<ArquivoExportado> gerar(
    List<LancamentoModel> lancamentos,
    FormatoArquivo formato,
    String titulo,
  ) async {
    final linhas = [for (final l in lancamentos) LinhaExportada(l)];
    final Uint8List bytes;
    // Fora da linha principal: milhares de lançamentos travariam a tela.
    if (formato == FormatoArquivo.planilha) {
      bytes = await compute(montarPlanilha, linhas);
    } else {
      Future<Uint8List> fonte(String peso) async =>
          Uint8List.sublistView(await rootBundle.load('assets/fonts/pdf-$peso.ttf'));
      bytes = await compute(montarPdf, (
        linhas: linhas,
        titulo: titulo,
        geradoEm: Relogio.hoje,
        normal: await fonte('regular'),
        negrito: await fonte('bold'),
      ));
    }
    return ArquivoExportado(nomeDoArquivo(titulo, formato), formato.mime, bytes, linhas.length);
  }

  /// "FinUp-dezembro-2026.xlsx", "FinUp-busca-mercado.pdf".
  static String nomeDoArquivo(String titulo, FormatoArquivo formato) {
    var nome = Texto.simplificar(titulo)
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll('-de-', '-');
    if (nome.length > 60) nome = nome.substring(0, 60);
    nome = nome.replaceAll(RegExp(r'^-+|-+$'), '');
    return '${nome.isEmpty ? 'FinUp' : 'FinUp-$nome'}.${formato.extensao}';
  }

  /// Total de cada categoria (despesas negativas), receitas primeiro e do maior
  /// para o menor.
  static List<({String tipo, String categoria, int centavos})> resumo(
      List<LinhaExportada> linhas) {
    final somas = <(String, String), int>{};
    for (final l in linhas) {
      final k = (l.tipo, l.categoria);
      somas[k] = (somas[k] ?? 0) + l.centavos;
    }
    return [
      for (final MapEntry(key: (tipo, categoria), value: v) in somas.entries)
        (tipo: tipo, categoria: categoria, centavos: v),
    ]..sort((a, b) => a.tipo != b.tipo
        ? b.tipo.compareTo(a.tipo)
        : b.centavos.abs().compareTo(a.centavos.abs()));
  }
}

// ── Planilha ────────────────────────────────────────────────────

/// Número de série do Excel: dias desde 30/12/1899.
int _serie(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(1899, 12, 30)).inDays;

String _xml(String s) {
  final limpo = StringBuffer();
  for (final r in s.runes) {
    // Caracteres de controle e metades de emoji deixariam o arquivo inválido.
    final valido = r == 9 || r == 10 || r >= 0x20 && r < 0xD800 || r > 0xDFFF && r != 0xFFFE && r != 0xFFFF;
    if (valido) limpo.writeCharCode(r);
  }
  return const HtmlEscape(HtmlEscapeMode.attribute).convert(limpo.toString());
}

/// Estilos das células, na ordem de `cellXfs`.
const _normal = 0, _cabecalho = 1, _data = 2, _valor = 3, _total = 4, _valorTotal = 5;

/// Monta o .xlsx à mão (é um zip de XML): os textos vão como texto, nunca como
/// fórmula, e datas e valores como números com formato.
Uint8List montarPlanilha(List<LinhaExportada> linhas) {
  String texto(String s, [int estilo = _normal]) => s.isEmpty && estilo == _normal
      ? '<c/>'
      : '<c s="$estilo" t="inlineStr"><is><t xml:space="preserve">${_xml(s)}</t></is></c>';
  String numero(num n, int estilo) => '<c s="$estilo"><v>$n</v></c>';
  String valor(int centavos, [int estilo = _valor]) =>
      numero(num.parse((centavos / 100).toStringAsFixed(2)), estilo);
  String linha(List<String> celulas) => '<row>${celulas.join()}</row>';

  String aba(List<int> larguras, String linhas, {String? filtro}) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" '
      'activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>'
      '<cols>${[
        for (final (i, w) in larguras.indexed)
          '<col min="${i + 1}" max="${i + 1}" width="$w" customWidth="1"/>',
      ].join()}</cols>'
      '<sheetData>$linhas</sheetData>'
      '${filtro == null ? '' : '<autoFilter ref="$filtro"/>'}</worksheet>';

  final corpo = StringBuffer(linha([for (final c in Exportacao.colunas) texto(c, _cabecalho)]));
  var saldo = 0;
  for (final l in linhas) {
    saldo += l.centavos;
    corpo.write(linha([
      numero(_serie(l.data), _data),
      texto(l.descricao),
      texto(l.categoria),
      texto(l.tipo),
      valor(l.centavos),
      texto(l.situacao),
      texto(l.parcela),
      texto(l.cartao),
      l.compra == null ? '<c/>' : numero(_serie(l.compra!), _data),
    ]));
  }

  final resumo = [
    linha([for (final c in const ['Tipo', 'Categoria', 'Total']) texto(c, _cabecalho)]),
    for (final r in Exportacao.resumo(linhas))
      linha([texto(r.tipo), texto(r.categoria), valor(r.centavos)]),
    linha([texto('Saldo', _total), texto('', _total), valor(saldo, _valorTotal)]),
  ].join();

  const ns = 'http://schemas.openxmlformats.org';
  const cab = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  const tipo = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
  final ultima = 'I${linhas.length + 1}';
  final partes = {
    '[Content_Types].xml': '$cab<Types xmlns="$ns/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$tipo.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="$tipo.worksheet+xml"/>'
        '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="$tipo.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="$tipo.styles+xml"/></Types>',
    '_rels/.rels': '$cab<Relationships xmlns="$ns/package/2006/relationships">'
        '<Relationship Id="rId1" Type="$ns/officeDocument/2006/relationships/officeDocument" '
        'Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '$cab<workbook xmlns="$ns/spreadsheetml/2006/main" '
        'xmlns:r="$ns/officeDocument/2006/relationships"><sheets>'
        '<sheet name="Lançamentos" sheetId="1" r:id="rId1"/>'
        '<sheet name="Resumo" sheetId="2" r:id="rId2"/></sheets>'
        '<definedNames><definedName name="_xlnm._FilterDatabase" localSheetId="0" hidden="1">'
        "'Lançamentos'!\$A\$1:\$I\$${linhas.length + 1}</definedName></definedNames></workbook>",
    'xl/_rels/workbook.xml.rels': '$cab<Relationships xmlns="$ns/package/2006/relationships">'
        '<Relationship Id="rId1" Type="$ns/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="$ns/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>'
        '<Relationship Id="rId3" Type="$ns/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>',
    'xl/styles.xml': '$cab<styleSheet xmlns="$ns/spreadsheetml/2006/main">'
        '<numFmts count="1"><numFmt numFmtId="164" formatCode="dd/mm/yyyy"/></numFmts>'
        '<fonts count="3"><font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FF1B45BD"/><bgColor indexed="64"/></patternFill></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="6"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
        '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
        '<xf numFmtId="4" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
        '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
        '<xf numFmtId="4" fontId="2" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/></cellXfs>'
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
        '</styleSheet>',
    'xl/worksheets/sheet1.xml':
        aba(const [12, 34, 18, 11, 14, 13, 10, 20, 17], corpo.toString(), filtro: 'A1:$ultima'),
    'xl/worksheets/sheet2.xml': aba(const [12, 22, 16], resumo),
  };
  final zip = Archive();
  for (final MapEntry(key: nome, value: conteudo) in partes.entries) {
    zip.addFile(ArchiveFile.bytes(nome, utf8.encode(conteudo)));
  }
  return Uint8List.fromList(ZipEncoder().encode(zip));
}

// ── PDF ─────────────────────────────────────────────────────────

typedef DadosPdf = ({
  List<LinhaExportada> linhas,
  String titulo,
  DateTime geradoEm,
  Uint8List normal,
  Uint8List negrito,
});

const _margem = 40.0;
const _azul = PdfColor.fromInt(0xff1b45bd);
const _preto = PdfColor.fromInt(0xff1b1b1b);
const _cinza = PdfColor.fromInt(0xff55657d);
const _fio = PdfColor.fromInt(0xffe6e9ee);

/// Colunas do PDF: início e largura.
const _x = [40.0, 100.0, 312.0, 402.0];
const _larguras = [56.0, 204.0, 84.0, 60.0];

String _comSinal(int centavos) =>
    '${centavos < 0 ? '−' : '+'} ${Fmt.brl(centavos.abs() / 100)}';

/// Desenha direto na página. As tabelas prontas do pacote ficam lentas demais
/// com milhares de linhas.
Future<Uint8List> montarPdf(DadosPdf d) async {
  final doc = PdfDocument();
  final normal = PdfTtfFont(doc, ByteData.sublistView(d.normal));
  final negrito = PdfTtfFont(doc, ByteData.sublistView(d.negrito));
  const formato = PdfPageFormat.a4;
  final direita = formato.width - _margem;

  // Emojis e outros símbolos que a fonte não tem sairiam como quadrados.
  String so(String s) => String.fromCharCodes(
      s.runes.map((r) => r < 32 ? 32 : r).where(normal.isRuneSupported));
  double largura(String s, PdfFont f, double t) => f.stringMetrics(s).advanceWidth * t;

  /// Quebra em linhas que cabem em [max]; palavra maior que a coluna é cortada.
  List<String> quebrar(String s, double max, double tamanho) {
    final linhas = <String>[];
    var atual = '';
    for (var palavra in so(s).split(' ').where((p) => p.isNotEmpty)) {
      final junto = atual.isEmpty ? palavra : '$atual $palavra';
      if (largura(junto, normal, tamanho) <= max) {
        atual = junto;
        continue;
      }
      if (atual.isNotEmpty) linhas.add(atual);
      while (largura(palavra, normal, tamanho) > max) {
        final runas = palavra.runes.toList();
        var n = runas.length;
        while (n > 1 && largura(String.fromCharCodes(runas.take(n)), normal, tamanho) > max) {
          n--;
        }
        linhas.add(String.fromCharCodes(runas.take(n)));
        palavra = String.fromCharCodes(runas.skip(n));
      }
      atual = palavra;
    }
    if (atual.isNotEmpty) linhas.add(atual);
    return linhas;
  }

  late PdfGraphics g;
  late double y;
  var numero = 0;
  final paginas = <PdfGraphics>[];
  void escrever(String s, double x, double y, PdfFont f, double t, PdfColor cor) {
    if (s.isEmpty) return;
    g.setFillColor(cor);
    g.drawString(f, t, s, x, y);
  }

  void naDireita(String s, double y, PdfFont f, double t, PdfColor cor) =>
      escrever(s, direita - largura(s, f, t), y, f, t, cor);
  void fio(double y, [PdfColor cor = _fio]) {
    g.setStrokeColor(cor);
    g.setLineWidth(0.6);
    g.drawLine(_margem, y, direita, y);
    g.strokePath();
  }

  void novaPagina() {
    numero++;
    g = PdfPage(doc, pageFormat: formato).getGraphics();
    paginas.add(g);
    y = formato.height - _margem;
    if (numero == 1) {
      escrever('FinUp', _margem, y - 16, negrito, 20, _azul);
      y -= 36;
      for (final l in quebrar('Lançamentos: ${d.titulo}', direita - _margem, 11)) {
        escrever(l, _margem, y, normal, 11, _cinza);
        y -= 15;
      }
      final entradas = d.linhas.fold<int>(0, (s, l) => l.receita ? s + l.centavos : s);
      final saidas = d.linhas.fold<int>(0, (s, l) => l.receita ? s : s - l.centavos);
      y -= 4;
      fio(y);
      for (final (i, (rotulo, valor)) in [
        ('Entradas', Fmt.brl(entradas / 100)),
        ('Saídas', Fmt.brl(saidas / 100)),
        ('Saldo', Fmt.comSinal((entradas - saidas) / 100)),
      ].indexed) {
        final x = _margem + i * 172;
        escrever(rotulo, x, y - 17, normal, 9, _cinza);
        escrever(valor, x, y - 33, negrito, 13, _preto);
      }
      y -= 44;
      fio(y);
      y -= 10;
    }
    for (final (i, t) in const ['Data', 'Descrição', 'Categoria', 'Situação'].indexed) {
      escrever(t, _x[i], y - 9, negrito, 9, _cinza);
    }
    naDireita('Valor', y - 9, negrito, 9, _cinza);
    y -= 15;
    fio(y, _cinza);
  }

  novaPagina();
  for (final l in d.linhas) {
    final descricao = quebrar(l.descricao, _larguras[1], 9);
    final detalhe = quebrar(
      [
        if (l.parcela.isNotEmpty) 'Parcela ${l.parcela}',
        if (l.cartao.isNotEmpty) l.cartao,
        if (l.compra != null) 'compra em ${Fmt.dataCurta(l.compra!)}',
      ].join(' · '),
      _larguras[1],
      7.5,
    );
    final categoria = quebrar(l.categoria, _larguras[2], 9);
    final altura = [descricao.length * 12.0 + detalhe.length * 10.0, categoria.length * 12.0, 12.0]
            .reduce((a, b) => a > b ? a : b) +
        7;
    if (y - altura < _margem + 16) novaPagina();
    final base = y - 12.5;
    escrever(Fmt.dataCurta(l.data), _x[0], base, normal, 9, _preto);
    var yy = base;
    for (final s in descricao) {
      escrever(s, _x[1], yy, normal, 9, _preto);
      yy -= 12;
    }
    for (final s in detalhe) {
      escrever(s, _x[1], yy + 1, normal, 7.5, _cinza);
      yy -= 10;
    }
    yy = base;
    for (final s in categoria) {
      escrever(s, _x[2], yy, normal, 9, _preto);
      yy -= 12;
    }
    escrever(l.situacao, _x[3], base, normal, 9, _preto);
    naDireita(_comSinal(l.centavos), base, normal, 9, _preto);
    y -= altura;
    fio(y);
  }
  for (final (i, pagina) in paginas.indexed) {
    g = pagina;
    escrever('Gerado em ${Fmt.dataCurta(d.geradoEm)}', _margem, _margem - 8, normal, 8, _cinza);
    naDireita('Página ${i + 1} de ${paginas.length}', _margem - 8, normal, 8, _cinza);
  }
  return doc.save();
}

// ── Enviar e salvar ─────────────────────────────────────────────

/// O que depende do aparelho. Os testes trocam [atual] por uma versão falsa.
class SaidaArquivo {
  static SaidaArquivo atual = SaidaArquivo();

  /// Abre a tela de compartilhar. [origem] é o botão: o iPad exige.
  Future<void> enviar(ArquivoExportado a, Rect? origem) async {
    var arquivo = XFile.fromData(a.bytes, mimeType: a.mime, name: a.nome);
    if (!kIsWeb) {
      // Para enviar, o arquivo precisa existir no aparelho. Fica numa pasta
      // nossa, para só o último sobrar e sair da conta apagar.
      await limparTemporarios();
      final pasta = await _pasta();
      await pasta.create(recursive: true);
      final f = File('${pasta.path}/${a.nome}');
      await f.writeAsBytes(a.bytes, flush: true);
      arquivo = XFile(f.path, mimeType: a.mime);
    }
    await SharePlus.instance.share(
      ShareParams(files: [arquivo], fileNameOverrides: [a.nome], sharePositionOrigin: origem),
    );
  }

  static Future<Directory> _pasta() async =>
      Directory('${(await getTemporaryDirectory()).path}/finup_exportados');

  /// Apaga as cópias feitas para enviar. O que a pessoa salvou não é tocado.
  static Future<void> limparTemporarios() async {
    if (kIsWeb) return;
    try {
      final nossa = await _pasta();
      for (final d in [
        nossa,
        // No Android o share_plus guarda mais uma cópia, na área do próprio app.
        if (defaultTargetPlatform == TargetPlatform.android)
          Directory('${nossa.parent.path}/share_plus'),
      ]) {
        if (await d.exists()) await d.delete(recursive: true);
      }
    } catch (_) {
      // Sem acesso à pasta não há o que apagar, e isso não pode impedir a saída.
    }
  }

  /// A pessoa escolhe a pasta. Devolve false se ela desistiu.
  Future<bool> salvar(ArquivoExportado a) async =>
      await FilePicker.saveFile(fileName: a.nome, bytes: a.bytes, mimeType: a.mime) != null;
}
