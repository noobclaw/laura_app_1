package com.lauraco.leafvox

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.OK

private data class SubscriptionOffer(
    val details: ProductDetails,
    val offerToken: String,
    val formattedPrice: String,
    val hasFreeTrial: Boolean
)

class StoreManager(context: Context) : PurchasesUpdatedListener {
    companion object {
        const val YEARLY_PRODUCT_ID = "com.lauraco.leafvox.pro_yearly"

        private fun isYearly(products: List<String>) = products.singleOrNull() == YEARLY_PRODUCT_ID

        fun isValidSubscriptionPurchase(
            purchaseState: Int,
            isAcknowledged: Boolean,
            products: List<String>,
            packageName: String,
            expectedPackage: String
        ): Boolean = purchaseState == Purchase.PurchaseState.PURCHASED && isAcknowledged &&
            packageName == expectedPackage && isYearly(products)
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val expectedPackage = context.packageName
    private val prefs = context.getSharedPreferences("store", Context.MODE_PRIVATE)
    var pro by mutableStateOf(
        prefs.getBoolean("pro", false) && prefs.getString("subscriptionPlan", null) == YEARLY_PRODUCT_ID
    )
        private set
    private var yearlyOffer by mutableStateOf<SubscriptionOffer?>(null)
    val yearlyPrice get() = yearlyOffer?.formattedPrice
    val yearlyHasFreeTrial get() = yearlyOffer?.hasFreeTrial == true
    var loadingProducts by mutableStateOf(true)
        private set
    var purchasing by mutableStateOf(false)
        private set
    var restoring by mutableStateOf(false)
        private set
    var failed by mutableStateOf(false)
    var statusRes by mutableStateOf(0)

    private var connecting = false
    private var queryingProducts = false
    private var queryVersion = 0
    private val acknowledging = mutableSetOf<String>()
    private val client = BillingClient.newBuilder(context)
        .setListener(this)
        .enableAutoServiceReconnection()
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().enablePrepaidPlans().build())
        .build()

