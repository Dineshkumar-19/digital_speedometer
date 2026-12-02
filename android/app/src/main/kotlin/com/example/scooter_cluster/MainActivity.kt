package com.example.scooter_cluster // <-- Unga existing package name-ai apdiye vachikonga

import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.dinesh.scooter_cluster/bubble"
        private const val PREFS_NAME = "FlutterSharedPreferences"
        private const val SPEED_PREF_KEY = "flutter.live_speed_kmh"
        private val mainHandler = Handler(Looper.getMainLooper())

        private var windowManager: WindowManager? = null
        private var bubbleView: LinearLayout? = null
        private var speedTextView: TextView? = null
        private var unitTextView: TextView? = null
        private var bubbleBg: GradientDrawable? = null
        private var prefListener: SharedPreferences.OnSharedPreferenceChangeListener? = null

        private fun dp(context: Context, value: Int): Int {
            return TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP,
                value.toFloat(),
                context.resources.displayMetrics
            ).toInt()
        }

        private fun extractSpeedDouble(raw: Any?): Double {
            return when (raw) {
                is Float -> raw.toDouble()
                is Double -> raw
                is Long -> Double.fromBits(raw)
                is Int -> raw.toDouble()
                is String -> raw.substringAfterLast("!").toDoubleOrNull() ?: 0.0
                else -> 0.0
            }
        }

        fun showSpeedBubble(context: Context, initialSpeed: Double) {
            val appCtx = context.applicationContext
            if (!Settings.canDrawOverlays(appCtx)) return

            mainHandler.post {
                if (bubbleView != null) {
                    updateBubbleSpeed(appCtx, initialSpeed)
                    return@post
                }

                windowManager = appCtx.getSystemService(Context.WINDOW_SERVICE) as WindowManager

                val sizePx = dp(appCtx, 56)
                bubbleBg = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(Color.parseColor("#EE0E1218"))
                    setStroke(dp(appCtx, 2), Color.parseColor("#00F0FF"))
                }

                val container = LinearLayout(appCtx).apply {
                    orientation = LinearLayout.VERTICAL
                    gravity = Gravity.CENTER
                    background = bubbleBg
                    elevation = dp(appCtx, 6).toFloat()
                }

                speedTextView = TextView(appCtx).apply {
                    text = initialSpeed.toInt().toString()
                    setTextColor(Color.WHITE)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
                    typeface = Typeface.DEFAULT_BOLD
                    gravity = Gravity.CENTER
                    includeFontPadding = false
                }

                unitTextView = TextView(appCtx).apply {
                    text = "km/h"
                    setTextColor(Color.parseColor("#00F0FF"))
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 8f)
                    typeface = Typeface.DEFAULT_BOLD
                    gravity = Gravity.CENTER
                    includeFontPadding = false
                }

                container.addView(speedTextView)
                container.addView(unitTextView)

                val layoutFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                } else {
                    @Suppress("DEPRECATION")
                    WindowManager.LayoutParams.TYPE_PHONE
                }

                val params = WindowManager.LayoutParams(
                    sizePx,
                    sizePx,
                    layoutFlag,
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
                    PixelFormat.TRANSLUCENT
                ).apply {
                    gravity = Gravity.TOP or Gravity.START
                    x = dp(appCtx, 14)
                    y = dp(appCtx, 180)
                }

                val displayMetrics = appCtx.resources.displayMetrics
                val screenWidth = displayMetrics.widthPixels
                val screenHeight = displayMetrics.heightPixels
                val edgeMargin = dp(appCtx, 12)

                var initialX = 0
                var initialY = 0
                var initialTouchX = 0f
                var initialTouchY = 0f
                var isClick = false

                container.setOnTouchListener { _, event ->
                    when (event.action) {
                        MotionEvent.ACTION_DOWN -> {
                            initialX = params.x
                            initialY = params.y
                            initialTouchX = event.rawX
                            initialTouchY = event.rawY
                            isClick = true
                            true
                        }
                        MotionEvent.ACTION_MOVE -> {
                            val dx = (event.rawX - initialTouchX).toInt()
                            val dy = (event.rawY - initialTouchY).toInt()
                            if (abs(dx) > 10 || abs(dy) > 10) isClick = false

                            val maxX = screenWidth - sizePx - edgeMargin
                            val maxY = screenHeight - sizePx - dp(appCtx, 48)
                            params.x = (initialX + dx).coerceIn(edgeMargin, maxX)
                            params.y = (initialY + dy).coerceIn(dp(appCtx, 36), maxY)

                            windowManager?.updateViewLayout(container, params)
                            true
                        }
                        MotionEvent.ACTION_UP -> {
                            if (isClick) {
                                val launchIntent = appCtx.packageManager
                                    .getLaunchIntentForPackage(appCtx.packageName)
                                    ?.apply {
                                        addFlags(
                                            Intent.FLAG_ACTIVITY_NEW_TASK or
                                                Intent.FLAG_ACTIVITY_SINGLE_TOP
                                        )
                                    }
                                if (launchIntent != null) appCtx.startActivity(launchIntent)
                                hideSpeedBubble(appCtx)
                            } else {
                                val middleX = screenWidth / 2
                                val bubbleCenterX = params.x + (sizePx / 2)
                                params.x = if (bubbleCenterX < middleX) {
                                    edgeMargin
                                } else {
                                    screenWidth - sizePx - edgeMargin
                                }
                                windowManager?.updateViewLayout(container, params)
                            }
                            true
                        }
                        else -> false
                    }
                }

                bubbleView = container
                windowManager?.addView(container, params)

                // Listen directly to FlutterSharedPreferences so live speed updates even after app swipe-close
                val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                prefListener?.let { prefs.unregisterOnSharedPreferenceChangeListener(it) }
                prefListener = SharedPreferences.OnSharedPreferenceChangeListener { sharedPrefs, key ->
                    if (key == SPEED_PREF_KEY) {
                        val speed = extractSpeedDouble(sharedPrefs.all[key])
                        updateBubbleSpeed(appCtx, speed)
                    }
                }
                prefs.registerOnSharedPreferenceChangeListener(prefListener)
            }
        }

        fun updateBubbleSpeed(context: Context, speedKmh: Double) {
            val appCtx = context.applicationContext
            mainHandler.post {
                speedTextView?.text = speedKmh.toInt().toString()
                val colorHex = when {
                    speedKmh < 60.0 -> "#00F0FF"
                    speedKmh < 85.0 -> "#FFD740"
                    else -> "#FF5252"
                }
                val parsed = Color.parseColor(colorHex)
                bubbleBg?.setStroke(dp(appCtx, 2), parsed)
                unitTextView?.setTextColor(parsed)
            }
        }

        fun hideSpeedBubble(context: Context? = null) {
            mainHandler.post {
                val appCtx = context?.applicationContext ?: bubbleView?.context?.applicationContext
                prefListener?.let { listener ->
                    appCtx?.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        ?.unregisterOnSharedPreferenceChangeListener(listener)
                }
                prefListener = null

                bubbleView?.let {
                    try {
                        windowManager?.removeView(it)
                    } catch (_: Exception) {
                    }
                }
                bubbleView = null
                speedTextView = null
                unitTextView = null
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        setupBubbleChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    private fun setupBubbleChannel(context: Context, messenger: BinaryMessenger) {
        val appCtx = context.applicationContext
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> {
                    result.success(Settings.canDrawOverlays(appCtx))
                }
                "requestPermission" -> {
                    if (!Settings.canDrawOverlays(appCtx)) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:${appCtx.packageName}")
                        ).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        appCtx.startActivity(intent)
                    }
                    result.success(true)
                }
                "showBubble" -> {
                    val speed = call.argument<Double>("speed") ?: 0.0
                    showSpeedBubble(appCtx, speed)
                    result.success(true)
                }
                "updateSpeed" -> {
                    val speed = call.argument<Double>("speed") ?: 0.0
                    updateBubbleSpeed(appCtx, speed)
                    result.success(true)
                }
                "hideBubble" -> {
                    hideSpeedBubble(appCtx)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        // Intentionally NOT calling hideSpeedBubble() so bubble survives Recent Apps swipe-close
        super.onDestroy()
    }
}