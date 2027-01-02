package com.lauraco.panlio

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import com.android.billingclient.api.*

const val privacyURL="https://256btc.com/privacy/"
const val termsURL="https://play.google.com/about/play-terms/"
enum class Tier {
    annual;
    val id get() = "com.lauraco.panlio.pro.annual"
    fun cta(eligible: Boolean) = if (eligible) "trial_cta" else "subscribe"
}

class SubscriptionStore(context: Context): PurchasesUpdatedListener {
    companion object {
        private fun isAnnualPurchase(purchaseState: Int, products: List<String>,
                                     packageName: String, expectedPackage: String): Boolean =
            purchaseState == Purchase.PurchaseState.PURCHASED && packageName == expectedPackage &&
                products.singleOrNull() == Tier.annual.id

        fun isValidSubscriptionPurchase(purchaseState: Int, isAcknowledged: Boolean, products: List<String>,
                                        packageName: String, expectedPackage: String): Boolean =
            isAcknowledged && isAnnualPurchase(purchaseState, products, packageName, expectedPackage)
    }

    private val main = Handler(Looper.getMainLooper())
    private val expectedPackage = context.packageName
    private val subs = BillingClient.ProductType.SUBS
    private val client = BillingClient.newBuilder(context).setListener(this).enableAutoServiceReconnection()
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build()).build()
    private var closed = false
    private var connecting = false
    private var acknowledging = false
    private var generation = 0
    private var product by mutableStateOf<ProductDetails?>(null)
    private var verified by mutableStateOf(false)
    var active by mutableStateOf<Tier?>(null)
        private set
    var fetching by mutableStateOf(true)
        private set
    var restoring by mutableStateOf(false)
        private set
    var restoreResult by mutableStateOf<String?>(null)
        private set
    var failed by mutableStateOf(false)
        private set
    var busy by mutableStateOf(false)
        private set
    val pro get() = active == Tier.annual
    val ready get() = verified && !fetching && !busy && !failed

    private fun onMain(action: () -> Unit) {
        main.post { if (!closed) action() }
    }

    private fun offer(): ProductDetails.SubscriptionOfferDetails? =
        product?.subscriptionOfferDetails.orEmpty().filter {
            val phases = it.pricingPhases.pricingPhaseList
            val renewal = phases.lastOrNull() ?: return@filter false
            renewal.billingPeriod == "P1Y" && renewal.recurrenceMode == ProductDetails.RecurrenceMode.INFINITE_RECURRING &&
                (phases.size == 1 || (phases.size == 2 && phases.first().priceAmountMicros == 0L &&
                    phases.first().billingPeriod in setOf("P1W","P7D") && phases.first().billingCycleCount == 1))
        }.maxByOrNull { it.pricingPhases.pricingPhaseList.size }

    val eligible get() = offer()?.pricingPhases?.pricingPhaseList?.size == 2
    fun price(tier: Tier): String? = offer()?.takeIf { product?.productId == tier.id }
        ?.pricingPhases?.pricingPhaseList?.lastOrNull()?.formattedPrice

    fun restore() {
        restoring = true
        restoreResult = null
        connect()
    }

    private fun fail() {
        failed = true
        fetching = false
        restoring = false
    }

    fun connect() {
        // An acknowledgement is always followed by a fresh ownership query.
        if (closed || connecting || acknowledging) return
        fetching = true
        verified = false
        failed = false
        if (client.isReady) { refresh(); return }
        connecting = true
        client.startConnection(object: BillingClientStateListener {
            override fun onBillingServiceDisconnected() = onMain {
                generation++
                connecting = false
                acknowledging = false
                verified = false
                busy = false
                fail()
            }
            override fun onBillingSetupFinished(result: BillingResult) = onMain {
                connecting = false
                if (result.responseCode == BillingClient.BillingResponseCode.OK) refresh() else fail()
            }
        })
    }

    private fun refresh() {
        val ticket = ++generation
        val request = QueryProductDetailsParams.Product.newBuilder()
            .setProductId(Tier.annual.id).setProductType(subs).build()
        val params = QueryProductDetailsParams.newBuilder().setProductList(listOf(request)).build()
        client.queryProductDetailsAsync(params) { result, details ->
            onMain {
                if (ticket != generation) return@onMain
                product = details.productDetailsList.firstOrNull { it.productId == Tier.annual.id && it.productType == subs }
                fetching = false
                if (result.responseCode != BillingClient.BillingResponseCode.OK || offer() == null) failed = true
            }
        }
        queryOwnership(ticket)
    }

    private fun queryOwnership(ticket: Int, canAcknowledge: Boolean = true) {
        val params = QueryPurchasesParams.newBuilder().setProductType(subs).build()
        client.queryPurchasesAsync(params) { result, purchases ->
            onMain {
                if (ticket != generation) return@onMain
                if (result.responseCode != BillingClient.BillingResponseCode.OK) {
                    fail()
                    return@onMain
                }
                val valid = purchases.any {
                    isValidSubscriptionPurchase(it.purchaseState, it.isAcknowledged, it.products, it.packageName, expectedPackage)
                }
                active = if (valid) Tier.annual else null
                val unacknowledged = purchases.firstOrNull {
                    !it.isAcknowledged && isAnnualPurchase(it.purchaseState, it.products, it.packageName, expectedPackage)
                }
                if (unacknowledged != null) {
                    if (canAcknowledge) acknowledge(ticket, unacknowledged) else fail()
                    return@onMain
                }
                verified = true
                if (restoring) {
                    restoreResult = if (pro) "restored" else "none_restored"
                    restoring = false
                }
            }
        }
    }

    private fun acknowledge(ticket: Int, purchase: Purchase) {
        acknowledging = true
        val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build()
        client.acknowledgePurchase(params) { result ->
            onMain {
                if (ticket != generation) return@onMain
                acknowledging = false
                if (result.responseCode == BillingClient.BillingResponseCode.OK) {
                    queryOwnership(ticket, canAcknowledge = false)
                } else fail()
            }
        }
    }

    fun buy(activity: Activity) {
        if (!ready || pro || restoring) return
        val item = product ?: return
        val token = offer()?.offerToken ?: return
        val params = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(item).setOfferToken(token).build()
        busy = true
        val result = client.launchBillingFlow(activity, BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(params)).build())
        if (result.responseCode != BillingClient.BillingResponseCode.OK) {
            busy = false
            if (result.responseCode == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) connect() else fail()
        }
    }

    override fun onPurchasesUpdated(result: BillingResult, purchases: MutableList<Purchase>?) = onMain {
        busy = false
        connect()
        when (result.responseCode) {
            BillingClient.BillingResponseCode.OK, BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED,
            BillingClient.BillingResponseCode.USER_CANCELED -> Unit
            else -> failed = true
        }
    }

    fun manage(activity: Activity) {
        activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/account/subscriptions?sku=com.lauraco.panlio.pro.annual&package=com.lauraco.panlio")))
    }

    fun close() {
        closed = true
        client.endConnection()
    }
}
