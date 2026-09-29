import 'package:flutter/material.dart';

import '../app_constants.dart';
import 'expogo_colors.dart';
import 'expogo_dimensions.dart';

/// Marca do ExpoGo: "Expo" + "Go", com o "Go" diferenciado em cor/peso.
///
/// Construída só com texto e um ícone do Material — sem asset gráfico,
/// sem SVG e sem dependência nova. É a primeira identidade do produto,
/// deliberadamente simples de manter.
///
/// Usada no cabeçalho da Home e na tela de carregamento do boot.
class ExpoGoWordmark extends StatelessWidget {
  /// Tamanho da fonte da marca. O ícone e o espaçamento acompanham.
  final double fontSize;

  /// `true` quando a marca fica sobre fundo escuro (navy): "Expo" passa a
  /// branco em vez de azul-marinho.
  final bool onDark;

  /// Mostra o símbolo de navegação ao lado da marca.
  final bool showSymbol;

  const ExpoGoWordmark({
    super.key,
    this.fontSize = 28,
    this.onDark = false,
    this.showSymbol = true,
  });

  @override
  Widget build(BuildContext context) {
    final expoColor = onDark ? Colors.white : ExpoGoColors.navy;
    final goColor = onDark ? ExpoGoColors.primarySoft : ExpoGoColors.primary;

    // A marca é um elemento gráfico: em tela estreita, ou com a fonte do
    // sistema bem ampliada, ela reduz para caber em vez de estourar a
    // linha. O texto de conteúdo continua escalando normalmente.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showSymbol) ...[
            Icon(
              // Navegação é o núcleo do produto; o símbolo diz isso sem
              // prometer mapa nem localização automática.
              Icons.near_me_rounded,
              size: fontSize * 0.95,
              color: goColor,
            ),
            SizedBox(width: fontSize * 0.28),
          ],
          // `RichText` via Text.rich mantém a marca como uma única palavra
          // para leitores de tela: "ExpoGo".
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'Expo',
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w600,
                    color: expoColor,
                    letterSpacing: -0.5,
                  ),
                ),
                TextSpan(
                  text: 'Go',
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w800,
                    color: goColor,
                    letterSpacing: -0.5,
                  ),
                ),
              ],
            ),
            semanticsLabel: AppConstants.appName,
          ),
        ],
      ),
    );
  }
}

/// Marca com a assinatura do produto embaixo.
class ExpoGoWordmarkWithTagline extends StatelessWidget {
  final bool onDark;
  final double fontSize;

  const ExpoGoWordmarkWithTagline({
    super.key,
    this.onDark = false,
    this.fontSize = 28,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExpoGoWordmark(fontSize: fontSize, onDark: onDark),
        const SizedBox(height: ExpoGoSpacing.xs),
        Text(
          AppConstants.tagline,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: onDark ? Colors.white70 : ExpoGoColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
