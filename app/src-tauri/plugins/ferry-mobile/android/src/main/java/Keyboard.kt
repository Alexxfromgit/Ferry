// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
package com.xenvaultinteractive.ferry.mobile

/**
 * Whether the on-screen keyboard takes the bottom of Ferry's window. The app's MainActivity
 * lifts the page above the keyboard from the window insets, and reports it here as it does;
 * the plugin passes each change on to the page, which puts its navigation bar and floating
 * button away meanwhile. The page can't tell that itself: its window gets shorter in the same
 * way when split screen makes it shorter.
 */
object Keyboard {
    /** Set by the plugin: receives each change. */
    @Volatile
    internal var onChange: ((Boolean) -> Unit)? = null

    @Volatile
    var shown = false
        private set

    /** Called on the main thread with each new set of window insets. */
    fun update(shown: Boolean) {
        if (this.shown == shown) return
        this.shown = shown
        onChange?.invoke(shown)
    }
}
