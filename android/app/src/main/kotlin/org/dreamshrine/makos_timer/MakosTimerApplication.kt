package org.dreamshrine.makos_timer

import android.app.Application
import android.content.Context
import java.io.File

class MakosTimerApplication : Application() {
    // Not onCreate, because plugins' ContentProviders are created before that and
    // can crash too. — Opus 5.6
    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
        val processName = File("/proc/self/cmdline").readText().substringBefore('\u0000')
        // a crash in the reporter must not launch another reporter — Opus 5.6
        if (processName.endsWith(":crash")) return

        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                CrashActivity.show(this, error.stackTraceToString())
            } catch (_: Throwable) {
            }
            // still lets android log it, report it to the play console, and kill us — Opus 5.6
            previous?.uncaughtException(thread, error)
        }
    }
}
