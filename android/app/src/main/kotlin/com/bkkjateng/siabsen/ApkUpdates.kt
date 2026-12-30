package com.bkkjateng.siabsen

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import java.io.File
import java.security.MessageDigest

object ApkUpdates {
    private const val DOWNLOAD_NAME = "semar-update.apk"

    @Suppress("DEPRECATION")
    fun clearInstalledDownload(context: Context) {
        val lastUpdate = context.packageManager.getPackageInfo(context.packageName, 0).lastUpdateTime
        val file = File(context.cacheDir, DOWNLOAD_NAME)
        val modified = file.lastModified()
        if (modified > 0 && modified <= lastUpdate) {
            file.delete()
        }
    }

    @Suppress("DEPRECATION")
    private fun flags(): Int = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES

    @Suppress("DEPRECATION")
    private fun build(info: PackageInfo): Long = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo): Set<String> {
        val signatures = if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners else info.signatures
        return signatures.orEmpty().map { signature ->
            MessageDigest.getInstance("SHA-256").digest(signature.toByteArray()).joinToString("") { "%02x".format(it) }
        }.toSet()
    }

    @Suppress("DEPRECATION")
    fun installed(activity: MainActivity): Map<String, Any> {
        clearInstalledDownload(activity)
        val info = activity.packageManager.getPackageInfo(activity.packageName, flags())
        return mapOf("version" to (info.versionName ?: ""), "build" to build(info))
    }

    @Suppress("DEPRECATION")
    fun verify(activity: MainActivity, arguments: Map<*, *>) {
        val file = File(arguments["path"] as String).canonicalFile
        require(file.parentFile == activity.cacheDir.canonicalFile && file.name == DOWNLOAD_NAME)
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { stream ->
            val buffer = ByteArray(65536)
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        val hash = digest.digest().joinToString("") { "%02x".format(it) }
        require(hash == arguments["sha256"] as String) { "Hash APK tidak sesuai." }
        val archive = activity.packageManager.getPackageArchiveInfo(file.path, flags()) ?: error("APK tidak valid.")
        val current = activity.packageManager.getPackageInfo(activity.packageName, flags())
        require(archive.packageName == activity.packageName) { "Identitas aplikasi berbeda." }
        require(build(archive) == (arguments["build"] as Number).toLong() && build(archive) > build(current)) { "Nomor build tidak sesuai." }
        require(archive.versionName == arguments["version"] as String) { "Versi APK tidak sesuai." }
        val trusted = signers(current)
        require(trusted.isNotEmpty() && trusted == signers(archive)) { "Tanda tangan APK berbeda." }
    }
}
