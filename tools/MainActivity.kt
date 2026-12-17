package fr.raphael.runapp

import android.os.Bundle
import androidx.activity.result.ActivityResultLauncher
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseRouteResult
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.lifecycle.lifecycleScope
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.launch
import java.time.Instant

// Tracé GPS des séances Health Connect (Garmin, Samsung, Pixel Watch…)
class MainActivity : FlutterFragmentActivity() {
    private val routePerm = setOf("android.permission.health.READ_EXERCISE_ROUTES", HealthPermission.getReadPermission(ExerciseSessionRecord::class))
    private var askDone: ((Boolean) -> Unit)? = null
    private lateinit var ask: ActivityResultLauncher<Set<String>>

    override fun onCreate(savedInstanceState: Bundle?) {
        ask = registerForActivityResult(PermissionController.createRequestPermissionResultContract()) { g -> askDone?.invoke(g.containsAll(routePerm)); askDone = null }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "porcerun/route").setMethodCallHandler { call, result ->
            lifecycleScope.launch {
                try {
                    val hc = HealthConnectClient.getOrCreate(this@MainActivity)
                    when (call.method) {
                        "ask" -> {
                            val have = hc.permissionController.getGrantedPermissions()
                            if (have.containsAll(routePerm)) result.success(true)
                            else { askDone = { ok -> result.success(ok) }; ask.launch(routePerm) }
                        }
                        "route" -> {
                            val st = Instant.ofEpochMilli((call.argument<Number>("start") ?: 0).toLong())
                            val en = Instant.ofEpochMilli((call.argument<Number>("end") ?: 0).toLong())
                            val r = hc.readRecords(ReadRecordsRequest(ExerciseSessionRecord::class, TimeRangeFilter.between(st.minusSeconds(120), en.plusSeconds(120))))
                            val out = ArrayList<List<Double>>()
                            for (s in r.records) {
                                val rr = s.exerciseRouteResult
                                if (rr is ExerciseRouteResult.Data) {
                                    for (l in rr.exerciseRoute.route) out.add(listOf(l.latitude, l.longitude, l.altitude?.inMeters ?: 0.0, ((l.time.toEpochMilli() - st.toEpochMilli()) / 1000).toDouble()))
                                }
                            }
                            result.success(out)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.success(null)
                }
            }
        }
    }
}
