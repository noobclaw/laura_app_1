package com.laura.piperule

import org.junit.Assert.*
import org.junit.Test

class SubscriptionTest {
    @Test fun yearlyOfferPrefersTrialAndSkipsMissingTokens() {
        assertEquals("com.coinnaut.piperule.pro_yearly", BillingManager.ID)
        val base = Plan("base", "P1Y", "$14.99", false)
        val trial = base.copy(token = "trial", hasFreeTrial = true)
        val monthly = trial.copy(token = "monthly", period = "P1M")
        val blank = trial.copy(token = " ")
        assertEquals(trial, selectPlan(listOf(blank, monthly, base, trial)))
        assertEquals(base, selectPlan(listOf(monthly, base)))
        assertEquals(monthly, selectPlan(listOf(blank, monthly)))
        assertNull(selectPlan(listOf(blank)))
    }

    @Test fun onlyCompleteQueriesRevokeAndPendingKeepsCache() {
        assertEquals(true, entitlement(purchased = true, pending = true, fullQuery = true))
        assertEquals(false, entitlement(purchased = false, pending = false, fullQuery = true))
        assertNull(entitlement(purchased = false, pending = true, fullQuery = true))
        assertNull(entitlement(purchased = false, pending = false, fullQuery = false))
    }
}
