package com.lauraco.cueweave

import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.*

enum class SubscriptionPlan(val productId: String) {
    YEARLY(Store.YEARLY_PRODUCT_ID),
    MONTHLY(Store.MONTHLY_PRODUCT_ID)
}

class Store(private val host: MainActivity, private val message: (Int) -> Unit) : PurchasesUpdatedListener {
    companion object {
        const val YEARLY_PRODUCT_ID = "com.lauraco.cueweave.pro_yearly"
        const val MONTHLY_PRODUCT_ID = "com.lauraco.cueweave.pro_monthly"
        val PRODUCT_IDS = listOf(YEARLY_PRODUCT_ID, MONTHLY_PRODUCT_ID)

        fun isValidSubscriptionPurchase(
            purchaseState: Int,
            isAcknowledged: Boolean,
            products: List<String>,
            packageName: String,
            expectedPackage: String
        ): Boolean = purchaseState == Purchase.PurchaseState.PURCHASED && isAcknowledged &&
            packageName == expectedPackage && products.any { it in PRODUCT_IDS }
    }

    private data class Offer(
        val details: ProductDetails,
        val offerToken: String,
        val formattedPrice: String,
        val hasFreeTrial: Boolean
    )

    private var offers by mutableStateOf<Map<SubscriptionPlan, Offer>>(emptyMap())
    val yearlyPrice get() = offers[SubscriptionPlan.YEARLY]?.formattedPrice
    val monthlyPrice get() = offers[SubscriptionPlan.MONTHLY]?.formattedPrice
    val yearlyHasFreeTrial get() = offers[SubscriptionPlan.YEARLY]?.hasFreeTrial == true
    var loadingProducts by mutableStateOf(true)
        private set
    private var flowOpen by mutableStateOf(false)
    val purchasing get() = flowOpen || acknowledging.isNotEmpty()
    var activePlan by mutableStateOf<SubscriptionPlan?>(null)
        private set
    val pro get() = activePlan != null

