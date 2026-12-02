// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
package com.xenvaultinteractive.ferry

import android.graphics.Color
import android.os.Bundle
import androidx.activity.OnBackPressedCallback
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen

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
}
