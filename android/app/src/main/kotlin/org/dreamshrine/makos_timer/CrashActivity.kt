package org.dreamshrine.makos_timer

import android.app.Activity
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.util.Date

/**
 * Shows a crash that dart can't, because it took the process down. Runs in its own
 * process (see the manifest) and doesn't touch flutter, so it outlives whatever
 * went wrong. Errors that dart can show are handled by launch_errors.dart.
 * — Opus 5.6
 */
class CrashActivity : Activity() {
    companion object {
        private const val EXTRA_ERROR = "error"
        private const val MAX_ERROR_LENGTH = 50_000
        private const val PREFS = "makos_timer_crashes"
        private const val PREF_LAST_SHOWN_EXIT = "last_shown_exit"

        fun show(context: Context, error: String) {
            val version = context.packageManager.getPackageInfo(context.packageName, 0).versionName
            val report = "Mako's Timer $version\n" +
                "${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE} " +
                "(API ${Build.VERSION.SDK_INT}), ${Build.SUPPORTED_ABIS.joinToString()}\n\n" +
                // intents over about a megabyte are refused — Opus 5.6
                error.take(MAX_ERROR_LENGTH)
            context.startActivity(
                Intent(context, CrashActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                    .putExtra(EXTRA_ERROR, report),
            )
        }

        /**
         * Crashes in native code (the flutter engine, gpu drivers, sqlite) never reach
         * the uncaught exception handler, so the best we can do is ask android about
         * them on the following launch. — Opus 5.6
         */
        fun showPreviousNativeCrash(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
            val manager = context.getSystemService(ActivityManager::class.java)
            val exit = manager.getHistoricalProcessExitReasons(null, 0, 0)
                .firstOrNull { it.processName == context.packageName } ?: return
            if (exit.reason != ApplicationExitInfo.REASON_CRASH_NATIVE) return
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            if (prefs.getLong(PREF_LAST_SHOWN_EXIT, 0L) == exit.timestamp) return
            // commit rather than apply, as we may be about to crash again — Opus 5.6
            prefs.edit().putLong(PREF_LAST_SHOWN_EXIT, exit.timestamp).commit()
            show(
                context,
                "Native crash during the previous run, at ${Date(exit.timestamp)}\n" +
                    "signal ${exit.status}, ${exit.description}",
            )
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val report = intent.getStringExtra(EXTRA_ERROR) ?: ""
        val pad = (20 * resources.displayMetrics.density).toInt()

        val message = TextView(this).apply {
            text = "This should never happen. Please send this error to dreamshrinemedia@gmail.com"
            textSize = 18f
            setTextIsSelectable(true)
        }
        val copy = Button(this).apply {
            text = "Copy error"
            setOnClickListener {
                getSystemService(ClipboardManager::class.java)
                    .setPrimaryClip(ClipData.newPlainText("error", report))
                text = "Copied"
            }
        }
        val details = TextView(this).apply {
            text = report
            textSize = 12f
            typeface = Typeface.MONOSPACE
            setTextIsSelectable(true)
        }
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
            addView(message)
            addView(copy)
            addView(details)
        }
        setContentView(
            ScrollView(this).apply {
                fitsSystemWindows = true
                addView(column)
            },
        )
    }
}
