package com.epavone.breviarium

import android.app.Activity
import android.os.Build
import android.os.Bundle
import android.os.Debug
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.time.LocalDate

/**
 * Milestone 1's bare test app: loads the engine, times it, and compares its text with
 * Linux's at the tap of a button. Not the design of anything.
 */
class ProofActivity : Activity() {
    private lateinit var report: TextView
    private lateinit var compare: Button

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        report = TextView(this).apply {
            textSize = 16f
            setTextIsSelectable(true)
        }
        compare = Button(this).apply {
            text = "Compare the text"
            isEnabled = false
            setOnClickListener { compareText() }
        }
        val padding = (20 * resources.displayMetrics.density).toInt()
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(padding, padding, padding, padding)
            addView(compare)
            addView(report)
        }
        setContentView(ScrollView(this).apply {
            fitsSystemWindows = true
            addView(column)
        })
        measure()
    }

    private fun measure() {
        report.text = "Loading…"
        background {
            val today = LocalDate.now()
            val loading = millis { Engine.load(applicationContext) }
            val hours = (0 until HOURS).map { hour ->
                millis { checkNotNull(Engine.hourText(today.year, today.monthValue, today.dayOfMonth, hour)) }
            }
            val vespers = Engine.hourText(today.year, today.monthValue, today.dayOfMonth, VESPERS)
            val text = """
                ${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE}, ${Build.SUPPORTED_ABIS.first()}
                Data loaded in $loading ms
                Today's eight hours: ${hours.joinToString(", ")} ms
                Memory: ${Debug.getPss() / 1024} MB
            """.trimIndent()
            runOnUiThread {
                report.text = "$text\n\n$vespers"
                compare.isEnabled = true
            }
        }
    }

    private fun compareText() {
        compare.isEnabled = false
        background {
            val result = Comparison.run(applicationContext) { done, total ->
                runOnUiThread { report.text = "Comparing: $done of $total" }
            }
            val verdict = if (result.differences.isEmpty()) {
                "All ${result.compared} offices are identical to the Linux text."
            } else {
                "${result.differences.size} of ${result.compared} offices differ:\n" + result.differences.take(20).joinToString("\n")
            }
            val text = "$verdict\n\n${result.totalMillis / 1000} s in all, " +
                "${result.totalMillis / result.compared} ms on average, ${result.slowestMillis} ms at most\n" +
                "Memory: ${Debug.getPss() / 1024} MB"
            runOnUiThread {
                report.text = text
                compare.isEnabled = true
            }
        }
    }

    /** Runs [task] on the engine's thread; a failure is shown rather than lost. */
    private fun background(task: () -> Unit) {
        Engine.run {
            try {
                task()
            } catch (failure: Exception) {
                runOnUiThread { report.text = "Failed: $failure" }
            }
        }
    }

    private inline fun millis(task: () -> Unit): Long {
        val start = System.nanoTime()
        task()
        return (System.nanoTime() - start) / 1_000_000
    }

    private companion object {
        const val HOURS = 8
        const val VESPERS = 6
    }
}
