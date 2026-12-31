package fr.raphael.runapp

import android.os.Bundle
import androidx.activity.result.ActivityResultLauncher
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.aggregate.AggregateMetric
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.contracts.ExerciseRouteRequestContract
import androidx.health.connect.client.records.ExerciseRoute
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
    private val toutes = setOf(pExercice, pDistance, pCalories, pPas, pCardio, "android.permission.health.READ_HEALTH_DATA_HISTORY")
    private var askDone: (() -> Unit)? = null
    private lateinit var ask: ActivityResultLauncher<Set<String>>

    // Le tracé ne s'obtient jamais avec les autres autorisations : Android impose sa propre fenêtre, séance par séance ou pour toutes
    private val tracesLues = HashMap<String, ExerciseRoute>()
    private var traceDone: ((ExerciseRoute?) -> Unit)? = null
    private lateinit var demandeTrace: ActivityResultLauncher<String>

    override fun onCreate(savedInstanceState: Bundle?) {
        ask = registerForActivityResult(PermissionController.createRequestPermissionResultContract()) { g -> askDone?.invoke(); askDone = null; g.size }
        demandeTrace = registerForActivityResult(ExerciseRouteRequestContract()) { r -> traceDone?.invoke(r); traceDone = null }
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
                        // combien de courses ont un tracé lisible, bloqué ou absent ; « demander » ouvre la fenêtre d'Android s'il est bloqué
                        "traces" -> {
                            val st = Instant.ofEpochMilli((call.argument<Number>("start") ?: 0).toLong())
                            val en = Instant.ofEpochMilli((call.argument<Number>("end") ?: 0).toLong())
                            suspend fun compte(): Pair<Map<String, Int>, String?> {
                                var oui = 0; var bloque = 0; var sans = 0
                                var dernier: String? = null
                                var page: String? = null
                                do {
                                    val r = hc.readRecords(ReadRecordsRequest(ExerciseSessionRecord::class, TimeRangeFilter.between(st, en), pageToken = page))
                                    for (s in r.records) {
                                        if (s.exerciseType != ExerciseSessionRecord.EXERCISE_TYPE_RUNNING) continue
                                        val rr = s.exerciseRouteResult
                                        if (rr is ExerciseRouteResult.Data || tracesLues.containsKey(s.metadata.id)) oui++
                                        else if (rr is ExerciseRouteResult.ConsentRequired) { bloque++; dernier = s.metadata.id }
                                        else sans++
                                    }
                                    page = r.pageToken
                                } while (!page.isNullOrEmpty())
                                return Pair(mapOf("oui" to oui, "bloque" to bloque, "sans" to sans), dernier)
                            }
                            val (n, id) = compte()
                            if (call.argument<Boolean>("demander") != true || id == null || traceDone != null) result.success(n)
                            else {
                                traceDone = { t ->
                                    if (t != null) tracesLues[id] = t
                                    lifecycleScope.launch { result.success(try { compte().first } catch (e: Exception) { n }) }
                                }
                                try { demandeTrace.launch(id) } catch (e: Exception) { traceDone = null; result.success(n) }
                            }
                        }
                        "route" -> {
                            val st = Instant.ofEpochMilli((call.argument<Number>("start") ?: 0).toLong())
                            val en = Instant.ofEpochMilli((call.argument<Number>("end") ?: 0).toLong())
                            val r = hc.readRecords(ReadRecordsRequest(ExerciseSessionRecord::class, TimeRangeFilter.between(st.minusSeconds(120), en.plusSeconds(120))))
                            val out = ArrayList<List<Double>>()
                            for (s in r.records) {
                                val rr = s.exerciseRouteResult
                                val trace = if (rr is ExerciseRouteResult.Data) rr.exerciseRoute else tracesLues[s.metadata.id]
                                if (trace != null) {
                                    for (l in trace.route) out.add(listOf(l.latitude, l.longitude, l.altitude?.inMeters ?: 0.0, ((l.time.toEpochMilli() - st.toEpochMilli()) / 1000).toDouble()))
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
