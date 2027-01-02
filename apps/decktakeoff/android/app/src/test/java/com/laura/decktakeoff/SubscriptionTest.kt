package com.laura.decktakeoff

import org.junit.Assert.*
import org.junit.Test

class SubscriptionTest {
    private val year = Phase("P1Y", 12990000L, "12,99 €", true)
    private val base = Offer("base", true, listOf(year))
    private val trial = Offer("trial", false, listOf(Phase("P7D", 0L, "Free", false), year))

    @Test fun eligibleTrialUsesItsTokenAndRecurringPrice() {
        for (period in listOf("P7D", "P1W")) {
            val eligible = trial.copy(phases = listOf(Phase(period, 0L, "$0.00", false), year))
            val selected = requireNotNull(annualOffer(listOf(base, eligible)))
            assertEquals("trial", selected.token)
            assertTrue(selected.hasFreeTrial)
            assertEquals("12,99 €", selected.price)
        }
    }

    @Test fun ineligibleOrDifferentTrialFallsBackToBase() {
        val other = trial.copy(phases = listOf(Phase("P1M", 0L, "Free", false), year))
        val selected = requireNotNull(annualOffer(listOf(other, base)))
        assertEquals(base, selected)
        assertFalse(selected.hasFreeTrial)
    }

    @Test fun neverLaunchMonthlyOrInvalidOffers() {
        assertNull(annualOffer(listOf(base.copy(token = ""), base.copy(phases = emptyList()),
            base.copy(phases = listOf(year.copy(micros = 0))),
            base.copy(phases = listOf(year.copy(recurring = false))),
            trial.copy(phases = listOf(trial.phases.first(), year.copy(period = "P1M"))))))
    }

    @Test fun onlyCompleteSuccessfulQueryCanRevoke() {
        assertEquals(false, entitlement(false, false, true))
        assertNull(entitlement(false, false, false))
        assertNull(entitlement(false, true, true))
        assertNull(entitlement(false, true, false))
        assertEquals(true, entitlement(true, true, true))
        assertEquals(true, entitlement(true, false, false))
    }
}
