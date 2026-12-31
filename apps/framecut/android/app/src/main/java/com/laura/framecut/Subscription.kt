package com.laura.framecut

internal data class SubscriptionOffer(
    val token: String,
    val period: String,
    val formattedPrice: String,
    val trialPeriod: String? = null
) {
    val hasFreeTrial: Boolean get() = trialPeriod != null
    val hasWeekTrial: Boolean get() = trialPeriod == "P1W" || trialPeriod == "P7D"
}

internal fun selectOffer(offers: List<SubscriptionOffer>): SubscriptionOffer? {
    val usable = offers.filter { it.token.isNotBlank() }
    val candidates = usable.filter { it.period == "P1Y" }.ifEmpty { usable }
    return candidates.firstOrNull { it.hasWeekTrial }
        ?: candidates.firstOrNull { it.hasFreeTrial }
        ?: candidates.firstOrNull()
}

// Only a complete, successful Play query can revoke. Null leaves the cache unchanged.
internal fun entitlementUpdate(purchased: Boolean, pending: Boolean, full: Boolean): Boolean? = when {
    purchased -> true
    pending || !full -> null
    else -> false
}
