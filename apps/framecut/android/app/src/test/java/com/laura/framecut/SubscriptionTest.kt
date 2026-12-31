package com.laura.framecut

import org.junit.Assert.*
import org.junit.Test

class SubscriptionTest {
    @Test fun yearlyOfferPrefersEligibleTrialAndSkipsBlankTokens() {
        assertEquals("com.coinnaut.framecut.pro_yearly", sku)
        val base = SubscriptionOffer("base", "P1Y", "$19.99")
        val trial = base.copy(token = "trial", trialPeriod = "P7D")
        val monthly = trial.copy(token = "monthly", period = "P1M")
        val otherTrial = trial.copy(token = "intro", trialPeriod = "P3D")
        assertEquals(trial, selectOffer(listOf(monthly, base, otherTrial, trial)))
        assertEquals(otherTrial, selectOffer(listOf(base, otherTrial)))
        assertEquals(base, selectOffer(listOf(monthly, trial.copy(token = " "), base)))
        assertEquals(monthly, selectOffer(listOf(monthly)))
        assertNull(selectOffer(listOf(base.copy(token = ""))))
    }

    @Test fun expiredSubscriptionsRevokeOnlyOnCompleteQueries() {
        assertEquals(false, entitlementUpdate(purchased = false, pending = false, full = true))
        assertNull(entitlementUpdate(purchased = false, pending = true, full = true))
        assertNull(entitlementUpdate(purchased = false, pending = false, full = false))
        assertEquals(true, entitlementUpdate(purchased = true, pending = true, full = false))
    }
}
