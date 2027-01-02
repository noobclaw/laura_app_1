package com.laura.reefledger

import android.app.Activity
import android.content.Intent
import android.net.Uri
import com.android.billingclient.api.BillingClient.BillingResponseCode.*
import androidx.compose.runtime.*
import com.android.billingclient.api.*

class Store(private val host: Activity, private val message: (String) -> Unit) : PurchasesUpdatedListener {
    private val prefs = host.getSharedPreferences("store", 0)
    var pro by mutableStateOf(prefs.getBoolean("owned", false))
        private set
    private fun show(key: String) = message(key)

    fun manageSubscription() {
        val url = "https://play.google.com/store/account/subscriptions?sku=$PRODUCT&package=${host.packageName}"
        runCatching { host.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
            .onFailure { show("store") }
    }

    private var product: ProductDetails? = null
    private var offer by mutableStateOf<Offer?>(null)
    val price get() = offer?.price ?: "$12.99"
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
                    if (restoreRequested) show("store")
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
            else if (restore) show("store")
        }
    }

    private fun process(items: List<Purchase>, feedback: Boolean, fullQuery: Boolean) {
        val matches = items.filter { PRODUCT in it.products && it.packageName == host.packageName }
        val owned = matches.firstOrNull { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        val pending = matches.any { it.purchaseState == Purchase.PurchaseState.PENDING }
        val next = entitlement(owned != null, pending, fullQuery)
        if (next != null) {
            pro = next
            prefs.edit().putBoolean("owned", next).apply()
            if (feedback) show(if (next) "active" else "none")
        } else if (feedback && pending) show("pending")
        if (owned != null && !owned.isAcknowledged) {
            val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(owned.purchaseToken).build()
            billing.acknowledgePurchase(params) { if (it.responseCode != OK) show("store") }
        }
    }

    override fun onPurchasesUpdated(result: BillingResult, purchases: MutableList<Purchase>?) {
        busy = false
        when (result.responseCode) {
            OK -> process(purchases.orEmpty(), feedback = true, fullQuery = false)
            ITEM_ALREADY_OWNED -> connect(true)
            USER_CANCELED -> Unit
            else -> show("store")
        }
    }

    fun buy() {
        if (busy || pro) return
        val details = product
        val selected = offer
        if (details == null || selected == null || !billing.isReady) {
            connect()
            show("store")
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
            else if (result.responseCode != USER_CANCELED) show("store")
        }
    }

    fun close() = billing.endConnection()
}
