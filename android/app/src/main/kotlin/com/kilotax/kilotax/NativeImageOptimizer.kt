package com.kiloclaim.kiloclaim

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.Build
import java.io.File
import java.io.FileOutputStream
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Native Android off-thread receipt image optimizer.
 * Decodes with sub-sampling, applies EXIF orientation, clamps to maxDimension,
 * and encodes lossy WebP with EXIF metadata stripped.
 */
object NativeImageOptimizer {
    fun compressToWebp(
        sourcePath: String,
        targetPath: String,
        maxDimension: Int,
        quality: Int
    ): String? {
        val sourceFile = File(sourcePath)
        if (!sourceFile.exists()) return null

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(sourcePath, bounds)
        val srcWidth = bounds.outWidth
        val srcHeight = bounds.outHeight
        if (srcWidth <= 0 || srcHeight <= 0) return null

        val safeMax = max(1, maxDimension)
        var inSampleSize = 1
        while ((srcWidth / (inSampleSize * 2)) >= safeMax ||
            (srcHeight / (inSampleSize * 2)) >= safeMax
        ) {
            inSampleSize *= 2
        }

        val decodeOpts = BitmapFactory.Options().apply {
            this.inSampleSize = inSampleSize
        }
        val decoded = BitmapFactory.decodeFile(sourcePath, decodeOpts) ?: return null

        val oriented = applyExifOrientation(decoded, sourcePath)
        if (oriented !== decoded) {
            decoded.recycle()
        }

        val finalBitmap = scaleDownIfNeeded(oriented, safeMax)
        if (finalBitmap !== oriented) {
            oriented.recycle()
        }

        return try {
            val targetFile = File(targetPath)
            targetFile.parentFile?.mkdirs()
            val format = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                Bitmap.CompressFormat.WEBP_LOSSY
            } else {
                @Suppress("DEPRECATION")
                Bitmap.CompressFormat.WEBP
            }
            val safeQuality = quality.coerceIn(1, 100)
            FileOutputStream(targetFile).use { out ->
                val ok = finalBitmap.compress(format, safeQuality, out)
                if (!ok) return null
                out.flush()
            }
            targetFile.absolutePath
        } finally {
            finalBitmap.recycle()
        }
    }

    private fun applyExifOrientation(bitmap: Bitmap, sourcePath: String): Bitmap {
        val orientation = try {
            ExifInterface(sourcePath).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL
            )
        } catch (_: Exception) {
            ExifInterface.ORIENTATION_NORMAL
        }

        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                matrix.postRotate(90f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                matrix.postRotate(270f)
                matrix.postScale(-1f, 1f)
            }
            else -> return bitmap
        }

        return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
    }

    private fun scaleDownIfNeeded(bitmap: Bitmap, maxDimension: Int): Bitmap {
        val longest = max(bitmap.width, bitmap.height)
        if (longest <= maxDimension) return bitmap
        val scale = maxDimension.toFloat() / longest.toFloat()
        val targetW = max(1, (bitmap.width * scale).roundToInt())
        val targetH = max(1, (bitmap.height * scale).roundToInt())
        return Bitmap.createScaledBitmap(bitmap, targetW, targetH, true)
    }
}
