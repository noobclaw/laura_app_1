package com.laura.framecut

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.util.AtomicFile
import android.widget.Toast
import androidx.compose.runtime.*
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.*
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.Locale

const val sku = "com.coinnaut.framecut.pro_yearly"
val languages = listOf("en","zh-Hans","zh-Hant","es","de","fr","ja","ko","pt-BR","it")
val languageNames = listOf("English","简体中文","繁體中文","Español","Deutsch","Français","日本語","한국어","Português (Brasil)","Italiano")
private fun initialLanguage(): String {
    val l = Locale.getDefault()
    return when(l.language) {
        "zh" -> if(l.script=="Hant" || l.country in setOf("TW","HK","MO")) languages[2] else languages[1]
        "pt" -> "pt-BR"
        else -> languages.firstOrNull { it==l.language } ?: "en"
    }
}
class Store(val host: Activity) : PurchasesUpdatedListener {
    private val prefs = host.getSharedPreferences("framecut",Context.MODE_PRIVATE)
    var lang by mutableStateOf(prefs.getString("lang",null) ?: initialLanguage())
    var metric by mutableStateOf(prefs.getBoolean("metric",false))
    var pro by mutableStateOf(prefs.getBoolean("pro",false))
        private set
    private data class Listing(val product: ProductDetails, val offer: SubscriptionOffer)
    private var listing by mutableStateOf<Listing?>(null)
    val hasFreeTrial: Boolean get() = listing?.offer?.hasFreeTrial == true
    val annualPrice: String get() = listing?.offer?.formattedPrice ?: "$19.99"
    val annualPlan: Boolean get() = listing?.offer?.period?.let { it == "P1Y" } ?: true

    fun priceLabel(): String {
        if (!annualPlan) return t("play_terms")
        val trial = listing?.offer?.hasWeekTrial == true
        return t(if (trial) "trial_price" else "annual_price").format(annualPrice)
    }

    fun manageSubscription() = openLink(
        "https://play.google.com/store/account/subscriptions?sku=$sku&package=${host.packageName}"
    )

