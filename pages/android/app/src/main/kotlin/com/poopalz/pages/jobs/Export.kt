package com.poopalz.pages

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.format.DateFormat
import androidx.core.content.FileProvider
import bot.ouro.ui.app.OuroAppJobScope
import bot.ouro.ui.app.OuroJobFailed
import bot.ouro.ui.app.OuroJobFailure
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.util.Date
import java.util.TimeZone
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Makes the files the Export page asks for, and hands them to Android's share sheet. What it can ask, and what comes back, is at
 * the top of `Export.swift`.
 */
object Export : PageJob {
    override suspend fun OuroAppJobScope.answer(context: Context, input: Any?): Any? {
        val asked = input as? Map<*, *> ?: throw OuroJobFailed(OuroJobFailure.Unsupported)
        return when (asked["do"]) {
            "times" -> times(context, numbers(asked["at"]))
            "csv" -> share(context, asked, "text/csv") { it.write("${asked["text"]}".encodeToByteArray()) }
            "pdf" -> share(context, asked, "application/pdf") { pdf(asked, it) }
            "forget" -> withContext(Dispatchers.IO) {
                forget(context)
                null
            }
            else -> throw OuroJobFailed(OuroJobFailure.Unsupported)
        }
    }

    // Not as the process starts, because one may start only to let another app read the file.
    override fun opened(context: Context) = forget(context)

    private fun times(context: Context, all: List<Double>): Map<String, Any> {
        val (day, time) = DateFormat.getMediumDateFormat(context) to DateFormat.getTimeFormat(context)
        val dates = all.map { Date(it.toLong()) }
        return mapOf("minutes" to dates.map { TimeZone.getDefault().getOffset(it.time) / 60_000 }, "words" to dates.map { "${day.format(it)}, ${time.format(it)}" })
    }

    private fun pdf(asked: Map<*, *>, out: OutputStream) {
        val document = PdfDocument()
        try {
            (asked["pages"] as? List<*>).orEmpty().forEachIndexed { index, lines ->
                val page = document.startPage(PdfDocument.PageInfo.Builder(number(asked["width"]).toInt(), number(asked["height"]).toInt(), index + 1).create())
                (lines as? List<*>).orEmpty().forEach { line ->
                    if (line !is Map<*, *>) return@forEach
                    val (text, room) = "${line["text"]}" to number(line["width"])
                    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        color = Color.parseColor("${line["color"]}")
                        textSize = number(line["size"]).toFloat()
                        typeface = if (line["bold"] == true) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
                    }
                    val wide = paint.measureText(text)
                    if (wide > room) paint.textScaleX = (room / wide).toFloat()
                    page.canvas.drawText(text, number(line["x"]).toFloat(), number(line["y"]).toFloat(), paint)
                }
                document.finishPage(page)
            }
            document.writeTo(out)
        } finally {
            document.close()
        }
    }

    private suspend fun share(context: Context, asked: Map<*, *>, type: String, write: (OutputStream) -> Unit): Any? {
        val file = withContext(Dispatchers.IO) {
            forget(context)
            try {
                File(folder(context).apply { mkdirs() }, "${asked["name"]}").also { it.outputStream().use(write) }
            } catch (problem: IOException) {
                forget(context)
                throw OuroJobFailed(OuroJobFailure.Refused, problem)
            }
        }
        val link = FileProvider.getUriForFile(context, "${context.packageName}.shared", file)
        val send = Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM, link).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        // The share sheet may read only what the clip names, and shows its name.
        send.clipData = ClipData.newRawUri(file.name, link)
        // Without this, a phone with only one app that takes the file opens it there at once, and nobody chose that.
        val choose = Intent.createChooser(send, null).putExtra(Intent.EXTRA_AUTO_LAUNCH_SINGLE_CHOICE, false).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        withContext(Dispatchers.Main) { context.startActivity(choose) }
        return null
    }

    private fun folder(context: Context) = File(context.cacheDir, "export")

    /** Deletes the last export, which holds the whole log. */
    private fun forget(context: Context) {
        folder(context).deleteRecursively()
    }

    private fun number(value: Any?) = (value as? Number)?.toDouble() ?: 0.0
    private fun numbers(value: Any?) = (value as? List<*>).orEmpty().map(::number)
}
