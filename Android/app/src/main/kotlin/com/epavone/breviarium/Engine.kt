package com.epavone.breviarium

import android.content.Context
import android.content.res.AssetManager
import java.util.concurrent.Callable
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.Future

/**
 * The Swift engine (Packages/BreviariumAndroid). Its functions are not thread-safe, so
 * everything goes through [run], one thread with the stack the engine has on other systems.
 */
object Engine {
    private const val STACK_BYTES = 8L * 1024 * 1024

    private val thread: ExecutorService = Executors.newSingleThreadExecutor { task ->
        Thread(null, task, "engine", STACK_BYTES)
    }

    init {
        System.loadLibrary("BreviariumEngine")
    }

    private external fun load(assets: AssetManager, name: String): ByteArray?
    private external fun hour(year: Int, month: Int, day: Int, hour: Int): ByteArray?
    private external fun sweepLine(index: Int): ByteArray?

    external fun sweepCount(): Int

    fun <T> run(task: Callable<T>): Future<T> = thread.submit(task)

    /** Loads the data file the app carries. */
    fun load(context: Context) {
        load(context.assets, "breviarium-data.json")?.let { error("The engine could not read its data: ${it.decodeToString()}") }
    }

    /** An hour of the 1962 Roman office as plain lines; [hour] counts from Matins. */
    fun hourText(year: Int, month: Int, day: Int, hour: Int): String? = hour(year, month, day, hour)?.decodeToString()

    /** One line of the comparison with Linux. */
    fun comparisonLine(index: Int): String = checkNotNull(sweepLine(index)) { "No office $index" }.decodeToString()
}
