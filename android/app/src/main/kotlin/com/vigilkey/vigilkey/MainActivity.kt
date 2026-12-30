// ============================================================================
// Archivo: android/app/src/main/kotlin/com/vigilkey/vigilkey/MainActivity.kt
// Propósito: Actividad principal Android de VigilKey endurecida mediante
// `WindowManager.LayoutParams.FLAG_SECURE` para impedir capturas de pantalla,
// grabación de pantalla y vistas previas en el selector de apps recientes.
// ============================================================================

package com.vigilkey.vigilkey

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity

/// Actividad raíz de VigilKey en Android con protección visual obligatoria.
class MainActivity : FlutterActivity() {
    /// Aplica `FLAG_SECURE` al crear la ventana principal para proteger códigos 2FA.
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableSecureWindowFlag()
    }

    /// Reafirma `FLAG_SECURE` al reanudar la actividad ante cambios de ventana o pantalla dividida.
    override fun onResume() {
        super.onResume()
        enableSecureWindowFlag()
    }

    /// Activa el indicador nativo `FLAG_SECURE` sobre la ventana actual de Android.
    private fun enableSecureWindowFlag() {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }
}
