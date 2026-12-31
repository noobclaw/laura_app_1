package com.laura.pooldose

import android.icu.text.MeasureFormat
import android.icu.util.Measure
import android.icu.util.MeasureUnit
import com.android.billingclient.api.ProductDetails
import java.util.Locale

internal data class Plan(
    val token: String,
    val period: String,
    val price: String,
    val hasFreeTrial: Boolean,
    val trialPeriod: String? = null
)

// A Play fallback offer may have a different billing period from the configured year.
internal fun periodLabel(period: String, language: String): String {
    val value = period.drop(1).dropLast(1).toIntOrNull() ?: return period
    val unit = when (period.last()) {
        'D' -> MeasureUnit.DAY
        'W' -> MeasureUnit.WEEK
        'M' -> MeasureUnit.MONTH
        'Y' -> MeasureUnit.YEAR
        else -> return period
    }
    val format = MeasureFormat.getInstance(Locale.forLanguageTag(language), MeasureFormat.FormatWidth.WIDE)
    return format.formatMeasures(Measure(value, unit))
}

internal fun selectPlan(plans: List<Plan>): Plan? {
    val available = plans.filter { it.token.isNotBlank() }
    val annual = available.filter { it.period == "P1Y" }
    val choices = annual.ifEmpty { available }
    return choices.firstOrNull { it.hasFreeTrial } ?: choices.firstOrNull()
}

internal fun ProductDetails.selectedPlan(): Plan? =
    selectPlan(subscriptionOfferDetails.orEmpty().mapNotNull { offer ->
        val phases = offer.pricingPhases.pricingPhaseList
        val recurring = phases.lastOrNull() ?: return@mapNotNull null
        Plan(offer.offerToken, recurring.billingPeriod, recurring.formattedPrice,
            phases.first().priceAmountMicros == 0L, phases.first().billingPeriod)
    })

// Only a complete, successful Play query can establish absence. Null keeps the cache.
internal fun entitlement(purchased: Boolean, pending: Boolean, fullQuery: Boolean): Boolean? = when {
    purchased -> true
    pending || !fullQuery -> null
    else -> false
}