    fun connect() {
        if (client.isReady) {
            loadProducts()
            restore()
            return
        }
        if (connecting) return
        connecting = true
        loadingProducts = true
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingServiceDisconnected() = Unit
            override fun onBillingSetupFinished(result: BillingResult) {
                mainHandler.post {
                    connecting = false
                    if (result.responseCode == OK) {
                        loadProducts()
                        restore()
                    } else {
                        loadingProducts = false
                        if (restoring) failed = true
                        restoring = false
                    }
                }
            }
        })
    }

    private fun selectOffer(details: ProductDetails): SubscriptionOffer? {
        val candidates = details.subscriptionOfferDetails.orEmpty().mapNotNull { offer ->
            val phases = offer.pricingPhases.pricingPhaseList
            val recurring = phases.lastOrNull() ?: return@mapNotNull null
            if (recurring.billingPeriod != "P1Y" || recurring.priceAmountMicros <= 0L ||
                recurring.recurrenceMode != ProductDetails.RecurrenceMode.INFINITE_RECURRING ||
                offer.offerToken.isBlank()) return@mapNotNull null
            val trial = phases.firstOrNull()?.takeIf { it.priceAmountMicros == 0L }
            // Only advertise a week when the offer goes directly from seven free days to the shown price.
            val hasFreeTrial = phases.size == 2 && trial != null &&
                trial.billingPeriod in setOf("P1W", "P7D") &&
                (trial.recurrenceMode == ProductDetails.RecurrenceMode.NON_RECURRING || trial.billingCycleCount == 1)
            if (!hasFreeTrial && (phases.size != 1 || offer.offerId != null)) return@mapNotNull null
            SubscriptionOffer(details, offer.offerToken, recurring.formattedPrice, hasFreeTrial)
        }
        return candidates.firstOrNull { it.hasFreeTrial } ?: candidates.firstOrNull()
    }

    private fun loadProducts() {
        if (queryingProducts) return
        queryingProducts = true
        loadingProducts = true
        val request = QueryProductDetailsParams.Product.newBuilder()
            .setProductId(YEARLY_PRODUCT_ID).setProductType(BillingClient.ProductType.SUBS).build()
        val params = QueryProductDetailsParams.newBuilder().setProductList(listOf(request)).build()
        client.queryProductDetailsAsync(params) { result, response ->
            mainHandler.post {
                queryingProducts = false
                loadingProducts = false
                yearlyOffer = if (result.responseCode == OK) {
                    response.productDetailsList.firstOrNull { it.productId == YEARLY_PRODUCT_ID }
                        ?.let(::selectOffer)
                } else null
            }
        }
    }

    fun buy(activity: Activity) {
        if (purchasing || pro || loadingProducts) return
        val offer = yearlyOffer ?: run { connect(); return }
        val item = BillingFlowParams.ProductDetailsParams.newBuilder()
            .setProductDetails(offer.details).setOfferToken(offer.offerToken).build()
        val flow = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(item)).build()
        purchasing = true
        when (client.launchBillingFlow(activity, flow).responseCode) {
            OK -> return
            BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED -> restore()
            BillingClient.BillingResponseCode.USER_CANCELED -> Unit
            else -> { failed = true; connect() }
        }
        purchasing = false
    }

    fun manageSubscriptions(activity: Activity) {
        val uri = Uri.parse("https://play.google.com/store/account/subscriptions?sku=$YEARLY_PRODUCT_ID&package=${activity.packageName}")
        runCatching { activity.startActivity(Intent(Intent.ACTION_VIEW, uri)) }.onFailure { failed = true }
    }

    fun restorePurchases() {
        if (restoring) return
        restoring = true
        restore()
    }

    fun restore() {
        if (!client.isReady) { connect(); return }
        val version = ++queryVersion
        val params = QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.SUBS).build()
        client.queryPurchasesAsync(params) { result, purchases ->
            mainHandler.post {
                if (version != queryVersion) return@post
                if (result.responseCode == OK) {
                    processPurchases(purchases, fullQuery = true)
                } else if (restoring) {
                    restoring = false
                    failed = true
                }
            }
        }
    }

    private fun updateProEntitlement(enabled: Boolean) {
        val lostAccess = pro && !enabled
        pro = enabled
        prefs.edit().putBoolean("pro", enabled)
            .putString("subscriptionPlan", if (enabled) YEARLY_PRODUCT_ID else null).apply()
        if (lostAccess) {
            // Trial eligibility and offer tokens may have changed during the subscription.
            yearlyOffer = null
            loadProducts()
        }
    }

    private fun finishRestore() {
        if (!restoring || acknowledging.isNotEmpty()) return
        restoring = false
        if (!failed && statusRes != R.string.pending) {
            statusRes = if (pro) R.string.active_pro else R.string.no_purchase
        }
    }

    // Query results are authoritative. Purchase updates only describe changed items.
    private fun processPurchases(purchases: List<Purchase>, fullQuery: Boolean) {
        val subscriptions = purchases.filter { purchase ->
            purchase.packageName == expectedPackage && isYearly(purchase.products)
        }
        val paid = subscriptions.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        if (fullQuery) {
            // Ignore late acknowledgements for tokens Play no longer returns.
            acknowledging.retainAll(paid.map { it.purchaseToken }.toSet())
            if (paid.none { it.isAcknowledged }) updateProEntitlement(false)
        }
        if (subscriptions.any { it.purchaseState == Purchase.PurchaseState.PENDING }) {
            statusRes = R.string.pending
        }
        for (purchase in paid) {
            if (purchase.isAcknowledged) {
                acknowledging.remove(purchase.purchaseToken)
                grant(purchase, purchase.isAcknowledged)
            } else if (acknowledging.add(purchase.purchaseToken)) {
                val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build()
                client.acknowledgePurchase(params) { ackResult ->
                    mainHandler.post {
                        if (!acknowledging.remove(purchase.purchaseToken)) return@post
                        if (ackResult.responseCode == OK) {
                            grant(purchase, acknowledged = true)
                        } else {
                            failed = true
                        }
                        finishRestore()
                    }
                }
            }
        }
        finishRestore()
    }

    private fun grant(purchase: Purchase, acknowledged: Boolean) {
        if (isValidSubscriptionPurchase(purchase.purchaseState, acknowledged, purchase.products,
                purchase.packageName, expectedPackage)) {
            updateProEntitlement(true)
        }
    }

    override fun onPurchasesUpdated(result: BillingResult, purchases: MutableList<Purchase>?) {
        mainHandler.post {
            purchasing = false
            when (result.responseCode) {
                OK -> {
                    // A query started before checkout may still report an empty list.
                    queryVersion++
                    processPurchases(purchases.orEmpty(), fullQuery = false)
                    restore()
                }
                BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED -> restore()
                BillingClient.BillingResponseCode.USER_CANCELED -> Unit
                else -> failed = true
            }
        }
    }
}
