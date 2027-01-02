package com.laura.decktakeoff

import com.android.billingclient.api.ProductDetails

const val PRODUCT = "com.coinnaut.decktakeoff.pro_yearly"

internal data class Phase(val period: String, val micros: Long, val price: String, val recurring: Boolean)
internal data class Offer(val token: String, val base: Boolean, val phases: List<Phase>) {
    val price get() = phases.last().price
    val hasFreeTrial: Boolean get() = phases.firstOrNull()?.micros == 0L
}

internal fun annualOffer(offers: List<Offer>): Offer? {
    val annual = offers.filter { offer ->
        val lastPhase = offer.phases.lastOrNull()
        offer.token.isNotBlank() && lastPhase?.period == "P1Y" &&
            lastPhase.recurring && lastPhase.micros > 0
    }
    // Only advertise the week when Play actually returns it for this account.
    return annual.firstOrNull {
        it.hasFreeTrial && it.phases.size == 2 && it.phases.first().period in setOf("P1W", "P7D")
    } ?: annual.firstOrNull { it.base && it.phases.size == 1 }
}

internal fun ProductDetails.annualOffer(): Offer? =
    annualOffer(subscriptionOfferDetails.orEmpty().map { offer ->
        Offer(offer.offerToken, offer.offerId == null, offer.pricingPhases.pricingPhaseList.map {
            Phase(it.billingPeriod, it.priceAmountMicros, it.formattedPrice,
                it.recurrenceMode == ProductDetails.RecurrenceMode.INFINITE_RECURRING)
        })
    })

// A pending transaction or a partial update cannot establish absence.
internal fun entitlement(purchased: Boolean, pending: Boolean, fullQuery: Boolean): Boolean? = when {
    purchased -> true
    pending || !fullQuery -> null
    else -> false
}