    private val main = Handler(Looper.getMainLooper())
    private val client = BillingClient.newBuilder(host).setListener(this)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().enablePrepaidPlans().build())
        .enableAutoServiceReconnection().build()
    private var closed = false
    private var starting = false
    private var notifyRestore = false
    private var queryId = 0
    private val acknowledging = mutableStateMapOf<String, Boolean>()

    fun refresh(notify: Boolean = false) {
        if (closed) return
        notifyRestore = notifyRestore || notify
        if (starting) return
        loadingProducts = true
        if (client.isReady) return query()
        starting = true
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                main.post {
                    if (closed) return@post
                    starting = false
                    if (result.responseCode == OK) query() else {
                        loadingProducts = false
                        offers = emptyMap()
                        if (notifyRestore) message(R.string.store_error)
                        notifyRestore = false
                    }
                }
            }
            override fun onBillingServiceDisconnected() {
                main.post {
                    if (closed) return@post
                    starting = false
                    loadingProducts = false
                }
            }
        })
    }

    private fun selectOffer(plan: SubscriptionPlan, details: ProductDetails): Offer? {
        val yearly = plan == SubscriptionPlan.YEARLY
        val period = if (yearly) "P1Y" else "P1M"
        return details.subscriptionOfferDetails.orEmpty().mapNotNull { offer ->
            val phases = offer.pricingPhases.pricingPhaseList
            val recurring = phases.lastOrNull { it.priceAmountMicros > 0L } ?: return@mapNotNull null
            if (recurring.recurrenceMode != ProductDetails.RecurrenceMode.INFINITE_RECURRING ||
                recurring.billingPeriod != period || recurring != phases.last()) return@mapNotNull null
            val first = phases.first()
            val hasFreeTrial = first.priceAmountMicros == 0L
            // Only present offers whose complete pricing schedule the paywall can describe.
            if (hasFreeTrial) {
                if (!yearly || phases.size != 2 || first.billingCycleCount != 1 ||
                    first.billingPeriod !in listOf("P7D", "P1W")) return@mapNotNull null
            } else if (phases.size != 1) return@mapNotNull null
            Offer(details, offer.offerToken, recurring.formattedPrice, hasFreeTrial)
        }.maxByOrNull { it.hasFreeTrial }
    }

    private fun query() {
        val request = ++queryId
        val type = BillingClient.ProductType.SUBS
        val items = PRODUCT_IDS.map { id ->
            QueryProductDetailsParams.Product.newBuilder().setProductId(id).setProductType(type).build()
        }
        val params = QueryProductDetailsParams.newBuilder().setProductList(items).build()
        client.queryProductDetailsAsync(params) { status, result ->
            main.post {
                if (closed || request != queryId) return@post
                offers = if (status.responseCode == OK) {
                    SubscriptionPlan.entries.mapNotNull { plan ->
                        val details = result.productDetailsList.firstOrNull { it.productId == plan.productId }
                        details?.let { selectOffer(plan, it) }?.let { plan to it }
                    }.toMap()
                } else emptyMap()
                loadingProducts = false
            }
        }
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(type).build()) { status, purchases ->
            main.post {
                if (closed || request != queryId) return@post
                if (status.responseCode == OK) update(purchases, notifyRestore, full = true)
                else if (notifyRestore) message(R.string.store_error)
                notifyRestore = false
            }
        }
    }

    private fun valid(item: Purchase, acknowledged: Boolean = item.isAcknowledged) =
        isValidSubscriptionPurchase(item.purchaseState, acknowledged, item.products, item.packageName, host.packageName)

    private fun planOf(item: Purchase) = SubscriptionPlan.entries.first { it.productId in item.products }

    private fun update(items: List<Purchase>, notify: Boolean, full: Boolean) {
        val matching = items.filter { it.packageName == host.packageName && it.products.any { id -> id in PRODUCT_IDS } }
        val owned = matching.firstOrNull { valid(it) }
        val unacknowledged = matching.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED && !it.isAcknowledged }
        if (full) {
            // An authoritative snapshot also invalidates callbacks for purchases no longer present.
            val pendingTokens = unacknowledged.map { it.purchaseToken }.toSet()
            acknowledging.keys.toList().filterNot { it in pendingTokens }.forEach { acknowledging.remove(it) }
            activePlan = owned?.let { planOf(it) }
        } else if (owned != null) {
            activePlan = planOf(owned)
        }
        for (item in unacknowledged) {
            val token = item.purchaseToken
            val awaiting = acknowledging[token]
            acknowledging[token] = awaiting == true || (notify && owned == null)
            if (awaiting != null) continue
            val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build()
            client.acknowledgePurchase(params) { result ->
                main.post {
                    if (closed) return@post
                    val announce = acknowledging.remove(token) ?: return@post
                    if (result.responseCode == OK && valid(item, acknowledged = true)) {
                        activePlan = planOf(item)
                        if (announce) message(R.string.unlocked)
                    } else message(R.string.store_error)
                }
            }
        }
        if (notify) {
            when {
                owned != null -> message(R.string.unlocked)
                unacknowledged.isNotEmpty() -> Unit // Wait for acknowledgement.
                matching.any { it.purchaseState == Purchase.PurchaseState.PENDING } -> message(R.string.pending)
                else -> message(R.string.no_purchase)
            }
        }
    }

    override fun onPurchasesUpdated(status: BillingResult, purchases: MutableList<Purchase>?) {
        main.post {
            if (closed) return@post
            flowOpen = false
            when (status.responseCode) {
                OK -> {
                    update(purchases.orEmpty(), notify = true, full = false)
                    refresh()
                }
                ITEM_ALREADY_OWNED -> refresh(true)
                USER_CANCELED -> Unit
                else -> message(R.string.store_error)
            }
        }
    }

    fun buy(plan: SubscriptionPlan) {
        if (pro || purchasing || loadingProducts) return
        val offer = offers[plan]
        if (offer == null || !client.isReady) {
            refresh()
            message(R.string.store_error)
            return
        }
        val item = BillingFlowParams.ProductDetailsParams.newBuilder()
            .setProductDetails(offer.details).setOfferToken(offer.offerToken).build()
        val flow = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(item)).build()
        flowOpen = true
        val code = client.launchBillingFlow(host, flow).responseCode
        if (code != OK) {
            flowOpen = false
            if (code == ITEM_ALREADY_OWNED) refresh(true)
            else if (code != USER_CANCELED) message(R.string.store_error)
        }
    }

    fun manageSubscriptions() {
        host.openLink("https://play.google.com/store/account/subscriptions?package=${host.packageName}")
    }

    fun close() {
        closed = true
        client.endConnection()
    }
}
