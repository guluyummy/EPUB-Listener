package com.epublistener

import android.content.Context
import android.content.res.AssetManager
import java.io.File
import java.io.FileOutputStream

/**
 * Unpacks the bundled offline TTS models (`assets/models/kokoro` and `assets/models/zipvoice`)
 * into the app's private `filesDir/models/` once on first launch so Rust `sherpa-onnx` C-API
 * can read real filesystem paths.
 */
object BundledModelInstaller {
    private const val KOKORO_ASSET_ROOT = "models/kokoro"
    private const val KOKORO_SENTINEL = ".kokoro_v1_1_10voices_ready"

    private const val ZIPVOICE_ASSET_ROOT = "models/zipvoice"
    private const val ZIPVOICE_SENTINEL = ".zipvoice_123m_int8_ready"

    data class InstalledModels(
        val kokoroDir: File,
        val zipvoiceDir: File,
    )

    fun targetDir(context: Context): File = File(context.filesDir, "models/kokoro")

    fun zipvoiceTargetDir(context: Context): File = File(context.filesDir, "models/zipvoice")

    fun isKokoroInstalled(context: Context): Boolean {
        val dir = targetDir(context)
        return File(dir, KOKORO_SENTINEL).exists() &&
            File(dir, "model.int8.onnx").exists() &&
            File(dir, "voices.bin").exists()
    }

    fun isZipVoiceInstalled(context: Context): Boolean {
        val dir = zipvoiceTargetDir(context)
        return File(dir, ZIPVOICE_SENTINEL).exists() &&
            File(dir, "encoder.int8.onnx").exists() &&
            File(dir, "decoder.int8.onnx").exists() &&
            File(dir, "vocos_24khz.onnx").exists()
    }

    fun installAllIfNeeded(
        context: Context,
        onProgress: (done: Int, total: Int) -> Unit = { _, _ -> },
    ): InstalledModels {
        val kokoroDir = targetDir(context)
        val zipvoiceDir = zipvoiceTargetDir(context)
        val needKokoro = !isKokoroInstalled(context)
        val needZipVoice = !isZipVoiceInstalled(context)
        if (!needKokoro && !needZipVoice) {
            return InstalledModels(kokoroDir, zipvoiceDir)
        }

        val assets = context.assets
        val tasks = mutableListOf<Pair<String, File>>()
        if (needKokoro) {
            val files = mutableListOf<String>()
            collectAssetFiles(assets, KOKORO_ASSET_ROOT, files)
            for (rel in files) {
                tasks.add(rel to File(kokoroDir, rel.removePrefix("$KOKORO_ASSET_ROOT/")))
            }
        }
        if (needZipVoice) {
            val files = mutableListOf<String>()
            collectAssetFiles(assets, ZIPVOICE_ASSET_ROOT, files)
            for (rel in files) {
                tasks.add(rel to File(zipvoiceDir, rel.removePrefix("$ZIPVOICE_ASSET_ROOT/")))
            }
        }

        val total = tasks.size.coerceAtLeast(1)
        tasks.forEachIndexed { idx, (assetPath, outFile) ->
            outFile.parentFile?.mkdirs()
            assets.open(assetPath).use { input ->
                FileOutputStream(outFile).use { output ->
                    input.copyTo(output, bufferSize = 64 * 1024)
                }
            }
            onProgress(idx + 1, total)
        }

        if (needKokoro) {
            kokoroDir.mkdirs()
            File(kokoroDir, KOKORO_SENTINEL).writeText("ok")
        }
        if (needZipVoice) {
            zipvoiceDir.mkdirs()
            File(zipvoiceDir, ZIPVOICE_SENTINEL).writeText("ok")
        }
        return InstalledModels(kokoroDir, zipvoiceDir)
    }

    private fun collectAssetFiles(assets: AssetManager, path: String, out: MutableList<String>) {
        val children = assets.list(path) ?: return
        if (children.isEmpty()) {
            out.add(path)
        } else {
            for (child in children) {
                collectAssetFiles(assets, "$path/$child", out)
            }
        }
    }
}
