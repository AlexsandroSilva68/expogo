package com.expogo.expogo

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Nome do canal usado pelo lado Dart (ver
 * lib/data/sensors/native_orientation_source.dart) para assinar o rumo
 * relativo derivado do sensor TYPE_GAME_ROTATION_VECTOR.
 */
private const val ORIENTATION_CHANNEL = "expogo/orientation_sensor"

/**
 * Canal do relatório Excel (F5.5, "Abrir"), usado por
 * lib/data/reports/fair_report_export.dart.
 */
private const val REPORT_FILES_CHANNEL = "expogo/report_files"

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, ORIENTATION_CHANNEL)
            .setStreamHandler(OrientationStreamHandler(applicationContext))

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, REPORT_FILES_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "open") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                val mimeType = call.argument<String>("mimeType")
                if (path == null || mimeType == null) {
                    result.error("BAD_ARGS", "path e mimeType são obrigatórios.", null)
                    return@setMethodCallHandler
                }
                try {
                    result.success(openReport(File(path), mimeType))
                } catch (e: Exception) {
                    // Arquivo fora de cache/relatorios/ (o FileProvider
                    // recusa), arquivo ausente ou recusa do sistema.
                    result.error("OPEN_FAILED", e.message, null)
                }
            }
    }

    /**
     * Pede ao Android que abra o relatório num aplicativo externo
     * compatível (ACTION_VIEW), com URI content:// do [ReportFileProvider]
     * e permissão **temporária** de leitura — nunca um caminho file://.
     *
     * Devolve "requested" quando o sistema entregou o pedido a um
     * aplicativo (não garante que ele exibiu o arquivo) e "no_app" quando
     * nenhum aplicativo abre o tipo. startActivity não depende da
     * visibilidade de pacotes do Android 11+, então não há <queries>.
     */
    private fun openReport(file: File, mimeType: String): String {
        check(file.isFile) { "Arquivo do relatório não encontrado." }
        val uri = FileProvider.getUriForFile(this, "$packageName.relatorios", file)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mimeType)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return try {
            startActivity(intent)
            "requested"
        } catch (e: ActivityNotFoundException) {
            "no_app"
        }
    }
}

/**
 * FileProvider próprio do relatório. Subclasse para não colidir, no
 * manifesto final, com o provider do share_plus (que também é um
 * FileProvider).
 */
class ReportFileProvider : FileProvider()

/**
 * Lê o sensor `TYPE_GAME_ROTATION_VECTOR` do Android — rotation vector
 * fundido por giroscópio, sem referência geomagnética/bússola (CLAUDE.md
 * seção 5, RN13). O pacote `sensors_plus` não expõe esse sensor (só
 * acelerômetro, giroscópio, magnetômetro, acelerômetro sem gravidade e
 * barômetro — verificado no código-fonte do pacote antes de escrever esta
 * classe; ver docs/log_desenvolvimento.md, Módulo 4), daí este Platform
 * Channel nativo.
 *
 * Conversão do rotation vector (quaternion) para um ângulo de rumo
 * horizontal utilizável, considerando a postura real de uso do ExpoGo
 * (aparelho na vertical, câmera traseira apontando na direção do
 * deslocamento — RN19/CLAUDE.md seção 12.1):
 *
 * `SensorManager.getRotationMatrixFromVector` converte o rotation vector
 * em uma matriz de rotação R (3x3, "row-major", 9 valores) que mapeia
 * coordenadas do aparelho para coordenadas de um referencial "mundo"
 * (arbitrário e consistente para TYPE_GAME_ROTATION_VECTOR, já que não há
 * bússola — não representa norte magnético, e não precisa representar,
 * pois a calibração explícita do RF11 é quem dá significado à referência
 * usada pelo app).
 *
 * A 3ª coluna de R (índices 2, 5 e 8 do array "row-major") é a
 * representação, no referencial do mundo, do eixo Z do aparelho. Pela
 * definição padrão de eixos de sensores do Android, o eixo Z do aparelho
 * aponta para fora da tela, em direção a quem segura o aparelho. Na
 * postura de uso do ExpoGo — aparelho na vertical, tela voltada para o
 * usuário, câmera traseira voltada para a direção do deslocamento — a
 * direção do deslocamento é justamente o eixo **-Z** do aparelho (o
 * oposto do eixo Z), não o eixo Y (topo do aparelho) que
 * `SensorManager.getOrientation()` usa por padrão. Usar `getOrientation`
 * sem correção assume o aparelho deitado (tela para cima) e fica instável
 * perto de 90° de inclinação — exatamente a inclinação da postura vertical
 * de uso do ExpoGo (o próprio Android tem esse problema documentado para
 * apps de câmera/bússola). Por isso este código calcula o rumo
 * diretamente a partir da coluna da matriz, em vez de usar
 * `getOrientation`/`remapCoordinateSystem`.
 *
 * `headingDegrees = atan2(-R[2], -R[5])`, normalizado para [0°, 360°),
 * usando a convenção de bússola (0° = referência "norte" do sensor, valor
 * crescendo no sentido horário). Essa fórmula foi verificada manualmente
 * com dois casos de referência antes de ser usada aqui (aparelho "olhando"
 * para a referência do sensor → 0°; aparelho girado 90° para a direita a
 * partir dela → 90°) — ver docs/log_desenvolvimento.md, Módulo 4, para o
 * detalhamento da derivação.
 *
 * Esse ângulo já é relativo ao próprio sensor (não ao norte magnético,
 * conforme RN13); a calibração explícita do usuário (RF11), feita na
 * camada de domínio (`lib/domain/sensors/orientation_calibration.dart`),
 * é quem estabelece a referência zero que importa para a navegação.
 */
private class OrientationStreamHandler(
    private val context: Context,
) : EventChannel.StreamHandler, SensorEventListener {
    private val sensorManager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val rotationSensor: Sensor? =
        sensorManager.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
    private var eventSink: EventChannel.EventSink? = null
    private val rotationMatrix = FloatArray(9)

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        eventSink = sink
        val sensor = rotationSensor
        if (sensor == null) {
            sink.error(
                "SENSOR_UNAVAILABLE",
                "Sensor de rotação (TYPE_GAME_ROTATION_VECTOR) não está " +
                    "disponível neste aparelho.",
                null,
            )
            return
        }
        sensorManager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_GAME)
    }

    override fun onCancel(arguments: Any?) {
        sensorManager.unregisterListener(this)
        eventSink = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        // getRotationMatrixFromVector aceita tanto o rotation vector com 3
        // quanto com 4+ componentes (x, y, z[, w][, estimativa de precisão]).
        SensorManager.getRotationMatrixFromVector(rotationMatrix, event.values)

        val forwardWorldX = -rotationMatrix[2]
        val forwardWorldY = -rotationMatrix[5]

        var headingDegrees = Math.toDegrees(
            Math.atan2(forwardWorldX.toDouble(), forwardWorldY.toDouble()),
        )
        if (headingDegrees < 0) headingDegrees += 360.0

        eventSink?.success(headingDegrees)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
}
