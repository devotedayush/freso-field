package app.freso.field

import android.content.Intent
import android.net.Uri
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.ai.DownloadStatus
import com.google.firebase.ai.FirebaseAI
import com.google.firebase.ai.InferenceMode
import com.google.firebase.ai.InferenceSource
import com.google.firebase.ai.OnDeviceConfig
import com.google.firebase.ai.OnDeviceModelOption
import com.google.firebase.ai.OnDeviceModelStatus
import com.google.firebase.ai.type.GenerativeBackend
import com.google.firebase.ai.type.PublicPreviewAPI
import com.google.firebase.appcheck.FirebaseAppCheck
import com.google.firebase.appcheck.playintegrity.PlayIntegrityAppCheckProviderFactory
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import org.json.JSONObject

@OptIn(PublicPreviewAPI::class)
class MainActivity : FlutterActivity() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val cloudEnabled get() = BuildConfig.FIREBASE_APP_ID.isNotBlank()
    private val cloudModelName = "gemini-3.5-flash-lite"

    private fun appFor(name: String, options: FirebaseOptions) =
        FirebaseApp.getApps(this).firstOrNull { it.name == name }
            ?: FirebaseApp.initializeApp(applicationContext, options, name)

    private val localModel by lazy {
        // ONLY_ON_DEVICE resolves to the SDK's local provider. These identifiers don't
        // belong to a remote app. The harvest note never reaches a cloud-capable model.
        val localApp = appFor("freso-device", FirebaseOptions.Builder()
            .setProjectId("freso-local-only").setApplicationId("freso-local-only")
            .setApiKey("local-only").build())
        FirebaseAI.getInstance(localApp, GenerativeBackend.googleAI()).generativeModel(
            modelName = cloudModelName,
            onDeviceConfig = OnDeviceConfig(mode = InferenceMode.ONLY_ON_DEVICE,
                modelOption = OnDeviceModelOption.PREVIEW_FAST, maxOutputTokens = 160,
                temperature = 0.1f, enableThinking = false)
        )
    }

    private val cloudModel by lazy {
        check(cloudEnabled)
        val cloudApp = appFor("freso-cloud", FirebaseOptions.Builder()
            .setApplicationId(BuildConfig.FIREBASE_APP_ID).setApiKey(BuildConfig.FIREBASE_API_KEY)
            .setProjectId(BuildConfig.FIREBASE_PROJECT_ID).build())
        FirebaseAppCheck.getInstance(cloudApp).installAppCheckProviderFactory(
            PlayIntegrityAppCheckProviderFactory.getInstance())
        FirebaseAI.getInstance(cloudApp, GenerativeBackend.googleAI()).generativeModel(
            modelName = cloudModelName, onDeviceConfig = OnDeviceConfig(InferenceMode.ONLY_IN_CLOUD))
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.freso.field/assistant")
            .setMethodCallHandler { call, reply ->
                scope.launch {
                    try {
                        when (call.method) {
                            "cloudEnabled" -> reply.success(cloudEnabled)
                            "prepare" -> reply.success(prepare())
                            "extract" -> reply.success(extract(call))
                            "buyerDraft" -> reply.success(buyerDraft(call))
                            "openHosted" -> { openHosted(call); reply.success(null) }
                            else -> reply.notImplemented()
                        }
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (e: Exception) {
                        reply.error(call.method, e.javaClass.simpleName, null)
                    }
                }
            }
    }

    private suspend fun prepare(): Map<String, String> {
        val extension = localModel.onDeviceExtension ?: return mapOf("state" to "UNAVAILABLE")
        var status = extension.checkStatus()
        if (status == OnDeviceModelStatus.DOWNLOADABLE) {
            extension.download().collect { if (it is DownloadStatus.DownloadFailed) throw it.exception }
            status = extension.checkStatus()
        }
        if (status == OnDeviceModelStatus.AVAILABLE) {
            extension.warmUp()
            return mapOf("state" to "AVAILABLE", "model" to extension.getModelName())
        }
        return mapOf("state" to status.toString())
    }

    private suspend fun extract(call: MethodCall): Map<String, String> {
        val note = call.argument<String>("note").orEmpty()
        require(note.isNotBlank() && note.length <= 1200)
        val extension = checkNotNull(localModel.onDeviceExtension)
        if (extension.checkStatus() != OnDeviceModelStatus.AVAILABLE) return mapOf("state" to "UNAVAILABLE")
        val response = localModel.generateContent(
            "Read this farmer's harvest note. Return JSON only with kg (number), kgQuote " +
            "(exact original weight, digits and unit), cropQuote (exact crop word from note). " +
            "Preserve Hindi spelling in quotes. Example: For 40 kg aloo return " +
            "{\"kg\":40,\"kgQuote\":\"40 kg\",\"cropQuote\":\"aloo\"}. " +
            "If ambiguous return {}. Harvest note: " + JSONObject.quote(note))
        check(response.inferenceSource == InferenceSource.ON_DEVICE)
        return mapOf("text" to response.text.orEmpty(), "source" to "on_device")
    }

    private fun lot(call: MethodCall): Pair<String, Double> {
        val crop = call.argument<String>("crop").orEmpty()
        val kg = call.argument<Number>("kg")?.toDouble() ?: 0.0
        require(crop in setOf("Potato", "Tomato", "Onion") && kg.isFinite() && kg > 0)
        return Pair(crop, kg)
    }

    private suspend fun buyerDraft(call: MethodCall): Map<String, String> {
        val (crop, kg) = lot(call)
        val market = call.argument<String>("market").orEmpty().take(100)
        val pickup = call.argument<Boolean>("pickup") == true
        val scenario = JSONObject().put("crop", crop).put("kg", kg).put("market", market)
            .put("pickupOption", pickup)
        val response = cloudModel.generateContent(
            "Pick the two most relevant questions for a farmer contacting a buyer about this lot. " +
            "Allowed IDs: rate, quantity, pickup, delivery, grade, payment. " +
            "Return only JSON with questionIds as an array of two different IDs. Lot: $scenario")
        check(response.inferenceSource == InferenceSource.IN_CLOUD)
        return mapOf("text" to response.text.orEmpty(), "source" to "in_cloud")
    }

    private fun openHosted(call: MethodCall) {
        val (crop, kg) = lot(call)
        val fragment = "assistant?crop=${Uri.encode(crop)}&kg=${Uri.encode(kg.toString())}"
        val uri = Uri.parse("https://devotedayush.github.io/freso-field/#$fragment")
        startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }
}
