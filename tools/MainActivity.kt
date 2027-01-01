package fr.raphael.runapp

import android.content.Context
import android.os.Bundle
import androidx.activity.result.ActivityResultLauncher
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.HealthConnectFeatures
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
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.time.Duration
import java.time.Instant
import java.time.LocalTime
import java.time.ZonedDateTime

private val pExercice = HealthPermission.getReadPermission(ExerciseSessionRecord::class)
private val pDistance = HealthPermission.getReadPermission(DistanceRecord::class)
private val pCalories = HealthPermission.getReadPermission(TotalCaloriesBurnedRecord::class)
private val pPas = HealthPermission.getReadPermission(StepsRecord::class)
private val pCardio = HealthPermission.getReadPermission(HeartRateRecord::class)
private const val pFond = "android.permission.health.READ_HEALTH_DATA_IN_BACKGROUND"

/// Lecture appli fermée : tous les téléphones ne la proposent pas
private fun fondDispo(hc: HealthConnectClient): Boolean = try {
    hc.features.getFeatureStatus(HealthConnectFeatures.FEATURE_READ_HEALTH_DATA_IN_BACKGROUND) == HealthConnectFeatures.FEATURE_STATUS_AVAILABLE
} catch (e: Throwable) { false }

private fun toutes(hc: HealthConnectClient): Set<String> {
    val s = setOf(pExercice, pDistance, pCalories, pPas, pCardio, "android.permission.health.READ_HEALTH_DATA_HISTORY")
    return if (fondDispo(hc)) s + pFond else s
}

private suspend fun droitsDe(hc: HealthConnectClient): ArrayList<String> {
    val l = ArrayList(hc.permissionController.getGrantedPermissions())
    if (!fondDispo(hc)) l.add("porcerun.FOND_INDISPO")
    return l
}

// Le tracé ne s'obtient jamais avec les autres autorisations : Android impose sa propre fenêtre, séance par séance ou pour toutes
private val tracesLues = HashMap<String, ExerciseRoute>()

/// Séances Health Connect (Garmin, Samsung, Pixel Watch…). Sans écran (act nul), rien n'est demandé : on lit seulement
fun brancheSante(ctx: Context, messager: BinaryMessenger, scope: CoroutineScope, act: MainActivity?) {
    MethodChannel(messager, "porcerun/route").setMethodCallHandler { call, result ->
    scope.launch {
            try {
                val hc = HealthConnectClient.getOrCreate(ctx)
                when (call.method) {
                    // autorisations déjà données, sans rien demander
                    "droits" -> result.success(droitsDe(hc))
                    // une seule fenêtre pour tout demander
                    "ask" -> {
                        val voulues = toutes(hc)
                        if (act == null || hc.permissionController.getGrantedPermissions().containsAll(voulues)) result.success(droitsDe(hc))
                        else {
                            act.askDone = { scope.launch { result.success(try { droitsDe(hc) } catch (e: Exception) { ArrayList<String>() }) } }
                            act.ask.launch(voulues)
                        }
                    }
                    // séances avec distance, calories, pas et cardio : chaque donnée manquante est ignorée, jamais bloquante
                    "reglages" -> { act?.startActivity(HealthConnectClient.getHealthConnectManageDataIntent(ctx)); result.success(act != null) }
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
                        if (call.argument<Boolean>("demander") != true || id == null || act == null || act.traceDone != null) result.success(n)
                        else {
                            act.traceDone = { t ->
                                if (t != null) tracesLues[id] = t
                                scope.launch { result.success(try { compte().first } catch (e: Exception) { n }) }
                            }
                            try { act.demandeTrace.launch(id) } catch (e: Exception) { act.traceDone = null; result.success(n) }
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

class MainActivity : FlutterFragmentActivity() {
    var askDone: (() -> Unit)? = null
    lateinit var ask: ActivityResultLauncher<Set<String>>
    var traceDone: ((ExerciseRoute?) -> Unit)? = null
    lateinit var demandeTrace: ActivityResultLauncher<String>

    override fun onCreate(savedInstanceState: Bundle?) {
        ask = registerForActivityResult(PermissionController.createRequestPermissionResultContract()) { g -> askDone?.invoke(); askDone = null; g.size }
        demandeTrace = registerForActivityResult(ExerciseRouteRequestContract()) { r -> traceDone?.invoke(r); traceDone = null }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        brancheSante(this, flutterEngine.dartExecutor.binaryMessenger, lifecycleScope, this)
        ouverte = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "porcerun/fond")
        try { SanteFond.prevoir(applicationContext, false) } catch (e: Exception) { }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        ouverte = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        /// L'appli encore en mémoire, même en arrière-plan : c'est elle qui lit, pour ne pas ouvrir une deuxième connexion au compte
        @Volatile var ouverte: MethodChannel? = null
    }
}

/// Lecture de la montre vers 13 h, 19 h et 21 h, appli fermée. Android choisit la minute exacte
class SanteFond(ctx: Context, p: WorkerParameters) : CoroutineWorker(ctx, p) {
    override suspend fun doWork(): Result {
        try {
            val hc = HealthConnectClient.getOrCreate(applicationContext)
            val g = hc.permissionController.getGrantedPermissions()
            if (pFond in g && pExercice in g && pDistance in g) withContext(Dispatchers.Main) { withTimeoutOrNull(180_000) { lire() } }
        } catch (e: Throwable) {
        }
        try { prevoir(applicationContext, true) } catch (e: Exception) { }
        return Result.success()
    }

    private suspend fun lire() {
        val fini = CompletableDeferred<Unit>()
        val app = MainActivity.ouverte
        if (app != null) {
            app.invokeMethod("lire", null, object : MethodChannel.Result {
                override fun success(r: Any?) { fini.complete(Unit) }
                override fun error(c: String, m: String?, d: Any?) { fini.complete(Unit) }
                override fun notImplemented() { fini.complete(Unit) }
            })
            fini.await()
            return
        }
        val l = FlutterInjector.instance().flutterLoader()
        l.startInitialization(applicationContext)
        l.ensureInitializationComplete(applicationContext, null)
        val e = FlutterEngine(applicationContext)
        val scope = CoroutineScope(Dispatchers.Main)
        try {
            brancheSante(applicationContext, e.dartExecutor.binaryMessenger, scope, null)
            MethodChannel(e.dartExecutor.binaryMessenger, "porcerun/fond").setMethodCallHandler { _, r -> r.success(null); fini.complete(Unit) }
            e.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(l.findAppBundlePath(), "santeFond"))
            fini.await()
        } finally {
            e.destroy()
        }
    }

    companion object {
        fun prevoir(ctx: Context, suite: Boolean) {
            val n = ZonedDateTime.now()
            val t = listOf(13, 19, 21).map { n.with(LocalTime.of(it, 0)) }.firstOrNull { it.isAfter(n.plusMinutes(10)) } ?: n.plusDays(1).with(LocalTime.of(13, 0))
            val w = OneTimeWorkRequestBuilder<SanteFond>()
                .setInitialDelay(Duration.between(n, t))
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .build()
            WorkManager.getInstance(ctx).enqueueUniqueWork("montre", if (suite) ExistingWorkPolicy.APPEND_OR_REPLACE else ExistingWorkPolicy.KEEP, w)
        }
    }
}
