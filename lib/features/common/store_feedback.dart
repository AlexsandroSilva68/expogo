import 'package:flutter/material.dart';

import '../../data/user/minha_feira_store.dart';

/// Executa uma gravação de "Minha feira" pedida por um gesto da interface
/// e avisa o visitante se ela falhar.
///
/// Devolve `true` se gravou. Numa falha **de persistência**
/// ([MinhaFeiraStoreException]) mostra uma mensagem simples — sem detalhe
/// técnico — e devolve `false`; a tela continua mostrando o estado do
/// store. Quando a gravação **foi feita** e só a atualização da tela falhou
/// ([MinhaFeiraRefreshException]), a mensagem diz que salvou — e não manda
/// tentar de novo, o que duplicaria a operação. Qualquer outro erro é de
/// programação e segue adiante, de propósito: não é engolido.
///
/// O [ScaffoldMessenger] é obtido **antes** da espera, e o [context] não é
/// usado depois dela: a mensagem aparece mesmo se a tela que pediu a
/// gravação já tiver saído.
Future<bool> saveWithFeedback(
  BuildContext context,
  Future<void> Function() write,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await write();
    return true;
  } on MinhaFeiraStoreException catch (e) {
    if (messenger != null && messenger.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(storeFailureMessage(e))));
    }
    return false;
  }
}

/// Mensagem ao visitante para uma falha de persistência.
String storeFailureMessage(MinhaFeiraStoreException e) => switch (e) {
  MinhaFeiraUnavailableException() =>
    'Não foi possível acessar os dados da sua feira. Tente novamente.',
  MinhaFeiraWriteException() =>
    'Não foi possível salvar a alteração. Tente novamente.',
  MinhaFeiraRefreshException() =>
    'A alteração foi salva, mas não foi possível atualizar os dados na tela.',
};
