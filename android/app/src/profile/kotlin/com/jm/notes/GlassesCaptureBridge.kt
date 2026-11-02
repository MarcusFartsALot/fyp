package com.jm.notes

import android.app.Activity
import io.flutter.plugin.common.BinaryMessenger

// No Meta mock SDK is linked into production builds.
class GlassesCaptureBridge(activity: Activity, messenger: BinaryMessenger) {
    fun dispose() {}
}
