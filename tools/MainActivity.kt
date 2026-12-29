package fr.raphael.runapp

import android.os.Bundle
import androidx.activity.result.ActivityResultLauncher
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.aggregate.AggregateMetric
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseRouteResult
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.metadata.DataOrigin
import androidx.health.connect.client.request.AggregateRequest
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
    private val pExercice = HealthPermission.getReadPermission(ExerciseSessionRecord::class)
    private val pDistance = HealthPermission.getReadPermission(DistanceRecord::class)
    private val pCalories = HealthPermission.getReadPermission(TotalCaloriesBurnedRecord::class)
    private val pPas = HealthPermission.getReadPermission(StepsRecord::class)
    private val pCardio = HealthPermission.getReadPermission(HeartRateRecord::class)
    private val toutes = setOf(pExercice, pDistance, pCalories, pPas, pCardio, "android.permission.health.READ_EXERCISE_ROUTES", "android.permission.health.READ_HEALTH_DATA_HISTORY")
    private var askDone: (() -> Unit)? = null
    private lateinit var ask: ActivityResultLauncher<Set<String>>

    override fun onCreate(savedInstanceState: Bundle?) {
        ask = registerForActivityResult(PermissionController.createRequestPermissionResultContract()) { g -> askDone?.invoke(); askDone = null; g.size }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "porcerun/route").setMethodCallHandler { call, result ->
            lifecycleScope.launch {
                try {
                    val hc = HealthConnectClient.getOrCreate(this@MainActivity)
                    when (call.method) {
                        // autorisations déjà données, sans rien demander
                        "droits" -> result.success(ArrayList(hc.permissionController.getGrantedPermissions()))
                        // une seule fenêtre pour tout demander
                        "ask" -> {
                            val have = hc.permissionController.getGrantedPermissions()
                            if (have.containsAll(toutes)) result.success(ArrayList(have))
                            else {
                                askDone = {
                                    lifecycleScope.launch {
                                        val g = try { hc.permissionController.getGrantedPermissions() } catch (e: Exception) { emptySet<String>() }
                                        result.success(ArrayList(g))
                                    }
                                }
                                ask.launch(toutes)
                            }
                        }
                        // séances avec distance, calories, pas et cardio : chaque donnée manquante est ignorée, jamais bloquante
                        "reglages" -> { startActivity(HealthConnectClient.getHealthConnectManageDataIntent(this@MainActivity)); result.success(true) }
                        "seances" -> {
                            val droits = hc.permissionController.getGrantedPermissions()
                            val m = HashSet<AggregateMetric<*>>()
                            if (pDistance in droits) m.add(DistanceRecord.DISTANCE_TOTAL)
                            if (pCalories in droits) m.add(TotalCaloriesBurnedRecord.ENERGY_TOTAL)
                            if (pPas in droits) m.add(StepsRecord.COUNT_TOTAL)
                            if (pCardio in droits) { m.add(HeartRateRecord.BPM_AVG); m.add(HeartRateRecord.BPM_MAX) }
                            val st = Instant.ofEpochMilli((call.argument<Number>("start") ?: 0).toLong())
                            val en = Instant.ofEpochMilli((call.argument<Number>("end") ?: 0).toLong())
                            val out = ArrayList<Map<String, Any?>>()
                            try {
                                var page: String? = null
                                do {
                                    val r = hc.readRecords(ReadRecordsRequest(ExerciseSessionRecord::class, TimeRangeFilter.between(st, en), pageToken = page))
                                    for (s in r.records) {
                                        val course = s.exerciseType == ExerciseSessionRecord.EXERCISE_TYPE_RUNNING || s.exerciseType == ExerciseSessionRecord.EXERCISE_TYPE_RUNNING_TREADMILL
                                        val plage = TimeRangeFilter.between(s.startTime, s.endTime)
                                        // d'abord les données de l'appli de la montre, sinon toutes (le téléphone aussi compte la distance)
                                        val a = if (!course || m.isEmpty()) null else try { hc.aggregate(AggregateRequest(m, plage, setOf(s.metadata.dataOrigin))) } catch (e: Exception) { null }
                                        val b = if (!course || m.isEmpty() || a?.get(DistanceRecord.DISTANCE_TOTAL) != null) null else try { hc.aggregate(AggregateRequest(m, plage, emptySet<DataOrigin>())) } catch (e: Exception) { null }
                                        out.add(mapOf(
                                            "id" to s.metadata.id,
                                            "type" to (if (course) "RUNNING" else "TYPE_" + s.exerciseType),
                                            "de" to s.startTime.toEpochMilli(),
                                            "a" to s.endTime.toEpochMilli(),
                                            "source" to s.metadata.dataOrigin.packageName,
                                            "m" to (a?.get(DistanceRecord.DISTANCE_TOTAL) ?: b?.get(DistanceRecord.DISTANCE_TOTAL))?.inMeters,
                                            "kcal" to (a?.get(TotalCaloriesBurnedRecord.ENERGY_TOTAL) ?: b?.get(TotalCaloriesBurnedRecord.ENERGY_TOTAL))?.inKilocalories,
                                            "pas" to (a?.get(StepsRecord.COUNT_TOTAL) ?: b?.get(StepsRecord.COUNT_TOTAL)),
                                            "bpm" to (a?.get(HeartRateRecord.BPM_AVG) ?: b?.get(HeartRateRecord.BPM_AVG)),
                                            "bpmMax" to (a?.get(HeartRateRecord.BPM_MAX) ?: b?.get(HeartRateRecord.BPM_MAX)),
                                        ))
                                    }
                                    page = r.pageToken
                                } while (!page.isNullOrEmpty())
                                result.success(out)
                            } catch (e: Exception) {
                                result.error("lecture", e.message ?: e.toString(), null)
                            }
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
