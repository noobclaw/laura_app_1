package com.lauraco.panlio

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.*
import com.android.billingclient.api.*

const val privacyURL="https://256btc.com/privacy/"
const val termsURL="https://play.google.com/about/play-terms/"
enum class Tier {
    annual,monthly,lifetime;
    val id get()="com.lauraco.panlio.pro."+name
    fun cta(eligible:Boolean) = when {
        this==lifetime -> "unlock"
        this==annual && eligible -> "trial_cta"
        else -> "subscribe"
    }
}
class SubscriptionStore(context:Context): PurchasesUpdatedListener {
    private val prefs=context.getSharedPreferences("entitlements",Context.MODE_PRIVATE)
    private val subs=BillingClient.ProductType.SUBS
    private val once=BillingClient.ProductType.INAPP
    private val client=BillingClient.newBuilder(context).setListener(this).enableAutoServiceReconnection()
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build()).build()
    private val products=mutableStateMapOf<Tier,ProductDetails>()
    private val owned=mutableStateMapOf<String,Tier>()
    private val verified=mutableStateListOf<String>()
    private var connecting=false
    private var generation=0
    var fetching by mutableStateOf(true)
        private set
    var restoring by mutableStateOf(false)
        private set
    var restoreResult by mutableStateOf<String?>(null)
        private set
    private var failure by mutableStateOf(false)
    var failed: Boolean
        get() = failure
        private set(value) {
            failure = value
            if (value) {
                fetching = false
                restoring = false
            }
        }
    var busy by mutableStateOf(false)
    val active get()=owned[once] ?: owned[subs]
    val pro get()=active!=null
    val ready get()=subs in verified && once in verified && !busy
    init {
        for(type in listOf(subs,once)) {
            val entry=Tier.entries.firstOrNull { it.name==prefs.getString(type,null) }
            if(entry!=null && (type==once || System.currentTimeMillis() in prefs.getLong("last",0)..prefs.getLong("last",0)+86400000L)) owned[type]=entry
        }
    }
    private fun offer(tier:Tier):ProductDetails.SubscriptionOfferDetails? {
        val offers=products[tier]?.subscriptionOfferDetails.orEmpty()
        val period=if(tier==Tier.annual) "P1Y" else "P1M"
        return offers.filter { it.pricingPhases.pricingPhaseList.lastOrNull()?.billingPeriod==period }
            .filter {
                val phases=it.pricingPhases.pricingPhaseList
                phases.size==1 || (tier==Tier.annual && phases.size==2 && phases.first().priceAmountMicros==0L &&
                    phases.first().billingPeriod in setOf("P1W","P7D") && phases.first().billingCycleCount==1)
            }.maxByOrNull { it.pricingPhases.pricingPhaseList.size }
    }
    val eligible get()=offer(Tier.annual)?.pricingPhases?.pricingPhaseList?.size==2
    fun price(tier:Tier):String? = if(tier==Tier.lifetime) products[tier]?.oneTimePurchaseOfferDetailsList?.firstOrNull()?.formattedPrice
        else offer(tier)?.pricingPhases?.pricingPhaseList?.lastOrNull()?.formattedPrice
    fun restore() {
        restoring = true
        restoreResult = null
        connect()
    }

    fun connect() {
        fetching = true
        if(client.isReady) { refresh(); return }
        if(connecting) return
        connecting=true
        client.startConnection(object:BillingClientStateListener {
            override fun onBillingServiceDisconnected() { connecting=false; verified.clear(); failed=true }
            override fun onBillingSetupFinished(result:BillingResult) {
                connecting=false
                if(result.responseCode==BillingClient.BillingResponseCode.OK) refresh() else failed=true
            }
        })
    }
    private fun refresh() {
        var remaining = 2
        val ticket=++generation
        verified.clear()
        failed=false
        for(type in listOf(subs,once)) {
            val tiers=Tier.entries.filter { (it==Tier.lifetime)==(type==once) }
            val requests=tiers.map { QueryProductDetailsParams.Product.newBuilder().setProductId(it.id).setProductType(type).build() }
            client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(requests).build()) { result,details ->
                if(ticket==generation) {
                    if(result.responseCode!=BillingClient.BillingResponseCode.OK) failed=true
                    for(tier in tiers) {
                        products.remove(tier)
                        details.productDetailsList.firstOrNull { it.productId==tier.id }?.let { products[tier]=it }
                    }
                    remaining--
                    if (remaining == 0) fetching = false
                }
            }
            client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(type).build()) { result,purchases ->
                if(ticket!=generation) return@queryPurchasesAsync
                if(result.responseCode!=BillingClient.BillingResponseCode.OK) { failed=true; return@queryPurchasesAsync }
                val paid=purchases.filter { p -> p.purchaseState==Purchase.PurchaseState.PURCHASED && tiers.any { it.id in p.products } }
                val tier=tiers.firstOrNull { t -> paid.any { t.id in it.products } }
                if(tier==null) owned.remove(type) else owned[type]=tier
                prefs.edit().putString(type,tier?.name).apply()
                if(type==subs) prefs.edit().putLong("last",System.currentTimeMillis()).apply()
                verified.add(type)
                if (restoring && verified.size == 2) {
                    restoreResult = if (pro) "restored" else "none_restored"
                    restoring = false
                }
                paid.filterNot { it.isAcknowledged }.forEach { p ->
                    client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(p.purchaseToken).build()) {
                        if(it.responseCode!=BillingClient.BillingResponseCode.OK) failed=true
                    }
                }
            }
        }
    }
    fun buy(activity:Activity,tier:Tier) {
        if(!ready || pro || price(tier)==null) return
        val item=products[tier] ?: return
        val params=BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(item)
        val token=if(tier==Tier.lifetime) item.oneTimePurchaseOfferDetailsList?.firstOrNull()?.offerToken else offer(tier)?.offerToken
        token?.let { params.setOfferToken(it) }
        busy=true
        if(client.launchBillingFlow(activity,BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(params.build())).build()).responseCode!=BillingClient.BillingResponseCode.OK) {
            failed=true; busy=false
        }
    }
    override fun onPurchasesUpdated(result:BillingResult,purchases:MutableList<Purchase>?) {
        busy=false
        when(result.responseCode) {
            BillingClient.BillingResponseCode.OK,BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED -> connect()
            BillingClient.BillingResponseCode.USER_CANCELED -> Unit
            else -> failed=true
        }
    }
    fun manage(activity:Activity) {
        activity.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("https://play.google.com/store/account/subscriptions?package=com.lauraco.panlio")))
    }
    fun close() = client.endConnection()
}
