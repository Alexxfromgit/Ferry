// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
package com.xenvaultinteractive.ferry.mobile

import androidx.activity.BackEventCompat
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import app.tauri.plugin.JSObject

/**
 * Back, while something in Ferry's page is open to go back from (a dialog, an opened ticket,
 * a preview, another tab). The page turns this on and off (`setBackEnabled`); while it's on,
 * the gesture goes to the page as it happens, so what's about to close can follow the finger
 * (Material's predictive back), and Back itself closes it. While it's off, Back is the
 * activity's own (see MainActivity).
 *
 * The callback is registered the first time it's turned on, after MainActivity has added its
 * own, so it comes first while enabled.
 */
internal class BackBridge(
    private val activity: ComponentActivity,
    private val emit: (JSObject) -> Unit,
) {
    private var callback: OnBackPressedCallback? = null

    fun setEnabled(enabled: Boolean) {
        activity.runOnUiThread {
            val existing = callback
            if (existing != null) {
                existing.isEnabled = enabled
            } else if (enabled) {
                callback = object : OnBackPressedCallback(true) {
                    override fun handleOnBackStarted(backEvent: BackEventCompat) = send("started", backEvent)
                    override fun handleOnBackProgressed(backEvent: BackEventCompat) = send("progress", backEvent)
                    override fun handleOnBackCancelled() = send("cancelled", null)
                    override fun handleOnBackPressed() = send("invoked", null)
                }.also { activity.onBackPressedDispatcher.addCallback(activity, it) }
            }
        }
    }

    private fun send(phase: String, event: BackEventCompat?) {
        val edge = if (event?.swipeEdge == BackEventCompat.EDGE_RIGHT) -1 else 1
        emit(
            JSObject()
                .put("type", "back")
                .put("phase", phase)
                .put("progress", (event?.progress ?: 0f).toDouble())
                .put("edge", edge),
        )
    }
}
