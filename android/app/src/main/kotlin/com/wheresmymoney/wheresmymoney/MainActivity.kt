package com.wheresmymoney.wheresmymoney

import android.app.ActivityManager
import android.content.Context
import android.os.StatFs
import android.telephony.TelephonyManager
import java.util.Locale
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity is required by local_auth (App Lock).
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Phone memory and free space, so the app can recommend an on-device AI model.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wmm/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> {
                    val mi = ActivityManager.MemoryInfo()
                    (getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(mi)
                    val dir = getExternalFilesDir(null) ?: filesDir
                    result.success(mapOf("ram" to mi.totalMem, "free" to StatFs(dir.path).availableBytes))
                }
                // Where the phone is, for the app currency: mobile network country, SIM country, language region.
                "country" -> {
                    val tm = getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
                    result.success(mapOf(
                        "network" to (try { tm?.networkCountryIso } catch (e: Exception) { null } ?: ""),
                        "sim" to (try { tm?.simCountryIso } catch (e: Exception) { null } ?: ""),
                        "locale" to Locale.getDefault().country
                    ))
                }
                else -> result.notImplemented()
            }
        }
    }
}
