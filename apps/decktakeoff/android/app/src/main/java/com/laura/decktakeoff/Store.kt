package com.laura.decktakeoff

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

val languages = listOf("en","zh-Hans","zh-Hant","es","de","fr","ja","ko","pt","it")
val languageNames = listOf("English","简体中文","繁體中文","Español","Deutsch","Français","日本語","한국어","Português (Brasil)","Italiano")
private fun initialLanguage(): String {
    val l = Locale.getDefault()
    return when(l.language) {
        "zh" -> if(l.script=="Hant" || l.country in setOf("TW","HK","MO")) languages[2] else languages[1]
        "pt" -> "pt"
        else -> languages.firstOrNull { it==l.language } ?: "en"
    }
}
class Store(val host: Activity) : PurchasesUpdatedListener {
    private val prefs = host.getSharedPreferences("decktakeoff",Context.MODE_PRIVATE)
    var lang by mutableStateOf(prefs.getString("lang",null) ?: initialLanguage())
    var metric by mutableStateOf(prefs.getBoolean("metric",false))
    var pro by mutableStateOf(prefs.getBoolean("pro",false))
        private set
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
    fun privacy() = openLink("https://256btc.com/privacy/decktakeoff/?lang=$lang")

    private val file = AtomicFile(File(host.noBackupFilesDir,"projects.json"))
    private var damaged = false
    var history by mutableStateOf(try {
        if(file.baseFile.exists() || File(file.baseFile.path+".bak").exists()) {
            val data=JSONArray(String(file.readFully(),Charsets.UTF_8))
            List(data.length()) { decodeRevision(data.getJSONObject(it)) }
        } else emptyList()
    } catch(_:Exception) {
        damaged=true
        notifyUser("fileerror")
        emptyList()
    })
        private set
    var current by mutableStateOf(history.firstOrNull())
    var draft by mutableStateOf(history.firstOrNull()?.deck ?: Deck(metric=metric))
    var page by mutableIntStateOf(0)
    var editing by mutableStateOf(false)
    var client by mutableStateOf(current?.name.orEmpty())
    // Preserve an unfinished estimate separately from the append-only quote archive.
    init {
        prefs.getString("workspace",null)?.let { stored ->
            runCatching {
                val obj=JSONObject(stored)
                val pending=decodeRevision(obj.getJSONObject("draft"))
                current=history.find { it.name==obj.optString("job") && it.number==obj.optInt("number") }
                draft=pending.deck
                client=obj.getString("client")
            }.onFailure { notifyUser("fileerror") }
        }
    }
    fun rememberWorkspace() {
        val obj=JSONObject().put("draft",encodeRevision(DeckRevision("draft",1,draft)))
            .put("job",current?.name).put("number",current?.number).put("client",client)
        prefs.edit().putString("workspace",obj.toString()).apply()
    }
    fun open(rev:DeckRevision) {
        draft=rev.deck
        current=rev
        client=rev.name
        editing=false
        page=0
    }
    fun save() {
        if(!pro) { page=3; return }
        if(damaged) { notifyUser("fileerror"); return }
        val name=client.trim()
        if(name.isEmpty()) { notifyUser("client"); return }
        val number=(history.firstOrNull { it.name==name }?.number ?: 0)+1
        val snap=DeckRevision(name,number,draft.copy(inputs=draft.inputs.toMap()))
        val next=listOf(snap)+history
        try {
            val bytes=JSONArray(next.map(::encodeRevision)).toString().toByteArray()
            val out=file.startWrite()
            try { out.write(bytes); file.finishWrite(out) }
            catch(e:Exception) { file.failWrite(out); throw e }
            history=next
            current=snap
            client=name
            editing=false
            rememberWorkspace()
        } catch(_:Exception) { notifyUser("fileerror") }
    }
    private fun show(key: String) = notifyUser(key)

    fun manageSubscription() =
        openLink("https://play.google.com/store/account/subscriptions?sku=$PRODUCT&package=${host.packageName}")

    private var product: ProductDetails? = null
    private var offer by mutableStateOf<Offer?>(null)
    val price get() = offer?.price ?: "$19.99"
    val hasFreeTrial: Boolean get() = offer?.hasFreeTrial == true
    private var busy = false
    private var connecting = false
    private var restoreRequested = false
    private val billing = BillingClient.newBuilder(host.applicationContext)
        .setListener(this)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder()
            .enableOneTimeProducts().enablePrepaidPlans().build())
        .enableAutoServiceReconnection()
        .build()

    fun connect(restore: Boolean = false) {
        if (restore) restoreRequested = true
        if (connecting) return
        if (billing.isReady) { query(); return }
        connecting = true
        billing.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                connecting = false
                if (result.responseCode == OK) query()
                else {
                    offer = null
                    if (restoreRequested) show("storeerror")
                    restoreRequested = false
                }
            }
            override fun onBillingServiceDisconnected() { connecting = false }
        })
    }

    private fun query() {
        val restore = restoreRequested
        restoreRequested = false
        val item = QueryProductDetailsParams.Product.newBuilder()
            .setProductId(PRODUCT).setProductType(BillingClient.ProductType.SUBS).build()
        val params = QueryProductDetailsParams.newBuilder().setProductList(listOf(item)).build()
        billing.queryProductDetailsAsync(params) { result, data ->
            product = if (result.responseCode == OK) {
                data.productDetailsList.firstOrNull { it.productId == PRODUCT }
            } else null
            offer = product?.annualOffer()
        }
        val purchases = QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.SUBS).build()
        billing.queryPurchasesAsync(purchases) { result, items ->
            if (result.responseCode == OK) process(items, restore, fullQuery = true)
            else if (restore) show("storeerror")
        }
    }

    private fun process(items: List<Purchase>, feedback: Boolean, fullQuery: Boolean) {
        val matches = items.filter { PRODUCT in it.products && it.packageName == host.packageName }
        val owned = matches.firstOrNull { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        val pending = matches.any { it.purchaseState == Purchase.PurchaseState.PENDING }
        val next = entitlement(owned != null, pending, fullQuery)
        if (next != null) {
            pro = next
            prefs.edit().putBoolean("pro", next).apply()
            if (feedback) show(if (next) "active" else "notfound")
        } else if (feedback && pending) show("pending")
        if (owned != null && !owned.isAcknowledged) {
            val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(owned.purchaseToken).build()
            billing.acknowledgePurchase(params) { if (it.responseCode != OK) show("storeerror") }
        }
    }

    override fun onPurchasesUpdated(result: BillingResult, purchases: MutableList<Purchase>?) {
        busy = false
        when (result.responseCode) {
            OK -> process(purchases.orEmpty(), feedback = true, fullQuery = false)
            ITEM_ALREADY_OWNED -> connect(true)
            USER_CANCELED -> Unit
            else -> show("storeerror")
        }
    }

    fun buy() {
        if (busy || pro) return
        val details = product
        val selected = offer
        if (details == null || selected == null || !billing.isReady) {
            connect()
            show("storeerror")
            return
        }
        val item = BillingFlowParams.ProductDetailsParams.newBuilder()
            .setProductDetails(details).setOfferToken(selected.token).build()
        val flow = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(item)).build()
        busy = true
        val result = billing.launchBillingFlow(host, flow)
        if (result.responseCode != OK) {
            busy = false
            if (result.responseCode == ITEM_ALREADY_OWNED) connect(true)
            else if (result.responseCode != USER_CANCELED) show("storeerror")
        }
    }

    fun close() = billing.endConnection()
}
