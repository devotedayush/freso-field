package app.freso.field

import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.ai.DownloadStatus
import com.google.firebase.ai.FirebaseAI
import com.google.firebase.ai.InferenceMode
import com.google.firebase.ai.InferenceSource
import com.google.firebase.ai.OnDeviceConfig
import com.google.firebase.ai.OnDeviceExtension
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

    private val localAi by lazy {
        // These identifiers belong only to the device runtime.
        val localApp = appFor("freso-device", FirebaseOptions.Builder()
            .setProjectId("freso-local-only").setApplicationId("freso-local-only")
            .setApiKey("local-only").build())
        FirebaseAI.getInstance(localApp, GenerativeBackend.googleAI())
    }

    private fun localModel(option: OnDeviceModelOption) = localAi.generativeModel(
        modelName = cloudModelName,
        onDeviceConfig = OnDeviceConfig(mode = InferenceMode.ONLY_ON_DEVICE,
            modelOption = option, maxOutputTokens = 160, temperature = 0.1f, enableThinking = false)
    )

    private val stableModel by lazy { localModel(OnDeviceModelOption.STABLE) }
    private val previewModel by lazy { localModel(OnDeviceModelOption.PREVIEW_FAST) }
    private val nano4Names = setOf("nano-v4", "nano-v4-fast", "nano-v4-full")

    private fun localModels() = sequence {
        tryLocal { stableModel }?.let { yield(OnDeviceModelOption.STABLE to it) }
        tryLocal { previewModel }?.let { yield(OnDeviceModelOption.PREVIEW_FAST to it) }
    }

    private inline fun <T> tryLocal(action: () -> T): T? = try {
        action()
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        null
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
                            "openBuyerEnquiry" -> { openBuyerEnquiry(call); reply.success(null) }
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

    private suspend fun nano4Name(extension: OnDeviceExtension): String? =
        tryLocal { extension.getModelName() }?.takeIf { it in nano4Names }

    private suspend fun prepareAvailable(extension: OnDeviceExtension): Map<String, String>? {
        val name = nano4Name(extension) ?: return null
        tryLocal { extension.warmUp() } ?: return null
        return mapOf("state" to "AVAILABLE", "model" to name)
    }

    private suspend fun prepare(): Map<String, String> {
        var downloading = false
        val downloads = mutableListOf<Pair<OnDeviceModelOption, OnDeviceExtension>>()
        for ((option, model) in localModels()) {
            val extension = model.onDeviceExtension ?: continue
            when (tryLocal { extension.checkStatus() }) {
                OnDeviceModelStatus.AVAILABLE -> prepareAvailable(extension)?.let { return it }
                OnDeviceModelStatus.DOWNLOADABLE -> downloads.add(option to extension)
                OnDeviceModelStatus.DOWNLOADING -> downloading = true
                else -> Unit
            }
        }
        // AICore can report DOWNLOADABLE before it can report the model name.
        // Prefer known Nano 4 downloads, then unnamed preview, then unnamed stable.
        val eligibleDownloads = downloads.mapNotNull { (option, extension) ->
            val reportedName = tryLocal { extension.getModelName() }?.takeIf { it.isNotBlank() }
            when {
                reportedName in nano4Names -> 0 to extension
                reportedName != null -> null
                option == OnDeviceModelOption.PREVIEW_FAST -> 1 to extension
                else -> 2 to extension
            }
        }.sortedBy { it.first }
        for ((priority, extension) in eligibleDownloads) {
            if (priority > 0 && downloading) break
            tryLocal {
                extension.download().collect { if (it is DownloadStatus.DownloadFailed) throw it.exception }
            } ?: continue
            when (tryLocal { extension.checkStatus() }) {
                OnDeviceModelStatus.AVAILABLE -> prepareAvailable(extension)?.let { return it }
                OnDeviceModelStatus.DOWNLOADING -> downloading = true
                else -> Unit
            }
        }
        return mapOf("state" to if (downloading) "DOWNLOADING" else "UNAVAILABLE")
    }

    private suspend fun extract(call: MethodCall): Map<String, String> {
        val note = call.argument<String>("note").orEmpty()
        require(note.isNotBlank() && note.length <= 1200)
        val prompt = "Read this farmer's harvest note. Return JSON only with kg (number), kgQuote " +
            "(exact original weight, digits and unit), cropQuote (exact crop word from note). " +
            "Preserve Hindi spelling in quotes. Example: For 40 kg aloo return " +
            "{\"kg\":40,\"kgQuote\":\"40 kg\",\"cropQuote\":\"aloo\"}. " +
            "If ambiguous return {}. Harvest note: " + JSONObject.quote(note)
        for ((_, model) in localModels()) {
            val extension = model.onDeviceExtension ?: continue
            if (tryLocal { extension.checkStatus() } != OnDeviceModelStatus.AVAILABLE ||
                nano4Name(extension) == null) continue

            val response = tryLocal { model.generateContent(prompt) } ?: continue
            val responseModel = response.modelVersion ?: continue
            if (response.inferenceSource == InferenceSource.ON_DEVICE && responseModel in nano4Names) {
                return mapOf("text" to response.text.orEmpty(), "source" to "on_device", "model" to responseModel)
            }
        }
        return mapOf("state" to "UNAVAILABLE")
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

    private fun openBuyerEnquiry(call: MethodCall) {
        val (crop, kg) = lot(call)
        val pickup = requireNotNull(call.argument<Boolean>("pickup"))
        val lang = requireNotNull(call.argument<String>("lang"))
        startActivity(BuyerEnquiryActivity.intentFor(this, crop, kg, pickup, lang))
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }
}
