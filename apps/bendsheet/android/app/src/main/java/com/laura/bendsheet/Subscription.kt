package com.laura.bendsheet

internal const val SKU = "com.coinnaut.bendsheet.pro_yearly"

internal data class Phase(
    val period: String, val micros: Long, val price: String,
    val recurring: Boolean, val cycles: Int
)
internal data class Offer(val token: String, val id: String?, val phases: List<Phase>)
internal data class AnnualPlan(val offerToken: String, val price: String, val hasFreeTrial: Boolean)

internal fun annualPlan(offers: List<Offer>): AnnualPlan? {
    var base: AnnualPlan? = null
    for (offer in offers) {
        val renewal = offer.phases.lastOrNull() ?: continue
        if (renewal.period != "P1Y" || !renewal.recurring || renewal.micros <= 0 ||
            renewal.price.isBlank() || offer.token.isBlank()) continue
        val first = offer.phases.first()
        // Only advertise the two-phase, seven-day offer described on the paywall.
        if (offer.phases.size == 2 && first.micros == 0L && first.cycles == 1 &&
            first.period in setOf("P7D", "P1W")) {
            return AnnualPlan(offer.token, renewal.price, true)
        }
        if (base == null && offer.id == null && offer.phases.size == 1) {
            base = AnnualPlan(offer.token, renewal.price, false)
        }
    }
    return base
}

// Only a successful full Play snapshot can revoke access. Null preserves the cache.
internal fun entitlementUpdate(purchased: Boolean, pending: Boolean, full: Boolean): Boolean? = when {
    purchased -> true
    pending || !full -> null
    else -> false
}
