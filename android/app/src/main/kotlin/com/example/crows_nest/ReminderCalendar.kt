package com.example.crows_nest

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.format.DateTimeParseException

/** Read the same committed schedule as My Day, even with Flutter stopped. */
internal fun readCalendar(context: Context, plan: ReminderPlan) {
    val file = context.getDatabasePath("crows_nest.db")
    if (!file.exists()) return
    SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
        val since = arrayOf(plan.firstDay.toString())
        val results = mutableMapOf<String, MutableSet<LocalDate>>()
        db.rawQuery("SELECT series,day FROM routine_results WHERE day >= ?", since).use { rows ->
            while (rows.moveToNext()) {
                val day = parseDate(rows.getString(1)) ?: continue
                results.getOrPut(rows.getString(0)) { mutableSetOf() }.add(day)
            }
        }
        db.rawQuery("""
            SELECT series,title,effective,cadence,minute,
              (SELECT MIN(n.effective) FROM routine_versions n
               WHERE n.series=v.series AND n.effective>v.effective) AS endDay
            FROM routine_versions v
            WHERE cadence <> 'stopped' AND (endDay IS NULL OR endDay > ?)
        """.trimIndent(), since).use { rows ->
            while (rows.moveToNext()) {
                val series = rows.getString(0)
                val start = parseDate(rows.getString(2)) ?: continue
                ReminderRule(series, rows.getString(1), start, rows.getString(3),
                    rows.getInt(4), parseDate(rows.getString(5)))
                    .collect(plan, results[series].orEmpty())
            }
        }
        // Earlier Crow editions store individual dated blocks.
        db.rawQuery("SELECT startTime,title FROM blocks WHERE startTime >= ?",
            arrayOf(plan.firstDay.minusDays(1).toString())).use { rows ->
            while (rows.moveToNext()) {
                val stamp = rows.getString(0)
                val at = try {
                    if (stamp.endsWith("Z")) Instant.parse(stamp)
                    else LocalDateTime.parse(stamp).atZone(plan.zone).toInstant()
                } catch (_: DateTimeParseException) { continue }
                plan.add(at.toEpochMilli(), rows.getString(1))
            }
        }
    }
}

private fun parseDate(raw: String?): LocalDate? = try {
    raw?.let { LocalDate.parse(it) }
} catch (_: DateTimeParseException) { null }
