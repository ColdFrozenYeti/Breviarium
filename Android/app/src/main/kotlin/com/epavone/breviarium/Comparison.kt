package com.epavone.breviarium

import android.content.Context

/** Compares this device's text with the result Linux gave for the same offices. */
object Comparison {
    class Result(val compared: Int, val differences: List<String>, val slowestMillis: Long, val totalMillis: Long)

    /** Call from [Engine.run], after [Engine.load]. */
    fun run(context: Context, progress: (done: Int, total: Int) -> Unit = { _, _ -> }): Result {
        val expected = context.assets.open("expected-sweep.txt").bufferedReader().use { it.readLines() }
        val count = Engine.sweepCount()
        check(expected.size == count) { "Linux compared ${expected.size} offices, this app has $count" }
        val differences = mutableListOf<String>()
        var slowest = 0L
        val start = System.nanoTime()
        for (index in 0 until count) {
            val before = System.nanoTime()
            val line = Engine.comparisonLine(index)
            slowest = maxOf(slowest, System.nanoTime() - before)
            if (line != expected[index]) differences += "$index: expected ${expected[index]}, got $line"
            if (index % 20 == 0) progress(index, count)
        }
        return Result(count, differences, slowest / 1_000_000, (System.nanoTime() - start) / 1_000_000)
    }
}