    var busy by mutableStateOf(false)
    private val contexts = mutableMapOf<String,Context>()
    fun t(key: String): String {
        val id = words[key] ?: return key
        val ctx = contexts.getOrPut(lang) {
            val tag = when(lang) { "zh-Hans" -> "zh-CN"; "zh-Hant" -> "zh-TW"; else -> lang }
            host.createConfigurationContext(Configuration(host.resources.configuration).apply { setLocale(Locale.forLanguageTag(tag)) })
        }
        return ctx.getString(id)
    }
    fun notifyUser(key: String) = Toast.makeText(host,t(key),Toast.LENGTH_LONG).show()
    fun settings(language: String = lang, metricUnits: Boolean = metric) {
        lang=language
        metric=metricUnits
        prefs.edit().putString("lang",lang).putBoolean("metric",metric).apply()
    }
    fun openLink(url: String) {
        runCatching { host.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse(url))) }.onFailure { notifyUser("fileerror") }
    }
    fun privacy() = openLink("https://256btc.com/privacy/framecut/?lang=$lang")

    private val file = AtomicFile(File(host.noBackupFilesDir,"projects.json"))
    private var damaged = false
    var jobs by mutableStateOf(try {
        if(file.baseFile.exists() || File(file.baseFile.path+".bak").exists()) {
            val json = JSONArray(String(file.readFully(), Charsets.UTF_8))
            List(json.length()) { Job.decode(json.getJSONObject(it)) }
        } else emptyList()
    } catch (_: Exception) {
        damaged = true
        notifyUser("fileerror")
        emptyList()
    })
        private set
    var selected by mutableStateOf("")
    val project get() = jobs.find { it.name == selected } ?: jobs.firstOrNull()
    var layout by mutableStateOf(Layout())
    var page by mutableStateOf("stair")
    var pay by mutableStateOf(false)
    var title by mutableStateOf("")
    fun open(job: Job, version: Layout) {
        layout = if(pro) version else version.copy(mode="common")
        title = job.name
        page = version.kind
    }
    fun save(name: String): Boolean {
        val next = Job.saving(layout,name,jobs,pro)
        if(next == null) { pay=true; return false }
        if(!write(next)) return false
        selected = name
        title = name
        page = "projects"
        return true
    }
    fun delete(job: Job) {
        if(write(jobs - job) && title == job.name) title = ""
    }
    private fun write(next: List<Job>): Boolean {
        if(damaged) { notifyUser("fileerror"); return false }
        return try {
            val bytes = JSONArray(next.map { it.encode() }).toString().toByteArray()
            val out = file.startWrite()
            try { out.write(bytes); file.finishWrite(out) }
            catch(e: Exception) { file.failWrite(out); throw e }
            jobs = next
            true
        } catch(_: Exception) { notifyUser("fileerror"); false }
    }
    private val client=BillingClient.newBuilder(host).setListener(this)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().enablePrepaidPlans().build())
        .enableAutoServiceReconnection().build()
    private var connecting=false
    fun connect(restore: Boolean=false) {
        if(client.isReady) { query(restore); return }
        if(connecting) { if(restore) notifyUser("pending"); return }
        connecting=true
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                connecting=false
                if(result.responseCode==OK) query(restore) else if(restore) notifyUser("storeerror")
            }
            override fun onBillingServiceDisconnected() { connecting=false }
        })
    }
    private fun query(restore: Boolean) {
        val type=BillingClient.ProductType.SUBS
        val item=QueryProductDetailsParams.Product.newBuilder().setProductId(sku).setProductType(type).build()
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(listOf(item)).build()) { result,data ->
            val product = data.productDetailsList.firstOrNull { it.productId == sku }
            listing = if (result.responseCode == OK && product != null) {
                val offers = product.subscriptionOfferDetails.orEmpty().mapNotNull { offer ->
                    val phases = offer.pricingPhases.pricingPhaseList
                    val recurring = phases.lastOrNull() ?: return@mapNotNull null
                    val first = phases.first()
                    SubscriptionOffer(offer.offerToken, recurring.billingPeriod, recurring.formattedPrice,
                        first.billingPeriod.takeIf { first.priceAmountMicros == 0L })
                }
                selectOffer(offers)?.let { Listing(product, it) }
            } else null
        }
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(type).build()) { result,items ->
            if (result.responseCode == OK) process(items, restore, full = true)
            else if (restore) notifyUser("storeerror") // Keep the cached entitlement on errors.
        }
    }
    private fun process(items: List<Purchase>,feedback: Boolean,full: Boolean) {
        val matching=items.filter { sku in it.products && it.packageName==host.packageName }
        val owned=matching.firstOrNull { it.purchaseState==Purchase.PurchaseState.PURCHASED }
        val pending = matching.any { it.purchaseState == Purchase.PurchaseState.PENDING }
        val update = entitlementUpdate(owned != null, pending, full)
        if (update == null) {
            if (feedback && pending) notifyUser("pending")
            return
        }
        pro = update
        prefs.edit().putBoolean("pro", update).apply()
        if (feedback) notifyUser(if (update) "subscription_active" else "notfound")
        if(owned!=null && !owned.isAcknowledged) {
            client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(owned.purchaseToken).build()) {
                if(it.responseCode!=OK) notifyUser("storeerror")
            }
        }
    }
    override fun onPurchasesUpdated(result: BillingResult, purchases: MutableList<Purchase>?) {
        busy=false
        when(result.responseCode) {
            OK -> process(purchases.orEmpty(),true,false)
            ITEM_ALREADY_OWNED -> connect(true)
            USER_CANCELED -> Unit
            else -> notifyUser("storeerror")
        }
    }
    fun buy() {
        if(busy || pro) return
        val current = listing
        if (current == null || !client.isReady) { connect(); notifyUser("storeerror"); return }
        val params = BillingFlowParams.ProductDetailsParams.newBuilder()
            .setProductDetails(current.product)
            .setOfferToken(current.offer.token)
            .build()
        busy=true
        val result=client.launchBillingFlow(host,BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(params)).build())
        if(result.responseCode!=OK) {
            busy=false
            if(result.responseCode==ITEM_ALREADY_OWNED) connect(true) else notifyUser("storeerror")
        }
    }
    fun close() = client.endConnection()
}

data class Job(val name: String, val at: Long, val number: Int, val versions: List<Layout>) {
    fun encode() = JSONObject().put("name",name).put("at",at).put("number",number)
        .put("versions",JSONArray(versions.map {
            JSONObject().put("kind",it.kind).put("mode",it.mode).put("values",JSONObject(it.values))
        }))
    companion object {
        fun saving(data: Layout,name: String,jobs: List<Job>,pro: Boolean): List<Job>? {
            val prior = jobs.find { it.name == name }
            if(!pro && prior == null && jobs.size >= 3) return null
            val past = prior?.versions.orEmpty()
            // Preserve an existing archive if the store cannot confirm a previous unlock.
            val versions = if(pro || past.size>1) listOf(data)+past else listOf(data)
            val job = Job(name,System.currentTimeMillis(),(prior?.number ?: 0)+1,versions)
            return listOf(job)+jobs.filterNot { it.name == name }
        }
        fun decode(json: JSONObject): Job {
            val versions = json.getJSONArray("versions")
            require(versions.length()>0)
            return Job(json.getString("name"),json.getLong("at"),json.getInt("number"),List(versions.length()) {
                val row = versions.getJSONObject(it)
                val values = row.getJSONObject("values")
                Layout(row.getString("kind"),row.getString("mode"),defaults.mapValues { (k,v) -> values.optDouble(k,v) })
            })
        }
    }
}
