package com.laura.bendsheet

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
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.File
import java.util.Locale

val languages = listOf("en","zh-Hans","zh-Hant","es","de","fr","ja","ko","pt","it")
val languageNames = listOf("English","简体中文","繁體中文","Español","Deutsch","Français","日本語","한국어","Português","Italiano")
private fun initialLanguage(): String {
    val l = Locale.getDefault()
    return when(l.language) {
        "zh" -> if(l.script=="Hant" || l.country in setOf("TW","HK","MO")) languages[2] else languages[1]
        "pt" -> "pt"
        else -> languages.firstOrNull { it==l.language } ?: "en"
    }
}
class Store(val host: Activity) : PurchasesUpdatedListener {
    private val prefs = host.getSharedPreferences("bendsheet",Context.MODE_PRIVATE)
    var lang by mutableStateOf(prefs.getString("lang",null) ?: initialLanguage())
    var metric by mutableStateOf(prefs.getBoolean("metric",false))
    var pro by mutableStateOf(prefs.getBoolean("pro",false))
        private set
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
    fun privacy() = openLink("https://256btc.com/privacy/bendsheet/?lang=$lang")


    private val file = AtomicFile(File(host.noBackupFilesDir,"library.json"))
    private var damaged=false
    private val archive=Json { encodeDefaults=true }
    var library by mutableStateOf(try {
        if(file.baseFile.exists() || File(file.baseFile.path+".bak").exists()) {
            archive.decodeFromString<Library>(file.readFully().decodeToString()).also { data ->
                require(data.jobs.all { j -> j.versions.isNotEmpty() && j.versions.all { it.pattern()!=null } })
                require(data.cards.all { it.material in materials.indices && it.die>0 })
            }
        } else Library()
    } catch (_:Exception) {
        damaged=true
        notifyUser("fileerror")
        Library()
    })
        private set
    var part by mutableStateOf(Part())
    var page by mutableIntStateOf(0)
    var title by mutableStateOf("")
    var selected by mutableStateOf("")
    val project get()=library.jobs.find { it.name==selected } ?: library.jobs.firstOrNull()
    fun premium(action:()->Unit) { if(pro) action() else page=3 }
    fun save(name:String) {
        val next=library.saving(name,part,pro)
        if(next==null) { page=3; return }
        if(write(next)) { selected=name; title=name; page=2 }
    }
    fun write(next:Library):Boolean {
        if(damaged) { notifyUser("fileerror"); return false }
        return try {
            val bytes=archive.encodeToString(next).encodeToByteArray()
            val out=file.startWrite()
            try { out.write(bytes); file.finishWrite(out) }
            catch(e:Exception){ file.failWrite(out); throw e }
            library=next
            true
        } catch(_:Exception) { notifyUser("fileerror"); false }
    }
    var coupon by mutableStateOf(listOf(98.95078,1.5875,50.8,50.8,1.1684,90.0,12.0))
    var metal by mutableIntStateOf(1)
    fun saveDraft(bundle:android.os.Bundle) {
        bundle.putString("part",Json.encodeToString(part))
        bundle.putInt("page",page)
        bundle.putString("title",title)
        bundle.putInt("metal",metal)
        bundle.putString("selected",selected)
        bundle.putDoubleArray("coupon",coupon.toDoubleArray())
    }
    fun restoreDraft(b:android.os.Bundle) {
        part=Json.decodeFromString<Part>(b.getString("part") ?: return)
        page=b.getInt("page")
        title=b.getString("title").orEmpty()
        metal=b.getInt("metal")
        selected=b.getString("selected").orEmpty()
        coupon=b.getDoubleArray("coupon")?.toList() ?: coupon
    }
    private fun feedback(key: String) = notifyUser(key)
    fun manageSubscription() = openLink(
        "https://play.google.com/store/account/subscriptions?sku=$SKU&package=${host.packageName}"
    )

    private data class Listing(val product: ProductDetails, val plan: AnnualPlan)
    private var listing by mutableStateOf<Listing?>(null)
    val price get() = listing?.plan?.price ?: "$19.99"
    val hasFreeTrial get() = listing?.plan?.hasFreeTrial == true

