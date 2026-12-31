package com.epublistener

import android.content.Context
import android.content.res.AssetManager
import java.io.File
import java.io.FileOutputStream

/**
 * Unpacks the bundled trimmed Kokoro-82M INT8 multi-lang v1.1 model
 * (`assets/models/kokoro`) into the app's private `filesDir/models/kokoro`
 * once on first launch so Rust `sherpa-onnx` C-API can read real filesystem paths.
 */
object BundledModelInstaller {
    private const val ASSET_ROOT = "models/kokoro"
    private const val SENTINEL_NAME = ".kokoro_v1_1_10voices_ready"

    fun targetDir(context: Context): File = File(context.filesDir, "models/kokoro")

    fun isInstalled(context: Context): Boolean {
        val dir = targetDir(context)
        return File(dir, SENTINEL_NAME).exists() &&
            File(dir, "model.int8.onnx").exists() &&
            File(dir, "voices.bin").exists()
    }

    fun installIfNeeded(
        context: Context,
        onProgress: (done: Int, total: Int) -> Unit = { _, _ -> },
    ): File {
        val destRoot = targetDir(context)
        if (isInstalled(context)) return destRoot

        val assets = context.assets
        val files = mutableListOf<String>()
        collectAssetFiles(assets, ASSET_ROOT, files)

        val total = files.size.coerceAtLeast(1)
        files.forEachIndexed { idx, relPath ->
            val relativeSub = relPath.removePrefix("$ASSET_ROOT/")
            val outFile = File(destRoot, relativeSub)
            outFile.parentFile?.mkdirs()
            assets.open(relPath).use { input ->
                FileOutputStream(outFile).use { output ->
                    input.copyTo(output, bufferSize = 64 * 1024)
                }
            }
            onProgress(idx + 1, total)
        }

        File(destRoot, SENTINEL_NAME).writeText("ok")
        return destRoot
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
