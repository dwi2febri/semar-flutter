package com.bkkjateng.siabsen

import android.app.AlertDialog
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.hardware.fingerprint.FingerprintManager
import android.os.Build
import android.os.CancellationSignal
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingAuthentication: CancellationSignal? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.bkkjateng.siabsen/updates").setMethodCallHandler { call, result ->
            when (call.method) {
                "installed" -> result.success(ApkUpdates.installed(this))
                "verify" -> Thread {
                    try {
                        ApkUpdates.verify(this, call.arguments as Map<*, *>)
                        runOnUiThread { result.success(null) }
                    } catch (_: Exception) {
                        runOnUiThread { result.error("INVALID_APK", "APK tidak lolos verifikasi versi atau tanda tangan.", null) }
                    }
                }.start()
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.bkkjateng.siabsen/launcher-icon",
        ).setMethodCallHandler { call, result ->
            if (call.method != "setIcon") {
                result.notImplemented()
            } else {
                try {
                    LauncherIcon.apply(this, (call.arguments as? String).orEmpty())
                    result.success(null)
                } catch (_: RuntimeException) {
                    result.error("LAUNCHER_ICON_UNAVAILABLE", "Ikon SEMAR belum dapat diperbarui.", null)
                }
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.bkkjateng.siabsen/biometrics",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> result.success(biometricsAvailable())
                "authenticate" -> authenticate(result)
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun biometricsAvailable(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            return getSystemService(BiometricManager::class.java)
                ?.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG) ==
                BiometricManager.BIOMETRIC_SUCCESS
        }
        return getSystemService(FingerprintManager::class.java)?.let {
            it.isHardwareDetected && it.hasEnrolledFingerprints()
        } == true
    }

    private fun authenticate(result: MethodChannel.Result) {
        if (pendingAuthentication != null || !biometricsAvailable()) {
            result.success(false)
            return
        }

        val cancellation = CancellationSignal()
        pendingAuthentication = cancellation
        fun finish(verified: Boolean) {
            if (pendingAuthentication !== cancellation) return
            pendingAuthentication = null
            result.success(verified)
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                BiometricPrompt.Builder(this)
                    .setTitle("Verifikasi SEMAR")
                    .setSubtitle("Gunakan biometrik perangkat")
                    .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
                    .setNegativeButton("Batal", mainExecutor) { _, _ -> finish(false) }
                    .build()
                    .authenticate(cancellation, mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(auth: BiometricPrompt.AuthenticationResult) {
                            finish(true)
                        }

                        override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                            finish(false)
                        }
                    })
            } else {
                authenticateFingerprint(cancellation, ::finish)
            }
        } catch (_: IllegalStateException) {
            finish(false)
        } catch (_: SecurityException) {
            finish(false)
        }
    }

    @Suppress("DEPRECATION")
    private fun authenticateFingerprint(cancellation: CancellationSignal, finish: (Boolean) -> Unit) {
        val manager = getSystemService(FingerprintManager::class.java)
        if (manager == null) {
            finish(false)
            return
        }

        val dialog = AlertDialog.Builder(this)
            .setTitle("Verifikasi SEMAR")
            .setMessage("Sentuh sensor sidik jari.")
            .setNegativeButton("Batal") { _, _ -> finish(false) }
            .create()
        dialog.setOnDismissListener {
            cancellation.cancel()
            finish(false)
        }
        dialog.show()
        manager.authenticate(null, cancellation, 0, object : FingerprintManager.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(auth: FingerprintManager.AuthenticationResult) {
                finish(true)
                dialog.dismiss()
            }

            override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                finish(false)
                dialog.dismiss()
            }

            override fun onAuthenticationFailed() {
                dialog.setMessage("Sidik jari belum dikenali. Silakan coba lagi.")
            }
        }, null)
    }

    override fun onDestroy() {
        pendingAuthentication?.cancel()
        super.onDestroy()
    }
}
