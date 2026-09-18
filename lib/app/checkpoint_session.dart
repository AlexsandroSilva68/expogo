import '../domain/instructions/route_checkpoint.dart';
import '../domain/instructions/route_instruction.dart';
import 'recommended_route.dart';

/// Progresso de uma navegação por checkpoints **confirmados pelo usuário**
/// (Fase 4.5), sobre uma rota já calculada na Fase 4.4.
///
/// Valor imutável: confirmar ou voltar devolve uma nova instância. Isso
/// torna a transição atômica — não existe estado intermediário meio
/// atualizado — e mantém a lógica de progressão testável sem controller,
/// sem widget e sem banco.
///
/// ## Relação real entre instruções e checkpoints
///
/// `RouteInstructionGenerator` produz, para uma rota com `N` trechos de
/// via, **`N` instruções e `N + 1` checkpoints**:
///
/// ```
/// instruções   :  i0        i1        i2
/// checkpoints  :  c0 ------ c1 ------ c2 ------ c3
///                 origin    viaChange viaChange arrival
/// ```
///
/// Ou seja: `instructions[k]` é o que se faz **a partir de**
/// `checkpoints[k]`, e `checkpoints[k + 1]` é onde aquele trecho termina.
/// As listas **não têm o mesmo tamanho** e `instruction[i]` não corresponde
/// a `checkpoint[i]` como "mesma coisa" — por isso este objeto navega pelos
/// dois de forma explícita, em vez de tratar um índice de lista de textos
/// como se fosse a posição na rota.
///
/// O checkpoint de origem (`c0`) **não é confirmável**: é onde o usuário
/// já está quando a navegação começa. Confirmáveis são `c1..cN` — exatamente
/// `N`, o mesmo número de instruções. É esse `N` que aparece como o "de Y"
/// em "Etapa X de Y".
///
/// Rota de custo zero (origem igual ao destino, Fase 4.4): `N = 0`
/// instruções e um único checkpoint de chegada. A sessão já nasce
/// [hasArrived], sem etapa fictícia para confirmar.
class CheckpointSession {
  /// Rota a que este progresso pertence. Guardada junto de propósito: uma
  /// sessão não pode descrever a rota errada, e a troca de rota exige uma
  /// sessão nova.
  final RecommendedRouteFound route;

  /// Quantos checkpoints confirmáveis o usuário já confirmou. Nunca maior
  /// que [totalSteps], nunca negativo.
  final int confirmedSteps;

  const CheckpointSession._(this.route, this.confirmedSteps);

  /// Sessão no início: posição lógica na origem, nada confirmado.
  factory CheckpointSession.start(RecommendedRouteFound route) =>
      CheckpointSession._(route, 0);

  List<RouteInstruction> get instructions => route.instructions.instructions;

  List<RouteCheckpoint> get checkpoints => route.instructions.checkpoints;

  /// Etapas efetivamente confirmáveis pelo usuário — o "de Y" do progresso.
  /// Igual ao número de instruções, e igual a `checkpoints.length - 1`.
  int get totalSteps => instructions.length;

  /// Se o destino já foi alcançado. Verdadeiro desde o início quando a rota
  /// não tem nenhum trecho a percorrer.
  bool get hasArrived => confirmedSteps >= totalSteps;

  /// Etapa atual em base 1, para exibição ("Etapa X de Y"). `null` na
  /// chegada, quando não há mais etapa a seguir.
  int? get currentStepNumber => hasArrived ? null : confirmedSteps + 1;

  /// Instrução a seguir agora. `null` na chegada.
  RouteInstruction? get currentInstruction =>
      hasArrived ? null : instructions[confirmedSteps];

  /// Texto da instrução atual, já redigido pelo
  /// `RouteInstructionRenderer` na Fase 4.4. `null` na chegada.
  ///
  /// A UI exibe este texto, mas **nenhuma decisão de progressão depende
  /// dele** — quem manda é a estrutura de checkpoints.
  String? get currentInstructionText =>
      hasArrived ? null : route.instructionTexts[confirmedSteps];

  /// Posição lógica do usuário: o **último checkpoint confirmado** — ou a
  /// origem, antes da primeira confirmação, e o checkpoint de chegada
  /// depois da última.
  ///
  /// Não existe posição estimada entre checkpoints: o ExpoGo não sabe
  /// continuamente onde o usuário está (`CLAUDE.md` §14).
  RouteCheckpoint get logicalPosition => checkpoints[confirmedSteps];

  /// Próximo checkpoint a confirmar. `null` na chegada.
  ///
  /// É o argumento esperado por [confirm]: a confirmação identifica *qual*
  /// checkpoint está sendo confirmado, em vez de simplesmente "avançar".
  /// Sempre a **mesma instância** que veio de `RouteInstructionGenerator`
  /// através de [RecommendedRouteFound] — é isso que [confirm] usa como
  /// credencial.
  RouteCheckpoint? get pendingCheckpoint =>
      hasArrived ? null : checkpoints[confirmedSteps + 1];

  /// Confirma [checkpoint] e avança **exatamente uma** etapa.
  ///
  /// Devolve `null` quando a confirmação não se aplica: já chegou, ou
  /// [checkpoint] não é o [pendingCheckpoint] **desta** sessão.
  ///
  /// ## Por que identidade de instância, e não [RouteCheckpoint.index]
  ///
  /// O índice diz a **posição na rota** — serve para ordem, progressão e
  /// apresentação. Ele **não prova pertencimento a esta sessão**: cada rota
  /// numera seus checkpoints a partir de 0, então o checkpoint de índice 1
  /// de uma rota anterior é estruturalmente idêntico (mesmo índice, mesmo
  /// tipo, às vezes até o mesmo nó) ao pendente de uma rota nova. Autorizar
  /// por índice deixaria um checkpoint da rota A avançar a sessão da rota
  /// B por coincidência.
  ///
  /// A autorização é por identidade de objeto porque a cadeia inteira
  /// preserva as instâncias: o gerador cria os checkpoints uma única vez,
  /// `RecommendedRouteFound` os guarda, a sessão os lê da própria rota e a
  /// UI devolve exatamente o [pendingCheckpoint] que recebeu. Nada os
  /// recria no caminho, então não é preciso inventar id de rota, UUID ou
  /// hash.
  ///
  /// Isso também é o que mantém o toque duplo inofensivo: depois da
  /// primeira confirmação o pendente passa a ser **outra** instância, e a
  /// referência antiga que o botão ainda carrega deixa de autorizar. Sem
  /// debounce por tempo.
  CheckpointSession? confirm(RouteCheckpoint checkpoint) {
    final pending = pendingCheckpoint;
    if (pending == null) return null;
    if (!identical(checkpoint, pending)) return null;
    return CheckpointSession._(route, confirmedSteps + 1);
  }

  /// Volta uma etapa. Devolve `null` se já está na origem — a posição
  /// lógica nunca vai antes dela. Voltando a partir da chegada,
  /// [hasArrived] deixa de valer, porque é derivado de [confirmedSteps].
  CheckpointSession? goBack() {
    if (confirmedSteps == 0) return null;
    return CheckpointSession._(route, confirmedSteps - 1);
  }

  @override
  String toString() =>
      'CheckpointSession(${hasArrived ? "chegou" : "etapa "
                "$currentStepNumber de $totalSteps"}, '
      'posição: ${logicalPosition.node.id})';
}
