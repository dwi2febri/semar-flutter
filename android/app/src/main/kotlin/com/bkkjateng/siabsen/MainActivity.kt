package com.bkkjateng.siabsen

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import com.google.firebase.messaging.FirebaseMessaging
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
    private var pushChannel: MethodChannel? = null
    private var permissionResult: MethodChannel.Result? = null
    private var pendingAuthentication: CancellationSignal? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pushChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.bkkjateng.siabsen/push").also { channel ->
            SemarMessagingService.onTokenRefresh = { channel.invokeMethod("tokenRefresh", null) }
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSignedIn" -> {
                        SemarMessagingService.setSignedIn(this, call.arguments == true)
                        result.success(null)
                    }
                    "requestPermission" -> {
                        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            val prefs = getSharedPreferences("semar_push", MODE_PRIVATE)
                            if (permissionResult != null || prefs.getBoolean("permission_requested", false)) result.success(false) else {
                                prefs.edit().putBoolean("permission_requested", true).apply()
                                permissionResult = result
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7104)
                            }
                        } else result.success(true)
                    }
                    "getToken" -> FirebaseMessaging.getInstance().token.addOnCompleteListener { task ->
                        if (task.isSuccessful) result.success(task.result)
                        else result.error("FCM_UNAVAILABLE", "Layanan notifikasi belum tersedia.", null)
                    }
                    "takeInitialNotification" -> result.success(takePushId(intent))
                    else -> result.notImplemented()
                }
            }
        }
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

    private fun takePushId(source: Intent?): String? {
        val id = source?.getStringExtra(SemarMessagingService.EXTRA_ID)
            ?: source?.getStringExtra("notification_id")
        source?.removeExtra(SemarMessagingService.EXTRA_ID)
        source?.removeExtra("notification_id")
        return id?.takeIf { it.matches(Regex("[1-9][0-9]{0,18}")) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        takePushId(intent)?.let { pushChannel?.invokeMethod("notificationOpened", it) }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 7104) {
            permissionResult?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            permissionResult = null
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
        SemarMessagingService.onTokenRefresh = null
        pushChannel?.setMethodCallHandler(null)
        permissionResult?.success(false)
        permissionResult = null
        pendingAuthentication?.cancel()
        super.onDestroy()
    }
}
