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

enum class SubscriptionPlan(val productId: String) {
    YEARLY("com.lauraco.leafvox.pro_yearly"),
    MONTHLY("com.lauraco.leafvox.pro_monthly")
}

private data class SubscriptionOffer(
    val details: ProductDetails,
    val offerToken: String,
    val formattedPrice: String,
    val hasFreeTrial: Boolean
)

class StoreManager(context: Context) : PurchasesUpdatedListener {
    companion object {
        const val YEARLY_PRODUCT_ID = "com.lauraco.leafvox.pro_yearly"
        const val MONTHLY_PRODUCT_ID = "com.lauraco.leafvox.pro_monthly"
        val PRODUCT_IDS = setOf(YEARLY_PRODUCT_ID, MONTHLY_PRODUCT_ID)

        fun isValidSubscriptionPurchase(
            purchaseState: Int,
            isAcknowledged: Boolean,
            products: List<String>,
            packageName: String,
            expectedPackage: String
        ): Boolean = purchaseState == Purchase.PurchaseState.PURCHASED && isAcknowledged &&
            packageName == expectedPackage && products.any { it in PRODUCT_IDS }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val expectedPackage = context.packageName
    private val prefs = context.getSharedPreferences("store", Context.MODE_PRIVATE)
    var activePlan by mutableStateOf(SubscriptionPlan.entries.firstOrNull {
        prefs.getBoolean("pro", false) && it.productId == prefs.getString("subscriptionPlan", null)
    })
        private set
    val pro get() = activePlan != null
    private var offers by mutableStateOf<Map<SubscriptionPlan, SubscriptionOffer>>(emptyMap())
    val yearlyPrice get() = offers[SubscriptionPlan.YEARLY]?.formattedPrice
    val monthlyPrice get() = offers[SubscriptionPlan.MONTHLY]?.formattedPrice
    val yearlyHasFreeTrial get() = offers[SubscriptionPlan.YEARLY]?.hasFreeTrial == true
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

    private fun selectOffer(plan: SubscriptionPlan, details: ProductDetails): SubscriptionOffer? {
        val period = if (plan == SubscriptionPlan.YEARLY) "P1Y" else "P1M"
        val candidates = details.subscriptionOfferDetails.orEmpty().mapNotNull { offer ->
            val phases = offer.pricingPhases.pricingPhaseList
            val recurring = phases.lastOrNull { it.priceAmountMicros > 0L } ?: return@mapNotNull null
            if (recurring.billingPeriod != period ||
                recurring.recurrenceMode != ProductDetails.RecurrenceMode.INFINITE_RECURRING ||
                offer.offerToken.isBlank()) return@mapNotNull null
            val trial = phases.firstOrNull()?.takeIf { it.priceAmountMicros == 0L }
            // Only advertise a week when the offer goes directly from seven free days to the shown price.
            val hasFreeTrial = plan == SubscriptionPlan.YEARLY && phases.size == 2 && trial != null &&
                trial.billingPeriod in setOf("P1W", "P7D") &&
                (trial.recurrenceMode == ProductDetails.RecurrenceMode.NON_RECURRING || trial.billingCycleCount == 1)
            if (!hasFreeTrial && offer.offerId != null) return@mapNotNull null
            SubscriptionOffer(details, offer.offerToken, recurring.formattedPrice, hasFreeTrial)
        }
        return candidates.firstOrNull { it.hasFreeTrial } ?: candidates.firstOrNull()
    }

    private fun loadProducts() {
        if (queryingProducts) return
        queryingProducts = true
        loadingProducts = true
        val requests = PRODUCT_IDS.map { id ->
            QueryProductDetailsParams.Product.newBuilder()
                .setProductId(id).setProductType(BillingClient.ProductType.SUBS).build()
        }
        val params = QueryProductDetailsParams.newBuilder().setProductList(requests).build()
        client.queryProductDetailsAsync(params) { result, response ->
            mainHandler.post {
                queryingProducts = false
                loadingProducts = false
                if (result.responseCode == OK) {
                    offers = response.productDetailsList.mapNotNull { details ->
                        val plan = SubscriptionPlan.entries.firstOrNull { it.productId == details.productId }
                            ?: return@mapNotNull null
                        selectOffer(plan, details)?.let { plan to it }
                    }.toMap()
                }
            }
        }
    }

    fun buy(activity: Activity, plan: SubscriptionPlan) {
        if (purchasing || pro) return
        val offer = offers[plan] ?: run { connect(); return }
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
        val uri = Uri.parse("https://play.google.com/store/account/subscriptions?package=${activity.packageName}")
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

    private fun setPlan(plan: SubscriptionPlan?) {
        val lostAccess = pro && plan == null
        activePlan = plan
        prefs.edit().putBoolean("pro", pro).putString("subscriptionPlan", plan?.productId).apply()
        if (lostAccess) {
            // Trial eligibility and offer tokens may have changed during the subscription.
            offers = emptyMap()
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
            purchase.packageName == expectedPackage && purchase.products.any { it in PRODUCT_IDS }
        }
        val paid = subscriptions.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        if (fullQuery) {
            // Ignore late acknowledgements for tokens Play no longer returns.
            acknowledging.retainAll(paid.map { it.purchaseToken }.toSet())
            if (paid.none { it.isAcknowledged }) setPlan(null)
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
            setPlan(SubscriptionPlan.entries.first { it.productId in purchase.products })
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
