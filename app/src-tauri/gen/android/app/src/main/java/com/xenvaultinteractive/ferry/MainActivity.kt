// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
package com.xenvaultinteractive.ferry

import android.graphics.Color
import android.os.Bundle
import android.view.View
import androidx.activity.OnBackPressedCallback
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.core.graphics.Insets
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.updatePadding
import com.xenvaultinteractive.ferry.mobile.Keyboard

/** How much of the window the keyboard takes before the page counts it as up. */
private const val KEYBOARD_MIN_DP = 150

class MainActivity : TauriActivity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    // The launch splash is the night background with no icon (Theme.ferry.Starting); the web UI
    // draws the branded intro once it loads, so the two meet without a flash. The WebView is
    // night until then too: Tauri applies tauri.conf.json's backgroundColor to it.
    installSplashScreen()
    // Ferry's UI is always dark, so the system bars keep light icons even in light mode.
    enableEdgeToEdge(
      statusBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
      navigationBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
    )
    super.onCreate(savedInstanceState)
    fitAboveKeyboard()
    // Back at Ferry's root sends it to the background instead of finishing the activity:
    // downloads keep running, and the Tauri runtime aborts the process when its activity is
    // destroyed. That holds on Android 12+ too: leaving Back to the system there (for its
    // back-to-home animation) was tried, and the process ended. Registered after the plugins'
    // own callbacks, so it takes precedence over them; while something in the page is open,
    // the ferry-mobile plugin's callback, added later, comes first (see BackBridge).
    onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
      override fun handleOnBackPressed() {
        moveTaskToBack(true)
      }
    })
  }

  /**
   * Edge to edge, the system no longer resizes the window for the keyboard: the WebView would
   * only pan its page up, sliding it under the status bar and the app bar out of sight. So the
   * page is lifted above the keyboard here, as Android's guidance for edge-to-edge apps has it,
   * and the page sees a shorter window (it then also puts its navigation bar away).
   *
   * While the keyboard is up, the page is told the navigation bar is no longer below it: the
   * keyboard covers that, so its safe-area inset would only leave a gap above the keyboard.
   * And it's told the keyboard is up (see the ferry-mobile plugin's Keyboard): from its height
   * alone, a window made shorter in split screen would look the same.
   */
  private fun fitAboveKeyboard() {
    val content = findViewById<View>(android.R.id.content)
    ViewCompat.setOnApplyWindowInsetsListener(content) { view, insets ->
      val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
      // First, so the page hears of it about when it's resized. A keyboard that only leaves a
      // strip on screen (a hardware keyboard's suggestions) isn't counted, as before.
      Keyboard.update(ime.bottom > KEYBOARD_MIN_DP * view.resources.displayMetrics.density)
      view.updatePadding(bottom = ime.bottom)
      if (ime.bottom == 0) {
        insets
      } else {
        val nav = insets.getInsets(WindowInsetsCompat.Type.navigationBars())
        WindowInsetsCompat.Builder(insets)
          .setInsets(WindowInsetsCompat.Type.ime(), Insets.NONE)
          .setInsets(WindowInsetsCompat.Type.navigationBars(), Insets.of(nav.left, nav.top, nav.right, 0))
          .build()
      }
    }
  }
}
