import '../models/repeticao_model.dart';
import 'api_client.dart';
import 'lancamento_service.dart';

/// Contas e receitas que se repetem (/recorrencias). Os lançamentos de cada uma
/// são criados pelo servidor e chegam com os demais, no [LancamentoService].
class RepeticaoService {
  RepeticaoService._();

  static Future<List<RepeticaoModel>> listar() async => [
        for (final m in await ApiClient.get('/recorrencias') as List)
          RepeticaoModel.fromApi(Map<String, dynamic>.from(m as Map)),
      ];

  /// Para de criar e tira as que ainda vão vencer, ou volta a criar.
  static Future<void> pausar(RepeticaoModel r, bool pausada) => _mudar(r, {'pausada': pausada});

  static Future<void> encerrar(RepeticaoModel r) => _mudar(r, {'encerrada': true});

  static Future<void> _mudar(RepeticaoModel r, Map<String, dynamic> corpo) async {
    try {
      await ApiClient.put('/recorrencias/${r.id}', corpo);
    } on ApiException catch (e) {
      if (e.podeTerGravado) LancamentoService.marcarDesatualizado();
      rethrow;
    }
    await LancamentoService.recarregarDepoisDeGravar();
  }
}
