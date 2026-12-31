package com.laura.piperule

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.content.SharedPreferences
import androidx.compose.runtime.*
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.*
import com.laura.piperule.R.string as S

class BillingManager(private val activity: Activity,private val prefs:SharedPreferences) : PurchasesUpdatedListener {
    companion object { const val ID="com.coinnaut.piperule.pro_yearly" }
    var pro by mutableStateOf(prefs.getBoolean(ID,false))
        private set
    var status by mutableIntStateOf(0)
    private var product: ProductDetails? = null
    private var plan by mutableStateOf<Plan?>(null)
    val price get() = plan?.price ?: "$14.99"
    val hasFreeTrial: Boolean get() = plan?.hasFreeTrial == true
    val weeklyTrial get() = hasFreeTrial && (plan?.trialPeriod == "P7D" || plan?.trialPeriod == "P1W")
    val period get() = plan?.period ?: "P1Y"
    val annual get() = period == "P1Y"

    fun manageSubscription() {
        val url = "https://play.google.com/store/account/subscriptions?sku=$ID&package=${activity.packageName}"
        runCatching { activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
            .onFailure { status = S.failed }
    }
    private var connecting=false
    private val client=BillingClient.newBuilder(activity.applicationContext)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().enablePrepaidPlans().build())
        .enableAutoServiceReconnection().setListener(this).build()

    fun refresh(manual:Boolean=false) {
        if (client.isReady) { query(manual);return }
        if(connecting) return
        connecting=true
        client.startConnection(object:BillingClientStateListener {
            override fun onBillingSetupFinished(result:BillingResult) {
                connecting=false
                if(result.responseCode==OK) query(manual) else if(manual) status=S.failed
            }
            override fun onBillingServiceDisconnected() { connecting=false }
        })
    }
    private fun query(manual:Boolean) {
        val item=QueryProductDetailsParams.Product.newBuilder().setProductId(ID)
            .setProductType(BillingClient.ProductType.SUBS).build()
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(listOf(item)).build()) { result, data ->
            if(result.responseCode==OK) {
                product=data.productDetailsList.firstOrNull { it.productId==ID }
                plan = product?.selectedPlan()
            }
        }
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.SUBS).build()) { r,list ->
            if(r.responseCode==OK) {
                process(list, manual, fullQuery = true)
            } else if(manual) status=S.failed
        }
    }

    private fun process(items: List<Purchase>, manual: Boolean, fullQuery: Boolean) {
        val matching = items.filter { ID in it.products && it.packageName == activity.packageName }
        val owned = matching.firstOrNull { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        val pending = matching.any { it.purchaseState == Purchase.PurchaseState.PENDING }
        val next = entitlement(owned != null, pending, fullQuery)
        if (next == null) {
            if (pending && (manual || !fullQuery)) status = S.pending
            return
        }
        pro = next
        prefs.edit().putBoolean(ID, next).apply()
        status = when {
            !manual -> 0
            next -> S.active
            else -> S.none_found
        }
        if (owned != null && !owned.isAcknowledged) {
            val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(owned.purchaseToken).build()
            client.acknowledgePurchase(params) { if (it.responseCode != OK) status = S.failed }
        }
    }
    fun buy() {
        if (pro) return
        val p=product
        val token = plan?.token
        if(p==null || token == null || !client.isReady) {refresh(); status=S.failed;return}
        val item=BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(p).setOfferToken(token).build()
        val params=BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(item)).build()
        val result=client.launchBillingFlow(activity,params)
        if(result.responseCode==ITEM_ALREADY_OWNED) refresh(true)
        else if(result.responseCode!=OK && result.responseCode!=USER_CANCELED) status=S.failed
    }
    override fun onPurchasesUpdated(result:BillingResult,purchases:MutableList<Purchase>?) {
        when(result.responseCode) {
            OK -> process(purchases.orEmpty(), manual = false, fullQuery = false)
            USER_CANCELED -> status=0
            ITEM_ALREADY_OWNED -> refresh(true)
            else -> status=S.failed
        }
    }
    fun close() = client.endConnection()
}
