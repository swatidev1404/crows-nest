package com.example.crows_nest

import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId

// Standalone JVM test. No emulator, Android libraries or credentials needed.
fun main() {
    val india = ZoneId.of("Asia/Kolkata")
    fun time(value: String, zone: ZoneId = india) =
        LocalDateTime.parse(value).atZone(zone).toInstant().toEpochMilli()
    fun rule(cadence: String, start: String = "2026-12-31") =
        ReminderRule("r", "Read", LocalDate.parse(start), cadence, 8 * 60)
    fun expectNext(cadence: String, from: String, expected: String, start: String = "2026-12-31") {
        val plan = ReminderPlan(time(from), 0L, india)
        rule(cadence, start).collect(plan, emptySet())
        check(plan.next == time(expected) && plan.due.isEmpty()) { cadence }
    }
    expectNext("once", "2026-12-30T23:59", "2026-12-31T08:00")
    expectNext("daily", "2026-12-31T08:00", "2027-01-01T08:00")
    expectNext("weekdays", "2027-01-01T08:01", "2027-01-04T08:00")
    expectNext("weekly", "2026-12-31T09:00", "2027-01-07T08:00")
    expectNext("fortnightly", "2026-12-31T09:00", "2027-01-14T08:00")
    expectNext("monthly", "2027-01-31T09:00", "2027-03-31T08:00")
    expectNext("yearly", "2096-03-01T00:00", "2104-02-29T08:00", "2096-02-29")
    val at = time("2026-12-31T08:00")
    val due = ReminderPlan(at + 60_000, at, india)
    rule("daily").collect(due, emptySet())
    rule("once").copy(title = "Walk").collect(due, emptySet())
    check(due.due == listOf("Read", "Walk") && due.next == time("2027-01-01T08:00"))
    val again = ReminderPlan(at + 60_001, due.next, india)
    rule("daily").collect(again, emptySet())
    check(again.due.isEmpty() && again.next == due.next)
    val stopped = ReminderPlan(at, at, india)
    rule("daily").copy(until = LocalDate.parse("2026-12-31")).collect(stopped, emptySet())
    rule("stopped").collect(stopped, emptySet())
    rule("once").collect(stopped, setOf(LocalDate.parse("2026-12-31")))
    check(stopped.next == 0L && stopped.due.isEmpty())
    rule("daily").copy(minute = 540).collect(stopped, emptySet())
    check(stopped.next == at + 3_600_000)
    val late = ReminderPlan(at + 3_600_001, at, india)
    rule("once").collect(late, emptySet())
    check(late.due.isEmpty() && late.next == 0L)
    val ny = ZoneId.of("America/New_York")
    val dst = ReminderPlan(time("2027-03-13T09:00", ny), 0L, ny)
    rule("daily").collect(dst, emptySet())
    check(dst.next == time("2027-03-14T08:00", ny))
    println("Reminder plan checks passed")
}
