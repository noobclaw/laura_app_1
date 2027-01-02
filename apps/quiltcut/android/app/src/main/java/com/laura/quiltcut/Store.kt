package com.laura.quiltcut

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.*
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.*

class Store(private val host:Activity) : PurchasesUpdatedListener {
    private val prefs=host.getSharedPreferences("store",0)
    var pro by mutableStateOf(prefs.getBoolean(SKU,false))
        private set
    var status by mutableStateOf("")
        private set
    var busy by mutableStateOf(false)
        private set
    private fun feedback(key: String) { status = key }
    private fun openLink(url: String) {
        runCatching { host.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
            .onFailure { feedback("error") }
    }
    fun manageSubscription() = openLink(
        "https://play.google.com/store/account/subscriptions?sku=$SKU&package=${host.packageName}"
    )

    private data class Listing(val product: ProductDetails, val plan: AnnualPlan)
    private var listing by mutableStateOf<Listing?>(null)
    val price get() = listing?.plan?.price ?: "$14.99"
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
            status = ""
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
                if (result.responseCode == OK) refresh() else finishRestore("error")
            }
            override fun onBillingServiceDisconnected() {
                connecting = false
                if (!closed) finishRestore("error")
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
                else finishRestore("error")
            }
        }
    }

    private fun accept(items: List<Purchase>, full: Boolean) {
        val matching = items.filter { SKU in it.products && it.packageName == host.packageName }
        val owned = matching.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        val pending = matching.any { it.purchaseState == Purchase.PurchaseState.PENDING }
        entitlementUpdate(owned.isNotEmpty(), pending, full)?.let { active ->
            pro = active
            prefs.edit().putBoolean(SKU, active).apply()
        }
        val message = when {
            owned.isNotEmpty() -> ""
            pending -> "pending"
            else -> "none"
        }
        if (full && !restoring) {
            status = if (pending && owned.isEmpty()) "pending" else ""
        } else if (restoring) finishRestore(message) else feedback(message)
        owned.filterNot { it.isAcknowledged }.forEach { purchase ->
            val ack = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build()
            client.acknowledgePurchase(ack) { result ->
                if (result.responseCode != OK) host.runOnUiThread { if (!closed) feedback("error") }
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
            else -> feedback("error")
        }
    }

    fun buy() {
        if (busy || pro || closed) return
        status = ""
        val current = listing
        if (current == null || !client.isReady) {
            connect()
            feedback("error")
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
            if (result.responseCode == ITEM_ALREADY_OWNED) connect(true) else feedback("error")
        }
    }

    fun close() {
        closed = true
        client.endConnection()
    }
}