    private val client = BillingClient.newBuilder(host).setListener(this)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder()
            .enableOneTimeProducts().enablePrepaidPlans().build())
        .enableAutoServiceReconnection()
        .build()
    private var connecting = false
    private var closed = false
    private var restoring = false
    private var revision = 0

    fun connect(restore: Boolean = false) {
        if (closed) return
        if (restore) {
            if (busy) return
            restoring = true
            busy = true
        }
        if (client.isReady) { refresh(); return }
        if (connecting) return
        connecting = true
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                connecting = false
                if (closed) return
                if (result.responseCode == OK) refresh() else finishRestore("storeerror")
            }
            override fun onBillingServiceDisconnected() {
                connecting = false
                if (!closed) finishRestore("storeerror")
            }
        })
    }

    private fun finishRestore(message: String) {
        if (!restoring) return
        restoring = false
        busy = false
        feedback(message)
    }

    private fun refresh() {
        val request = ++revision
        val item = QueryProductDetailsParams.Product.newBuilder().setProductId(SKU)
            .setProductType(BillingClient.ProductType.SUBS).build()
        val detailsQuery = QueryProductDetailsParams.newBuilder().setProductList(listOf(item)).build()
        client.queryProductDetailsAsync(detailsQuery) { result, data ->
            host.runOnUiThread {
                if (closed || request != revision) return@runOnUiThread
                val product = data.productDetailsList.firstOrNull { it.productId == SKU }
                listing = if (result.responseCode == OK && product != null) {
                    val offers = product.subscriptionOfferDetails.orEmpty().map { offer ->
                        Offer(offer.offerToken, offer.offerId, offer.pricingPhases.pricingPhaseList.map {
                            Phase(it.billingPeriod, it.priceAmountMicros, it.formattedPrice,
                                it.recurrenceMode == ProductDetails.RecurrenceMode.INFINITE_RECURRING,
                                it.billingCycleCount)
                        })
                    }
                    annualPlan(offers)?.let { Listing(product, it) }
                } else null
            }
        }
        val query = QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.SUBS).build()
        client.queryPurchasesAsync(query) { result, items ->
            host.runOnUiThread {
                if (closed || request != revision) return@runOnUiThread
                if (result.responseCode == OK) accept(items, full = true)
                else finishRestore("storeerror")
            }
        }
    }

    private fun accept(items: List<Purchase>, full: Boolean) {
        val matching = items.filter { SKU in it.products && it.packageName == host.packageName }
        val owned = matching.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        val pending = matching.any { it.purchaseState == Purchase.PurchaseState.PENDING }
        entitlementUpdate(owned.isNotEmpty(), pending, full)?.let { active ->
            pro = active
            prefs.edit().putBoolean("pro", active).apply()
        }
        val message = when {
            owned.isNotEmpty() -> "active"
            pending -> "pending"
            else -> "notfound"
        }
        if (full || restoring) finishRestore(message) else feedback(message)
        owned.filterNot { it.isAcknowledged }.forEach { purchase ->
            val ack = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build()
            client.acknowledgePurchase(ack) { result ->
                if (result.responseCode != OK) host.runOnUiThread { if (!closed) feedback("storeerror") }
            }
        }
    }

    override fun onPurchasesUpdated(result: BillingResult, purchases: MutableList<Purchase>?) {
        if (closed) return
        busy = false
        when (result.responseCode) {
            OK -> {
                // An older snapshot must not revoke a purchase just delivered by Play.
                revision++
                accept(purchases.orEmpty(), full = false)
            }
            ITEM_ALREADY_OWNED -> connect(true)
            USER_CANCELED -> Unit
            else -> feedback("storeerror")
        }
    }

    fun buy() {
        if (busy || pro || closed) return
        val current = listing
        if (current == null || !client.isReady) {
            connect()
            feedback("storeerror")
            return
        }
        val offer = current.plan
        val product = BillingFlowParams.ProductDetailsParams.newBuilder()
            .setProductDetails(current.product).setOfferToken(offer.offerToken).build()
        busy = true
        val flow = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(product)).build()
        val result = client.launchBillingFlow(host, flow)
        if (result.responseCode != OK) {
            busy = false
            if (result.responseCode == ITEM_ALREADY_OWNED) connect(true) else feedback("storeerror")
        }
    }

    fun close() {
        closed = true
        client.endConnection()
    }
}
