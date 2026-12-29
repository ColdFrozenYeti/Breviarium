package com.epavone.breviarium

import android.Manifest
import android.content.pm.PackageManager
import android.os.Debug
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class EngineTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    /** Every office of the sweep reads on Android as it does on Linux. */
    @Test
    fun textIsIdenticalToLinux() {
        val result = Engine.run {
            val start = System.nanoTime()
            Engine.load(context)
            Log.i(TAG, "Data loaded in ${(System.nanoTime() - start) / 1_000_000} ms")
            Comparison.run(context)
        }.get()
        Log.i(
            TAG,
            "${result.compared} offices compared, ${result.differences.size} differ; " +
                "${result.totalMillis / result.compared} ms on average, ${result.slowestMillis} ms at most, " +
                "${Debug.getPss() / 1024} MB",
        )
        assertTrue("Nothing was compared", result.compared > 2000)
        assertEquals("Offices that differ", emptyList<String>(), result.differences)
    }

    /** The app is fully offline (CLAUDE.md): Android itself must refuse it the network. */
    @Test
    fun hasNoInternetPermission() {
        assertEquals(PackageManager.PERMISSION_DENIED, context.checkSelfPermission(Manifest.permission.INTERNET))
    }

    private companion object {
        const val TAG = "BreviariumProof"
    }
}
