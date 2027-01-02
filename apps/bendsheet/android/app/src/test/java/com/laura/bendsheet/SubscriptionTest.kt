package com.laura.bendsheet

import org.junit.Assert.*
import org.junit.Test

class SubscriptionTest {
    private val annual = Phase("P1Y", 19990000L, "19,99 €", true, 0)
    private val free = Phase("P7D", 0L, "Free", false, 1)
    private val base = Offer("annual", null, listOf(annual))
    private val trial = Offer("eligible", "trial", listOf(free, annual))

    @Test fun eligibleTrialWinsAndDisplaysRecurringPrice() {
        val expected = AnnualPlan("eligible", "19,99 €", true)
        assertEquals(expected, annualPlan(listOf(base, trial)))
        assertEquals(expected, annualPlan(listOf(trial, base)))
        assertEquals(expected, annualPlan(listOf(trial.copy(phases = listOf(
            free.copy(period = "P1W", price = "$0.00"), annual)))))
    }

    @Test fun ineligibleOrDifferentIntroFallsBackToAnnualBase() {
        val expected = AnnualPlan("annual", "19,99 €", false)
        assertEquals(expected, annualPlan(listOf(base)))
        for (intro in listOf(free.copy(period = "P3D"), free.copy(cycles = 2), free.copy(micros = 1))) {
            assertEquals(expected, annualPlan(listOf(trial.copy(phases = listOf(intro, annual)), base)))
        }
    }

    @Test fun rejectMonthlyPrepaidEmptyOrFreeRenewal() {
        assertNull(annualPlan(emptyList()))
        assertNull(annualPlan(listOf(base.copy(phases = emptyList()), base.copy(token = ""))))
        for (invalid in listOf(annual.copy(period = "P1M"), annual.copy(recurring = false),
            annual.copy(micros = 0L), annual.copy(price = ""))) {
            assertNull(annualPlan(listOf(trial.copy(phases = listOf(free, invalid)))))
        }
    }

    @Test fun completedPurchaseWinsOverPending() {
        assertTrue(entitlementUpdate(true, true, true) == true)
        assertTrue(entitlementUpdate(true, false, false) == true)
    }

    @Test fun successfulEmptyQueryRevokesExpiredAccess() {
        assertTrue(entitlementUpdate(false, false, true) == false)
    }

    @Test fun noCacheWriteForPendingOrIncompleteSnapshot() {
        assertNull(entitlementUpdate(false, true, true))
        assertNull(entitlementUpdate(false, false, false))
        assertNull(entitlementUpdate(false, true, false))
    }
}
