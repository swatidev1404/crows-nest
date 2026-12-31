package com.example.crows_nest

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit

/** A version ends on the effective date of the next edit, including a stop. */
internal data class ReminderRule(
    val series: String, val title: String, val start: LocalDate,
    val cadence: String, val minute: Int, val until: LocalDate? = null
) {
    // Mirror CalendarRoutine.schedule. Never clamp a missing calendar date.
    private fun matches(day: LocalDate): Boolean = when (cadence) {
        "once" -> day == start
        "daily" -> true
        "weekdays" -> day.dayOfWeek.value <= 5
        "weekly" -> day.dayOfWeek == start.dayOfWeek
        "fortnightly" -> ChronoUnit.DAYS.between(start, day) % 14 == 0L
        "monthly" -> day.dayOfMonth == start.dayOfMonth
        "yearly" -> day.month == start.month && day.dayOfMonth == start.dayOfMonth
        else -> false
    }

    fun collect(plan: ReminderPlan, outcomes: Set<LocalDate>) {
        if (minute !in 0..1439 || cadence == "stopped" || title.isBlank()) return
        var day = maxOf(start, plan.firstDay)
        if (cadence == "once" && day != start) return
        // Even Feb 29 recurs within eight years across non-leap centuries.
        val limit = day.plusYears(8)
        while ((until == null || day < until) && day <= limit) {
            if (matches(day) && day !in outcomes) {
                val at = day.atTime(minute / 60, minute % 60).atZone(plan.zone)
                    .toInstant().toEpochMilli()
                if (plan.add(at, title)) break
            }
            if (cadence == "once") break
            day = day.plusDays(1)
        }
    }
}

/** One wakeup per timestamp. Collect delayed alerts together, then arm the next. */
internal class ReminderPlan(
    val now: Long, pending: Long, val zone: ZoneId = ZoneId.systemDefault()
) {
    // A fresh install must never announce old calendar entries.
    private val lower = if (pending in 1..now) maxOf(pending, now - 3_600_000) else now + 1
    val firstDay: LocalDate = Instant.ofEpochMilli(lower).atZone(zone).toLocalDate()
    var next: Long = 0
        private set
    val due = mutableListOf<String>()

    fun add(at: Long, title: String): Boolean {
        if (at < lower) return false
        if (at <= now) {
            due.add(title)
            return false
        }
        if (next == 0L || at < next) next = at
        return true
    }
}
