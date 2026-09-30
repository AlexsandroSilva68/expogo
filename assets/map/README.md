# assets/map — planta do mapa (asset local)

O mapa do ExpoGo (M3) desenha a base espacial sobre a planta oficial da
ABCasa. **A planta não é versionada**: ainda não há autorização para
redistribuí-la no repositório.

Para usar a planta real no desenvolvimento, copie-a para esta pasta com o
nome exato:

    assets/map/planta_abcasa_2026.png

(a partir da referência local `assets/reference/PLANTA-ABCASA-2026.png`,
2918 × 3040 px). O `.gitignore` impede que a cópia entre no git.

Sem o arquivo, o app compila normalmente e o mapa mostra só o traçado de
corredores da base, identificado como diagnóstico — nunca uma planta falsa.
